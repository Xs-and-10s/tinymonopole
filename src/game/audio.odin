/*
Procedural audio: every sound is synthesized in code, nothing is loaded from
disk (so no asset licences). Chiptune-ish, to match the pixel look: square,
pulse and triangle waves and noise, through a gentle low-pass.

Two kinds of sound:

	one-shots  short samples made once at startup (make_sounds) and played
	           by voices: the flip blip, a wall tick, a bumper boing, a
	           flipper kick, gate entry, losing a life, the Level fanfare.
	layers     synthesized live from the game's state every chunk: the gate
	           hum (rises as an exit gate pulls you in), the black hole's
	           rumble, and the rail's buzz.

Polarity is in the sound as it is in the colour: positive is higher and
brighter (pulse waves), negative lower and rounder (triangle waves).

Mixing is Sinefield's design: on the main thread, every frame `audio_pump`
tops the SDL stream up to AUDIO_AHEAD seconds of sound, so all state stays on
one thread. A new one-shot throws away the queued-but-unplayed audio and
re-synthesizes it with the sound starting right away, and the app asks SDL
for small device buffers (AUDIO_DEVICE_FRAMES), so a tap is heard at once.

On iOS, SDL's "ambient" audio session (app.odin) means the ringer switch
silences the game and the player's own music keeps playing.

Loudness knobs are in playtest.json5: volume, sfx_volume, mute.
*/
package game

import "core:c"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import sdl "vendor:sdl3"

import "../world"

AUDIO_RATE          :: 48000
AUDIO_AHEAD         :: 0.03  // seconds of sound kept queued
AUDIO_DEVICE_FRAMES :: "256" // per device buffer (~5 ms); SDL's default 1024 adds ~60 ms of lag
AUDIO_CHUNK         :: 256   // samples synthesized per step
MAX_VOICES          :: 12

// How much later a sound is heard than a frame drawn at the same moment is
// seen. On iOS the app measures it from the audio route (audio_latency.odin);
// not used for timing yet, only kept for when music needs it.
AUDIO_SYNC_DEFAULT :: 0.03
AUDIO_SYNC_MAX     :: 0.4
audio_sync: f32 = AUDIO_SYNC_DEFAULT

set_audio_latency :: proc(seconds: f64) -> f32 {
	audio_sync = clamp(f32(seconds), 0, AUDIO_SYNC_MAX)
	return audio_sync
}

// One-shot loudness and thresholds.
BOUNCE_SOUND_MIN :: 0.8  // units/s into a surface; softer touches are silent
BOUNCE_LOUD      :: 6.0  // an impact this hard plays at full loudness
TURN_PITCH       :: 0.7  // everything drops this much while a turn slows time

// Layer loudness (the layers are quiet: they sit under the one-shots).
HUM_GAIN    :: 0.06
RUMBLE_GAIN :: 0.2  // Mark: louder (2026-12-07)
// Rushing air when you fly past a black hole fast (the slingshot in 1.2):
// band noise, louder and brighter with closeness times speed.
RUSH_GAIN   :: 0.35
RUSH_SPEED  :: 10.0 // units/s for a full rush
// The rumble is heard this many times further out than the hole's field
// reaches (Mark: hear it from further away, 2026-12-07).
RUMBLE_REACH :: 1.6
BUZZ_GAIN   :: 0.022 // Mark: a little quieter (2026-12-07)
LAYER_LOWPASS :: 2800.0 // Hz

Wave :: enum {
	Square,   // hollow, Game Boy
	Pulse,    // 25% duty: thin and nasal, NES lead
	Triangle, // soft and round, NES bass
	Saw,      // bright and buzzy
}

Sfx_Kind :: enum {
	Flip_Pos,  // a blip that jumps up a fourth
	Flip_Neg,  // a blip that drops a fourth
	Tick,      // hitting a wall: a short click
	Boing,     // hitting a charged pole (a bumper): a springy bend down
	Kick,      // a flipper kicking you off: a snappy thwack
	Exit,      // into the exit gate: a bright rising arpeggio
	Fanfare,   // through the Level's last gate: a short tune
	Lose,      // into a black hole: a falling wah into a thump
	Fall,      // off an open edge: a falling whistle
	Last_Life, // after Lose or Fall when no lives are left: a slow sad phrase
	Turn,      // across a turn line: a downward whoosh
}

Sfx :: struct {
	kind: Sfx_Kind,
	gain: f32,
	rate: f32, // playback speed; below 1 is deeper and longer
	delay: f32, // seconds before it starts
}

