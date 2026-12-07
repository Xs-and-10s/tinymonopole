/*
Platform-agnostic game state and flow. Knows about taps and time, and draws
with the SDL renderer. It never touches windows, events, or app lifecycle;
that lives in the `tinymonopole` package one level up.

Files in this package:

	game.odin     state, taps, the per-frame update and Domain-to-Domain flow
	domains.odin  the Domain library (embedded, or hot-reloaded on desktop)
	view.odin     fitting a Domain to the screen, and rotating it
	draw.odin     rendering
	pixel.odin    the optional pixelated look
	audio.odin    procedural sound: one-shots, live layers, mixing
	settings.odin playtest settings (playtest.json5)
	juice.odin    shake, particles, hit-stop, the Level-complete moment

The simulation itself (forces, collisions, Domain files) is in src/world.
*/
package game

import "core:log"
import "core:math"
import "core:strconv"
import "core:strings"

import "../world"

Vec2 :: world.Vec2

// Flow timing, seconds.
EXIT_TIME  :: 0.45 // orb drawn into the gate, Domain fades
DIE_TIME   :: 0.75 // orb spirals into the black hole
ENTER_TIME :: 0.30 // new Domain fades in (no turn)
TURN_TIME  :: 0.70 // new Domain rotates into place when the orientation changes

// Crossing a turn line (Domain 1.8): the view swings round to the new region
// over MID_TURN_TIME while the game runs at MID_TURN_SLOW speed, so the player
// has time to turn the phone. Taps still work.
MID_TURN_TIME :: 0.9
MID_TURN_SLOW :: 0.3

// Lives (Mark, 2026-12-06). Touching a black hole or leaving through an open
// edge costs one. While any are left the Domain restarts; losing the last
// sends you back to the Level's latest checkpoint you've reached (1.9; Mark,
// 2026-12-07), or else its first Domain. You get the full count at the start of every Level,
// including when play loops back to 1.1 after the last Domain. To try another
// count, set `lives` in playtest.json5 (settings.odin).

// The lives row refills one pip at a time after a Level (re)starts.
REFILL_STEP :: 0.12

MAX_STEPS_PER_FRAME :: 12 // after a long hitch, drop time rather than spiral

TRAIL_LEN      :: 28
TRAIL_INTERVAL :: 1.0 / 60.0

Phase :: enum {
	Entering, // fading or turning in; taps are ignored
	Playing,
	Exiting,
	Dying,
}

Trail_Sample :: struct {
	pos:    Vec2,
	charge: world.Charge,
}

State :: struct {
	time:        f64, // real time, drives every animation
	lib:         Library,
	domain:      int, // index into lib.domains
	sim:         world.Sim,
	phase:       Phase,
	phase_time:  f32,
	accum:       f32,
	pending_taps: int,
	attempts:    int, // tries at the current Domain
	lives:       int, // left, out of settings.lives
	lost_life:   bool, // the death playing now costs the last life
	refill_time: f64,  // when the lives row last refilled, for its animation
	last_flip:   f64, // time of the last flip, for the ring effect

	// The last hard impact, for the pop effect (draw.odin).
	pop_time:     f64,
	pop_at:       Vec2,
	pop_strength: f32, // 0..1

	// The orb's recent path, for the trail.
	trail:       [TRAIL_LEN]Trail_Sample,
	trail_head:  int,
	trail_len:   int,
	trail_timer: f32,

	// Where the flow animations aim.
	exit_point: Vec2, // nearest point of the exit gate
	hole_point: Vec2,
	death_pos:  Vec2,
	death_vel:  Vec2, // the orb's velocity as it went off an open edge
	fell_out:   bool, // the death playing now is off an open edge, not into a hole
	next_domain: int,

	// View: where the Domain sits on screen (view.odin).
	screen:     Vec2,    // output size in pixels
	safe:       [4]f32,  // safe area x, y, w, h in pixels
	safe_insets: [4]f32, // tools only: fake insets (left, top, right, bottom, pixels) for a headless window, which has none
	view:       View,    // the one being drawn this frame
	turn_from:  View,    // the view before a Domain change or a turn line, while turning
	turning:    bool,
	mid_turn:   f32,          // seconds left of a turn-line turn (0 = none)
	turn_from_region: world.Rect, // the region before it

	// Desktop: the window follows each Domain's orientation unless
	// phone_mode keeps a portrait window and rotates the view like a phone.
	phone_mode:      bool,
	window_dirty:    bool,
	window_portrait: bool,

	using stars: Stars,
	using juice: Juice,

	title:    Title, // the title screen and the end card (title.odin, end_card.odin)
	level_time: f64, // seconds of play in this run of the Level (end_card.odin)
	settings: Settings,
	pixel:    Pixel_Target, // the low-res texture for the pixelated look

	sfx:       [16]Sfx, // sounds asked for this frame; the audio mixer drains them
	sfx_count: int,

	haptics:      [8]Haptic, // buzzes asked for this frame; the app drains them (haptics.odin)
	haptic_count: int,
	last_bounce_haptic: f64,
	game_over_at: f64, // when the game-over rumble starts (0 = none)
	stuck: Stuck, // stuck detection (stuck.odin)
}

