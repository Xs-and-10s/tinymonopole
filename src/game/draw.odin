/*
Rendering. Colours carry the rules, so they live here as named constants:

	positive  sunny orange
	negative  deep blue to indigo
	neutral   off-white
	black     black holes (with a pale rim so they read on the dark ground)
	ground    near-black slate with tiny stars

Every shape is built from one primitive, a capsule outline (a disc is a
capsule with both ends at one point), transformed vertex by vertex through
the view. That keeps everything correct under any rotation, which the
landscape-in-portrait view needs. Walls are the exception: they are
square-ended boxes, so they read as hard and rigid. Auras and field washes are
triangle strips whose alpha fades to zero.
*/
package game

import "core:c"
import "core:fmt"
import "core:math"
import sdl "vendor:sdl3"

import "../world"

Color :: [4]f32

POS          :: Color{1.00, 0.60, 0.12, 1}
POS_LIGHT    :: Color{1.00, 0.84, 0.48, 1}
NEG          :: Color{0.30, 0.32, 0.95, 1}
NEG_LIGHT    :: Color{0.60, 0.62, 1.00, 1}
NEUTRAL      :: Color{0.92, 0.91, 0.86, 1}
GROUND       :: Color{0.020, 0.024, 0.034, 1} // outside the Domain
DOMAIN_FLOOR :: Color{0.050, 0.058, 0.078, 1}
HOLE_RIM     :: Color{0.78, 0.74, 0.95, 1}

// Every glowing thing (the orb, charged bodies) has an aura: a tight, bright
// glow hugging its surface. A charged body's field is shown separately as a
// faint wash that fades to nothing exactly at its range.
AURA_WIDTH  :: 0.32 // world units beyond the surface
AURA_ALPHA  :: 0.55 // at the surface
FIELD_ALPHA :: 0.06 // field wash at the body's surface

// Impacts with solid things: a quick flash and ring at the contact point.
POP_TIME :: 0.28
POP_MIN  :: 1.2 // units/s into the surface; softer touches don't pop

charge_color :: proc(c: world.Charge) -> Color {
	switch c {
	case .pos: return POS
	case .neg: return NEG
	case .neutral:
	}
	return NEUTRAL
}

charge_light :: proc(c: world.Charge) -> Color {
	switch c {
	case .pos: return POS_LIGHT
	case .neg: return NEG_LIGHT
	case .neutral:
	}
	return NEUTRAL
}

with_alpha :: proc(col: Color, a: f32) -> Color {
	return {col.r, col.g, col.b, col.a * a}
}

// ---------------------------------------------------------------------------
// Primitives.

OUTLINE_HALF :: 18 // points per half circle
OUTLINE_N    :: OUTLINE_HALF * 2

// The outline of a capsule around segment a-b with radius r, in world units.
capsule_outline :: proc(a, b: Vec2, r: f32) -> (pts: [OUTLINE_N]Vec2) {
	d := b - a
	l := math.sqrt(d.x * d.x + d.y * d.y)
	dir := l > 1e-5 ? d / l : Vec2{1, 0}
	base := math.atan2(dir.y, dir.x)
	for i in 0 ..< OUTLINE_HALF {
		t := f32(i) / f32(OUTLINE_HALF - 1)
		a0 := base - math.PI / 2 + t * math.PI // around b
		a1 := base + math.PI / 2 + t * math.PI // around a
		pts[i] = b + Vec2{math.cos(a0), math.sin(a0)} * r
		pts[OUTLINE_HALF + i] = a + Vec2{math.cos(a1), math.sin(a1)} * r
	}
	return
}

vert :: proc(p: Vec2, col: Color) -> sdl.Vertex {
	return {position = {p.x, p.y}, color = {col.r, col.g, col.b, col.a}}
}

// Filled convex outline (world units), fanned from its centroid.
fill :: proc(r: ^sdl.Renderer, v: View, pts: []Vec2, col: Color) {
	if col.a <= 0.002 do return
	center: Vec2
	for p in pts do center += p
	center /= f32(len(pts))
	cs := to_screen(v, center)
	verts: [OUTLINE_N * 3]sdl.Vertex
	n := 0
	for i in 0 ..< len(pts) {
		verts[n + 0] = vert(cs, col)
		verts[n + 1] = vert(to_screen(v, pts[i]), col)
		verts[n + 2] = vert(to_screen(v, pts[(i + 1) % len(pts)]), col)
		n += 3
	}
	sdl.RenderGeometry(r, nil, &verts[0], c.int(n), nil, 0)
}

// A band between two outlines with matching points, colour fading from
// inner to outer.
band :: proc(r: ^sdl.Renderer, v: View, inner, outer: []Vec2, ci, co: Color) {
	if ci.a <= 0.002 && co.a <= 0.002 do return
	verts: [OUTLINE_N * 6]sdl.Vertex
	n := 0
	for i in 0 ..< len(inner) {
		j := (i + 1) % len(inner)
		i0, i1 := to_screen(v, inner[i]), to_screen(v, inner[j])
		o0, o1 := to_screen(v, outer[i]), to_screen(v, outer[j])
		verts[n + 0] = vert(i0, ci)
		verts[n + 1] = vert(o0, co)
		verts[n + 2] = vert(o1, co)
		verts[n + 3] = vert(i0, ci)
		verts[n + 4] = vert(o1, co)
		verts[n + 5] = vert(i1, ci)
		n += 6
	}
	sdl.RenderGeometry(r, nil, &verts[0], c.int(n), nil, 0)
}

