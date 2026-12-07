/*
The title screen (Mark chose "Line", 2026-12-07): TINY MONOPOLE on one line,
set sideways along Domain 1.1 like the game you're about to play, over the
live Domain under a dark scrim, with TAP TO START breathing below it. You
turn the phone to read it, which is the first thing 1.1 asks of you anyway.

The orb waits at its gate, drawn over the scrim so it's the only bright orb
on screen. The first tap only dismisses the title (it doesn't flip the orb);
the Domain is held still until then, and the lives row pops in as it goes.
`title: false` in playtest.json5 skips it. Tests and tools start without it
(DEFAULT_SETTINGS); tools/title_shot renders it.

The lettering is our own 5x7 pixel font, drawn as blocks on the pixelated
look's grid so it is as crisp and chunky as the rest of the scene.
*/
package game

import "core:math"
import sdl "vendor:sdl3"

Title :: struct {
	on:      bool,
	leaving: bool,
	start:   f64, // s.time when the title appeared
	left_at: f64, // s.time of the tap that dismissed it
}

TITLE_IN  :: 0.6 // seconds to fade in
TITLE_OUT :: 0.4 // seconds to fade out after the tap

// TAP TO START fades in and out (never fully dark) rather than blinking:
// calmer than a hard blink, and more alive than solid.
PROMPT_FADE_PERIOD :: 1.8 // seconds, one full breath
PROMPT_FADE_MIN    :: 0.15

title_begin :: proc(s: ^State) {
	s.title = {on = true, start = s.time}
}

// A tap while the title is up dismisses it, and is used up doing so.
title_tap :: proc(s: ^State) -> (used: bool) {
	t := &s.title
	if !t.on do return false
	if !t.leaving {
		t.leaving = true
		t.left_at = s.time
	}
	return true
}

// Returns true while the title holds the game still.
title_update :: proc(s: ^State) -> (holding: bool) {
	t := &s.title
	if !t.on do return false
	if t.leaving && s.time - t.left_at >= TITLE_OUT {
		t.on = false
		s.refill_time = s.time // the lives row pops in
		return false
	}
	return true
}

// ---------------------------------------------------------------------------
// The font. Each glyph is 7 rows; width varies by glyph. '#' is a block.

Glyph :: struct {
	ch:   rune,
	rows: [7]string,
}

GLYPHS :: [?]Glyph {
	{'A', {".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"}},
	{'E', {"#####", "#....", "#....", "####.", "#....", "#....", "#####"}},
	{'I', {"###", ".#.", ".#.", ".#.", ".#.", ".#.", "###"}},
	{'L', {"#....", "#....", "#....", "#....", "#....", "#....", "#####"}},
	{'M', {"#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"}},
	{'N', {"#...#", "##..#", "##..#", "#.#.#", "#..##", "#..##", "#...#"}},
	{'O', {".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."}},
	{'P', {"####.", "#...#", "#...#", "####.", "#....", "#....", "#...."}},
	{'R', {"####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"}},
	{'S', {".####", "#....", "#....", ".###.", "....#", "....#", "####."}},
	{'T', {"#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."}},
	{'Y', {"#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."}},
}

SPACE_WIDTH :: 3

glyph_for :: proc(ch: rune) -> (Glyph, bool) {
	glyphs := GLYPHS
	for g in glyphs do if g.ch == ch do return g, true
	return {}, false
}

text_cells :: proc(text: string) -> int {
	w := 0
	for ch, i in text {
		if i > 0 do w += 1
		if g, ok := glyph_for(ch); ok do w += len(g.rows[0])
		else do w += SPACE_WIDTH
	}
	return w
}

// Where text goes: `origin` is its top-left corner in screen pixels, `right`
// and `down` the text's directions on screen (axis-aligned: the view only
// ever sits at quarter turns once settled).
Text_Frame :: struct {
	origin:      Vec2,
	right, down: Vec2,
	cell:        f32, // screen pixels per font block
}