// The app passes load_settings() (playtest.json5); tests and tools get the
// defaults unless they say otherwise.
init :: proc(s: ^State, settings := DEFAULT_SETTINGS) -> bool {
	s.settings = settings
	stars_init(s)
	if !library_load(&s.lib) do return false
	start := domain_index(&s.lib, s.settings.start_domain)
	if start < 0 {
		log.warnf("no Domain %q; starting at the first one", s.settings.start_domain)
		start = 0
	}
	enter_domain(s, start, false)
	refill_lives(s)
	s.level_time = 0
	if s.settings.title do title_begin(s)
	return true
}

current :: proc(s: ^State) -> ^world.Domain {
	return &s.lib.domains[s.domain]
}

// Starts a Domain. `turn` animates from the current view to the new one.
enter_domain :: proc(s: ^State, index: int, turn: bool) {
	if turn {
		s.turn_from = s.view
	}
	s.domain = index
	f := current(s)
	world.sim_start(&s.sim, f)
	s.phase = .Entering
	s.phase_time = 0
	s.accum = 0
	s.pending_taps = 0
	s.trail_len = 0
	s.pop_time = 0
	s.mid_turn = 0
	s.turning = turn && s.turn_from.scale > 0 && view_differs(s.turn_from, target_view(s, f.region))
	s.window_dirty = true
	s.window_portrait = f.orientation == .portrait
	juice_enter(s)
	stuck_reset(s)
	log.infof("Domain %s (%v)", f.id, f.orientation)
}

// After a turn line the view swings back to where the Domain starts.
restart_domain :: proc(s: ^State) {
	s.attempts += 1
	enter_domain(s, s.domain, true)
}

refill_lives :: proc(s: ^State) {
	s.lives = s.settings.lives
	s.refill_time = s.time
}

// A black hole has taken the orb (the spiral has finished).
lose_life :: proc(s: ^State) {
	s.lives = max(s.lives - 1, 0)
	if s.lives > 0 {
		restart_domain(s)
		return
	}
	first := checkpoint_for(s, s.domain)
	log.infof("out of lives; back to %s", s.lib.domains[first].id)
	s.attempts = 0
	enter_domain(s, first, true)
	refill_lives(s)
	if is_level_start(s, first) do s.level_time = 0 // a fresh run of the Level
}

// "1.4" is in Level "1".
level_of :: proc(id: string) -> string {
	if i := strings.index_byte(id, '.'); i >= 0 do return id[:i]
	return id
}

// The index of the first Domain of `id`'s Level: the lowest number after the
// dot (so 1.2 comes before 1.10, which a plain sort of ids gets wrong).
level_start :: proc(s: ^State, id: string) -> int {
	level := level_of(id)
	best, best_n := -1, max(int)
	for f, i in s.lib.domains {
		if level_of(f.id) != level do continue
		n := max(int) - 1 // ids with no number after the dot sort last
		if len(f.id) > len(level) + 1 {
			if v, ok := strconv.parse_int(f.id[len(level) + 1:]); ok do n = v
		}
		if n < best_n do best, best_n = i, n
	}
	return best >= 0 ? best : s.domain
}

// The number after the dot ("1.10" is 10), for ordering Domains in a Level.
domain_number :: proc(id: string) -> int {
	i := strings.index_byte(id, '.')
	if i < 0 do return max(int) - 1
	if v, ok := strconv.parse_int(id[i + 1:]); ok do return v
	return max(int) - 1
}

