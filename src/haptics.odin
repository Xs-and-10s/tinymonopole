/*
Hands the game's haptics (game/haptics.odin) to the platform.

iOS  ios/haptics.m: a small Objective-C file in the Xcode project, using Core
     Haptics. SDL3 has no phone vibration on iOS (its haptic API there only
     drives game controllers), so we call our own three C functions.
     Desktop and Android: dropped for now.

The black hole rumble is continuous: its level is sent every frame (0 stops
it).
*/
package tinymonopole

import "game"

when IS_IOS {
	// These live in ios/haptics.m, linked into the same app. The library
	// import is only something to hang the declarations on: a static
	// library leaves the symbols for the app's link to resolve.
	foreign import haptics_lib "system:System"

	@(default_calling_convention = "c")
	foreign haptics_lib {
		tm_haptics_init  :: proc() ---
		tm_haptics_pause :: proc(paused: b8) ---
		tm_haptic        :: proc(intensity, sharpness: f32) ---
		tm_haptic_rumble :: proc(intensity, sharpness: f32) ---
	}
}

haptics_init :: proc() {
	when IS_IOS do tm_haptics_init()
}

haptics_pause :: proc(paused: bool) {
	when IS_IOS do tm_haptics_pause(b8(paused))
}

haptics_pump :: proc(g: ^game.State) {
	rumble := game.haptic_rumble(g)
	when IS_IOS do tm_haptic_rumble(rumble, game.RUMBLE_SHARPNESS)
	else do _ = rumble
	for h in game.take_haptics(g) {
		when IS_IOS {
			tm_haptic(h.intensity, h.sharpness)
		} else {
			_ = h
		}
	}
}
