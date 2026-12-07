/*
Title screen candidates (2026-12-07): drawn over live Domain 1.1, for Mark to
compare before one is wired into the game flow. tools/title_shot renders
them; nothing in the game turns a title on yet.

The lettering is our own 5x7 pixel font, drawn as blocks on the pixelated
look's grid so it is as crisp and chunky as the rest of the scene. An "O" can
be drawn as an orb instead of a letter, in either polarity.

Styles:
	dim       the Domain dimmed under a scrim; TINY / MONO / POLE stacked in
	          off-white, upright (portrait)
	polarity  no scrim; MONO in orange over POLE in blue with each O a
	          glowing orb of its word's colour, on a dark band across the corridor (portrait)
	sideways  set along the Domain, like the game you're about to play:
	          TINY MONOPOLE on one line, the O's orbs of alternating
	          polarity (turn the phone to read it)
	attract   the Domain plays its own solution on a loop; a small title on
	          top takes the orb's colour and flips with it (portrait)

The "TAP TO START" prompt can be solid, blink (hard on/off) or fade (a slow
in-out breath).
*/
package game

import "core:math"
import sdl "vendor:sdl3"

Title_Style :: enum {
	dim,
	polarity,
	sideways,
	attract,
	// Sideways with Dim's lettering (Mark, 2026-12-07): off-white, no orb
	// O's, scrim, and the real orb drawn over the scrim so it's the only orb.
	side_line,    // TINY MONOPOLE, one line
	side_stack,   // small TINY over a big MONOPOLE
	side_dim,     // Dim's TINY / MONO / POLE stack, turned with the Domain
	side_turn,    // starts upright like Dim, then turns with the Domain
}

SIDE_TURN_HOLD :: 1.6 // seconds upright before the turn
SIDE_TURN_TIME :: 0.7

Prompt_Style :: enum {
	fade,
	blink,
	solid,
}

Title :: struct {
	on:     bool,
	style:  Title_Style,
	prompt: Prompt_Style,
	start:  f64, // s.time when the title appeared
}

PROMPT_FADE_PERIOD  :: 1.8 // seconds, one full breath
PROMPT_FADE_MIN     :: 0.15
PROMPT_BLINK_PERIOD :: 1.0
PROMPT_BLINK_ON     :: 0.6 // share of the period it's visible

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
// and `down` unit screen directions (a quarter turn for sideways text).
Text_Frame :: struct {
	origin:      Vec2,
	right, down: Vec2,
	cell:        f32, // screen pixels per font block
}

Text_Look :: struct {
	col:     Color,
	shadow:  Color, // drawn one cell down-right first; alpha 0 = none
	orb_o:   bool,  // draw each O as an orb
	orb_pos: bool,  // first orb's polarity; they alternate
	orb_glow: f32,
	orb_alternate: bool, // each orb O flips polarity from the last
}

cell_rect :: proc(r: ^sdl.Renderer, f: Text_Frame, cx, cy: f32, col: Color) {
	p := f.origin + f.right * (cx * f.cell) + f.down * (cy * f.cell)
	q := p + (f.right + f.down) * f.cell
	if abs(f.right.x * f.right.y) > 1e-4 {
		// Mid-turn: a rotated square.
		pts := [4]Vec2{p, p + f.right * f.cell, q, p + f.down * f.cell}
		fill(r, View{scale = 1}, pts[:], col)
		return
	}
	rect := sdl.FRect{min(p.x, q.x), min(p.y, q.y), abs(q.x - p.x), abs(q.y - p.y)}
	sdl.SetRenderDrawColorFloat(r, col.r, col.g, col.b, col.a)
	sdl.RenderFillRect(r, &rect)
}

