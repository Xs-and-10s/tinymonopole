/*
Platform-agnostic game state and flow. Knows about taps and time, and draws
with the SDL renderer. It never touches windows, events, or app lifecycle;
that lives in the `tinymonopole` package one level up.

Files in this package:

	game.odin    state, taps, the per-frame update and Field-to-Field flow
	fields.odin  the Field library (embedded, or hot-reloaded on desktop)
	view.odin    fitting a Field to the screen, and rotating it
	draw.odin    rendering

The simulation itself (forces, collisions, Field files) is in src/world.
*/
package game

import "core:log"
import "core:math"

import "../world"

Vec2 :: world.Vec2

// Flow timing, seconds.
EXIT_TIME  :: 0.45 // orb drawn into the gate, Field fades
DIE_TIME   :: 0.75 // orb spirals into the black hole
ENTER_TIME :: 0.30 // new Field fades in (no turn)
TURN_TIME  :: 0.70 // new Field rotates into place when the orientation changes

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
	field:       int, // index into lib.fields
	sim:         world.Sim,
	phase:       Phase,
	phase_time:  f32,
	accum:       f32,
	pending_taps: int,
	attempts:    int, // tries at the current Field
	last_flip:   f64, // time of the last flip, for the ring effect

	// The orb's recent path, for the trail.
	trail:       [TRAIL_LEN]Trail_Sample,
	trail_head:  int,
	trail_len:   int,
	trail_timer: f32,

	// Where the flow animations aim.
	exit_point: Vec2, // nearest point of the exit gate
	hole_point: Vec2,
	death_pos:  Vec2,
	next_field: int,

	// View: where the Field sits on screen (view.odin).
	screen:     Vec2,    // output size in pixels
	safe:       [4]f32,  // safe area x, y, w, h in pixels
	view:       View,    // the one being drawn this frame
	turn_from:  View,    // the view before a Field change, while turning
	turning:    bool,

	// Desktop: the window follows each Field's orientation unless
	// phone_mode keeps a portrait window and rotates the view like a phone.
	phone_mode:      bool,
	window_dirty:    bool,
	window_portrait: bool,

	using stars: Stars,
}

init :: proc(s: ^State) -> bool {
	stars_init(s)
	if !library_load(&s.lib) do return false
	start := field_index(&s.lib, START_FIELD)
	if start < 0 {
		log.warnf("no Field %q; starting at the first one", START_FIELD)
		start = 0
	}
	enter_field(s, start, false)
	return true
}

current :: proc(s: ^State) -> ^world.Field {
	return &s.lib.fields[s.field]
}

// Starts a Field. `turn` animates from the current view to the new one.
enter_field :: proc(s: ^State, index: int, turn: bool) {
	if turn {
		s.turn_from = s.view
	}
	s.field = index
	f := current(s)
	world.sim_start(&s.sim, f)
	s.phase = .Entering
	s.phase_time = 0
	s.accum = 0
	s.pending_taps = 0
	s.trail_len = 0
	s.turning = turn && s.turn_from.scale > 0 && view_differs(s.turn_from, target_view(s, f))
	s.window_dirty = true
	s.window_portrait = f.orientation == .portrait
	log.infof("Field %s (%v)", f.id, f.orientation)
}

restart_field :: proc(s: ^State) {
	s.attempts += 1
	enter_field(s, s.field, false)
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
			i := field_index(&s.lib, id)
			log.infof("fields reloaded; restarting %s", id)
			enter_field(s, i >= 0 ? i : 0, false)
		} else {
			log.error("reload failed; fix the Field file and save again")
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
		s.accum += dt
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
			switch world.step(&s.sim) {
			case .None:
			case .Exit:
				b := current(s).bodies[s.sim.gate]
				s.exit_point = world.closest_on_segment(s.sim.pos, b.a, b.b)
				s.death_pos = s.sim.pos
				s.next_field = next_index(s, b.next)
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
			enter_field(s, s.next_field, true)
		}

	case .Dying:
		if s.phase_time >= DIE_TIME do restart_field(s)
	}
}

// The end of the slice wraps back to the first Field.
next_index :: proc(s: ^State, id: string) -> int {
	if id != "" {
		if i := field_index(&s.lib, id); i >= 0 do return i
		log.warnf("exit leads to missing Field %q", id)
	}
	if i := field_index(&s.lib, START_FIELD); i >= 0 do return i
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
skip_field :: proc(s: ^State, delta: int) {
	n := len(s.lib.fields)
	if n == 0 do return
	s.attempts = 0
	enter_field(s, ((s.field + delta) % n + n) % n, true)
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
