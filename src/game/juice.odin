/*
Game juice: screen shake, particles, hit-stop, and the Level-complete moment.
Every effect here is cosmetic and lands on a sound from audio.odin, at the
same simulation step, so what you see and hear arrive together.

Rule: nothing here may change when a tap counts. The simulation never sees
any of it, and hit-stop (a short freeze) happens only on moments that end
play in a Domain (into a gate, into a hole, off an edge), never on bounces or
kicks mid-play, where it would shift the timed taps of 1.4, 1.9, 1.10 and
1.11 off what the player's rhythm expects.

Knobs (playtest.json5, settings.odin): `juice` turns all of it off, `shake`
and `particles` scale it (0 to 2), `hit_stop` and `flash` turn those parts
off on their own.
*/
package game

import "core:math"
import sdl "vendor:sdl3"

import "../world"

MAX_PARTICLES :: 384

// Shake: each event adds "trauma" (0..1), which decays; the offset is
// trauma squared, so small bumps barely move and big ones really kick.
SHAKE_MAX   :: 0.022 // of the screen's shorter side, at trauma 1
SHAKE_DECAY :: 2.4   // trauma lost per second

// Hit-stop: the game holds still for a beat when play in a Domain ends.
HITSTOP_EXIT  :: 0.05
HITSTOP_DEATH :: 0.08
HITSTOP_CLEAR :: 0.12

// The Level-complete moment (the Level's last gate): a longer exit with a
// flash, a shockwave across the screen, sparks in both colours, and the
// stars streaking past.
LEVEL_CLEAR_TIME :: 1.2 // replaces EXIT_TIME for that gate
CLEAR_FLASH_TIME :: 0.35
WARP_TIME        :: 1.6 // stars streak over this, from the gate on

// Impacts at least this hard (units/s) shake the screen.
SHAKE_IMPACT_MIN :: 3.5

Particle :: struct {
	pos, vel: Vec2,
	age, life: f32,
	size:      f32, // half-size: world units, or pixels when `screen`
	col:       Color,
	drag:      f32, // fraction of speed lost per second (roughly)
	pull_at:   Vec2, // pulled toward this point...
	pull:      f32,  // ...this hard (units/s²), 0 for none
	screen:    bool, // in screen pixels; survives a Domain change
}

Juice :: struct {
	parts:      [MAX_PARTICLES]Particle,
	part_count: int,
	rng:        u32,
	trauma:     f32,
	hitstop:    f32,  // seconds of freeze left
	level_clear: bool, // this exit is through the Level's last gate
	clear_time: f64,  // when the last Level-complete moment started
	clear_at:   Vec2, // and where on screen, in pixels
	collapsed:  bool, // the black hole's final thump has been shown
}

juice_on :: proc(s: ^State) -> bool {
	return s.settings.juice
}

rnd :: proc(s: ^State) -> f32 {
	if s.rng == 0 do s.rng = 0x51CE_D00D
	x := &s.rng
	x^ ~= x^ << 13
	x^ ~= x^ >> 17
	x^ ~= x^ << 5
	return f32(x^ >> 8) / f32(1 << 24)
}

rnd_range :: proc(s: ^State, lo, hi: f32) -> f32 {
	return lo + (hi - lo) * rnd(s)
}

dir_of :: proc(ang: f32) -> Vec2 {
	return {math.cos(ang), math.sin(ang)}
}

// How many particles an effect gets, scaled by the `particles` knob.
part_n :: proc(s: ^State, n: int) -> int {
	return int(math.round(f32(n) * s.settings.particles))
}

spawn :: proc(s: ^State, p: Particle) {
	if s.part_count >= MAX_PARTICLES {
		// Full: replace the oldest-looking one rather than drop the new.
		worst, worst_k := 0, f32(-1)
		for q, i in s.parts[:s.part_count] {
			if k := q.age / q.life; k > worst_k do worst, worst_k = i, k
		}
		s.parts[worst] = p
		return
	}
	s.parts[s.part_count] = p
	s.part_count += 1
}