draw_text :: proc(r: ^sdl.Renderer, f: Text_Frame, text: string, look: Text_Look) {
	px := View{scale = 1}
	orb_pos := look.orb_pos
	x: f32 = 0
	for ch, i in text {
		if i > 0 do x += 1
		g, ok := glyph_for(ch)
		if !ok {
			x += SPACE_WIDTH
			continue
		}
		w := f32(len(g.rows[0]))
		if ch == 'O' && look.orb_o {
			c := f.origin + f.right * ((x + w / 2) * f.cell) + f.down * (3.5 * f.cell)
			col := orb_pos ? POS : NEG
			light := orb_pos ? POS_LIGHT : NEG_LIGHT
			rad := 2.2 * f.cell
			halo(r, px, c, c, rad, rad + 1.4 * f.cell * look.orb_glow, with_alpha(light, 0.55 * look.col.a))
			disc(r, px, c, rad, with_alpha(col, look.col.a))
			disc(r, px, c, rad * 0.55, with_alpha(light, 0.9 * look.col.a))
			if look.orb_alternate do orb_pos = !orb_pos
		} else {
			for row, y in g.rows {
				for b, cx in transmute([]u8)row {
					if b != '#' do continue
					if look.shadow.a > 0 do cell_rect(r, f, x + f32(cx) + 1, f32(y) + 1, look.shadow)
				}
			}
			for row, y in g.rows {
				for b, cx in transmute([]u8)row {
					if b != '#' do continue
					cell_rect(r, f, x + f32(cx), f32(y), look.col)
				}
			}
		}
		x += w
	}
}

// Centred text: `center` is the middle of the line, in screen pixels.
draw_text_centered :: proc(r: ^sdl.Renderer, center, right, down: Vec2, cell: f32, grid: f32, text: string, look: Text_Look) {
	w := f32(text_cells(text)) * cell
	h := 7 * cell
	o := center - right * (w / 2) - down * (h / 2)
	if grid > 0 do o = {math.round(o.x / grid) * grid, math.round(o.y / grid) * grid}
	draw_text(r, {origin = o, right = right, down = down, cell = cell}, text, look)
}

prompt_alpha :: proc(style: Prompt_Style, t: f32) -> f32 {
	switch style {
	case .solid:
		return 1
	case .blink:
		return math.mod(t, PROMPT_BLINK_PERIOD) < PROMPT_BLINK_PERIOD * PROMPT_BLINK_ON ? 1 : 0
	case .fade:
		k := 0.5 - 0.5 * math.cos(t * 2 * math.PI / PROMPT_FADE_PERIOD)
		return PROMPT_FADE_MIN + (1 - PROMPT_FADE_MIN) * k
	}
	return 1
}

darker :: proc(col: Color, k: f32) -> Color {
	return {col.r * k, col.g * k, col.b * k, col.a}
}

// ---------------------------------------------------------------------------