Voice :: struct {
	kind:   Sfx_Kind,
	pos:    f32, // read position in the sample, fractional
	rate:   f32,
	gain:   f32,
	delay:  int, // samples to wait before starting
	active: bool,
}

// What the live layers need, read from the game once per frame.
Layer_Source :: struct {
	playing: bool,
	pitch:   f32, // 1, or less while a turn slows time
	charge:  world.Charge,
	hum:     f32, // 0..1: how close an exit gate that pulls you is
	rumble:  f32, // 0..1: how close the nearest black hole is
	rush:    f32, // 0..1: closeness to a black hole times speed
	buzz:    f32, // 0..1: on a rail, by speed; 0 off it
}

Layer :: struct {
	phase, phase2: f32,
	lp:            f32,
	gain:          f32,
}

Audio :: struct {
	stream:  ^sdl.AudioStream,
	samples: [Sfx_Kind][]f32,
	voices:  [MAX_VOICES]Voice,

	hum, rumble, buzz: Layer,
	noise_lp:          f32,
	rush_lp, rush_lp2: f32,
	rush_gain:         f32,

	master: f32, // fades toward its target, so muting doesn't click
	buf:    [AUDIO_CHUNK]f32,
}

// Returns false if there's no audio device; the game runs silently then.
audio_init :: proc(a: ^Audio) -> bool {
	audio_make_sounds(a)
	spec := sdl.AudioSpec{format = .F32, channels = 1, freq = AUDIO_RATE}
	a.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, nil, nil)
	if a.stream == nil do return false
	sdl.ResumeAudioStreamDevice(a.stream)
	return true
}

// Synthesizes every one-shot, with no device (tools/audio_preview uses this).
audio_make_sounds :: proc(a: ^Audio) {
	a.samples[.Flip_Pos]  = make_flip(true)
	a.samples[.Flip_Neg]  = make_flip(false)
	a.samples[.Tick]      = make_tick()
	a.samples[.Boing]     = make_boing()
	a.samples[.Kick]      = make_kick()
	a.samples[.Exit]      = make_notes({72, 76, 79, 84}, 0.055, .Pulse, 0.32, 0.18)
	a.samples[.Fanfare]   = make_notes({67, 72, 76, 79, 76, 79, 84}, 0.09, .Square, 0.28, 0.45)
	a.samples[.Lose]      = make_lose()
	a.samples[.Fall]      = make_sweep(1400, 180, 0.55, .Triangle, 0.45)
	a.samples[.Last_Life] = make_notes({67, 66, 65, 64}, 0.2, .Triangle, 0.5, 0.5)
	a.samples[.Turn]      = make_whoosh()
}

audio_quit :: proc(a: ^Audio) {
	if a.stream != nil do sdl.DestroyAudioStream(a.stream)
	for buf in a.samples do delete(buf)
	a^ = {}
}

audio_pause :: proc(a: ^Audio, paused: bool) {
	if a.stream == nil do return
	if paused {
		sdl.PauseAudioStreamDevice(a.stream)
		sdl.ClearAudioStream(a.stream)
	} else {
		sdl.ResumeAudioStreamDevice(a.stream)
	}
}

// Asks for a one-shot; the mixer starts it at its next pump. Any number of
// sounds can be asked for in a frame; past the queue's size they're dropped.
play_sfx :: proc(s: ^State, kind: Sfx_Kind, gain: f32 = 1, rate: f32 = 1, delay: f32 = 0) {
	if s.sfx_count >= len(s.sfx) do return
	r := rate
	if s.mid_turn > 0 do r *= TURN_PITCH
	s.sfx[s.sfx_count] = {kind, gain, r, delay}
	s.sfx_count += 1
}

// Reads the live layers' inputs from the game.
layer_source :: proc(s: ^State) -> Layer_Source {
	src := Layer_Source{playing = s.phase == .Playing, pitch = 1, charge = s.sim.charge}
	if s.mid_turn > 0 do src.pitch = TURN_PITCH
	if !src.playing do return src
	f := current(s)
	q := world.sign(s.sim.charge)
	for b in f.bodies {
		#partial switch b.kind {
		case .gate:
			if b.role != .exit || q * world.sign(b.charge) >= 0 do continue
			dist, _ := world.surface(b, s.sim.pos)
			src.hum = max(src.hum, 1 - clamp((dist - world.ORB_RADIUS) / max(b.range, 0.01), 0, 1))
		case .hole:
			d := linalg.length(s.sim.pos - b.at) - b.radius
			near := 1 - clamp(d / max(b.range * RUMBLE_REACH, 0.01), 0, 1)
			src.rumble = max(src.rumble, near)
			src.rush = max(src.rush, near * clamp(linalg.length(s.sim.vel) / RUSH_SPEED, 0, 1))
		case .rail:
			if linalg.length(world.rail_push(b, s.sim.pos, s.sim.charge)) > 0 {
				src.buzz = max(src.buzz, clamp(linalg.length(s.sim.vel) / 14, 0.15, 1))
			}
		}
	}
	return src
}