capsule :: proc(r: ^sdl.Renderer, v: View, a, b: Vec2, radius: f32, col: Color) {
	pts := capsule_outline(a, b, radius)
	fill(r, v, pts[:], col)
}

disc :: proc(r: ^sdl.Renderer, v: View, p: Vec2, radius: f32, col: Color) {
	capsule(r, v, p, p, radius, col)
}

// While the scene is pixelated, boxes are at least this many pixels thick
// on each side (half a block), so thin lines like the Domain's edges don't
// fall between the low-res texels and vanish. 0 otherwise.
box_min_half_px: f32

// A square-ended box around segment a-b, `half` thick on each side and
// reaching `half` past each end (so it covers the physics capsule).
box :: proc(r: ^sdl.Renderer, v: View, a, b: Vec2, half: f32, col: Color) {
	half := half
	if box_min_half_px > 0 && v.scale > 0 do half = max(half, box_min_half_px / v.scale)
	d := b - a
	l := math.sqrt(d.x * d.x + d.y * d.y)
	dir := l > 1e-5 ? d / l : Vec2{1, 0}
	n := Vec2{-dir.y, dir.x} * half
	t := dir * half
	pts := [4]Vec2{a - t + n, b + t + n, b + t - n, a - t - n}
	fill(r, v, pts[:], col)
}

// A soft halo from radius r0 (colour col) out to r1 (transparent).
halo :: proc(r: ^sdl.Renderer, v: View, a, b: Vec2, r0, r1: f32, col: Color) {
	inner := capsule_outline(a, b, r0)
	outer := capsule_outline(a, b, r1)
	band(r, v, inner[:], outer[:], col, with_alpha(col, 0))
}

ring :: proc(r: ^sdl.Renderer, v: View, p: Vec2, r0, r1: f32, col: Color) {
	inner := capsule_outline(p, p, r0)
	outer := capsule_outline(p, p, r1)
	band(r, v, inner[:], outer[:], col, col)
}

// A field wash: strongest at the surface, gone at `range`, shaped roughly
// like the (1 - x)^2 falloff in world.accel.
field :: proc(r: ^sdl.Renderer, v: View, a, b: Vec2, radius, range: f32, col: Color, strength: f32) {
	mid := radius + range * 0.35
	in_ := capsule_outline(a, b, radius)
	mi := capsule_outline(a, b, mid)
	out := capsule_outline(a, b, radius + range)
	c0 := with_alpha(col, FIELD_ALPHA * strength)
	c1 := with_alpha(col, FIELD_ALPHA * strength * 0.42)
	band(r, v, in_[:], mi[:], c0, c1)
	band(r, v, mi[:], out[:], c1, with_alpha(col, 0))
}

// An aura: a tight, bright glow just outside the surface. It falls off fast
// (a short bright band, then a short fade) so it reads as light, not haze.
aura :: proc(r: ^sdl.Renderer, v: View, a, b: Vec2, radius: f32, col: Color, strength: f32) {
	k := clamp(strength, 0, 1.5)
	in_ := capsule_outline(a, b, radius)
	mi := capsule_outline(a, b, radius + AURA_WIDTH * 0.3)
	out := capsule_outline(a, b, radius + AURA_WIDTH)
	c0 := with_alpha(col, min(AURA_ALPHA * k, 1))
	c1 := with_alpha(col, min(AURA_ALPHA * k * 0.4, 1))
	band(r, v, in_[:], mi[:], c0, c1)
	band(r, v, mi[:], out[:], c1, with_alpha(col, 0))
}

// ---------------------------------------------------------------------------
// Stars: screen space, so they stay put while a Domain turns.

STAR_COUNT :: 140

Star :: struct {
	pos:   Vec2, // 0..1 of the screen
	size:  f32,  // fraction of the shorter screen side
	alpha: f32,
	phase: f32,
}

Stars :: struct {
	star_list: [STAR_COUNT]Star,
}

stars_init :: proc(s: ^State) {
	seed: u32 = 0x7A11_0E5E
	rnd :: proc(x: ^u32) -> f32 {
		x^ ~= x^ << 13
		x^ ~= x^ >> 17
		x^ ~= x^ << 5
		return f32(x^ >> 8) / f32(1 << 24)
	}
	for &st in s.star_list {
		st = {
			pos   = {rnd(&seed), rnd(&seed)},
			size  = math.lerp(f32(0.0010), f32(0.0028), rnd(&seed) * rnd(&seed)),
			alpha = math.lerp(f32(0.15), f32(0.65), rnd(&seed)),
			phase = rnd(&seed) * math.TAU,
		}
	}
}

