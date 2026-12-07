/*
Renders the title screen (src/game/title.odin) over the start Domain,
headless, as a numbered BMP sequence for stills and GIFs.

	odin run tools/title_shot -- <out dir> <W>x<H> <seconds> <fps> [tap time]

Capture starts once the title has faded in, so a looping GIF doesn't flash.
With a tap time (seconds after capture starts) the title is dismissed then,
and the sequence carries on into play. END_CARD=1 renders the Level-complete
end card (end_card.odin) instead, with sample stats, from its first frame.
*/
package title_shot

import "core:c"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "vendor:sdl3"

import game "../../src/game"

main :: proc() {
	if len(os.args) < 5 {
		fmt.eprintln("usage: title_shot <out dir> <W>x<H> <seconds> <fps> [tap time]")
		os.exit(2)
	}
	out_dir := os.args[1]
	dims := strings.split(os.args[2], "x")
	w, _ := strconv.parse_int(dims[0])
	h, _ := strconv.parse_int(dims[1])
	secs, _ := strconv.parse_f32(os.args[3])
	fps, _ := strconv.parse_f32(os.args[4])
	tap_at: f32 = -1
	if len(os.args) > 5 do tap_at, _ = strconv.parse_f32(os.args[5])

	sdl.SetHint(sdl.HINT_VIDEO_DRIVER, "offscreen")
	if !sdl.Init({.VIDEO}) do os.exit(1)
	win := sdl.CreateWindow("title", c.int(w), c.int(h), {})
	r := sdl.CreateRenderer(win, "software")
	if win == nil || r == nil do os.exit(1)

	settings := game.DEFAULT_SETTINGS
	settings.title = true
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
	game.draw(s, r)
	game.enter_domain(s, s.domain, false)
	end_card := os.get_env("END_CARD", context.temp_allocator) != ""
	if end_card do game.end_card_begin(s, {level = "1", level_time = 247.9, lives_left = 2, lives_of = 3})

	DT :: f32(1.0 / 60.0)
	// Skip the fade-in; 1.8 s is one prompt breath, so loops line up.
	WARM: f32 = end_card ? 0 : 1.8
	t: f32 = 0
	frame := 0
	tapped := false
	for t < secs + WARM {
		if tap_at >= 0 && !tapped && t >= WARM + tap_at {
			game.tap(s)
			tapped = true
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
