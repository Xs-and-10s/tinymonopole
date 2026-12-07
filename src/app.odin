/*
SDL3 "main callbacks" app. SDL owns the loop and calls these four procs:

	app_init     once, before anything else
	app_iterate  once per frame (vsync-paced here)
	app_event    for every event, including iOS/Android lifecycle events
	app_quit     once, then SDL calls SDL_Quit itself

Callbacks are the model SDL recommends for iOS and Android, where the OS owns
the run loop, and the same code runs unchanged on desktop.

Entry points live in entry.odin. The infrastructure (callbacks, entry
points, build scripts, Xcode project) comes from Sinefield.
*/
package tinymonopole

import "base:runtime"
import "core:c"
import "core:log"
import sdl "vendor:sdl3"

import "game"

IS_IOS     :: ODIN_PLATFORM_SUBTARGET_IOS
IS_ANDROID :: ODIN_PLATFORM_SUBTARGET == .Android
IS_MOBILE  :: IS_IOS || IS_ANDROID

// Desktop window sizes, roughly an iPhone 15 in points.
PHONE_SHORT :: 393
PHONE_LONG  :: 852

App :: struct {
	// SDL calls us through "c" procs with no Odin context, so keep one here
	// and restore it at the top of every callback.
	ctx:        runtime.Context,
	window:     ^sdl.Window,
	renderer:   ^sdl.Renderer,
	last_ticks: u64,
	paused:     bool,
	audio:      game.Audio, // before `game`: after it, the name means the field
	game:       game.State,
	next_latency_check: u64,
	last_latency:       f64,
}

app_init :: proc "c" (appstate: ^rawptr, argc: c.int, argv: [^]cstring) -> sdl.AppResult {
	context = runtime.default_context()
	context.logger = log.create_console_logger() // stderr: Xcode console on iOS

	app := new(App)
	app.ctx = context
	appstate^ = app

	if !sdl.SetAppMetadata("Tiny Monopole", "0.1.0", "com.xsand10s.tinymonopole") {
		log.warnf("SDL_SetAppMetadata failed: %s", sdl.GetError()) // cosmetic; keep going
	}

	// The phone stays portrait; landscape Domains are drawn rotated (view.odin).
	sdl.SetHint(sdl.HINT_ORIENTATIONS, "Portrait")
	when !IS_MOBILE {
		// Clicks become finger events, so desktop runs the phone's input path.
		sdl.SetHint(sdl.HINT_MOUSE_TOUCH_EVENTS, "1")
	}

	// iOS: "ambient" means the ringer switch silences the game and the
	// player's own music keeps playing. Small device buffers keep a tap's
	// sound close to the tap.
	sdl.SetHint(sdl.HINT_AUDIO_CATEGORY, "ambient")
	sdl.SetHint(sdl.HINT_AUDIO_DEVICE_SAMPLE_FRAMES, game.AUDIO_DEVICE_FRAMES)

	if !sdl.Init({.VIDEO, .AUDIO}) {
		log.errorf("SDL_Init failed: %s", sdl.GetError())
		return .FAILURE
	}

	flags: sdl.WindowFlags = {.HIGH_PIXEL_DENSITY}
	when IS_MOBILE {
		flags += {.FULLSCREEN, .BORDERLESS}
	} else {
		flags += {.RESIZABLE}
	}
	// On iOS the size is ignored and the window fills the screen.
	app.window = sdl.CreateWindow("Tiny Monopole", PHONE_SHORT, PHONE_LONG, flags)
	if app.window == nil {
		log.errorf("SDL_CreateWindow failed: %s", sdl.GetError())
		return .FAILURE
	}

	app.renderer = sdl.CreateRenderer(app.window, nil) // Metal on Apple
	if app.renderer == nil {
		log.errorf("SDL_CreateRenderer failed: %s", sdl.GetError())
		return .FAILURE
	}
	sdl.SetRenderVSync(app.renderer, 1)

	if !game.init(&app.game, game.load_settings()) {
		log.error("no Domains loaded")
		return .FAILURE
	}

	if !game.audio_init(&app.audio) {
		log.warnf("no audio: %s", sdl.GetError()) // play on in silence
	}

	haptics_init()

	app.last_ticks = sdl.GetTicksNS()
	log.info("Tiny Monopole started")
	return .CONTINUE
}

