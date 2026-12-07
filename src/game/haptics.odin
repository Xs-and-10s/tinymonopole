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

Knobs (playtest.json5): `haptics` on or off, `haptic_strength` 0 to 2
(1 is the tuned amount; intensity tops out at 1 either way), and
`rumble_strength` 0 to 2 for the black hole rumble on its own.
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

// The black hole rumble: how hard, 0..1, at full closeness and speed.
// The lightest bounce tap is 0.25. (All raised about 22% after Mark's
// first playtest, 2026-12-07.)
RUMBLE_HAPTIC_MAX :: 0.2
// Below this much of the signal there's no rumble at all.
RUMBLE_HAPTIC_FLOOR :: 0.12
RUMBLE_SHARPNESS :: 0.1 // low and soft

// The rumble this frame, 0..1 (0 off). From the same signal as the audio rush.
haptic_rumble :: proc(s: ^State) -> f32 {
	if !s.settings.haptics || s.settings.rumble_strength <= 0 do return 0
	src := layer_source(s)
	if !src.playing do return 0
	k := src.rush * src.rumble // closeness twice, speed once
	if k < RUMBLE_HAPTIC_FLOOR do return 0
	k = (k - RUMBLE_HAPTIC_FLOOR) / (1 - RUMBLE_HAPTIC_FLOOR)
	return clamp(k * RUMBLE_HAPTIC_MAX * s.settings.rumble_strength, 0, 1)
}
