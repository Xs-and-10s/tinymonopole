/*
Playtest settings: the repo's playtest.json5, compiled into the game with
#load. Mark playtests on the phone, built from Xcode, where there's no
command line to pass options, so the knobs worth trying live in a file he can
edit before pressing Run.

The command-line defines still work on desktop and win over the file:
LIVES=5 or START_DOMAIN=1.4 scripts/run_desktop.sh. Tests and tools pass
DEFAULT_SETTINGS (or their own) so the file can't change what they check.
*/
package game

import "core:encoding/json"
import "core:log"

PLAYTEST_FILE :: #load("../../playtest.json5")

// Command-line overrides (scripts/run_desktop.sh); empty or 0 means "use the file".
LIVES_DEFINE        :: #config(LIVES, 0)
START_DOMAIN_DEFINE :: #config(START_DOMAIN, "")

Pixel_Scope :: enum {
	scene, // everything but the HUD
	stars, // only the starfield
}

Settings :: struct {
	pixel:        int, // block size in points; 0 or 1 = off
	pixel_scope:  Pixel_Scope,
	lives:        int,
	start_domain: string,
	volume:       f32,  // everything, 0 to 1
	sfx_volume:   f32,  // sound effects, 0 to 1, on top of volume
	mute:         bool,
	// Game juice (juice.odin).
	juice:        bool, // all of it; off = the game as it was before
	shake:        f32,  // screen shake, 0 (none) to 2; 1 is the tuned amount
	particles:    f32,  // particle counts, 0 to 2
	hit_stop:     bool, // the short freeze when you leave a Domain
	flash:        bool, // the screen flash when you clear a Level
	title:        bool, // the title screen on launch (title.odin)
	end_card:     bool, // the end card after a Level's last gate (end_card.odin)
	haptics:         bool, // taps in the hand on bounces and kicks (haptics.odin)
	haptic_strength: f32,  // 0 (none) to 2; 1 is the tuned amount
	rumble_strength: f32,  // the black hole rumble, 0 (none) to 2
	stuck:           bool, // stuck detection (stuck.odin)
}

DEFAULT_SETTINGS :: Settings {
	pixel        = 4, // the game's look (Mark, 2026-12-07); 0 = smooth
	pixel_scope  = .scene,
	lives        = 3,
	start_domain = "1.1",
	volume       = 1,
	sfx_volume   = 0.6, // Mark, 2026-12-07
	juice        = true,
	shake        = 1,
	particles    = 1,
	hit_stop     = true,
	flash        = true,
	title        = false, // tests and tools start in play; playtest.json5 turns it on
	end_card     = true,
	haptics         = true,
	haptic_strength = 1,
	rumble_strength = 1,
	stuck           = true,
}

// The file over the defaults, then the defines over the file. A file that
// doesn't parse is reported and ignored, so a typo never stops the game.
load_settings :: proc() -> Settings {
	st := DEFAULT_SETTINGS
	from_file := st
	if err := json.unmarshal(PLAYTEST_FILE, &from_file, .JSON5); err != nil {
		log.errorf("playtest.json5: %v; using defaults", err)
	} else {
		st = from_file
	}
	when LIVES_DEFINE > 0 do st.lives = LIVES_DEFINE
	when START_DOMAIN_DEFINE != "" do st.start_domain = START_DOMAIN_DEFINE
	st.lives = max(st.lives, 1)
	st.pixel = clamp(st.pixel, 0, 32)
	st.volume = clamp(st.volume, 0, 1)
	st.sfx_volume = clamp(st.sfx_volume, 0, 1)
	st.shake = clamp(st.shake, 0, 2)
	st.particles = clamp(st.particles, 0, 2)
	st.haptic_strength = clamp(st.haptic_strength, 0, 2)
	st.rumble_strength = clamp(st.rumble_strength, 0, 2)
	log.infof("playtest settings: %v", st)
	return st
}
