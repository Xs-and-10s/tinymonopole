/*
The simulation: Domains as data, and the force model that moves the orb.

This package knows nothing about SDL, windows, or drawing, so the headless
tests (tests/domains) and tools can run it without a display. The `game`
package owns time, input and rendering and calls `step` at a fixed rate.

Coordinates are world units with y pointing down, the same way round as the
screen. A Domain's short side is about 10 units. See docs/design.md for the
force model in prose and docs/levels.md for the file format.
*/
package world

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:math/linalg"

Vec2 :: [2]f32

// Names are lower case because they are what Domain files say.
Charge :: enum u8 {
	neutral,
	pos,
	neg,
}

Kind :: enum u8 {
	wall, // a segment with thickness; neutral or charged
	pole, // a charged (or neutral) disc
	gate, // a charged segment; exit gates end the Domain
	hole, // a black hole: pulls whatever your charge; touching the core ends the attempt
	rail, // a corridor that fires one charge from a to b and the other from b to a; not solid
}

Role :: enum u8 {
	exit,  // default: pass through it while opposite in charge
	entry, // where you came in; behaves as a charged wall
}

Orientation :: enum u8 {
	landscape,
	portrait,
}

Body :: struct {
	kind:     Kind,
	charge:   Charge,
	role:     Role,   // gates only
	a, b:     Vec2,   // walls and gates: the segment's ends
	at:       Vec2,   // poles and holes: the centre
	radius:   f32,    // disc radius, half the thickness of a segment, or half a rail's width; 0 = default
	strength: f32,    // peak acceleration (charges), mass (holes), or a rail's push; 0 = default
	range:    f32,    // reach of the force, from the body's surface; 0 = default
	next:     string, // exit gates: the Domain it leads to ("" = end of the Level)
}

Start :: struct {
	at:     Vec2,
	charge: Charge, // pos or neg; the orb is never neutral
}

Domain :: struct {
	id:          string,
	orientation: Orientation,
	size:        Vec2,
	start:       Start,
	bodies:      []Body,
	// Tap times in seconds from the start of the Domain that solve it. Not
	// used by the game; tests/domains plays them to prove the Domain works.
	solution:    []f32,
	// Optional, for Domains whose last tap is timed: the last tap of the
	// solution works anywhere from window[0] to window[1] seconds after the
	// tap before it. The tests check both ends and the middle.
	window:      [2]f32,
}

// ---------------------------------------------------------------------------
// Tuning. Everything here is "feel", not physics; see docs/design.md.

ORB_RADIUS :: 0.35

// Defaults per kind, used where a Domain file leaves the value out.
DEFAULT_RADIUS   := [Kind]f32{.wall = 0.08, .pole = 0.5, .gate = 0.2, .hole = 0.65, .rail = 0.6}
DEFAULT_STRENGTH := [Kind]f32{.wall = 30, .pole = 40, .gate = 40, .hole = 140, .rail = 22}
DEFAULT_RANGE    := [Kind]f32{.wall = 3, .pole = 5, .gate = 6, .hole = 9, .rail = 0} // rails act only inside

DRAG           :: 0.25 // velocity lost per second, as a fraction (air feel)
MAX_SPEED      :: 22.0 // units per second; keeps collisions honest and motion readable
HOLE_SOFTENING :: 0.8  // keeps black-hole pull finite near the core
FRICTION       :: 0.9  // contact friction; holds you on a wall that attracts you
BOUNCE_NEUTRAL :: 0.8  // restitution off neutral things: hard, a crisp pop
BOUNCE_CHARGED :: 0.3  // restitution off charged things
BOUNCE_MIN     :: 0.6  // slower impacts than this don't bounce (no jitter at rest)
CONTACT_SKIN   :: 0.01 // within this of a surface counts as resting on it
RELEASE_KICK   :: 6.0  // units/s: flipping against something that now repels pops you off it
EXIT_SLOP      :: 0.06 // how close to an exit gate counts as through it

