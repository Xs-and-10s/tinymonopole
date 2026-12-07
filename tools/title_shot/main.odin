/*
Renders the title screen candidates (src/game/title.odin) over Domain 1.1,
headless, as a numbered BMP sequence for stills and GIFs.

	odin run tools/title_shot -- <style> <prompt> <out dir> <W>x<H> <seconds> <fps>

style: dim, polarity, sideways, attract, side_line, side_stack, side_dim,
side_turn. prompt: fade, blink, solid.
The attract style plays 1.1's solution on a loop behind the title; the others
leave the orb clinging to its gate, as it waits for your first tap.
*/
package title_shot

import "core:c"
import "core:fmt"
import "core:os"
import "core:reflect"
import "core:strconv"
import "core:strings"
import sdl "vendor:sdl3"

import game "../../src/game"

main :: proc() {
	if len(os.args) < 7 {
		fmt.eprintln("usage: title_shot <style> <prompt> <out dir> <W>x<H> <seconds> <fps>")
		os.exit(2)
	}
	style, ok1 := reflect.enum_from_name(game.Title_Style, os.args[1])
	prompt, ok2 := reflect.enum_from_name(game.Prompt_Style, os.args[2])
	if !ok1 || !ok2 {
		fmt.eprintln("bad style or prompt")
		os.exit(2)
	}
	out_dir := os.args[3]
	dims := strings.split(os.args[4], "x")
	w, _ := strconv.parse_int(dims[0])
	h, _ := strconv.parse_int(dims[1])
	secs, _ := strconv.parse_f32(os.args[5])
	fps, _ := strconv.parse_f32(os.args[6])

	sdl.SetHint(sdl.HINT_VIDEO_DRIVER, "offscreen")
	if !sdl.Init({.VIDEO}) do os.exit(1)
	win := sdl.CreateWindow("title", c.int(w), c.int(h), {})
	r := sdl.CreateRenderer(win, "software")
	if win == nil || r == nil do os.exit(1)

	s := new(game.State)
	if !game.init(s, game.DEFAULT_SETTINGS) do os.exit(1)
	home := game.domain_index(&s.lib, "1.1")
	game.draw(s, r)
	game.enter_domain(s, home, false)
	s.title = {on = true, style = style, prompt = prompt, start = s.time}

	DT :: f32(1.0 / 60.0)
	t: f32 = 0
	frame := 0
	tapped := false
	// Skip the fade-in so a looping GIF doesn't flash: frames start once the
	// title is up, and the prompt's breath lines up with the loop.
	WARM :: f32(1.8)
	// The turning style starts its clock as capture starts, so the GIF shows
	// the upright hold and the turn.
	if style == .side_turn do s.title.start = s.time + f64(WARM) - 0.6
	for t < secs + WARM {
		if style == .attract {
			// Loop the solution: tap 0.5 s in, and come back to 1.1 after
			// the exit (the attract mode never leaves 1.1).
			if s.phase == .Playing && !tapped && s.sim.time >= 0.5 {
				game.tap(s)
				tapped = true
			}
			if s.domain != home && s.phase == .Entering {
				game.enter_domain(s, home, false)
				tapped = false
			}
		}
		game.update(s, DT)
		t += DT
		if t >= WARM + f32(frame) / fps {
			game.draw(s, r)
			surf := sdl.RenderReadPixels(r, nil)
			path := fmt.ctprintf("%s/f%04d.bmp", out_dir, frame)
			if surf == nil || !sdl.SaveBMP(surf, path) do fmt.eprintln("save:", sdl.GetError())
			sdl.DestroySurface(surf)
			frame += 1
		}
	}
	fmt.println("wrote", frame, "frames to", out_dir)
}
