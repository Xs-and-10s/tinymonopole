/*
Fitting a Domain to the screen.

Each Domain says whether it is landscape or portrait. The phone app is locked
to portrait (ios/project.yml), and a landscape Domain is drawn rotated a
quarter turn inside it: the player turns the phone. Doing the rotation
ourselves, instead of asking iOS to rotate the interface, means:

  - it is instant and identical on iOS, Android and desktop (no OS rotation
    APIs, no window size changes mid-game);
  - the turn between Domains of different orientation is our own animation;
  - input needs no mapping at all, because the only input is "a tap anywhere".

The rule is general: rotate when the Domain's long side doesn't match the
screen's. A desktop window that follows the Domain (the default) never
rotates; phone mode (O key) keeps the window portrait to preview the phone.

Landscape Domains are rotated so the phone is turned counterclockwise (top
of the phone to the left). ROTATE_CLOCKWISE flips that.

The view frames the part of the Domain in play (world.Sim.region), which is
normally the whole Domain. A Domain with a turn line (1.8) changes its region
part way through, and the view swings round to the new one in slow motion.
*/
package game

import "core:math"

import "../world"

ROTATE_CLOCKWISE :: false
FIT_MARGIN       :: 0.95 // fraction of the safe area the Domain may fill

View :: struct {
	angle:  f32,  // radians, applied after scaling
	scale:  f32,  // pixels per world unit
	center: Vec2, // screen pixel the Domain's centre maps to
	focus:  Vec2, // the world point drawn at `center`: the middle of the region
}

target_view :: proc(s: ^State, region: world.Rect) -> View {
	sx, sy, sw, sh := s.safe[0], s.safe[1], s.safe[2], s.safe[3]
	if sw <= 0 || sh <= 0 do return {}
	size := Vec2{region[2], region[3]}
	rotate := (sh > sw) != (world.rect_orientation(region) == .portrait)
	vw, vh := sw, sh
	if rotate do vw, vh = sh, sw
	angle: f32 = 0
	if rotate do angle = ROTATE_CLOCKWISE ? -math.PI / 2 : math.PI / 2
	return {
		angle  = angle,
		scale  = min(vw / size.x, vh / size.y) * FIT_MARGIN,
		center = {sx + sw / 2, sy + sh / 2},
		focus  = {region[0], region[1]} + size / 2,
	}
}

view_differs :: proc(a, b: View) -> bool {
	return abs(a.angle - b.angle) > 0.01 || abs(a.scale - b.scale) > 0.5
}

// `pan` also moves the focus, for a turn within one Domain. Between Domains
// the new one turns about its own middle.
lerp_view :: proc(a, b: View, t: f32, pan := false) -> View {
	return {
		angle  = math.lerp(a.angle, b.angle, t),
		scale  = math.lerp(a.scale, b.scale, t),
		center = math.lerp(a.center, b.center, t),
		focus  = pan ? math.lerp(a.focus, b.focus, t) : b.focus,
	}
}

// The largest scale at which a Domain turned by `angle` fits the safe area.
fit_scale :: proc(s: ^State, size: Vec2, angle: f32) -> f32 {
	c, sn := abs(math.cos(angle)), abs(math.sin(angle))
	bw := size.x * c + size.y * sn
	bh := size.x * sn + size.y * c
	return min(s.safe[2] / bw, s.safe[3] / bh) * FIT_MARGIN
}

// The view to draw this frame: the Domain's own, or partway through a turn.
// Mid-turn the Domain is scaled to fit at every angle, so it never spills
// off the screen while it swings round.
update_view :: proc(s: ^State) {
	region := s.sim.region
	target := target_view(s, region)
	size := Vec2{region[2], region[3]}
	if s.turning && s.phase == .Entering {
		v := lerp_view(s.turn_from, target, ease(s.phase_time / TURN_TIME))
		v.scale = fit_scale(s, size, v.angle)
		s.view = v
	} else if s.mid_turn > 0 {
		// A turn line: swing round to the new region, keeping both the old
		// and the new region on screen all the way.
		v := lerp_view(s.turn_from, target, ease(1 - s.mid_turn / MID_TURN_TIME), true)
		old := Vec2{s.turn_from_region[2], s.turn_from_region[3]}
		v.scale = min(v.scale, fit_scale(s, size, v.angle), fit_scale(s, old, v.angle))
		s.view = v
	} else {
		s.view = target
	}
}

to_screen :: proc(v: View, p: Vec2) -> Vec2 {
	q := (p - v.focus) * v.scale
	c, sn := math.cos(v.angle), math.sin(v.angle)
	return v.center + Vec2{q.x * c - q.y * sn, q.x * sn + q.y * c}
}
