/*
Headless checks of every Domain file, no window or SDL needed:

	odin test tests/domains

Each Domain carries a `solution` (tap times). Playing it must end at an exit
gate. Not tapping at all must not: a Domain you can finish by waiting teaches
nothing. Exit gates must lead to Domains that exist.
*/
package domains_test

import "core:fmt"
import "core:strings"
import "core:testing"

import "../../src/world"

FILES := #load_directory("../../domains")

// Everything lives in the temp allocator; the test runner frees it.
load_all :: proc(t: ^testing.T) -> [dynamic]world.Domain {
	out := make([dynamic]world.Domain, context.temp_allocator)
	for file in FILES {
		if !strings.has_suffix(file.name, ".json5") do continue
		f, err := world.parse_domain(file.data, context.temp_allocator)
		testing.expectf(t, err == "", "%s: %s", file.name, err)
		if err == "" do append(&out, f)
	}
	return out
}

@(test)
solutions_reach_an_exit :: proc(t: ^testing.T) {
	domains := load_all(t)
	testing.expect(t, len(domains) >= 2, "expected at least Domains 1.1 and 1.2")
	for &f in domains {
		testing.expectf(t, len(f.solution) > 0, "%s has no solution", f.id)
		out := world.play(&f, f.solution, 15)
		testing.expectf(t, out.event == .Exit, "%s: solution %v ended with %v at %.2fs, pos %v", f.id, f.solution, out.event, out.time, out.pos)
		if out.event == .Exit {
			b := f.bodies[out.body]
			testing.expectf(t, b.kind == .gate && b.role == .exit, "%s: exited through body %d, not an exit gate", f.id, out.body)
		}
	}
}

@(test)
waiting_does_not_solve :: proc(t: ^testing.T) {
	domains := load_all(t)
	for &f in domains {
		out := world.play(&f, {}, 15)
		testing.expectf(t, out.event != .Exit, "%s: finished without a tap", f.id)
	}
}

// For one-tap Domains that start at rest, the tap's timing must not matter.
@(test)
one_tap_domains_forgive_timing :: proc(t: ^testing.T) {
	domains := load_all(t)
	for &f in domains {
		if len(f.solution) != 1 do continue
		for tap in ([]f32{0.1, 0.5, 1.5, 4, 60}) {
			out := world.play(&f, {tap}, tap + 12)
			testing.expectf(t, out.event == .Exit, "%s: tap at %.1fs ended with %v", f.id, tap, out.event)
		}
	}
}

@(test)
exits_lead_somewhere :: proc(t: ^testing.T) {
	domains := load_all(t)
	ids := make(map[string]bool, context.temp_allocator)
	for f in domains do ids[f.id] = true
	for f in domains {
		for b in f.bodies {
			if b.kind == .gate && b.role == .exit && b.next != "" {
				testing.expect(t, b.next in ids, fmt.tprintf("%s: exit leads to missing Domain %q", f.id, b.next))
			}
		}
	}
}

// Putting the phone down must not lose the Domain: an orb resting where the
// Domain starts it stays there, however long you wait.
@(test)
idle_orb_stays_put :: proc(t: ^testing.T) {
	domains := load_all(t)
	for &f in domains {
		trace := make([dynamic]world.Vec2, context.temp_allocator)
		out := world.play(&f, {}, 120, &trace)
		testing.expectf(t, out.event == .None, "%s: idle orb ended with %v at %.1fs", f.id, out.event, out.time)
		settled := trace[240] // 2 s in
		drift := out.pos - settled
		testing.expectf(t, drift.x * drift.x + drift.y * drift.y < 0.01 * 0.01, "%s: idle orb drifted from %v to %v", f.id, settled, out.pos)
	}
}

// A rail fires its own charge from a to b and the opposite charge back, only
// inside its bed, at the same strength along its whole length.
@(test)
rail_fires_both_ways :: proc(t: ^testing.T) {
	r := world.Body{kind = .rail, charge = .neg, a = {0, 0}, b = {10, 0}, radius = 1, strength = 20}
	testing.expect_value(t, world.rail_push(r, {1, 0.5}, .neg), world.Vec2{20, 0})
	testing.expect_value(t, world.rail_push(r, {9, -0.5}, .neg), world.Vec2{20, 0})
	testing.expect_value(t, world.rail_push(r, {5, 0}, .pos), world.Vec2{-20, 0})
	testing.expect_value(t, world.rail_push(r, {5, 1.5}, .neg), world.Vec2{})  // beside it
	testing.expect_value(t, world.rail_push(r, {10.5, 0}, .neg), world.Vec2{}) // past its end
}

// Domains with a timed last tap: it must work across the whole `window`
// after the tap before it, however long you waited to make that tap, and
// leaving it out must not finish the Domain.
@(test)
timed_taps_have_a_window :: proc(t: ^testing.T) {
	domains := load_all(t)
	for &f in domains {
		w := f.window
		if w[1] <= 0 do continue
		n := len(f.solution)
		testing.expectf(t, n >= 2 && w[0] < w[1], "%s: window %v needs a solution of 2+ taps", f.id, w)
		if n < 2 do continue
		without := world.play(&f, f.solution[:n - 1], 15)
		testing.expectf(t, without.event != .Exit, "%s: finished without its last tap", f.id)
		for wait in ([]f32{0, 3.5}) {
			for k in 0 ..= 4 {
				taps := make([]f32, n, context.temp_allocator)
				for tap, i in f.solution do taps[i] = tap + wait
				taps[n - 1] = taps[n - 2] + w[0] + (w[1] - w[0]) * f32(k) / 4
				out := world.play(&f, taps, taps[n - 1] + 12)
				testing.expectf(t, out.event == .Exit, "%s: taps %v ended with %v", f.id, taps, out.event)
			}
		}
	}
}