draw_stars :: proc(s: ^State, r: ^sdl.Renderer) {
	short := min(s.screen.x, s.screen.y)
	t := f32(s.time)
	// After a Level is cleared the stars streak outward, as if the whole
	// field is flying past (juice.odin).
	warp := warp_amount(s)
	mid := s.screen / 2
	half_min := max(f32(0.6), pixel_block(s, r) / 2)
	for st in s.star_list {
		a := st.alpha * (0.75 + 0.25 * math.sin(t * 1.7 + st.phase))
		// Pixelated, every star is at least one block.
		half := max(st.size * short, half_min)
		p := Vec2{st.pos.x * s.screen.x, st.pos.y * s.screen.y}
		if warp > 0 {
			d := p - mid
			p = mid + d * (1 + 0.35 * warp)
			// The streak: a run of fading copies back toward the centre.
			steps := int(2 + 10 * warp)
			for i in 1 ..= steps {
				q := p - d * (0.04 * warp * f32(i))
				k := 1 - f32(i) / f32(steps + 1)
				sdl.SetRenderDrawColorFloat(r, 0.85, 0.88, 1, a * k * min(1 + warp, 1.6))
				rect := sdl.FRect{q.x - half, q.y - half, half * 2, half * 2}
				sdl.RenderFillRect(r, &rect)
			}
			a = min(a * (1 + warp), 1)
		}
		sdl.SetRenderDrawColorFloat(r, 0.85, 0.88, 1, a)
		rect := sdl.FRect{p.x - half, p.y - half, half * 2, half * 2}
		sdl.RenderFillRect(r, &rect)
	}
}

// ---------------------------------------------------------------------------
// The frame.

draw :: proc(s: ^State, r: ^sdl.Renderer) {
	w, h: c.int
	_ = sdl.GetRenderOutputSize(r, &w, &h)
	s.screen = {f32(w), f32(h)}
	sx, sy, sw, sh := safe_area(r, s.screen.x, s.screen.y)
	if i := s.safe_insets; i != {} {
		sx, sy, sw, sh = i[0], i[1], s.screen.x - i[0] - i[2], s.screen.y - i[1] - i[3]
	}
	s.safe = {sx, sy, sw, sh}
	update_view(s)
	v := s.view
	f := current(s)
	// Screen shake (juice.odin) moves only what's drawn, never s.view.
	shake_block: f32 = s.settings.pixel_scope == .scene ? pixel_block(s, r) : 0
	v.center += shake_offset(s, shake_block)

	sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_BLEND)
	sdl.SetRenderDrawColorFloat(r, GROUND.r, GROUND.g, GROUND.b, 1)
	sdl.RenderClear(r)
	// The pixelated look, if on (pixel.odin): the scene goes to a low-res
	// target until the HUD.
	pixel_scene := s.settings.pixel_scope == .scene && pixel_begin(s, r, GROUND, sdl.BLENDMODE_NONE)
	box_min_half_px = pixel_scene ? s.pixel.block / 2 : 0

	// Fade the whole Domain in and out with the flow.
	fade: f32 = 1
	switch s.phase {
	case .Entering:
		fade = ease(s.phase_time / (s.turning ? TURN_TIME * 0.8 : ENTER_TIME))
	case .Exiting:
		// The Level-complete moment holds the Domain a while longer.
		out := exit_time(s) > EXIT_TIME ? f32(0.6) : EXIT_TIME * 0.6
		fade = 1 - ease((s.phase_time - (exit_time(s) - out)) / out)
	case .Dying:
		// Losing the last life goes fully dark: you're leaving this Domain.
		dim: f32 = s.lost_life ? 0.95 : 0.5
		fade = 1 - dim * ease((s.phase_time - DIE_TIME * 0.6) / (DIE_TIME * 0.4))
	case .Playing:
	}

	// The floor of the part in play, then the stars over everything. During
	// a turn line's turn the old part fades out as the new one swings in.
	region := s.sim.region
	turn_k: f32 = 1
	floor := rect_corners(region)
	if s.mid_turn > 0 {
		turn_k = ease(1 - s.mid_turn / MID_TURN_TIME)
		old := rect_corners(s.turn_from_region)
		fill(r, v, old[:], with_alpha(DOMAIN_FLOOR, fade * (1 - turn_k)))
		fill(r, v, floor[:], with_alpha(DOMAIN_FLOOR, fade * turn_k))
	} else {
		fill(r, v, floor[:], with_alpha(DOMAIN_FLOOR, fade))
	}
	if s.settings.pixel_scope == .stars && pixel_begin(s, r, {0, 0, 0, 0}, sdl.BLENDMODE_BLEND_PREMULTIPLIED) {
		draw_stars(s, r)
		pixel_end(s, r)
	} else {
		draw_stars(s, r)
	}
	if s.mid_turn > 0 do draw_edges(r, v, f, s.turn_from_region, fade * (1 - turn_k))
	draw_edges(r, v, f, region, fade * turn_k)

	// A Domain that shows only part of itself at a time hides the rest,
	// except while it turns, when you see the new part come round.
	whole := world.Rect{0, 0, f.size.x, f.size.y}
	clipped := region != whole && s.mid_turn <= 0
	if clipped {
		lo, hi := Vec2{1e9, 1e9}, Vec2{-1e9, -1e9}
		for p in rect_corners(region) {
			q := to_screen(v, p)
			lo = {min(lo.x, q.x), min(lo.y, q.y)}
			hi = {max(hi.x, q.x), max(hi.y, q.y)}
		}
		clip := sdl.Rect{c.int(lo.x), c.int(lo.y), c.int(hi.x - lo.x + 1), c.int(hi.y - lo.y + 1)}
		sdl.SetRenderClipRect(r, &clip)
	}

	for b in f.bodies do draw_field(s, r, v, b, fade)
	for b in f.bodies do draw_aura(s, r, v, b, fade)
	for b, i in f.bodies {
		if b.kind == .turn && i < 64 && i in s.sim.turned do continue // crossed
		draw_body(s, r, v, b, fade)
	}
	draw_pops(s, r, v)
	draw_gate_flash(s, r, v)
	draw_particles(s, r, v, false)
	draw_trail(s, r, v, fade)
	draw_orb(s, r, v)
	if clipped do sdl.SetRenderClipRect(r, nil)
	draw_particles(s, r, View{scale = 1}, true)
	draw_clear(s, r)
	draw_title(s, r, v)
	if pixel_scene do pixel_end(s, r)
	box_min_half_px = 0
	if !s.title.on do draw_lives(s, r)

	when ODIN_DEBUG {
		draw_dev_label(s, r, f)
	}
	sdl.RenderPresent(r)
}

