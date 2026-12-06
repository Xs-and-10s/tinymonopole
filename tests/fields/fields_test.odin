/*
Headless checks of every Field file, no window or SDL needed:

	odin test tests/fields

Each Field carries a `solution` (tap times). Playing it must end at an exit
gate. Not tapping at all must not: a Field you can finish by waiting teaches
nothing. Exit gates must lead to Fields that exist.
*/
package fields_test

import "core:fmt"
import "core:strings"
import "core:testing"

import "../../src/world"

FILES := #load_directory("../../fields")

// Everything lives in the temp allocator; the test runner frees it.
load_all :: proc(t: ^testing.T) -> [dynamic]world.Field {
	out := make([dynamic]world.Field, context.temp_allocator)
	for file in FILES {
		if !strings.has_suffix(file.name, ".json5") do continue
		f, err := world.parse_field(file.data, context.temp_allocator)
		testing.expectf(t, err == "", "%s: %s", file.name, err)
		if err == "" do append(&out, f)
	}
	return out
}

@(test)
solutions_reach_an_exit :: proc(t: ^testing.T) {
	fields := load_all(t)
	testing.expect(t, len(fields) >= 2, "expected at least Fields 1.1 and 1.2")
	for &f in fields {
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
	fields := load_all(t)
	for &f in fields {
		out := world.play(&f, {}, 15)
		testing.expectf(t, out.event != .Exit, "%s: finished without a tap", f.id)
	}
}

// For one-tap Fields that start at rest, the tap's timing must not matter.
@(test)
one_tap_fields_forgive_timing :: proc(t: ^testing.T) {
	fields := load_all(t)
	for &f in fields {
		if len(f.solution) != 1 do continue
		for tap in ([]f32{0.1, 0.5, 1.5, 4}) {
			out := world.play(&f, {tap}, 15)
			testing.expectf(t, out.event == .Exit, "%s: tap at %.1fs ended with %v", f.id, tap, out.event)
		}
	}
}

@(test)
exits_lead_somewhere :: proc(t: ^testing.T) {
	fields := load_all(t)
	ids := make(map[string]bool, context.temp_allocator)
	for f in fields do ids[f.id] = true
	for f in fields {
		for b in f.bodies {
			if b.kind == .gate && b.role == .exit && b.next != "" {
				testing.expect(t, b.next in ids, fmt.tprintf("%s: exit leads to missing Field %q", f.id, b.next))
			}
		}
	}
}