// A spray of `n` sparks from `at`, centred on direction `ang`, spread ±`spread`.
spray :: proc(s: ^State, at: Vec2, n: int, ang, spread, speed_lo, speed_hi, life_lo, life_hi, size: f32, col: Color, drag: f32 = 5) {
	for _ in 0 ..< part_n(s, n) {
		a := ang + rnd_range(s, -spread, spread)
		spawn(s, {
			pos  = at,
			vel  = dir_of(a) * rnd_range(s, speed_lo, speed_hi),
			life = rnd_range(s, life_lo, life_hi),
			size = size * rnd_range(s, 0.7, 1.2),
			col  = col,
			drag = drag,
		})
	}
}

add_trauma :: proc(s: ^State, t: f32) {
	s.trauma = min(s.trauma + t, 1)
}

// ---------------------------------------------------------------------------
// Events, called from game.odin at the step they happen.

// A Domain has just started (or restarted): the orb gathers in from motes.
juice_enter :: proc(s: ^State) {
	// World particles belong to the Domain that's gone.
	n := 0
	for p in s.parts[:s.part_count] {
		if p.screen {
			s.parts[n] = p
			n += 1
		}
	}
	s.part_count = n
	s.hitstop = 0
	s.level_clear = false
	s.collapsed = false
	if !juice_on(s) do return
	dur: f32 = s.turning ? TURN_TIME : ENTER_TIME
	col := charge_light(s.sim.charge)
	count := part_n(s, 10)
	for i in 0 ..< count {
		a := f32(i) / f32(max(count, 1)) * math.TAU + rnd_range(s, -0.2, 0.2)
		d := rnd_range(s, 0.9, 1.4)
		spawn(s, {
			pos  = s.sim.pos + dir_of(a) * d,
			vel  = -dir_of(a) * d / dur,
			life = dur,
			size = 0.05,
			col  = col,
		})
	}
}

// A hard bounce (the same moment as the pop and the tick).
juice_impact :: proc(s: ^State) {
	if !juice_on(s) do return
	n := s.sim.pos - s.sim.impact_at
	l := math.sqrt(n.x * n.x + n.y * n.y)
	if l < 1e-5 do return
	n /= l
	strength := clamp(s.sim.impact / BOUNCE_LOUD, 0, 1)
	col := NEUTRAL
	if i := s.sim.impact_body; i >= 0 {
		b := current(s).bodies[i]
		if b.charge != .neutral do col = charge_light(b.charge)
	}
	spray(s, s.sim.impact_at, 2 + int(7 * strength), math.atan2(n.y, n.x), 1.2,
		1.5, 2 + 5 * strength, 0.15, 0.32, 0.045, col)
	if s.sim.impact >= SHAKE_IMPACT_MIN do add_trauma(s, 0.12 + 0.2 * strength)
}

// A tap: the orb sheds a few specks of the colour it just left.
juice_flip :: proc(s: ^State, old: world.Charge) {
	if !juice_on(s) do return
	spray(s, s.sim.pos, 5, rnd_range(s, 0, math.TAU), math.PI, 0.8, 1.8, 0.2, 0.35, 0.04, charge_light(old), 4)
}

// A flipper's kick.
juice_kick :: proc(s: ^State, b: world.Body, reach: f32) {
	if !juice_on(s) do return
	v := s.sim.vel
	ang := math.atan2(v.y, v.x)
	spray(s, s.sim.pos, 4 + int(6 * reach), ang + math.PI, 0.7, 1.5, 4, 0.15, 0.3, 0.05, charge_light(b.charge))
	add_trauma(s, 0.15 + 0.2 * reach)
}

