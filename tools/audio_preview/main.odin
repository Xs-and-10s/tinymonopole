/*
Renders the game's sound to WAV files, no window or audio device:

	odin run tools/audio_preview -- out_dir

Plays Level 1 through the real game.State at 60 fps, tapping each Domain's
`solution` (sim time, as the flow tests do), and mixes whatever the game asks
for exactly as the live mixer would. Writes:

	level-1.wav        1.1 to 1.11 in one go, ending in the Level fanfare
	domain-<id>.wav    each Domain on its own
	lose-hole.wav      1.4 with no second tap: into the black hole
	fall-out.wav       1.9 with no in-flight tap: off the open edge
	last-life.wav      1.4 with one life left

16-bit mono, 48 kHz.
*/
package audio_preview

import "core:fmt"
import "core:os"

import game "../../src/game"

DT :: f32(1.0 / 60.0)
SAMPLES_PER_FRAME :: f64(game.AUDIO_RATE) / 60

Recorder :: struct {
	a:     ^game.Audio,
	out:   [dynamic]f32,
	owed:  f64, // samples of time passed but not yet synthesized
	cues:  bool, // print each sound as it starts
}

main :: proc() {
	dir := len(os.args) > 1 ? os.args[1] : "."

	// The whole Level.
	{
		r, s := setup("1.1", 3)
		r.cues = true
		fmt.println("level-1.wav:")
		for {
			id := game.current(s).id
			play(&r, s, game.current(s).solution)
			if id == "1.11" do break
		}
		tail(&r, s, 2)
		write_wav(fmt.tprintf("%s/level-1.wav", dir), r.out[:])
	}
	// Each Domain alone.
	{
		_, lib := setup("1.1", 3)
		ids := make([dynamic]string)
		for d in lib.lib.domains do append(&ids, d.id)
		for id in ids {
			r, s := setup(id, 3)
			play(&r, s, game.current(s).solution)
			tail(&r, s, 1)
			write_wav(fmt.tprintf("%s/domain-%s.wav", dir, id), r.out[:])
		}
	}
	{
		r, s := setup("1.4", 3)
		r.cues = true
		play(&r, s, {0.5})
		tail(&r, s, 1)
		write_wav(fmt.tprintf("%s/lose-hole.wav", dir), r.out[:])
	}
	{
		r, s := setup("1.9", 3)
		r.cues = true
		play(&r, s, {0.5, 6.5})
		tail(&r, s, 1)
		write_wav(fmt.tprintf("%s/fall-out.wav", dir), r.out[:])
	}
	{
		r, s := setup("1.4", 3)
		r.cues = true
		s.lives = 1
		play(&r, s, {0.5})
		tail(&r, s, 1.5)
		write_wav(fmt.tprintf("%s/last-life.wav", dir), r.out[:])
	}
	fmt.printfln("wrote previews to %s", dir)
}

setup :: proc(id: string, lives: int) -> (r: Recorder, s: ^game.State) {
	s = new(game.State)
	settings := game.DEFAULT_SETTINGS
	settings.start_domain = id
	settings.lives = lives
	if !game.init(s, settings) {
		fmt.eprintln("game.init failed")
		os.exit(1)
	}
	r.a = new(game.Audio)
	game.audio_make_sounds(r.a)
	r.a.master = 1
	return
}

frame :: proc(r: ^Recorder, s: ^game.State) {
	game.update(s, DT)
	for e in s.sfx[:s.sfx_count] {
		if r.cues do fmt.printfln("  %6.2f s  %s %s  %v gain %.2f", f64(len(r.out)) / game.AUDIO_RATE, game.current(s).id, s.phase, e.kind, e.gain)
	}
	for e in s.sfx[:s.sfx_count] do game.start_voice(r.a, {e.kind, e.gain * s.settings.sfx_volume, e.rate, e.delay})
	s.sfx_count = 0
	src := game.layer_source(s)
	r.owed += SAMPLES_PER_FRAME
	for r.owed >= game.AUDIO_CHUNK {
		r.owed -= game.AUDIO_CHUNK
		game.synth(r.a, src, s.settings.volume)
		append(&r.out, ..r.a.buf[:])
	}
}

// Plays the current Domain from its fade-in until it is left, tapping at
// `taps` (sim seconds), then runs the transition out.
play :: proc(r: ^Recorder, s: ^game.State, taps: []f32) {
	for s.phase == .Entering do frame(r, s)
	next := 0
	frames := 0
	for s.phase == .Playing && frames < 60 * 20 {
		for next < len(taps) && taps[next] <= s.sim.time {
			game.tap(s)
			next += 1
		}
		frame(r, s)
		frames += 1
	}
	for s.phase == .Exiting || s.phase == .Dying do frame(r, s)
}

tail :: proc(r: ^Recorder, s: ^game.State, seconds: f32) {
	for _ in 0 ..< int(seconds * 60) do frame(r, s)
}

write_wav :: proc(path: string, samples: []f32) {
	data := make([]byte, 44 + 2 * len(samples))
	put32 :: proc(b: []byte, at: int, v: u32) { b[at], b[at+1], b[at+2], b[at+3] = u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24) }
	put16 :: proc(b: []byte, at: int, v: u16) { b[at], b[at+1] = u8(v), u8(v >> 8) }
	copy(data[0:], "RIFF")
	put32(data, 4, u32(36 + 2 * len(samples)))
	copy(data[8:], "WAVEfmt ")
	put32(data, 16, 16)
	put16(data, 20, 1) // PCM
	put16(data, 22, 1) // mono
	put32(data, 24, game.AUDIO_RATE)
	put32(data, 28, game.AUDIO_RATE * 2)
	put16(data, 32, 2)
	put16(data, 34, 16)
	copy(data[36:], "data")
	put32(data, 40, u32(2 * len(samples)))
	for v, i in samples {
		put16(data, 44 + 2 * i, u16(i16(clamp(v, -1, 1) * 32767)))
	}
	if err := os.write_entire_file(path, data); err != nil {
		fmt.eprintfln("can't write %s: %v", path, err)
		os.exit(1)
	}
}