cell_rect :: proc(r: ^sdl.Renderer, f: Text_Frame, cx, cy: f32) {
	p := f.origin + f.right * (cx * f.cell) + f.down * (cy * f.cell)
	q := p + (f.right + f.down) * f.cell
	rect := sdl.FRect{min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)}
	sdl.RenderFillRect(r, &rect)
}

draw_text :: proc(r: ^sdl.Renderer, f: Text_Frame, text: string, col: Color, shadow := Color{}) {
	pass :: proc(r: ^sdl.Renderer, f: Text_Frame, text: string, col: Color, off: f32) {
		sdl.SetRenderDrawColorFloat(r, col.r, col.g, col.b, col.a)
		x: f32 = 0
		for ch, i in text {
			if i > 0 do x += 1
			g, ok := glyph_for(ch)
			if !ok {
				x += SPACE_WIDTH
				continue
			}
			for row, y in g.rows {
				for b, cx in transmute([]u8)row {
					if b == '#' do cell_rect(r, f, x + f32(cx) + off, f32(y) + off)
				}
			}
			x += f32(len(g.rows[0]))
		}
	}
	if shadow.a > 0 do pass(r, f, text, shadow, 1) // one block down and right
	pass(r, f, text, col, 0)
}

// Centred text: `center` is the middle of the line, in screen pixels. The
// corner snaps to `grid` so blocks land on the pixelated look's blocks.
draw_text_centered :: proc(r: ^sdl.Renderer, center, right, down: Vec2, cell, grid: f32, text: string, col: Color, shadow := Color{}) {
	w := f32(text_cells(text)) * cell
	o := center - right * (w / 2) - down * (7 * cell / 2)
	if grid > 1 do o = {math.round(o.x / grid) * grid, math.round(o.y / grid) * grid}
	draw_text(r, {origin = o, right = right, down = down, cell = cell}, text, col, shadow)
}

prompt_alpha :: proc(t: f32) -> f32 {
	k := 0.5 - 0.5 * math.cos(t * 2 * math.PI / PROMPT_FADE_PERIOD)
	return PROMPT_FADE_MIN + (1 - PROMPT_FADE_MIN) * k
}

// ---------------------------------------------------------------------------

// Drawn inside the pixelated scene, after the Domain.
draw_title :: proc(s: ^State, r: ^sdl.Renderer, v: View) {
	t := &s.title
	if !t.on do return
	since := f32(s.time - t.start)
	a := ease(since / TITLE_IN)
	if t.leaving do a *= 1 - ease(f32(s.time - t.left_at) / TITLE_OUT)
	if a <= 0.002 do return

	grid: f32 = s.pixel.block > 0 ? s.pixel.block : 1
	unit := grid > 1 ? grid : 4 // one font block = one pixel-look block

	// The Domain's own right and down on screen: the text runs along it.
	o := to_screen(v, v.focus)
	rx := to_screen(v, v.focus + {1, 0}) - o
	ry := to_screen(v, v.focus + {0, 1}) - o
	right := rx / math.sqrt(rx.x * rx.x + rx.y * rx.y)
	down := ry / math.sqrt(ry.x * ry.x + ry.y * ry.y)

	scrim := sdl.FRect{0, 0, s.screen.x, s.screen.y}
	sdl.SetRenderDrawColorFloat(r, GROUND.r, GROUND.g, GROUND.b, 0.62 * a)
	sdl.RenderFillRect(r, &scrim)
	// The real orb, over the scrim: the only orb on screen.
	draw_orb(s, r, v)

	cell := unit * 2
	draw_text_centered(r, o - down * (cell * 2.5), right, down, cell, grid, "TINY MONOPOLE", with_alpha(NEUTRAL, a), with_alpha(GROUND, 0.9 * a))
	draw_text_centered(r, o + down * (cell * 8), right, down, unit, grid, "TAP TO START", with_alpha(NEUTRAL, 0.9 * a * prompt_alpha(since)))
}