STEP :: f32(1.0 / 120.0) // the game always steps at this rate

// ---------------------------------------------------------------------------
// Loading.

// Parses a Domain file (JSON5) and fills in defaults. Strings and slices are
// allocated with `allocator`; free them by freeing the allocator (the game
// uses an arena per load).
parse_domain :: proc(data: []byte, allocator := context.allocator) -> (f: Domain, err: string) {
	if uerr := json.unmarshal(data, &f, .JSON5, allocator); uerr != nil {
		return {}, fmt.tprintf("%v", uerr)
	}
	apply_defaults(&f)
	if msg := validate(&f); msg != "" do return {}, msg
	return f, ""
}

apply_defaults :: proc(f: ^Domain) {
	for &b in f.bodies {
		if b.radius == 0 do b.radius = DEFAULT_RADIUS[b.kind]
		if b.strength == 0 do b.strength = DEFAULT_STRENGTH[b.kind]
		if b.range == 0 do b.range = DEFAULT_RANGE[b.kind]
		// A rail's charge names what it fires from a to b; it is never neutral.
		if b.kind == .rail && b.charge == .neutral do b.charge = .pos
	}
}

validate :: proc(f: ^Domain) -> string {
	if f.id == "" do return "missing id"
	if f.size.x <= 0 || f.size.y <= 0 do return "size must be positive"
	if (f.orientation == .landscape) != (f.size.x >= f.size.y) {
		return fmt.tprintf("%s: orientation is %v but size is %v", f.id, f.orientation, f.size)
	}
	if f.start.charge == .neutral do return fmt.tprintf("%s: the orb starts neutral; use pos or neg", f.id)
	exits := 0
	for b in f.bodies {
		if b.kind == .gate && b.role == .exit {
			exits += 1
			if b.charge == .neutral do return fmt.tprintf("%s: an exit gate must be charged", f.id)
		}
	}
	if exits == 0 do return fmt.tprintf("%s: no exit gate", f.id)
	return ""
}

// ---------------------------------------------------------------------------
// Simulation.

Event :: enum {
	None,
	Exit,     // passed through an exit gate (Sim.gate says which)
	Consumed, // fell into a black hole (Sim.gate says which body)
}

Sim :: struct {
	domain:  ^Domain,
	pos:     Vec2,
	vel:     Vec2,
	charge:  Charge,
	time:    f32,
	gate:    int,  // body index for the last Event
	touching: bool, // in contact with something last step
	// The hardest impact of the last step (normal speed into the surface,
	// before the bounce) and where it happened, for the "pop" effect.
	impact:    f32,
	impact_at: Vec2,
}

sim_start :: proc(s: ^Sim, f: ^Domain) {
	s^ = {
		domain = f,
		pos    = f.start.at,
		charge = f.start.charge,
		gate   = -1,
	}
}

// Flips the orb's charge. Anything charged the orb is resting on that now
// repels it gives it a kick straight off its surface, so a launch from rest
// starts at speed instead of easing out of the contact: let go of a bubble
// under water and it doesn't creep up, it shoots.
flip :: proc(s: ^Sim) {
	s.charge = s.charge == .pos ? .neg : .pos
	q := sign(s.charge)
	for b in s.domain.bodies {
		if !solid(b) || b.charge == .neutral || q * sign(b.charge) <= 0 do continue
		dist, n := surface(b, s.pos)
		if dist - ORB_RADIUS > CONTACT_SKIN do continue
		vn := linalg.dot(s.vel, n)
		if vn < RELEASE_KICK do s.vel += n * (RELEASE_KICK - max(vn, 0))
	}
}

sign :: proc(c: Charge) -> f32 {
	switch c {
	case .pos: return 1
	case .neg: return -1
	case .neutral:
	}
	return 0
}

closest_on_segment :: proc(p, a, b: Vec2) -> Vec2 {
	ab := b - a
	len2 := linalg.dot(ab, ab)
	if len2 < 1e-8 do return a
	t := clamp(linalg.dot(p - a, ab) / len2, 0, 1)
	return a + ab * t
}

