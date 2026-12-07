/*
Renders frames of the real game headless (SDL's offscreen video driver and
software renderer) and saves them as BMP files. For checking visuals on a
machine with no display, such as CI or a cloud session.

	odin run tools/shot -- <domain id> <out dir> <W>x<H> <tap times,...> <capture times,...> [lives]

Example: odin run tools/shot -- 1.2 /tmp/shots 393x852 0.5 0.4,1.6,2.4
Times are seconds after the Domain becomes playable; SIM_TAPS=1 takes tap
times in simulation time instead, like the Domain files' `solution`. `lives` starts with
that many lives left instead of a full row.

The game's defaults are used (pixelated, 4-point blocks), not
playtest.json5. PIXEL overrides the block size, prefixed with "stars:" for
the stars-only scope: PIXEL=0 for the smooth look, PIXEL=stars:3.
*/
package shot

import "core:c"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "vendor:sdl3"

import game "../../src/game"

parse_list :: proc(s: string) -> [dynamic]f32 {
	out: [dynamic]f32
	if s == "-" do return out
	for part in strings.split(s, ",") {
		v, _ := strconv.parse_f32(part)
		append(&out, v)
	}
	return out
}

main :: proc() {
	if len(os.args) < 6 {
		fmt.eprintln("usage: shot <domain id> <out dir> <W>x<H> <taps|-> <captures>")
		os.exit(2)
	}
	id, out_dir := os.args[1], os.args[2]
	dims := strings.split(os.args[3], "x")
	w, _ := strconv.parse_int(dims[0])
	h, _ := strconv.parse_int(dims[1])
	taps := parse_list(os.args[4])
	caps := parse_list(os.args[5])

	sdl.SetHint(sdl.HINT_VIDEO_DRIVER, "offscreen")
	if !sdl.Init({.VIDEO}) {
		fmt.eprintln("SDL_Init:", sdl.GetError())
		os.exit(1)
	}
	win := sdl.CreateWindow("shot", c.int(w), c.int(h), {})
	r := sdl.CreateRenderer(win, "software")
	if win == nil || r == nil {
		fmt.eprintln("window/renderer:", sdl.GetError())
		os.exit(1)
	}

	settings := game.DEFAULT_SETTINGS
	if px := os.get_env("PIXEL", context.temp_allocator); px != "" {
		if strings.has_prefix(px, "stars:") {
			settings.pixel_scope = .stars
			px = px[len("stars:"):]
		}
		settings.pixel, _ = strconv.parse_int(px)
	}
	s := new(game.State)
	// SAFE=top,bottom fakes a phone's safe-area insets (pixels), e.g. 59,34
	// for an iPhone 16's Dynamic Island and home indicator.
	if v := os.get_env("SAFE", context.temp_allocator); v != "" {
		parts := strings.split(v, ",", context.temp_allocator)
		if len(parts) == 2 {
			top, _ := strconv.parse_f32(parts[0])
			bottom, _ := strconv.parse_f32(parts[1])
			s.safe_insets = {0, top, 0, bottom}
		}
	}
	if !game.init(s, settings) do os.exit(1)
	i := game.domain_index(&s.lib, id)
	if i < 0 {
		fmt.eprintln("no Domain", id)
		os.exit(1)
	}
	game.draw(s, r) // sets the view so the entry can turn from it
	game.enter_domain(s, i, false)
	if len(os.args) > 6 {
		if n, ok := strconv.parse_int(os.args[6]); ok do s.lives = n
	}

	sim_taps := os.get_env("SIM_TAPS", context.temp_allocator) == "1"
	DT :: f32(1.0 / 60.0)
	for s.phase == .Entering do game.update(s, DT)

	t: f32 = 0
	next_tap, next_cap := 0, 0
	for next_cap < len(caps) && t < 30 {
		// SIM_TAPS=1: tap times are simulation time (as in the Domain
		// files' `solution`), which runs slow during a turn line's turn.
		tap_clock := sim_taps ? s.sim.time : t
		for next_tap < len(taps) && taps[next_tap] <= tap_clock {
			game.tap(s)
			next_tap += 1
		}
		game.update(s, DT)
		t += DT
		if caps[next_cap] <= t {
			game.draw(s, r)
			surf := sdl.RenderReadPixels(r, nil)
			path := fmt.ctprintf("%s/%s_%.2f.bmp", out_dir, id, caps[next_cap])
			if surf == nil || !sdl.SaveBMP(surf, path) {
				fmt.eprintln("save:", sdl.GetError())
			} else {
				fmt.println("wrote", path, "phase", s.phase, "domain", game.current(s).id)
			}
			sdl.DestroySurface(surf)
			next_cap += 1
		}
	}
}
