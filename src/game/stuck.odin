/*
Stuck detection: when the orb has come to rest, or is creeping to a stop,
somewhere no tap can ever move it again, it pulses a warning and then
fizzles out, costing a life like any other death, and the Domain restarts.

Whether it's stuck is decided exactly, by world.stuck_for_good: the
simulation is deterministic and a tap only flips the colour, so if your
colour makes no difference anywhere along the rest of the orb's path, and
that path reaches nothing and stops, then nothing you could ever tap
changes it. A slow crawl that will reach a field, or anywhere your colour
matters, never counts, however slow. (Mark asked that it never fire while
progress is possible.)

It only fires once the orb has been crawling (below STUCK_SLOW) for
STUCK_AFTER seconds, so a stop is visibly a stop before the warning starts:
STUCK_PULSES pulses over STUCK_WARN seconds (a ring off the orb, a low
tick and a soft buzz each), then the fizzle. `stuck: false` in
playtest.json5 turns it off.

Places it can happen in Level 1 (2026-12-07): 1.9, if you tap once more
during the first long flight and then stop tapping (you float out of every
field's reach and drift to rest mid-table); 1.1 after a double tap at
launch 0.13 to 0.15 s apart; rarely in 1.5, 1.7, 1.8 and 1.11.
*/
package game

import "core:math/linalg"

import "../world"

STUCK_SLOW        :: 0.6  // units/s: slower than this counts as crawling
STUCK_AFTER       :: 1.5  // seconds crawling, and certainly stuck, before the warning
STUCK_CHECK_EVERY :: 0.25 // seconds between checks while crawling
STUCK_WARN        :: 1.2  // seconds of warning pulses
STUCK_PULSES      :: 3
FIZZLE_TIME       :: DIE_TIME // the death itself, like the others

Stuck :: struct {
	slow_time:   f32, // seconds the orb has been crawling
	check_timer: f32,
	certain:     bool, // the last check found it stuck for good
	warning:     bool,
	warn_time:   f32,
	pulses:      int, // pulses played so far
	fizzled:     bool, // the death playing now is a stuck fizzle
}

stuck_reset :: proc(s: ^State) {
	s.stuck = {}
}

// Once a frame while playing (not mid-turn). Returns true when the warning
// has run out and the orb should fizzle.
stuck_update :: proc(s: ^State, dt: f32) -> (fizzle: bool) {
	st := &s.stuck
	if !s.settings.stuck do return false
	if s.mid_turn > 0 do return false

	if st.warning {
		st.warn_time += dt
		// Pulses at 0, 1/3 and 2/3 of the warning.
		for st.pulses < STUCK_PULSES && st.warn_time >= f32(st.pulses) * STUCK_WARN / STUCK_PULSES {
			st.pulses += 1
			louder := f32(st.pulses) / STUCK_PULSES
			play_sfx(s, .Tick, 0.5 + 0.4 * louder, 0.55)
			haptic(s, 0.3 + 0.25 * louder, 0.2)
		}
		return st.warn_time >= STUCK_WARN
	}

	if linalg.length(s.sim.vel) >= STUCK_SLOW {
		st.slow_time = 0
		st.certain = false
		st.check_timer = 0
		return false
	}
	st.slow_time += dt
	st.check_timer -= dt
	if st.check_timer <= 0 {
		st.check_timer = STUCK_CHECK_EVERY
		st.certain = world.stuck_for_good(s.sim)
	}
	if st.certain && st.slow_time >= STUCK_AFTER {
		st.warning = true
		st.warn_time = 0
		st.pulses = 0
	}
	return false
}

// How far through a warning pulse the orb is (0..1), or -1 between pulses.
stuck_pulse :: proc(s: ^State) -> f32 {
	st := &s.stuck
	if !st.warning || s.phase != .Playing do return -1
	period: f32 = STUCK_WARN / STUCK_PULSES
	k := (st.warn_time - f32(st.pulses - 1) * period) / (period * 0.8)
	return k >= 0 && k < 1 ? k : -1
}