// Drawn inside the pixelated scene, after the Domain.
draw_title :: proc(s: ^State, r: ^sdl.Renderer, v: View) {
	t := &s.title
	if !t.on do return
	since := f32(s.time - t.start)
	appear := ease(since / 0.6)
	grid: f32 = s.pixel.block > 0 ? s.pixel.block : 1
	// Font blocks are whole pixel-look blocks.
	unit := grid > 1 ? grid : 4

	sx, sy, sw, sh := s.safe[0], s.safe[1], s.safe[2], s.safe[3]
	mid := Vec2{sx + sw / 2, sy + sh / 2}
	right, down := Vec2{1, 0}, Vec2{0, 1}
	prompt := with_alpha(NEUTRAL, 0.9 * appear * prompt_alpha(t.prompt, since))

	switch t.style {
	case .dim:
		scrim(r, s.screen, with_alpha(GROUND, 0.62 * appear))
		cell := unit * 3
		look := Text_Look{col = with_alpha(NEUTRAL, appear), shadow = with_alpha(GROUND, 0.9 * appear)}
		line := 9 * cell
		top := mid.y - line * 1.4
		for word, i in ([3]string{"TINY", "MONO", "POLE"}) {
			draw_text_centered(r, {mid.x, top + line * f32(i)}, right, down, cell, grid, word, look)
		}
		draw_text_centered(r, {mid.x, mid.y + sh * 0.3}, right, down, unit, grid, "TAP TO START", {col = prompt})

	case .polarity:
		cell := unit * 3
		line := 9 * cell
		band_h := line * 2 + cell * 10
		band := sdl.FRect{0, mid.y - band_h / 2, s.screen.x, band_h}
		sdl.SetRenderDrawColorFloat(r, DOMAIN_FLOOR.r, DOMAIN_FLOOR.g, DOMAIN_FLOOR.b, 0.92 * appear)
		sdl.RenderFillRect(r, &band)
		edge := with_alpha(NEUTRAL, 0.25 * appear)
		sdl.SetRenderDrawColorFloat(r, edge.r, edge.g, edge.b, edge.a)
		for y in ([2]f32{band.y, band.y + band.h - unit}) {
			e := sdl.FRect{0, y, s.screen.x, unit}
			sdl.RenderFillRect(r, &e)
		}
		draw_text_centered(r, {mid.x, mid.y - line * 0.5 - cell * 1.2}, right, down, unit, grid, "TINY", {col = with_alpha(NEUTRAL, 0.85 * appear)})
		glow := 0.8 + 0.2 * math.sin(since * 2.4)
		draw_text_centered(r, {mid.x, mid.y + cell * 0.6}, right, down, cell, grid, "MONO", {col = with_alpha(POS, appear), shadow = with_alpha(darker(POS, 0.35), appear), orb_o = true, orb_pos = true, orb_glow = glow})
		draw_text_centered(r, {mid.x, mid.y + line + cell * 0.6}, right, down, cell, grid, "POLE", {col = with_alpha(NEG, appear), shadow = with_alpha(darker(NEG, 0.35), appear), orb_o = true, orb_pos = false, orb_glow = glow})
		draw_text_centered(r, {mid.x, mid.y + sh * 0.33}, right, down, unit, grid, "TAP TO START", {col = prompt})

	case .sideways:
		// Along the Domain: text right = the Domain's +x on screen.
		o := to_screen(v, v.focus)
		rx := to_screen(v, v.focus + {1, 0}) - o
		ry := to_screen(v, v.focus + {0, 1}) - o
		right = rx / math.sqrt(rx.x * rx.x + rx.y * rx.y)
		down = ry / math.sqrt(ry.x * ry.x + ry.y * ry.y)
		scrim(r, s.screen, with_alpha(GROUND, 0.45 * appear))
		cell := unit * 2
		c := o - down * (cell * 2.5)
		glow := 0.8 + 0.2 * math.sin(since * 2.4)
		w1 := f32(text_cells("TINY ")) * cell
		w := f32(text_cells("TINY MONOPOLE")) * cell
		start := c - right * (w / 2)
		draw_text_centered(r, start + right * (w1 / 2), right, down, cell, grid, "TINY", {col = with_alpha(NEUTRAL, appear), shadow = with_alpha(GROUND, appear)})
		w2 := f32(text_cells("MONOPOLE")) * cell
		draw_text_centered(r, start + right * (w1 + cell + w2 / 2), right, down, cell, grid, "MONOPOLE", {col = with_alpha(NEUTRAL, appear), shadow = with_alpha(GROUND, appear), orb_o = true, orb_pos = true, orb_alternate = true, orb_glow = glow})
		draw_text_centered(r, o + down * (cell * 8), right, down, unit, grid, "TAP TO START", {col = prompt})

	case .attract:
		scrim(r, s.screen, with_alpha(GROUND, 0.35 * appear))
		col := charge_color(s.sim.charge)
		cell := unit * 2
		look := Text_Look{col = with_alpha(col, appear), shadow = with_alpha(darker(col, 0.3), appear)}
		line := 9 * cell
		top := sy + sh * 0.3
		for word, i in ([3]string{"TINY", "MONO", "POLE"}) {
			draw_text_centered(r, {mid.x, top + line * f32(i)}, right, down, cell, grid, word, look)
		}
		draw_text_centered(r, {mid.x, mid.y + sh * 0.3}, right, down, unit, grid, "TAP TO START", {col = prompt})
	case .side_line, .side_stack, .side_dim, .side_turn:
		draw_side_title(s, r, v, since, appear, unit, grid, prompt)
	}
}