rect_corners :: proc(q: world.Rect) -> [4]Vec2 {
	x0, y0, x1, y1 := q[0], q[1], q[0] + q[2], q[1] + q[3]
	return {{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}}
}

// The edges of the part in play are neutral walls: a thin, square-cornered
// frame. Where an edge is open (a `void`), the frame stops at a small post
// on each side of the gap, and the floor darkens toward the gap, so "no
// wall" reads as "nothing there".
OPEN_FADE :: 1.2 // world units over which the floor darkens toward an open edge

draw_edges :: proc(r: ^sdl.Renderer, v: View, f: ^world.Domain, q: world.Rect, fade: f32) {
	col := with_alpha(NEUTRAL, 0.35 * fade)
	post := with_alpha(NEUTRAL, 0.8 * fade)
	t: f32 = 0.04
	k := rect_corners(q)
	// Corners in edge order: left (k3 to k0), right (k1 to k2), top (k0 to
	// k1), bottom (k3 to k2), so each runs low to high along its edge.
	sides := [4][2]Vec2{{k[0], k[3]}, {k[1], k[2]}, {k[0], k[1]}, {k[3], k[2]}}
	inward := [4]Vec2{{1, 0}, {-1, 0}, {0, 1}, {0, -1}}
	for e in 0 ..< 4 {
		a, b := sides[e][0], sides[e][1]
		vertical := e < 2
		at :: proc(a: Vec2, vertical: bool, u: f32) -> Vec2 {
			return vertical ? Vec2{a.x, u} : Vec2{u, a.y}
		}
		lo := vertical ? a.y : a.x
		hi := vertical ? b.y : b.x
		// The open spans on this edge, sorted (there are only ever a few).
		spans: [8][2]f32
		n := 0
		for body in f.bodies {
			if body.kind != .void || n == len(spans) do continue
			ve, s0, s1 := world.void_span(q, body)
			if ve != e do continue
			spans[n] = {s0, s1}
			n += 1
		}
		for i in 1 ..< n {
			for j := i; j > 0 && spans[j][0] < spans[j - 1][0]; j -= 1 do spans[j], spans[j - 1] = spans[j - 1], spans[j]
		}
		cur := lo
		for i in 0 ..< n {
			if spans[i][0] > cur do box(r, v, at(a, vertical, cur), at(a, vertical, spans[i][0]), t, col)
			p0, p1 := at(a, vertical, spans[i][0]), at(a, vertical, spans[i][1])
			shade(r, v, p0, p1, inward[e] * OPEN_FADE, with_alpha(GROUND, 0.85 * fade))
			box(r, v, p0, p0 + inward[e] * 0.01, 0.1, post)
			box(r, v, p1, p1 + inward[e] * 0.01, 0.1, post)
			cur = max(cur, spans[i][1])
		}
		if hi > cur do box(r, v, at(a, vertical, cur), b, t, col)
	}
}

// A quad from the segment p0-p1 to the same segment moved by `depth`,
// coloured `col` along p0-p1 and fading to nothing at the far side.
shade :: proc(r: ^sdl.Renderer, v: View, p0, p1, depth: Vec2, col: Color) {
	if col.a <= 0.002 do return
	clear := with_alpha(col, 0)
	a, b := to_screen(v, p0), to_screen(v, p1)
	c0, c1 := to_screen(v, p0 + depth), to_screen(v, p1 + depth)
	verts := [6]sdl.Vertex{vert(a, col), vert(b, col), vert(c1, clear), vert(a, col), vert(c1, clear), vert(c0, clear)}
	sdl.RenderGeometry(r, nil, &verts[0], 6, nil, 0)
}

// How brightly a body glows: exit gates pulse, the entry gate is dimmed.
glow_strength :: proc(s: ^State, b: world.Body) -> f32 {
	t := f32(s.time)
	if b.kind == .gate && b.role == .exit do return 1.1 + 0.3 * math.sin(t * 3.2)
	if b.kind == .gate && b.role == .entry do return 0.6
	return 1
}