// Into an exit gate. `clear` is the Level's last gate.
juice_exit :: proc(s: ^State, b: world.Body, clear: bool) {
	s.level_clear = clear
	if !juice_on(s) do return
	if s.settings.hit_stop do s.hitstop = clear ? HITSTOP_CLEAR : HITSTOP_EXIT
	at := s.exit_point
	// Sparks in the gate's colour and white; the white ones read against
	// the gate's own glow.
	spray(s, at, clear ? 30 : 14, 0, math.PI, 2, clear ? 8 : 5.5, 0.4, 0.8, 0.065, charge_light(b.charge), 3)
	spray(s, at, clear ? 14 : 8, 0, math.PI, 1.5, 4.5, 0.3, 0.6, 0.06, NEUTRAL, 3)
	add_trauma(s, clear ? 0.55 : 0.18)
	if !clear do return
	s.clear_time = s.time
	s.clear_at = to_screen(target_view(s, s.sim.region), at)
	// Sparks in both colours, in screen space, so they fly on across the
	// next Domain as it turns in.
	short := min(s.screen.x, s.screen.y)
	for i in 0 ..< part_n(s, 56) {
		col := i % 2 == 0 ? POS_LIGHT : NEG_LIGHT
		spawn(s, {
			pos    = s.clear_at,
			vel    = dir_of(rnd_range(s, 0, math.TAU)) * rnd_range(s, 0.3, 1.4) * short,
			life   = rnd_range(s, 0.7, 1.4),
			size   = short * rnd_range(s, 0.012, 0.02),
			col    = col,
			drag   = 2.2,
			screen = true,
		})
	}
}

// Into a black hole, or off an open edge.
juice_death :: proc(s: ^State) {
	if !juice_on(s) do return
	if s.settings.hit_stop do s.hitstop = HITSTOP_DEATH
	if s.fell_out {
		v := s.death_vel
		// Debris left behind at the edge as the orb sails off: thrown back
		// and along the gap, so it stays on screen where you can see it.
		q := s.sim.region
		at := Vec2{clamp(s.death_pos.x, q[0], q[0] + q[2]), clamp(s.death_pos.y, q[1], q[1] + q[3])}
		spray(s, at, 14, math.atan2(v.y, v.x) + math.PI, 1.9, 1, 3.5, 0.4, 0.8, 0.07, charge_light(s.sim.charge), 2.5)
		add_trauma(s, s.lost_life ? 0.5 : 0.3)
	} else if s.stuck.fizzled {
		// The orb comes apart where it sat: specks drift off and fade.
		spray(s, s.death_pos, 16, 0, math.PI, 0.4, 1.6, 0.5, 1.0, 0.06, charge_light(s.sim.charge), 1.5)
		add_trauma(s, s.lost_life ? 0.35 : 0.15)
	} else {
		add_trauma(s, 0.3)
	}
}

// The spiral has finished: the hole swallows the orb with a thump (it lands
// on the thump at the end of the Lose sound).
juice_collapse :: proc(s: ^State) {
	s.collapsed = true
	if !juice_on(s) do return
	spray(s, s.hole_point, 20, 0, math.PI, 4, 8, 0.3, 0.5, 0.06, HOLE_RIM, 4)
	add_trauma(s, s.lost_life ? 0.6 : 0.4)
}

// ---------------------------------------------------------------------------
// Per frame.

// Runs every frame before the game's own update. Returns true while the
// game is held still by a hit-stop.
juice_update :: proc(s: ^State, dt: f32) -> (frozen: bool) {
	s.trauma = max(s.trauma - SHAKE_DECAY * dt, 0)
	if s.hitstop > 0 {
		s.hitstop -= dt
		return true
	}
	// Particles keep to the game's clock, slow-mo included.
	pdt := s.mid_turn > 0 ? dt * MID_TURN_SLOW : dt

	// The orb sheds specks that are pulled into the hole as it spirals in.
	if juice_on(s) && s.phase == .Dying && !s.fell_out && !s.stuck.fizzled && s.phase_time < DIE_TIME * 0.7 {
		pos, size, _ := orb_pose(s)
		if rnd(s) < s.settings.particles {
			spawn(s, {
				pos     = pos + dir_of(rnd_range(s, 0, math.TAU)) * world.ORB_RADIUS * size,
				vel     = dir_of(rnd_range(s, 0, math.TAU)) * 0.6,
				life    = 0.45,
				size    = 0.06,
				col     = charge_light(s.sim.charge),
				drag    = 1,
				pull_at = s.hole_point,
				pull    = 40,
			})
		}
	}

	n := 0
	for &p in s.parts[:s.part_count] {
		p.age += pdt
		if p.age >= p.life do continue
		if p.pull > 0 {
			d := p.pull_at - p.pos
			l := math.sqrt(d.x * d.x + d.y * d.y)
			if l < 0.08 do continue // swallowed
			p.vel += d / l * p.pull * pdt
		}
		p.vel *= max(1 - p.drag * pdt, 0)
		p.pos += p.vel * pdt
		s.parts[n] = p
		n += 1
	}
	s.part_count = n
	return false
}