// Distance from p to the body's surface, and the unit normal pointing from
// the body toward p.
surface :: proc(b: Body, p: Vec2) -> (dist: f32, n: Vec2) {
	q: Vec2
	switch b.kind {
	case .wall, .gate, .rail: q = closest_on_segment(p, b.a, b.b)
	case .pole, .hole: q = b.at
	}
	d := p - q
	l := linalg.length(d)
	if l < 1e-6 do return -b.radius, {0, -1}
	return l - b.radius, d / l
}

solid :: proc(b: Body) -> bool {
	return b.kind != .hole && b.kind != .rail
}

// A rail's push on charge c at p: a constant acceleration along the rail
// while the orb's centre is inside it (between its ends, within `radius` of
// its centre line), zero outside. Things of the rail's charge go from a to b,
// the opposite charge from b to a, so flipping reverses it. It is constant,
// not fading, so the whole length of the rail adds speed: a railgun.
rail_push :: proc(b: Body, p: Vec2, c: Charge) -> Vec2 {
	ab := b.b - b.a
	l := linalg.length(ab)
	if l < 1e-5 do return {}
	dir := ab / l
	rel := p - b.a
	along := linalg.dot(rel, dir)
	if along < 0 || along > l do return {}
	across := rel.x * dir.y - rel.y * dir.x
	if abs(across) > b.radius do return {}
	return dir * (b.strength * sign(c) * sign(b.charge))
}

// The orb's acceleration at p with charge c. Charged bodies push or pull
// along the line from their nearest surface point, with a smooth falloff
// that reaches zero at `range` (measured from the orb's edge). Black holes
// pull toward their centre with softened inverse-square gravity, faded out
// toward their range so every force has a visible edge.
accel :: proc(f: ^Domain, p: Vec2, c: Charge) -> Vec2 {
	a: Vec2
	q := sign(c)
	for b in f.bodies {
		if b.kind == .hole {
			d := b.at - p
			r := linalg.length(d)
			if r < 1e-4 || r > b.range do continue
			fade := 1 - smoothstep(b.range * 0.6, b.range, r)
			a += d / r * (b.strength / (r * r + HOLE_SOFTENING * HOLE_SOFTENING)) * fade
			continue
		}
		if b.kind == .rail {
			a += rail_push(b, p, c)
			continue
		}
		if b.charge == .neutral do continue
		dist, n := surface(b, p)
		gap := max(dist - ORB_RADIUS, 0)
		if gap >= b.range do continue
		x := 1 - gap / b.range
		// like charges (q * sign > 0) push along n, away from the body
		a += n * (b.strength * x * x * q * sign(b.charge))
	}
	return a
}

smoothstep :: proc(e0, e1, x: f32) -> f32 {
	t := clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
}

// The Domain's edges are solid neutral walls. Returns penetration and normal
// for the edge the orb is most inside, if any.
@(private)
edge_contact :: proc(f: ^Domain, p: Vec2, edge: int) -> (dist: f32, n: Vec2) {
	switch edge {
	case 0: return p.x, {1, 0}
	case 1: return f.size.x - p.x, {-1, 0}
	case 2: return p.y, {0, 1}
	}
	return f.size.y - p.y, {0, -1}
}

