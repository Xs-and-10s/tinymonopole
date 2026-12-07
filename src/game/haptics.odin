/*
Haptics: a tap in the hand on bounces and flipper kicks, as hard as the hit.
The game only asks for them (like sounds, a queue drained once a frame); the
app hands them to the platform (src/haptics.odin: Core Haptics on iOS,
nothing on desktop).

Each one is a Core Haptics "transient": one short click with an intensity
(how hard, 0..1) and a sharpness (0 a dull thud, 1 a crisp tick). Walls are
crisp, charged things softer, kicks firm. Like the rest of the juice they
never touch the simulation, so tap timing is untouched.

Near a black hole there's also a faint, low rumble (Mark, 2026-12-07): a
continuous buzz, not a click, that follows the audio rush (closeness times
speed), squared again by closeness so only close passes such as 1.2's
slingshot are felt. At full it stays below the lightest bounce tap.

Deaths have their own (see haptic_swallowed below): a building rumble and
a thump into a black hole, a sharp drop off an open edge, and a long fading
rumble when you lose your last life.

Knobs (playtest.json5): `haptics` on or off, `haptic_strength` 0 to 2
(1 is the tuned amount; intensity tops out at 1 either way; deaths
included), and `rumble_strength` 0 to 2 for the near-a-black-hole rumble
on its own.
*/
package game

Haptic :: struct {
	intensity: f32, // 0..1, after haptic_strength
	sharpness: f32, // 0..1
}

// Rolling along a wall makes a stream of small impacts; at most one bounce
// buzz per this many seconds keeps it from turning into a hum. Kicks always
// get theirs.
HAPTIC_BOUNCE_GAP :: 0.05

haptic :: proc(s: ^State, intensity, sharpness: f32) {
	if !s.settings.haptics || s.settings.haptic_strength <= 0 do return
	if s.haptic_count >= len(s.haptics) do return
	s.haptics[s.haptic_count] = {
		intensity = clamp(intensity * s.settings.haptic_strength, 0, 1),
		sharpness = clamp(sharpness, 0, 1),
	}
	s.haptic_count += 1
}

// A bounce, as loud as its sound (`loud` 0..1 from bounce_sound).
haptic_bounce :: proc(s: ^State, loud: f32, charged: bool) {
	if s.time - s.last_bounce_haptic < HAPTIC_BOUNCE_GAP do return
	s.last_bounce_haptic = s.time
	if charged {
		haptic(s, 0.37 + 0.6 * loud, 0.35) // a softer boing
	} else {
		haptic(s, 0.25 + 0.72 * loud, 0.8) // a crisp tick
	}
}

// A flipper's kick, harder nearer the tip (`reach` 0..1).
haptic_kick :: proc(s: ^State, reach: f32) {
	haptic(s, 0.75 + 0.25 * reach, 0.55)
}

// The app takes this frame's haptics (and the queue empties).
take_haptics :: proc(s: ^State) -> []Haptic {
	n := s.haptic_count
	s.haptic_count = 0
	return s.haptics[:n]
}

// The near-a-black-hole rumble: how hard, 0..1, at full closeness and
// speed. The lightest bounce tap is 0.25. (All raised about 22% after
// Mark's first playtest, 2026-12-07.)
RUMBLE_HAPTIC_MAX :: 0.2
// Below this much of the signal there's no rumble at all.
RUMBLE_HAPTIC_FLOOR :: 0.12
RUMBLE_SHARPNESS :: 0.1 // low and soft; every continuous rumble uses it

// Deaths (Mark, 2026-12-07). Into a black hole: a rumble that builds as the
// orb spirals in, ending in a hard, dull thump when it's swallowed. Off an
// open edge: one sharp hit, then nothing (a drop, not a pull). Losing your
// last life: after that, the longest and heaviest, a low rumble that fades
// as the screen goes dark. All under haptic_strength.
SPIRAL_RUMBLE_FROM :: 0.25
SPIRAL_RUMBLE_TO   :: 0.6
GAME_OVER_RUMBLE   :: 0.75 // at its start
GAME_OVER_TIME     :: 1.4  // seconds to fade out
GAME_OVER_AFTER_DROP :: 0.12 // seconds after a fall's hit that it starts

// Swallowed: the thump (on the hit-stop and the sound's thump).
haptic_swallowed :: proc(s: ^State) {
	haptic(s, 1, 0.3)
	if s.lost_life do s.game_over_at = s.time
}

// Off an open edge.
haptic_drop :: proc(s: ^State) {
	haptic(s, 0.95, 0.75)
	if s.lost_life do s.game_over_at = s.time + GAME_OVER_AFTER_DROP
}

// Stuck for good: a soft, dull thud as the orb fizzles out.
haptic_fizzle :: proc(s: ^State) {
	haptic(s, 0.7, 0.2)
	if s.lost_life do s.game_over_at = s.time + GAME_OVER_AFTER_DROP
}

// The continuous rumble this frame, 0..1 (0 off): the death rumbles, else
// the one near a black hole. The app sends it every frame.
haptic_rumble :: proc(s: ^State) -> f32 {
	if !s.settings.haptics do return 0
	level: f32 = 0
	hs := s.settings.haptic_strength

	// The spiral into a hole, until it's swallowed.
	if s.phase == .Dying && !s.fell_out && !s.stuck.fizzled && !s.collapsed {
		k := clamp(s.phase_time / (DIE_TIME * 0.7), 0, 1)
		level = max(level, (SPIRAL_RUMBLE_FROM + (SPIRAL_RUMBLE_TO - SPIRAL_RUMBLE_FROM) * k * k) * hs)
	}
	// Game over.
	if s.game_over_at > 0 && s.time >= s.game_over_at {
		k := f32(s.time - s.game_over_at) / GAME_OVER_TIME
		if k < 1 {
			level = max(level, GAME_OVER_RUMBLE * (1 - k) * (1 - k) * hs)
		} else {
			s.game_over_at = 0
		}
	}
	if level > 0 do return clamp(level, 0, 1)

	// Passing close by a black hole.
	if s.settings.rumble_strength <= 0 do return 0
	src := layer_source(s)
	if !src.playing do return 0
	k := src.rush * src.rumble // closeness twice, speed once
	if k < RUMBLE_HAPTIC_FLOOR do return 0
	k = (k - RUMBLE_HAPTIC_FLOOR) / (1 - RUMBLE_HAPTIC_FLOOR)
	return clamp(k * RUMBLE_HAPTIC_MAX * s.settings.rumble_strength, 0, 1)
}