// The screen offset this frame, in pixels: smooth noise from a few sines,
// scaled by trauma squared. Pixelated, it moves in whole blocks so the
// picture stays crisp.
shake_offset :: proc(s: ^State, block: f32) -> Vec2 {
	if !juice_on(s) || s.trauma <= 0 || s.settings.shake <= 0 do return {}
	amt := s.trauma * s.trauma * SHAKE_MAX * min(s.screen.x, s.screen.y) * s.settings.shake
	t := f32(s.time)
	o := Vec2{
		math.sin(t * 47) * 0.6 + math.sin(t * 83 + 1.3) * 0.4,
		math.sin(t * 53 + 2.1) * 0.6 + math.sin(t * 71 + 0.4) * 0.4,
	} * amt
	if block > 1 do o = {math.round(o.x / block) * block, math.round(o.y / block) * block}
	return o
}

// How far the stars are streaking, 0..1, after a Level is cleared.
warp_amount :: proc(s: ^State) -> f32 {
	if !juice_on(s) || s.clear_time <= 0 do return 0
	k := f32(s.time - s.clear_time) / WARP_TIME
	if k < 0 || k >= 1 do return 0
	return math.sin(k * math.PI) * (1 - 0.3 * k)
}

draw_particles :: proc(s: ^State, r: ^sdl.Renderer, v: View, screen: bool, fade: f32 = 1) {
	for p in s.parts[:s.part_count] {
		if p.screen != screen do continue
		k := p.age / p.life
		a := (1 - k * k) * fade
		size := p.size * (1 - 0.5 * k)
		box(r, v, p.pos, p.pos, size, with_alpha(p.col, a))
	}
}

// Over the exit gate as you go through it: a white flash.
draw_gate_flash :: proc(s: ^State, r: ^sdl.Renderer, v: View) {
	if !juice_on(s) || s.phase != .Exiting || s.sim.gate < 0 do return
	b := current(s).bodies[s.sim.gate]
	k := s.phase_time / (EXIT_TIME * 0.8)
	if k >= 1 do return
	a := (1 - k) * (1 - k)
	capsule(r, v, b.a, b.b, b.radius * (1 + 0.8 * a), with_alpha(NEUTRAL, 0.85 * a))
}

// The Level-complete flash and shockwave, in screen space over everything
// but the life dots.
draw_clear :: proc(s: ^State, r: ^sdl.Renderer) {
	if !juice_on(s) || s.clear_time <= 0 do return
	since := f32(s.time - s.clear_time)
	px := View{scale = 1}
	diag := math.sqrt(s.screen.x * s.screen.x + s.screen.y * s.screen.y)
	// Two rings, one in each colour, the second a beat behind.
	for i in 0 ..< 2 {
		k := (since - f32(i) * 0.12) / 0.9
		if k <= 0 || k >= 1 do continue
		rad := diag * ease_out(k)
		w := max(diag * 0.012 * (1 - k), 2)
		col := i == 0 ? POS_LIGHT : NEG_LIGHT
		ring(r, px, s.clear_at, rad, rad + w, with_alpha(col, 0.8 * (1 - k)))
	}
	if s.settings.flash && since < CLEAR_FLASH_TIME {
		k := since / CLEAR_FLASH_TIME
		a := 0.55 * (1 - k) * (1 - k)
		sdl.SetRenderDrawColorFloat(r, 1, 0.98, 0.92, a)
		rect := sdl.FRect{0, 0, s.screen.x, s.screen.y}
		sdl.RenderFillRect(r, &rect)
	}
}

// How long the exit animation runs.
exit_time :: proc(s: ^State) -> f32 {
	return s.level_clear && juice_on(s) ? LEVEL_CLEAR_TIME : EXIT_TIME
}