// Call once per frame, after update. Starts requested sounds and keeps the
// stream fed.
audio_pump :: proc(a: ^Audio, s: ^State) {
	sfx_gain := s.settings.sfx_volume
	started := s.sfx_count > 0
	for e in s.sfx[:s.sfx_count] do start_voice(a, {e.kind, e.gain * sfx_gain, e.rate, e.delay})
	s.sfx_count = 0
	if a.stream == nil do return

	// Drop audio that's queued but not yet playing, so the new sound starts
	// now instead of after it.
	if started do sdl.ClearAudioStream(a.stream)

	src := layer_source(s)
	src.hum *= sfx_gain
	src.rumble *= sfx_gain
	src.rush *= sfx_gain
	src.buzz *= sfx_gain
	master: f32 = s.settings.mute ? 0 : s.settings.volume
	ahead := c.int(AUDIO_AHEAD * AUDIO_RATE * size_of(f32))
	for sdl.GetAudioStreamQueued(a.stream) < ahead {
		synth(a, src, master)
		sdl.PutAudioStreamData(a.stream, &a.buf[0], c.int(size_of(a.buf)))
	}
}

start_voice :: proc(a: ^Audio, e: Sfx) {
	// A free voice, or else steal the quietest.
	slot, quietest := -1, f32(1e9)
	for v, i in a.voices {
		if !v.active { slot = i; break }
		if v.gain < quietest { quietest = v.gain; slot = i }
	}
	a.voices[slot] = {kind = e.kind, rate = e.rate, gain = e.gain, delay = int(e.delay * AUDIO_RATE), active = true}
}

// Fills a.buf with the next AUDIO_CHUNK samples.
synth :: proc(a: ^Audio, src: Layer_Source, target_master: f32) {
	glide := f32(1 - math.exp(-1.0 / (0.01 * AUDIO_RATE))) // ~10 ms loudness smoothing
	lp_k := f32(1 - math.exp(-math.TAU * LAYER_LOWPASS / AUDIO_RATE))
	pos := src.charge == .pos

	// Targets for the layers. Gate hum: a fifth apart pair whose pitch
	// climbs an octave as the gate gets near; positive is a thin pulse an
	// octave up, negative a round triangle.
	hum_target := src.playing ? HUM_GAIN * src.hum * src.hum : 0
	hum_freq := (pos ? 330 : 165) * math.pow(2, src.hum) * src.pitch
	rumble_target := src.playing ? RUMBLE_GAIN * src.rumble * src.rumble : 0
	rumble_freq := (38 + 30 * src.rumble) * src.pitch
	rush_target := src.playing ? RUSH_GAIN * src.rush * src.rush : 0
	rush_k := (0.02 + 0.12 * src.rush) * src.pitch
	buzz_target := src.playing ? BUZZ_GAIN * min(src.buzz * 4, 1) : 0
	buzz_freq := (pos ? 110 : 82) * (1 + src.buzz) * src.pitch

	for &out in a.buf {
		a.master += (target_master - a.master) * glide
		v: f32

		// Gate hum.
		a.hum.gain += (hum_target - a.hum.gain) * glide
		if a.hum.gain > 1e-5 {
			dt := hum_freq / AUDIO_RATE
			a.hum.phase = math.mod(a.hum.phase + dt, 1)
			a.hum.phase2 = math.mod(a.hum.phase2 + dt * 1.5, 1)
			w: Wave = pos ? .Pulse : .Triangle
			raw := oscillator(w, a.hum.phase, dt) + 0.5 * oscillator(w, a.hum.phase2, dt * 1.5)
			a.hum.lp += (raw - a.hum.lp) * lp_k
			v += a.hum.lp * a.hum.gain
		}

		// Black hole rumble: low noise under a falling-feel sine.
		a.rumble.gain += (rumble_target - a.rumble.gain) * glide
		if a.rumble.gain > 1e-5 {
			a.rumble.phase = math.mod(a.rumble.phase + rumble_freq / AUDIO_RATE, 1)
			a.noise_lp += (rand.float32_range(-1, 1) - a.noise_lp) * 0.02
			v += (math.sin(a.rumble.phase * math.TAU) + a.noise_lp * 3) * a.rumble.gain
		}

		// Rush: noise through a band that opens as you go faster and closer.
		a.rush_gain += (rush_target - a.rush_gain) * glide
		if a.rush_gain > 1e-5 {
			a.rush_lp += (rand.float32_range(-1, 1) - a.rush_lp) * rush_k
			a.rush_lp2 += (a.rush_lp - a.rush_lp2) * rush_k * 0.3
			v += (a.rush_lp - a.rush_lp2) * 4 * a.rush_gain
		}

		// Rail buzz: a low-passed saw.
		a.buzz.gain += (buzz_target - a.buzz.gain) * glide
		if a.buzz.gain > 1e-5 {
			dt := buzz_freq / AUDIO_RATE
			a.buzz.phase = math.mod(a.buzz.phase + dt, 1)
			raw := oscillator(.Saw, a.buzz.phase, dt)
			a.buzz.lp += (raw - a.buzz.lp) * lp_k * 0.5
			v += a.buzz.lp * a.buzz.gain
		}

		for &voice in a.voices {
			if !voice.active do continue
			if voice.delay > 0 {
				voice.delay -= 1
				continue
			}
			buf := a.samples[voice.kind]
			i := int(voice.pos)
			if i + 1 >= len(buf) {
				voice.active = false
				continue
			}
			f := voice.pos - f32(i)
			v += (buf[i] * (1 - f) + buf[i + 1] * f) * voice.gain
			voice.pos += voice.rate
		}

		out = math.tanh(v) * a.master // soft limit when sounds stack up
	}
}

