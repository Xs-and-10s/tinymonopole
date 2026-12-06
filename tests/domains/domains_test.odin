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
		for tap in ([]f32{0.1, 0.5, 1.5, 4}) {
			out := world.play(&f, {tap}, 15)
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