// The Domain's own right and down on screen.
domain_axes :: proc(v: View) -> (o, right, down: Vec2) {
	o = to_screen(v, v.focus)
	rx := to_screen(v, v.focus + {1, 0}) - o
	ry := to_screen(v, v.focus + {0, 1}) - o
	right = rx / math.sqrt(rx.x * rx.x + rx.y * rx.y)
	down = ry / math.sqrt(ry.x * ry.x + ry.y * ry.y)
	return
}

draw_side_title :: proc(s: ^State, r: ^sdl.Renderer, v: View, since, appear, unit, grid: f32, prompt: Color) {
	t := &s.title
	grid := grid
	o, right, down := domain_axes(v)
	final_right := right
	k: f32 = 1
	if t.style == .side_turn {
		// Upright first, then swing round to the Domain's frame.
		k = ease((since - SIDE_TURN_HOLD) / SIDE_TURN_TIME)
		target := math.atan2(right.y, right.x)
		a := target * k
		right = {math.cos(a), math.sin(a)}
		down = {-math.sin(a), math.cos(a)}
		if k > 0 && k < 1 do grid = 0 // no snapping mid-turn
	}
	scrim(r, s.screen, with_alpha(GROUND, 0.62 * appear))
	// The real orb, over the scrim: the only orb on screen.
	draw_orb(s, r, v)

	look := Text_Look{col = with_alpha(NEUTRAL, appear), shadow = with_alpha(GROUND, 0.9 * appear)}
	small := Text_Look{col = with_alpha(NEUTRAL, 0.8 * appear)}
	switch t.style {
	case .side_line:
		cell := unit * 2
		draw_text_centered(r, o - down * (cell * 2.5), right, down, cell, grid, "TINY MONOPOLE", look)
		draw_text_centered(r, o + down * (cell * 8), right, down, unit, grid, "TAP TO START", {col = prompt})
	case .side_stack:
		big := unit * 3
		draw_text_centered(r, o - down * (big * 9.6), right, down, unit * 2, grid, "TINY", small)
		draw_text_centered(r, o - down * (big * 1.5), right, down, big, grid, "MONOPOLE", look)
		draw_text_centered(r, o + down * (big * 6.5), right, down, unit, grid, "TAP TO START", {col = prompt})
	case .side_dim, .side_turn:
		cell := unit * 3
		line := 9 * cell
		// Sideways the stack sits toward the Domain's start and the prompt at
		// its far end; upright (before side_turn turns) they're centred, the
		// prompt below. Mid-turn they slide between the two.
		c := math.lerp(Vec2{0, -line * 0.4}, -final_right * (line * 1.1), k)
		pr := math.lerp(Vec2{0, s.safe[3] * 0.3}, final_right * (line * 2.2), k)
		for word, i in ([3]string{"TINY", "MONO", "POLE"}) {
			draw_text_centered(r, o + c + down * (line * f32(i - 1)), right, down, cell, grid, word, look)
		}
		draw_text_centered(r, o + pr, right, down, unit, grid, "TAP TO START", {col = prompt})
	case .dim, .polarity, .sideways, .attract:
	}
}

scrim :: proc(r: ^sdl.Renderer, screen: Vec2, col: Color) {
	rect := sdl.FRect{0, 0, screen.x, screen.y}
	sdl.SetRenderDrawColorFloat(r, col.r, col.g, col.b, col.a)
	sdl.RenderFillRect(r, &rect)
}
