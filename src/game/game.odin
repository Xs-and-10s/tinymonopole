/*
Platform-agnostic game state and flow. Knows about taps and time, and draws
with the SDL renderer. It never touches windows, events, or app lifecycle;
that lives in the `tinymonopole` package one level up.

Files in this package:

	game.odin     state, taps, the per-frame update and Domain-to-Domain flow
	domains.odin  the Domain library (embedded, or hot-reloaded on desktop)
	view.odin     fitting a Domain to the screen, and rotating it
	draw.odin    rendering

The simulation itself (forces, collisions, Domain files) is in src/world.
*/
package game

import "core:log"
import "core:math"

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
	next_domain: int,

	// View: where the Domain sits on screen (view.odin).
	screen:     Vec2,    // output size in pixels
	safe:       [4]f32,  // safe area x, y, w, h in pixels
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
}

init :: proc(s: ^State) -> bool {
	stars_init(s)
	if !library_load(&s.lib) do return false
	start := domain_index(&s.lib, START_DOMAIN)
	if start < 0 {
		log.warnf("no Domain %q; starting at the first one", START_DOMAIN)
		start = 0
	}
	enter_domain(s, start, false)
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
	log.infof("Domain %s (%v)", f.id, f.orientation)
}

// After a turn line the view swings back to where the Domain starts.
restart_domain :: proc(s: ^State) {
	s.attempts += 1
	enter_domain(s, s.domain, true)
}

// A tap anywhere: flips the orb's polarity on the next simulation step.
tap :: proc(s: ^State) {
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
				world.flip(&s.sim)
				s.last_flip = s.time
			}
			before := s.sim.region
			ev := world.step(&s.sim)
			if ev == .None && s.sim.impact >= POP_MIN {
				s.pop_time = s.time
				s.pop_at = s.sim.impact_at
				s.pop_strength = clamp(s.sim.impact / 6, 0.45, 1)
			}
			switch ev {
			case .None:
			case .Turn:
				s.turn_from = s.view
				s.turn_from_region = before
				s.mid_turn = MID_TURN_TIME
				s.window_dirty = true
				s.window_portrait = world.rect_orientation(s.sim.region) == .portrait
			case .Exit:
				b := current(s).bodies[s.sim.gate]
				s.exit_point = world.closest_on_segment(s.sim.pos, b.a, b.b)
				s.death_pos = s.sim.pos
				s.next_domain = next_index(s, b.next)
				s.phase = .Exiting
				s.phase_time = 0
			case .Consumed:
				s.hole_point = current(s).bodies[s.sim.gate].at
				s.death_pos = s.sim.pos
				s.phase = .Dying
				s.phase_time = 0
			}
		}
		record_trail(s, dt)

	case .Exiting:
		if s.phase_time >= EXIT_TIME {
			s.attempts = 0
			enter_domain(s, s.next_domain, true)
		}

	case .Dying:
		if s.phase_time >= DIE_TIME do restart_domain(s)
	}
}

// The end of the slice wraps back to the first Domain.
next_index :: proc(s: ^State, id: string) -> int {
	if id != "" {
		if i := domain_index(&s.lib, id); i >= 0 do return i
		log.warnf("exit leads to missing Domain %q", id)
	}
	if i := domain_index(&s.lib, START_DOMAIN); i >= 0 do return i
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