// Where losing your last life in Domain `index` sends you: the latest
// checkpoint at or before it in its Level, else the Level's first Domain.
checkpoint_for :: proc(s: ^State, index: int) -> int {
	id := s.lib.domains[index].id
	level, n := level_of(id), domain_number(id)
	best, best_n := -1, -1
	for f, i in s.lib.domains {
		if !f.checkpoint || level_of(f.id) != level do continue
		m := domain_number(f.id)
		if m <= n && m > best_n do best, best_n = i, m
	}
	return best >= 0 ? best : level_start(s, id)
}

is_level_start :: proc(s: ^State, index: int) -> bool {
	return level_start(s, s.lib.domains[index].id) == index
}

// A tap anywhere: flips the orb's polarity on the next simulation step.
tap :: proc(s: ^State) {
	if title_tap(s) do return // the first tap only dismisses the title
	if s.phase == .Playing do s.pending_taps += 1
}

update :: proc(s: ^State, dt: f32) {
	s.time += f64(dt)

	if library_changed(&s.lib, s.time) {
		id := current(s).id
		if library_load(&s.lib) {
			i := domain_index(&s.lib, id)
			log.infof("domains reloaded; restarting %s", id)
			enter_domain(s, i >= 0 ? i : 0, false)
		} else {
			log.error("reload failed; fix the Domain file and save again")
		}
	}

	// The title holds the Domain still (it may still fade in behind it).
	if title_update(s) {
		if s.phase == .Entering do s.phase_time += dt
		return
	}

	s.level_time += f64(dt) // hit-stops and slow motion count; cards don't
	if juice_update(s, dt) do return // hit-stop: hold still

	s.phase_time += dt
	switch s.phase {
	case .Entering:
		if s.phase_time >= (s.turning ? TURN_TIME : ENTER_TIME) {
			s.phase = .Playing
			s.phase_time = 0
			s.turning = false
		}

	case .Playing:
		if s.mid_turn > 0 {
			s.mid_turn = max(s.mid_turn - dt, 0)
			s.accum += dt * MID_TURN_SLOW
		} else {
			s.accum += dt
		}
		steps := 0
		for s.accum >= world.STEP && s.phase == .Playing {
			s.accum -= world.STEP
			steps += 1
			if steps > MAX_STEPS_PER_FRAME {
				s.accum = 0
				break
			}
			if s.pending_taps > 0 {
				s.pending_taps -= 1
				old := s.sim.charge
				world.flip(&s.sim)
				juice_flip(s, old)
				s.last_flip = s.time
				play_sfx(s, s.sim.charge == .pos ? .Flip_Pos : .Flip_Neg)
				if k := s.sim.kicked; k >= 0 {
					reach := world.flipper_reach(current(s).bodies[k], s.sim.pos)
					play_sfx(s, .Kick, 0.5 + 0.5 * reach)
					haptic_kick(s, reach)
					juice_kick(s, current(s).bodies[k], reach)
				}
			}
			before := s.sim.region
			ev := world.step(&s.sim)
			if ev == .None && s.sim.impact >= POP_MIN {
				s.pop_time = s.time
				s.pop_at = s.sim.impact_at
				s.pop_strength = clamp(s.sim.impact / 6, 0.45, 1)
				juice_impact(s)
			}
			if ev == .None && s.sim.impact >= BOUNCE_SOUND_MIN do bounce_sound(s)
			switch ev {
			case .None:
			case .Turn:
				s.turn_from = s.view
				s.turn_from_region = before
				s.mid_turn = MID_TURN_TIME
				s.window_dirty = true
				s.window_portrait = world.rect_orientation(s.sim.region) == .portrait
				play_sfx(s, .Turn, 0.8)
			case .Exit:
				b := current(s).bodies[s.sim.gate]
				s.exit_point = world.closest_on_segment(s.sim.pos, b.a, b.b)
				s.death_pos = s.sim.pos
				s.next_domain = next_index(s, b.next)
				// The Level's last gate leads back to a Level's first Domain.
				clear := is_level_start(s, s.next_domain)
				play_sfx(s, clear ? .Fanfare : .Exit)
				juice_exit(s, b, clear)
				s.phase = .Exiting
				s.phase_time = 0
			case .Consumed, .Out:
				s.fell_out = ev == .Out
				if !s.fell_out do s.hole_point = current(s).bodies[s.sim.gate].at
				s.death_pos = s.sim.pos
				s.death_vel = s.sim.vel
				s.lost_life = s.lives <= 1
				play_sfx(s, s.fell_out ? .Fall : .Lose)
				if s.fell_out do haptic_drop(s)
				if s.lost_life do play_sfx(s, .Last_Life, 0.9, delay = 0.55)
				s.phase = .Dying
				s.phase_time = 0
				juice_death(s)
			}
		}
		if s.phase == .Playing && stuck_update(s, dt) do fizzle(s)
		record_trail(s, dt)

	case .Exiting:
		if s.phase_time >= exit_time(s) {
			s.attempts = 0
			cleared := s.level_clear
			stats := Clear_Stats{
				level      = level_of(current(s).id),
				level_time = s.level_time,
				lives_left = s.lives,
				lives_of   = s.settings.lives,
			}
			enter_domain(s, s.next_domain, true)
			// A new Level, Level 1 again after its last Domain, or a
			// checkpoint.
			if is_level_start(s, s.domain) || current(s).checkpoint do refill_lives(s)
			if is_level_start(s, s.domain) do s.level_time = 0
			if cleared && s.settings.end_card do end_card_begin(s, stats)
		}

	case .Dying:
		if !s.fell_out && !s.stuck.fizzled && !s.collapsed && s.phase_time >= DIE_TIME * 0.7 {
			juice_collapse(s)
			haptic_swallowed(s)
		}
		if s.phase_time >= DIE_TIME do lose_life(s)
	}
}