draw_field :: proc(s: ^State, r: ^sdl.Renderer, v: View, b: world.Body, fade: f32) {
	switch b.kind {
	case .hole:
		// A gravitational shadow: darker than the floor, fading out where
		// the pull fades.
		halo(r, v, b.at, b.at, b.radius, b.range * 0.75, Color{0, 0, 0, 0.75 * fade})
	case .rail:
		// The rail's bed: a faint strip, so its extent reads at a glance.
		strip(r, v, b.a, b.b, b.radius, with_alpha(NEUTRAL, 0.045 * fade))
	case .wall, .pole, .gate, .flipper:
		if b.charge == .neutral do return
		a, e := ends(b)
		field(r, v, a, e, b.radius, b.range, charge_color(b.charge), glow_strength(s, b) * fade)
	case .turn, .void:
	}
}

draw_aura :: proc(s: ^State, r: ^sdl.Renderer, v: View, b: world.Body, fade: f32) {
	switch b.kind {
	case .hole:
		// a tight lensing glow just outside the core
		halo(r, v, b.at, b.at, b.radius * 1.1, b.radius * 1.75, with_alpha(HOLE_RIM, 0.22 * fade))
	case .rail, .turn, .void:
	case .flipper:
		tip := flipper_tip(s, b)
		aura(r, v, b.a, tip, b.radius, charge_light(b.charge), fade)
	case .wall, .pole, .gate:
		if b.charge == .neutral do return
		a, e := ends(b)
		aura(r, v, a, e, b.radius, charge_light(b.charge), glow_strength(s, b) * fade)
	}
}

ends :: proc(b: world.Body) -> (a, e: Vec2) {
	switch b.kind {
	case .wall, .gate, .rail, .flipper, .turn, .void: return b.a, b.b
	case .pole, .hole: return b.at, b.at
	}
	return
}

draw_body :: proc(s: ^State, r: ^sdl.Renderer, v: View, b: world.Body, fade: f32) {
	t := f32(s.time)
	col := charge_color(b.charge)
	switch b.kind {
	case .wall:
		// Square ends and a thin profile: something hard you bounce off.
		box(r, v, b.a, b.b, b.radius, with_alpha(col, fade))
		if b.charge != .neutral {
			box(r, v, b.a, b.b, b.radius * 0.35, with_alpha(charge_light(b.charge), 0.8 * fade))
		}
	case .pole:
		disc(r, v, b.at, b.radius, with_alpha(col, fade))
		disc(r, v, b.at, b.radius * 0.55, with_alpha(charge_light(b.charge), 0.7 * fade))
	case .gate:
		// Thicker than a wall, with a bright core between round posts as
		// wide as the gate itself.
		dim: f32 = b.role == .entry ? 0.6 : 1
		pulse: f32 = b.role == .exit ? 0.8 + 0.2 * math.sin(t * 3.2) : 0.6
		capsule(r, v, b.a, b.b, b.radius, with_alpha(col, dim * fade))
		d := b.b - b.a
		l := math.sqrt(d.x * d.x + d.y * d.y)
		inset := l > 1e-5 ? d / l * (b.radius * 1.6) : Vec2{}
		capsule(r, v, b.a + inset, b.b - inset, b.radius * 0.4, with_alpha(charge_light(b.charge), pulse * dim * fade))
		disc(r, v, b.a, b.radius, with_alpha(col, dim * fade))
		disc(r, v, b.b, b.radius, with_alpha(col, dim * fade))
	case .hole:
		draw_hole(s, r, v, b, fade)
	case .rail:
		draw_rail(s, r, v, b, fade)
	case .flipper:
		draw_flipper(s, r, v, b, fade)
	case .turn:
		draw_turn(s, r, v, b, fade)
	case .void: // drawn with the edges
	}
}

FLIPPER_SWING    :: 0.45 // radians the flipper swings up when it fires
FLIPPER_SWING_UP :: 0.05 // seconds to swing up
FLIPPER_SWING_DN :: 0.30 // and to fall back

// Where a flipper's tip is drawn: at rest, or swung up just after a flip
// to its colour fired it. The swing is drawn only; physically the kick
// happens at the moment of the flip (world.flip).
flipper_tip :: proc(s: ^State, b: world.Body) -> Vec2 {
	k: f32 = 0
	since := f32(s.time - s.last_flip)
	if s.sim.charge == b.charge && s.last_flip > 0 && s.phase == .Playing {
		if since < FLIPPER_SWING_UP {
			k = since / FLIPPER_SWING_UP
		} else {
			k = 1 - ease((since - FLIPPER_SWING_UP) / FLIPPER_SWING_DN)
		}
	}
	d := b.b - b.a
	if k <= 0 do return b.b
	// Swing whichever way lifts the tip (toward -y, "up" in the Domain).
	ang := FLIPPER_SWING * k
	c, sn := math.cos(ang), math.sin(ang)
	cw := Vec2{d.x * c - d.y * sn, d.x * sn + d.y * c}
	ccw := Vec2{d.x * c + d.y * sn, -d.x * sn + d.y * c}
	return b.a + (cw.y < ccw.y ? cw : ccw)
}