app_iterate :: proc "c" (appstate: rawptr) -> sdl.AppResult {
	app := (^App)(appstate)
	context = app.ctx

	now := sdl.GetTicksNS()
	dt := min(f64(now - app.last_ticks) / 1e9, 0.1) // clamp big gaps (debugger, background)
	app.last_ticks = now

	// iOS kills apps that render with Metal in the background.
	if app.paused do return .CONTINUE

	game.update(&app.game, f32(dt))
	update_audio_latency(app, now)
	game.audio_pump(&app.audio, &app.game)
	haptics_pump(&app.game)
	when !IS_MOBILE {
		follow_domain_orientation(app)
	}
	game.draw(&app.game, app.renderer)
	free_all(context.temp_allocator)
	return .CONTINUE
}

// Desktop: resize the window to each Domain's orientation, so the Domain fills
// it without rotating. Phone mode keeps it portrait, like the phone.
follow_domain_orientation :: proc(app: ^App) {
	g := &app.game
	if !g.window_dirty do return
	g.window_dirty = false
	portrait := g.window_portrait || g.phone_mode
	w, h: c.int = PHONE_SHORT, PHONE_LONG
	if !portrait do w, h = PHONE_LONG, PHONE_SHORT
	sdl.SetWindowSize(app.window, w, h)
}

app_event :: proc "c" (appstate: rawptr, event: ^sdl.Event) -> sdl.AppResult {
	app := (^App)(appstate)
	context = app.ctx

	#partial switch event.type {
	case .QUIT:
		return .SUCCESS

	case .KEY_DOWN:
		if event.key.repeat do break
		switch event.key.key {
		case sdl.K_ESCAPE, sdl.K_AC_BACK: // Escape on desktop, Back on Android
			return .SUCCESS
		case sdl.K_SPACE:
			game.tap(&app.game)
		// Desktop dev keys.
		case sdl.K_R:
			game.restart_domain(&app.game)
		case sdl.K_N:
			game.skip_domain(&app.game, 1)
		case sdl.K_P:
			game.skip_domain(&app.game, -1)
		case sdl.K_X: // pixelated look: block size
			game.cycle_pixel(&app.game)
		case sdl.K_Z: // pixelated look: whole scene or stars only
			game.toggle_pixel_scope(&app.game)
		case sdl.K_O:
			app.game.phone_mode = !app.game.phone_mode
			app.game.window_dirty = true
		}

	// The only input: a tap anywhere flips the orb's polarity.
	case .FINGER_DOWN:
		game.tap(&app.game)

	// Lifecycle. With main callbacks SDL delivers these here right away.
	case .WILL_ENTER_BACKGROUND:
		app.paused = true
		game.audio_pause(&app.audio, true)
		haptics_pause(true)
		log.info("background")
	case .DID_ENTER_FOREGROUND:
		app.paused = false
		game.audio_pause(&app.audio, false)
		haptics_pause(false)
		app.last_ticks = sdl.GetTicksNS()
		log.info("foreground")
	case .LOW_MEMORY:
		log.warn("low memory")
	}
	return .CONTINUE
}

app_quit :: proc "c" (appstate: rawptr, result: sdl.AppResult) {
	app := (^App)(appstate)
	if app == nil do return
	context = app.ctx

	game.audio_quit(&app.audio)
	if app.renderer != nil do sdl.DestroyRenderer(app.renderer)
	if app.window != nil do sdl.DestroyWindow(app.window)
	log.infof("Tiny Monopole quit: %v", result)
	free(app)
	// SDL calls SDL_Quit after this returns.
}