// Stuck for good (stuck.odin): the orb fizzles out where it is.
fizzle :: proc(s: ^State) {
	s.fell_out = false
	s.stuck.fizzled = true
	s.death_pos = s.sim.pos
	s.death_vel = {}
	s.lost_life = s.lives <= 1
	log.infof("stuck in %s at %v", current(s).id, s.sim.pos)
	play_sfx(s, .Lose, 0.8, 1.15)
	if s.lost_life do play_sfx(s, .Last_Life, 0.9, delay = 0.55)
	haptic_fizzle(s)
	s.phase = .Dying
	s.phase_time = 0
	juice_death(s)
}

// A wall tick, or a boing off anything charged, as loud as the impact.
bounce_sound :: proc(s: ^State) {
	loud := clamp((s.sim.impact - BOUNCE_SOUND_MIN) / (BOUNCE_LOUD - BOUNCE_SOUND_MIN), 0, 1)
	gain := 0.5 + 0.5 * loud // Mark: soft wall hits were too quiet
	charged := false
	if i := s.sim.impact_body; i >= 0 {
		b := current(s).bodies[i]
		charged = b.charge != .neutral && b.kind == .pole
	}
	haptic_bounce(s, loud, charged)
	if charged {
		play_sfx(s, .Boing, gain, 0.9 + 0.2 * loud)
	} else {
		// Harder hits are a touch lower; positive ticks a touch higher.
		rate: f32 = (s.sim.charge == .pos ? 1.15 : 0.9) * (1.1 - 0.2 * loud)
		play_sfx(s, .Tick, gain, rate)
	}
}

// The end of the slice wraps back to the first Domain.
next_index :: proc(s: ^State, id: string) -> int {
	if id != "" {
		if i := domain_index(&s.lib, id); i >= 0 do return i
		log.warnf("exit leads to missing Domain %q", id)
	}
	if i := domain_index(&s.lib, s.settings.start_domain); i >= 0 do return i
	return 0
}

record_trail :: proc(s: ^State, dt: f32) {
	s.trail_timer += dt
	if s.trail_timer < TRAIL_INTERVAL do return
	s.trail_timer = 0
	s.trail[s.trail_head] = {s.sim.pos, s.sim.charge}
	s.trail_head = (s.trail_head + 1) % TRAIL_LEN
	s.trail_len = min(s.trail_len + 1, TRAIL_LEN)
}

// Desktop helpers (keys in app.odin).
skip_domain :: proc(s: ^State, delta: int) {
	n := len(s.lib.domains)
	if n == 0 do return
	s.attempts = 0
	enter_domain(s, ((s.domain + delta) % n + n) % n, true)
	refill_lives(s)
	s.level_time = 0
}

ease :: proc(t: f32) -> f32 {
	x := clamp(t, 0, 1)
	return x * x * (3 - 2 * x)
}

ease_out :: proc(t: f32) -> f32 {
	x := clamp(t, 0, 1)
	return 1 - (1 - x) * (1 - x) * (1 - x)
}

_ :: math