// ---- One-shot synthesis -------------------------------------------------

midi_hz :: proc(note: f32) -> f32 {
	return 440 * math.pow(2, (note - 69) / 12)
}

// A short attack, then an exponential fade.
env :: proc(t, decay: f32) -> f32 {
	return min(t / 0.002, 1) * math.exp(-t * decay)
}

// Two quick notes: up a fourth (positive) or down one (negative). Positive
// is a bright pulse an octave higher, negative a round triangle.
make_flip :: proc(positive: bool) -> []f32 {
	NOTE :: 0.045
	n := int(2 * NOTE * AUDIO_RATE)
	out := make([]f32, n)
	notes := positive ? [2]f32{76, 81} : [2]f32{57, 52}
	wave: Wave = positive ? .Pulse : .Triangle
	gain: f32 = positive ? 0.3 : 0.5
	phase: f32
	for i in 0 ..< n {
		t := f32(i) / AUDIO_RATE
		second := t >= NOTE
		local := second ? t - NOTE : t
		dt := midi_hz(notes[second ? 1 : 0]) / AUDIO_RATE
		phase = math.mod(phase + dt, 1)
		out[i] = oscillator(wave, phase, dt) * env(local, second ? 30 : 12) * gain
	}
	return out
}

// A click: a burst of high noise and a short square ping.
make_tick :: proc() -> []f32 {
	n := int(0.06 * AUDIO_RATE)
	out := make([]f32, n)
	phase, prev: f32
	for i in 0 ..< n {
		t := f32(i) / AUDIO_RATE
		noise := rand.float32_range(-1, 1)
		hp := noise - prev
		prev = noise
		dt: f32 = 1200.0 / AUDIO_RATE
		phase = math.mod(phase + dt, 1)
		out[i] = hp * 0.5 * env(t, 120) + oscillator(.Square, phase, dt) * 0.5 * env(t, 60)
	}
	return out
}

// A spring: a square that bends down fast with a wobble.
make_boing :: proc() -> []f32 {
	n := int(0.28 * AUDIO_RATE)
	out := make([]f32, n)
	phase: f32
	for i in 0 ..< n {
		t := f32(i) / AUDIO_RATE
		freq := (220 + 500 * math.exp(-t * 18)) * (1 + 0.06 * math.sin(t * math.TAU * 22))
		dt := freq / AUDIO_RATE
		phase = math.mod(phase + dt, 1)
		out[i] = oscillator(.Square, phase, dt) * env(t, 11) * 0.3
	}
	return out
}

// A thwack: a sine thump that drops fast, with a noise snap on top.
make_kick :: proc() -> []f32 {
	n := int(0.18 * AUDIO_RATE)
	out := make([]f32, n)
	phase, lp: f32
	for i in 0 ..< n {
		t := f32(i) / AUDIO_RATE
		freq := 90 + 260 * math.exp(-t * 35)
		phase = math.mod(phase + freq / AUDIO_RATE, 1)
		noise := rand.float32_range(-1, 1)
		lp += (noise - lp) * 0.4
		out[i] = math.sin(phase * math.TAU) * env(t, 22) * 0.55 + lp * env(t, 60) * 0.35
	}
	return out
}