// A flipper: a tapered lip, thick at its hinge pin and thin at the tip,
// in its charge's colour with a light core.
draw_flipper :: proc(s: ^State, r: ^sdl.Renderer, v: View, b: world.Body, fade: f32) {
	col := charge_color(b.charge)
	tip := flipper_tip(s, b)
	d := tip - b.a
	l := math.sqrt(d.x * d.x + d.y * d.y)
	if l < 1e-5 do return
	dir := d / l
	n := Vec2{-dir.y, dir.x}
	wide := b.radius * 2.4
	thin := b.radius * 1.1
	body := [4]Vec2{b.a + n * wide, tip + n * thin, tip - n * thin, b.a - n * wide}
	fill(r, v, body[:], with_alpha(col, fade))
	disc(r, v, b.a, wide, with_alpha(col, fade))
	disc(r, v, tip, thin, with_alpha(col, fade))
	core := [4]Vec2{b.a + n * wide * 0.35, tip + n * thin * 0.3, tip - n * thin * 0.3, b.a - n * wide * 0.35}
	fill(r, v, core[:], with_alpha(charge_light(b.charge), 0.75 * fade))
	// the hinge pin
	disc(r, v, b.a, wide * 0.45, with_alpha(NEUTRAL, 0.9 * fade))
}

TURN_DASH :: 0.5 // world units per dash and gap

// A turn line: a faint dashed line that drifts and breathes, gone once
// you've crossed it.
draw_turn :: proc(s: ^State, r: ^sdl.Renderer, v: View, b: world.Body, fade: f32) {
	d := b.b - b.a
	l := math.sqrt(d.x * d.x + d.y * d.y)
	if l < 1e-5 do return
	dir := d / l
	t := f32(s.time)
	a := (0.28 + 0.1 * math.sin(t * 2.4)) * fade
	shift := math.mod(t * 0.6, TURN_DASH * 2)
	for x := -TURN_DASH * 2 + shift; x < l; x += TURN_DASH * 2 {
		x0, x1 := max(x, 0), min(x + TURN_DASH, l)
		if x1 <= x0 do continue
		box(r, v, b.a + dir * x0, b.a + dir * x1, 0.035, with_alpha(NEUTRAL, a))
	}
}

// A rectangle around segment a-b, `half` each side, ending flush at a and b.
strip :: proc(r: ^sdl.Renderer, v: View, a, b: Vec2, half: f32, col: Color) {
	d := b - a
	l := math.sqrt(d.x * d.x + d.y * d.y)
	if l < 1e-5 do return
	n := Vec2{-d.y, d.x} / l * half
	pts := [4]Vec2{a + n, b + n, b - n, a - n}
	fill(r, v, pts[:], col)
}

RAIL_SPACING :: 0.9  // world units between chevrons
RAIL_FLOW    :: 2.4  // chevrons drift this fast (units/s) in the lane you're in
RAIL_IDLE    :: 0.45 // and this fast in the other lane

// A rail is two lanes of chevrons: orange ones pointing the way it fires
// positive things, blue ones the way it fires negative things. They drift in
// the direction they point. The lane in the orb's current colour is bright,
// so the arrows you see are where the rail will send you, and a tap visibly
// turns them round.
draw_rail :: proc(s: ^State, r: ^sdl.Renderer, v: View, b: world.Body, fade: f32) {
	d := b.b - b.a
	l := math.sqrt(d.x * d.x + d.y * d.y)
	if l < 1e-5 do return
	dir := d / l
	perp := Vec2{-dir.y, dir.x}
	t := f32(s.time)
	size := min(b.radius * 0.42, 0.42)
	other: world.Charge = b.charge == .pos ? .neg : .pos
	lanes := [2]world.Charge{b.charge, other}
	for lane, i in lanes {
		forward: f32 = lane == b.charge ? 1 : -1 // along a->b or back
		offset := perp * (b.radius * 0.5 * (i == 0 ? -1 : 1))
		mine := lane == s.sim.charge
		alpha: f32 = mine ? 0.9 : 0.16
		flow: f32 = mine ? RAIL_FLOW : RAIL_IDLE
		shift := math.mod(t * flow, RAIL_SPACING)
		count := int(l / RAIL_SPACING) + 2
		for k in -1 ..< count {
			// distance along the lane's own direction, then back to a->b
			x := f32(k) * RAIL_SPACING + shift
			along := forward > 0 ? x : l - x
			// fade in and out at the rail's ends so the scroll has no pop
			edge := min(along, l - along)
			if edge < size do continue
			k_edge := clamp((edge - size) / RAIL_SPACING, 0, 1)
			col := with_alpha(charge_light(lane), alpha * k_edge * fade)
			c := b.a + dir * along + offset
			fwd := dir * forward
			tip := c + fwd * size * 0.5
			box(r, v, tip, c - fwd * size * 0.5 + perp * size, 0.045, col)
			box(r, v, tip, c - fwd * size * 0.5 - perp * size, 0.045, col)
		}
	}
}

// The pop where the orb hit something solid: a white flash and a fast ring.
draw_pops :: proc(s: ^State, r: ^sdl.Renderer, v: View) {
	since := f32(s.time - s.pop_time)
	if since >= POP_TIME || s.pop_time <= 0 do return
	k := since / POP_TIME
	a := s.pop_strength * (1 - k)
	disc(r, v, s.pop_at, 0.1 + 0.12 * s.pop_strength * (1 - k), with_alpha(NEUTRAL, 0.9 * a))
	r0 := 0.15 + 0.75 * ease_out(k) * (0.5 + 0.5 * s.pop_strength)
	ring(r, v, s.pop_at, r0, r0 + 0.08, with_alpha(NEUTRAL, 0.85 * a))
}

