/*
The Level-complete end card. After the Level's last gate (1.11's), the
Level-complete moment plays as before (juice.odin), the Level's first Domain
turns in behind a scrim, and this card sits over it, the same way the title
does: lettering along the Domain, the Domain held still, the orb waiting.

	LEVEL 1 CLEAR
	TIME 4:07
	LIVES **o
	LEVEL 2 COMING SOON
	TAP TO CONTINUE

TIME is how long this run of the Level took: from the moment play started in
its first Domain to its last gate. Losing your last life before a checkpoint
sends you back to the first Domain and starts the clock again; a checkpoint
(1.9) keeps it running. Title and end card time doesn't count, hit-stops and
slow motion do (they're part of playing). LIVES is the row as you went
through the gate.

Taps are ignored for END_CARD_ARM seconds, so the taps that finished the
Level don't dismiss the card unread. The next tap dismisses it (no flip) and
play goes on in the Level's first Domain with full lives. `end_card: false`
in playtest.json5 skips it.
*/
package game

import "core:fmt"
import sdl "vendor:sdl3"

END_CARD_ARM :: 1.0 // seconds before a tap can dismiss the end card

// How far 1.1's corridor walls are from its centre line, in Domain units.
// The card is laid out around them.
CARD_WALL :: 2.15

Clear_Stats :: struct {
	level:      string,
	level_time: f64, // seconds
	lives_left: int,
	lives_of:   int,
}

end_card_begin :: proc(s: ^State, stats: Clear_Stats) {
	s.title = {on = true, card = .Level_Clear, start = s.time, clear = stats}
}

// "4:07", or "0:42.3" under a minute.
format_time :: proc(secs: f64, buf: []u8) -> string {
	t := max(secs, 0)
	if t < 60 do return fmt.bprintf(buf, "0:%02d.%d", int(t), int(t * 10) % 10)
	m := int(t) / 60
	return fmt.bprintf(buf, "%d:%02d", m, int(t) % 60)
}

draw_end_card :: proc(s: ^State, r: ^sdl.Renderer, c: Card_Frame, a, since: f32) {
	st := s.title.clear
	o, right, down, u, grid := c.o, c.right, c.down, c.unit, c.grid
	white := with_alpha(NEUTRAL, a)
	shadow := with_alpha(GROUND, 0.9 * a)

	// Each line comes in a beat after the one above it.
	line_a :: proc(a, since: f32, i: int) -> f32 {
		return a * ease((since - 0.15 * f32(i)) / 0.35)
	}

	// Heading, time and lives sit together in the middle of 1.1's corridor;
	// the tease and the prompt hang just under its lower wall. Spacing is
	// in font blocks so lines never touch, whatever the screen. The heading
	// is two pixel blocks per font block (as the title) where it fits, else
	// one.
	pu := c.per_unit
	hs: f32 = f32(text_cells("LEVEL 10 CLEAR")) * u * 2 < pu * 17.5 ? 2 : 1
	top := -(7 * hs + 19) / 2 // the corridor group, in font blocks
	at :: proc(o, down: Vec2, px: f32) -> Vec2 {return o + down * px}
	head_y := (top + 3.5 * hs) * u
	time_y := (top + 7 * hs + 3 + 3.5) * u
	lives_y := time_y + 9 * u
	below := CARD_WALL * pu + 4 * u // under the corridor's lower wall
	tease_y := below + 3.5 * u
	prompt_y := tease_y + 10 * u

	buf: [64]u8
	draw_text_centered(r, at(o, down, head_y), right, down, u * hs, grid,
		fmt.bprintf(buf[:], "LEVEL %s CLEAR", st.level), white, shadow)

	tbuf: [16]u8
	tline: [32]u8
	draw_text_centered(r, at(o, down, time_y), right, down, u, grid,
		fmt.bprintf(tline[:], "TIME %s", format_time(st.level_time, tbuf[:])),
		with_alpha(NEUTRAL, line_a(a, since, 1)))

	// Lives as pips in the orb's colour, as in the lives row.
	pips: [40]u8
	n := 0
	for i in 0 ..< min(st.lives_of, 16) {
		if n > 0 {
			pips[n] = ' '
			n += 1
		}
		pips[n] = i < st.lives_left ? '*' : 'o'
		n += 1
	}
	lbuf: [64]u8
	la := line_a(a, since, 2)
	draw_text_centered(r, at(o, down, lives_y), right, down, u, grid,
		fmt.bprintf(lbuf[:], "LIVES %s", string(pips[:n])),
		with_alpha(NEUTRAL, la), accent = with_alpha(charge_color(s.sim.charge), la))

	// The tease, dimmer.
	nbuf: [64]u8
	draw_text_centered(r, at(o, down, tease_y), right, down, u, grid,
		fmt.bprintf(nbuf[:], "LEVEL %s COMING SOON", next_level_name(st.level)),
		with_alpha(NEUTRAL, 0.55 * line_a(a, since, 3)))

	// The prompt only once a tap will count.
	armed := since - END_CARD_ARM
	if armed > 0 {
		pa := a * ease(armed / 0.3) * prompt_alpha(armed)
		draw_text_centered(r, at(o, down, prompt_y), right, down, u, grid, "TAP TO CONTINUE", with_alpha(NEUTRAL, 0.9 * pa))
	}
}

// "1" -> "2"; a name that isn't a number gets "NEXT".
next_level_name :: proc(level: string) -> string {
	n := 0
	for ch in level {
		if ch < '0' || ch > '9' do return "NEXT"
		n = n * 10 + int(ch - '0')
	}
	return fmt.tprintf("%d", n + 1)
}
