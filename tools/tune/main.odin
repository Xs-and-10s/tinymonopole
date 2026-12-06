// Plays a Domain file headless and prints what happened, for tuning.
//   odin run tools/tune -- domains/1.2.json5 [tap times...]
package tune

import "core:fmt"
import "core:os"
import "core:strconv"

import "../../src/world"

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: tune <domain.json5> [tap seconds...]")
		os.exit(2)
	}
	data, rerr := os.read_entire_file(os.args[1], context.allocator)
	if rerr != nil {
		fmt.eprintln("read failed:", rerr)
		os.exit(1)
	}
	f, err := world.parse_domain(data)
	if err != "" {
		fmt.eprintln(err)
		os.exit(1)
	}
	taps: [dynamic]f32
	if len(os.args) > 2 {
		for a in os.args[2:] {
			v, _ := strconv.parse_f32(a)
			append(&taps, v)
		}
	} else {
		for t in f.solution do append(&taps, t)
	}
	trace: [dynamic]world.Vec2
	out := world.play(&f, taps[:], 12, &trace)
	for p, i in trace {
		if i % 12 == 0 do fmt.printf("t=%.2f  (%.2f, %.2f)\n", f32(i + 1) * world.STEP, p.x, p.y)
	}
	fmt.printf("%s taps=%v -> %v at %.2fs body=%d pos=%v\n", f.id, taps[:], out.event, out.time, out.body, out.pos)
}