// A Domain with a turn line must turn on the way to its exit; otherwise the
// turn teaches nothing. A turn changes the walls: after it, the orb must
// stay inside the new region.
@(test)
turns_happen_on_the_way :: proc(t: ^testing.T) {
	domains := load_all(t)
	for &f in domains {
		turns := 0
		for b in f.bodies do if b.kind == .turn do turns += 1
		if turns == 0 do continue
		out := world.play(&f, f.solution, 15)
		testing.expectf(t, out.turns == turns, "%s: solution crossed %d of %d turn lines", f.id, out.turns, turns)
		testing.expectf(t, world.play(&f, {}, 15).turns == 0, "%s: turned without a tap", f.id)
	}
}

// An orb that lands on a flipper of the opposite colour rolls to the tip and
// stays there; flipping then kicks it off, harder from the tip than from
// near the hinge.
@(test)
flipper_rolls_to_tip_and_kicks :: proc(t: ^testing.T) {
	bodies := []world.Body{{kind = .flipper, charge = .neg, a = {2, 5}, b = {8, 5}}}
	f := world.Domain{id = "flip", size = {10, 10}, start = {at = {3, 4.5}, charge = .pos}, bodies = bodies}
	world.apply_defaults(&f)
	s: world.Sim
	world.sim_start(&s, &f)
	for _ in 0 ..< 120 * 6 do world.step(&s)
	testing.expectf(t, abs(s.pos.x - 8) < 0.15 && s.pos.y < 5, "orb settled at %v, not on the tip (8, 5)", s.pos)
	world.flip(&s)
	tip_kick := -s.vel.y

	world.sim_start(&s, &f)
	s.pos = {3, 5 - 0.14 - world.ORB_RADIUS}
	world.flip(&s)
	hinge_kick := -s.vel.y
	testing.expectf(t, tip_kick > world.FLIPPER_KICK * 0.9, "tip kick %v", tip_kick)
	testing.expectf(t, hinge_kick < tip_kick * 0.4, "kick near the hinge %v vs tip %v", hinge_kick, tip_kick)
}

// A Domain's `fails` are the mistakes it's built to punish: each must cost a
// life (a black hole or an open edge), not quietly reset or finish.
@(test)
failures_cost_a_life :: proc(t: ^testing.T) {
	domains := load_all(t)
	for &f in domains {
		for taps in f.fails {
			out := world.play(&f, taps, (len(taps) > 0 ? taps[len(taps) - 1] : 0) + 12)
			testing.expectf(t, out.event == .Consumed || out.event == .Out, "%s: fail %v ended with %v at %.2fs, pos %v", f.id, taps, out.event, out.time, out.pos)
		}
	}
}

// An open edge has no wall: the orb passes through it and that's Out. The
// rest of the same edge is still a wall.
@(test)
open_edges_let_you_out :: proc(t: ^testing.T) {
	bodies := []world.Body{{kind = .void, a = {3, 10}, b = {6, 10}}, {kind = .gate, charge = .neg, a = {0, 0}, b = {1, 0}}}
	f := world.Domain{id = "void", size = {10, 10}, start = {at = {4.5, 8}, charge = .pos}, bodies = bodies}
	world.apply_defaults(&f)
	testing.expect_value(t, world.validate(&f), "")
	s: world.Sim
	world.sim_start(&s, &f)
	s.vel = {0, 8}
	ev := world.Event.None
	for _ in 0 ..< 240 {
		ev = world.step(&s)
		if ev != .None do break
	}
	testing.expect_value(t, ev, world.Event.Out)

	// Beside the gap, the same edge bounces you back.
	world.sim_start(&s, &f)
	s.pos = {8, 8}
	s.vel = {0, 8}
	for _ in 0 ..< 120 do ev = world.step(&s)
	testing.expect_value(t, ev, world.Event.None)
	testing.expectf(t, s.pos.y < 9.7, "orb at %v went through a wall", s.pos)

	// A void must lie along an edge.
	bad := world.Domain{id = "bad", size = {10, 10}, start = {at = {4.5, 8}, charge = .pos}, bodies = []world.Body{{kind = .void, a = {3, 5}, b = {6, 5}}, bodies[1]}}
	world.apply_defaults(&bad)
	testing.expect(t, world.validate(&bad) != "", "a void in the middle of the Domain should not validate")
}

// Domains with `windows`: each timed tap must work across its window after
// the tap before it (the taps after it keeping their gaps), however long you
// waited to start.
@(test)
each_timed_tap_has_a_window :: proc(t: ^testing.T) {
	domains := load_all(t)
	for &f in domains {
		if len(f.windows) == 0 do continue
		n := len(f.solution)
		for w, i in f.windows {
			if w[1] <= 0 do continue
			testing.expectf(t, i > 0 && w[0] < w[1], "%s: window %d %v", f.id, i, w)
			if i == 0 do continue
			for wait in ([]f32{0, 3.5}) {
				for k in 0 ..= 4 {
					taps := make([]f32, n, context.temp_allocator)
					for tap, j in f.solution do taps[j] = tap + wait
					shift := taps[i - 1] + w[0] + (w[1] - w[0]) * f32(k) / 4 - taps[i]
					for j in i ..< n do taps[j] += shift
					out := world.play(&f, taps, taps[n - 1] + 12)
					testing.expectf(t, out.event == .Exit, "%s: tap %d's window: taps %v ended with %v", f.id, i, taps, out.event)
				}
			}
		}
	}
}