// Notes (MIDI numbers) played one after another, each `note` seconds apart,
// ringing on for `tail` seconds after the last starts.
make_notes :: proc(notes: []f32, note: f32, wave: Wave, gain, tail: f32) -> []f32 {
	n := int((note * f32(len(notes) - 1) + tail) * AUDIO_RATE)
	out := make([]f32, n)
	for k in 0 ..< len(notes) {
		start := int(f32(k) * note * AUDIO_RATE)
		last := k == len(notes) - 1
		decay: f32 = last ? 4 / tail : 10
		dt := midi_hz(notes[k]) / AUDIO_RATE
		phase: f32
		for i in start ..< n {
			t := f32(i - start) / AUDIO_RATE
			// Each note stops when the next starts (one channel, like a chip).
			if !last && t >= note do break
			phase = math.mod(phase + dt, 1)
			out[i] += oscillator(wave, phase, dt) * env(t, decay) * gain
		}
	}
	return out
}

// A pitch sweep from f0 to f1 Hz over `seconds`.
make_sweep :: proc(f0, f1, seconds: f32, wave: Wave, gain: f32) -> []f32 {
	n := int(seconds * AUDIO_RATE)
	out := make([]f32, n)
	phase: f32
	for i in 0 ..< n {
		u := f32(i) / f32(n)
		freq := f0 * math.pow(f1 / f0, u)
		dt := freq / AUDIO_RATE
		phase = math.mod(phase + dt, 1)
		e := min(u / 0.02, 1) * (1 - u)
		out[i] = oscillator(wave, phase, dt) * e * gain
	}
	return out
}

// Sucked in: a square "wah" falling two octaves through a closing filter,
// ending in a low thump.
make_lose :: proc() -> []f32 {
	n := int(0.7 * AUDIO_RATE)
	out := make([]f32, n)
	phase, lp, phase2: f32
	for i in 0 ..< n {
		t := f32(i) / AUDIO_RATE
		u := t / 0.7
		freq := 440 * math.pow(f32(0.25), u) * (1 + 0.03 * math.sin(t * math.TAU * 9))
		dt := freq / AUDIO_RATE
		phase = math.mod(phase + dt, 1)
		k := 0.02 + 0.3 * (1 - u)
		lp += (oscillator(.Square, phase, dt) - lp) * k
		phase2 = math.mod(phase2 + (60 - 25 * u) / AUDIO_RATE, 1)
		thump := math.sin(phase2 * math.TAU) * max(u - 0.55, 0) * 2.5
		out[i] = (lp * 0.4 * (1 - u * 0.5) + thump * 0.5) * min(t / 0.005, 1) * min((0.7 - t) / 0.05, 1)
	}
	return out
}

// Noise through a falling band: air rushing past as the view swings round.
make_whoosh :: proc() -> []f32 {
	n := int(0.6 * AUDIO_RATE)
	out := make([]f32, n)
	lp, lp2: f32
	for i in 0 ..< n {
		u := f32(i) / f32(n)
		k := 0.25 * math.pow(f32(0.1), u)
		noise := rand.float32_range(-1, 1)
		lp += (noise - lp) * k
		lp2 += (lp - lp2) * k
		out[i] = (lp - lp2) * 3 * math.sin(u * math.PI)
	}
	return out
}

// One sample of a wave at phase t (0..1). dt is the phase step per sample;
// polyBLEP rounds off the jumps in square, pulse and saw so high notes don't
// alias into harsh extra tones.
oscillator :: proc(wave: Wave, t, dt: f32) -> f32 {
	switch wave {
	case .Square:
		v: f32 = t < 0.5 ? 1 : -1
		return v + poly_blep(t, dt) - poly_blep(math.mod(t + 0.5, 1), dt)
	case .Pulse:
		DUTY :: 0.25
		v: f32 = t < DUTY ? 1 : -1
		return (v + poly_blep(t, dt) - poly_blep(math.mod(t + 1 - DUTY, 1), dt)) * 0.8
	case .Triangle:
		return (4 * abs(t - 0.5) - 1) * 1.3
	case .Saw:
		return (2 * t - 1 - poly_blep(t, dt)) * 1.2
	}
	return 0
}

poly_blep :: proc(t, dt: f32) -> f32 {
	if t < dt {
		x := t / dt
		return x + x - x * x - 1
	}
	if t > 1 - dt {
		x := (t - 1) / dt
		return x * x + x + x + 1
	}
	return 0
}