// Contact response, in two halves.
//
// `contact_velocity` runs before the orb moves, for every surface it is
// already resting on: it removes velocity into the surface and applies
// friction that scales with how hard forces press the orb in. Doing this
// before the move is what makes friction static: an orb held on a gate stays
// exactly where it is, however long you wait. (Applying it after the move,
// as before, let a sideways pull creep the orb along a millimetre a step.)
//
// `resolve` runs after the move: it pushes the orb out of anything it has
// sunk into and bounces it off new impacts.
@(private)
contact_velocity :: proc(s: ^Sim, dist: f32, n: Vec2, acc: Vec2) -> bool {
	if dist - ORB_RADIUS > CONTACT_SKIN do return false
	press := -linalg.dot(acc, n) // > 0 when forces push into the surface
	if press <= 0 do return false
	vn := linalg.dot(s.vel, n)
	if vn < 0 && vn > -BOUNCE_MIN do s.vel -= n * vn
	vt := s.vel - n * linalg.dot(s.vel, n)
	speed := linalg.length(vt)
	if speed > 1e-6 {
		drop := min(FRICTION * press * STEP, speed)
		s.vel -= vt / speed * drop
	}
	return true
}

@(private)
resolve :: proc(s: ^Sim, dist: f32, n: Vec2, bounce: f32) -> bool {
	pen := ORB_RADIUS - dist
	if pen <= 0 do return false
	s.pos += n * pen
	vn := linalg.dot(s.vel, n)
	if vn < 0 {
		if -vn > s.impact {
			s.impact = -vn
			s.impact_at = s.pos - n * ORB_RADIUS
		}
		e := vn < -BOUNCE_MIN ? bounce : 0
		s.vel -= n * vn * (1 + e)
	}
	return true
}

// Advances one fixed STEP.
step :: proc(s: ^Sim) -> Event {
	f := s.domain
	acc := accel(f, s.pos, s.charge)
	s.vel += acc * STEP
	s.vel *= 1 - DRAG * STEP
	if sp := linalg.length(s.vel); sp > MAX_SPEED do s.vel *= MAX_SPEED / sp

	s.touching = false
	for b in f.bodies {
		if !solid(b) do continue
		dist, n := surface(b, s.pos)
		if contact_velocity(s, dist, n, acc) do s.touching = true
	}
	for e in 0 ..< 4 {
		dist, n := edge_contact(f, s.pos, e)
		if contact_velocity(s, dist, n, acc) do s.touching = true
	}

	s.pos += s.vel * STEP
	s.time += STEP

	s.impact = 0
	for _ in 0 ..< 2 { // two passes settle corners
		for b in f.bodies {
			if !solid(b) do continue
			dist, n := surface(b, s.pos)
			bounce: f32 = b.charge == .neutral ? BOUNCE_NEUTRAL : BOUNCE_CHARGED
			if resolve(s, dist, n, bounce) do s.touching = true
		}
		for e in 0 ..< 4 {
			dist, n := edge_contact(f, s.pos, e)
			if resolve(s, dist, n, BOUNCE_NEUTRAL) do s.touching = true
		}
	}

	for b, i in f.bodies {
		switch b.kind {
		case .gate:
			if b.role != .exit || sign(b.charge) * sign(s.charge) >= 0 do continue
			dist, _ := surface(b, s.pos)
			if dist - ORB_RADIUS <= EXIT_SLOP {
				s.gate = i
				return .Exit
			}
		case .hole:
			if linalg.length(s.pos - b.at) < b.radius {
				s.gate = i
				return .Consumed
			}
		case .wall, .pole, .rail:
		}
	}
	return .None
}

// Plays a Domain headless with taps at the given times. Used by the tests and
// by tools; the game itself steps in real time.
Outcome :: struct {
	event: Event,
	time:  f32,
	body:  int,
	pos:   Vec2,
}

play :: proc(f: ^Domain, taps: []f32, max_seconds: f32 = 12, trace: ^[dynamic]Vec2 = nil) -> Outcome {
	s: Sim
	sim_start(&s, f)
	next_tap := 0
	steps := int(math.ceil(max_seconds / STEP))
	for _ in 0 ..< steps {
		for next_tap < len(taps) && taps[next_tap] <= s.time + STEP * 0.5 {
			flip(&s)
			next_tap += 1
		}
		ev := step(&s)
		if trace != nil do append(trace, s.pos)
		if ev != .None do return {ev, s.time, s.gate, s.pos}
	}
	return {.None, s.time, -1, s.pos}
}