HOLE_SPECKS :: 22

draw_hole :: proc(s: ^State, r: ^sdl.Renderer, v: View, b: world.Body, fade: f32) {
	t := f32(s.time)
	// Specks spiralling in: they show the pull, and that it's the same pull
	// whatever your charge.
	for i in 0 ..< HOLE_SPECKS {
		seed := f32(i) * 0.618
		life := math.mod(seed + t * 0.22, 1) // 0 = outer edge, 1 = swallowed
		rad := b.radius * (1.1 + 2.6 * (1 - life) * (1 - life))
		ang := seed * math.TAU * 3 + t * (0.6 + 1.4 / (rad / b.radius))
		p := b.at + Vec2{math.cos(ang), math.sin(ang)} * rad
		a := 0.45 * math.sin(life * math.PI) * fade
		disc(r, v, p, 0.06, with_alpha(HOLE_RIM, a))
	}
	disc(r, v, b.at, b.radius, Color{0, 0, 0, fade})
	inner := capsule_outline(b.at, b.at, b.radius * 0.96)
	outer := capsule_outline(b.at, b.at, b.radius * 1.22)
	band(r, v, inner[:], outer[:], with_alpha(HOLE_RIM, 0.8 * fade), with_alpha(HOLE_RIM, 0))
}

draw_trail :: proc(s: ^State, r: ^sdl.Renderer, v: View, fade: f32) {
	if s.phase == .Entering do return
	for i in 0 ..< s.trail_len {
		idx := (s.trail_head - 1 - i + TRAIL_LEN) % TRAIL_LEN
		sm := s.trail[idx]
		k := 1 - f32(i + 1) / f32(TRAIL_LEN + 1)
		disc(r, v, sm.pos, world.ORB_RADIUS * (0.25 + 0.55 * k), with_alpha(charge_color(sm.charge), 0.35 * k * k * fade))
	}
}

// Where the orb is drawn, how big (1 = its real size) and how opaque: its
// real position in play, animated by the flow otherwise.
orb_pose :: proc(s: ^State) -> (pos: Vec2, size, alpha: f32) {
	pos = s.sim.pos
	size = 1
	alpha = 1
	switch s.phase {
	case .Entering:
		k := s.phase_time / (s.turning ? TURN_TIME : ENTER_TIME)
		size = 0.4 + 0.6 * ease_out(k)
		alpha = ease(k * 1.5)
	case .Playing:
	case .Exiting:
		k := ease(s.phase_time / (EXIT_TIME * 0.6))
		pos = math.lerp(s.death_pos, s.exit_point, k)
		size = 1 - 0.8 * k
		alpha = 1 - ease((s.phase_time - EXIT_TIME * 0.5) / (EXIT_TIME * 0.5))
	case .Dying:
		if s.stuck.fizzled {
			// Stuck: the orb flickers, shrinks and goes out where it sat.
			k := ease(s.phase_time / (DIE_TIME * 0.7))
			flicker: f32 = math.sin(s.phase_time * 60) > 0 ? 1 : 0.45
			size = 1 - 0.9 * k
			alpha = (1 - k) * flicker
			break
		}
		if s.fell_out {
			// Off an open edge: the orb carries on out, shrinking and fading.
			k := ease(s.phase_time / (DIE_TIME * 0.7))
			pos = s.death_pos + s.death_vel * (s.phase_time * (1 - 0.5 * k))
			size = 1 - 0.85 * k
			alpha = 1 - k
			break
		}
		// Spiral in.
		k := ease(s.phase_time / (DIE_TIME * 0.7))
		d := s.death_pos - s.hole_point
		ang := k * math.PI * 1.5
		c, sn := math.cos(ang), math.sin(ang)
		rot := Vec2{d.x * c - d.y * sn, d.x * sn + d.y * c}
		pos = s.hole_point + rot * (1 - k)
		size = 1 - 0.9 * k
		alpha = 1 - k * 0.6
	}
	return
}

draw_orb :: proc(s: ^State, r: ^sdl.Renderer, v: View) {
	pos, size, alpha := orb_pose(s)
	if alpha <= 0.01 do return

	charge := s.sim.charge
	col := charge_color(charge)
	rad := world.ORB_RADIUS * size

	// Flip feedback: a quick pop and a ring in the new colour.
	since := f32(s.time - s.last_flip)
	if since < 0.35 && s.phase == .Playing {
		k := since / 0.35
		rad *= 1 + 0.25 * (1 - k) * (1 - k)
		ring(r, v, pos, world.ORB_RADIUS * (1 + 2.5 * k), world.ORB_RADIUS * (1.12 + 2.5 * k), with_alpha(charge_light(charge), 0.8 * (1 - k)))
	}

	// Stuck warning (stuck.odin): each pulse swells the orb and sends out a
	// white ring.
	if k := stuck_pulse(s); k >= 0 {
		rad *= 1 + 0.3 * math.sin(k * math.PI)
		ring(r, v, pos, world.ORB_RADIUS * (1 + 3.5 * k), world.ORB_RADIUS * (1.15 + 3.5 * k), with_alpha(NEUTRAL, 0.9 * (1 - k)))
	}

	// Impact squash: a brief swell on a hard hit.
	since_pop := f32(s.time - s.pop_time)
	if since_pop < POP_TIME * 0.6 && s.phase == .Playing {
		k := since_pop / (POP_TIME * 0.6)
		rad *= 1 + 0.18 * s.pop_strength * (1 - k) * (1 - k)
	}

	aura(r, v, pos, pos, rad, charge_light(charge), 1.1 * alpha)
	disc(r, v, pos, rad, with_alpha(col, alpha))
	disc(r, v, pos, rad * 0.55, with_alpha(charge_light(charge), 0.9 * alpha))
}

// ---------------------------------------------------------------------------
// Lives: a row of small pips in the orb's current colour (they flip with
// it), centred in the gap between the Domain and the top (or bottom, if that gap is wider) of the safe area. They are
// drawn in screen space, but they're dots, so they read the same with the
// phone turned. A full pip is a life left; a faint ring is one used. The pip
// you're losing flares and drains while the orb spirals into the hole, and
// after a Level (re)starts the row refills one pip at a time.

LIFE_ALPHA :: 0.8

draw_lives :: proc(s: ^State, r: ^sdl.Renderer) {
	lives := s.settings.lives
	if lives <= 0 do return
	px := View{scale = 1} // draw in pixels
	sx, sy, sw, sh := s.safe[0], s.safe[1], s.safe[2], s.safe[3]
	if sw <= 0 || sh <= 0 do return

	// Where the Domain will sit once any turn is done.
	tv := target_view(s, s.sim.region)
	top, bottom: f32 = 1e9, -1e9
	for p in rect_corners(s.sim.region) {
		q := to_screen(tv, p)
		top, bottom = min(top, q.y), max(bottom, q.y)
	}
	gap_top, gap_bottom := top - sy, sy + sh - bottom
	gap := max(gap_top, gap_bottom)
	y := gap_top >= gap_bottom ? sy + gap_top / 2 : bottom + gap_bottom / 2
	rad := clamp(gap * 0.26, 3, max(tv.scale * 0.16, 3))
	step := rad * 3.4
	x0 := sx + sw / 2 - step * f32(lives - 1) / 2

	// The pips take the orb's colour, so they flip with it.
	col := charge_color(s.sim.charge)
	since_refill := f32(s.time - s.refill_time)
	for i in 0 ..< lives {
		p := Vec2{x0 + step * f32(i), y}
		ring(r, px, p, rad * 0.78, rad, with_alpha(col, 0.3))

		full: f32 = 0
		swell: f32 = 1
		if i < s.lives {
			// Refill: each pip pops in after the one before it.
			k := (since_refill - REFILL_STEP * f32(i)) / 0.25
			full = ease_out(k)
			swell = 1 + 0.5 * math.sin(clamp(k, 0, 1) * math.PI)
			if s.phase == .Dying && i == s.lives - 1 {
				// The life being lost: a bright flare, then it drains away.
				d := s.phase_time / DIE_TIME
				swell = 1 + 0.6 * math.sin(clamp(d * 2, 0, 1) * math.PI)
				full *= 1 - ease((d - 0.3) / 0.7)
			}
		}
		if full <= 0.01 do continue
		halo(r, px, p, p, rad * swell, rad * swell * 1.9, with_alpha(col, 0.35 * full))
		disc(r, px, p, rad * swell * (0.4 + 0.6 * full), with_alpha(col, LIFE_ALPHA * full))
	}
}

// ---------------------------------------------------------------------------
// Screen helpers (copied from Sinefield).

// The safe area in pixels: the part of the screen not under the notch,
// Dynamic Island, rounded corners, or home indicator.
safe_area :: proc(r: ^sdl.Renderer, fw, fh: f32) -> (x, y, w, h: f32) {
	x, y, w, h = 0, 0, fw, fh
	win := sdl.GetRenderWindow(r)
	if win == nil do return
	ww, wh: c.int
	rect: sdl.Rect
	if !sdl.GetWindowSize(win, &ww, &wh) || ww <= 0 || wh <= 0 do return
	if !sdl.GetWindowSafeArea(win, &rect) do return
	if rect.w <= 0 || rect.h <= 0 do return
	// The safe area is in window points; the renderer draws in pixels.
	sx, sy := fw / f32(ww), fh / f32(wh)
	return f32(rect.x) * sx, f32(rect.y) * sy, f32(rect.w) * sx, f32(rect.h) * sy
}

// Debug builds only: which Domain, and how many tries. Not part of the game.
draw_dev_label :: proc(s: ^State, r: ^sdl.Renderer, f: ^world.Domain) {
	scale := max(math.round(min(s.screen.x, s.screen.y) * 0.022 / sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE), 1)
	str := fmt.ctprintf("%s  try %d  lives %d%s", f.id, s.attempts + 1, s.lives, s.phone_mode ? "  phone" : "")
	sdl.SetRenderScale(r, scale, scale)
	sdl.SetRenderDrawColorFloat(r, 1, 1, 1, 0.35)
	sdl.RenderDebugText(r, (s.safe[0] + 8) / scale, (s.safe[1] + 8) / scale, str)
	sdl.SetRenderScale(r, 1, 1)
}
