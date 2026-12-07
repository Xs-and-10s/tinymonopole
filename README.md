# Tiny Monopole

A mobile game in Odin with SDL3. iOS first, Android later. You are a small
charged orb; the only input is a tap anywhere, which flips your polarity.
Like charges repel, opposite charges attract.

- Game design: [docs/design.md](docs/design.md)
- Domain file format: [docs/levels.md](docs/levels.md)

The infrastructure (SDL main callbacks, entry points, build scripts, XcodeGen
project) is copied from Sinefield, with its network code left out: Tiny
Monopole is offline-only.

## Layout

| Path                       | What                                                                            |
|----------------------------|---------------------------------------------------------------------------------|
| `src/app.odin`             | SDL3 main callbacks: init, iterate, event, quit. Lifecycle and input.           |
| `src/entry.odin`           | Entry points: Odin `main` on desktop, exported `tinymonopole_main` on iOS.      |
| `src/world/`               | The simulation: Domain data, force model, collisions. No SDL.                   |
| `src/game/game.odin`       | Game state, taps, Domain-to-Domain flow.                                        |
| `src/game/domains.odin`    | The Domain library: embedded, or hot-reloaded from disk on desktop.             |
| `src/game/view.odin`       | Fitting a Domain to the screen; rotating landscape Domains on a portrait phone. |
| `src/game/draw.odin`       | Rendering and the colour palette.                                               |
| `src/game/title.odin`      | The title screen and its pixel font.                                            |
| `src/game/audio.odin`      | Procedural sound effects (all synthesized, no files) and the mixer.             |
| `src/audio_latency.odin`   | iOS: reads the audio route's latency (speaker vs Bluetooth).                    |
| `domains/`                 | One JSON5 file per Domain.                                                      |
| `tests/domains/`           | Headless tests: every Domain's solution works, waiting doesn't.                 |
| `tests/flow/`              | Headless tests of the game flow: lives, restarts, where exits lead.             |
| `tools/tune/`              | Plays a Domain file headless and prints the orb's path.                         |
| `tools/shot/`              | Renders game frames headless to BMP (offscreen SDL, software renderer).         |
| `tools/title_shot/`        | Renders the title screen headless to a BMP sequence, for stills and GIFs.       |
| `tools/audio_preview/`     | Plays Level 1's solutions headless and writes the sound to WAV files.           |
| `ios/project.yml`          | XcodeGen spec for the iOS app target.                                           |
| `ios/main.c`               | Three-line C `main` that calls into the Odin library.                           |
| `scripts/run_desktop.sh`   | Build and run on macOS/Linux, with Domain hot reload.                           |
| `scripts/build_ios_lib.sh` | Build `libtinymonopole.a` for device or simulator. Xcode runs it.               |
| `scripts/fetch_sdl_ios.sh` | Download `SDL3.xcframework` into `vendor/` (iOS, and macOS desktop).            |

## How it fits together

SDL3's **main callbacks** own the loop (`SDL_AppInit/Iterate/Event/Quit`),
the model SDL recommends for iOS and Android, and it runs unchanged on
desktop.

- **Desktop:** Odin builds a normal executable. `main` calls
  `sdl.EnterAppMainCallbacks`. Mouse clicks become finger events
  (`SDL_HINT_MOUSE_TOUCH_EVENTS`), so desktop runs the phone's input path.
- **iOS:** Odin builds a static library with `-target:darwin_arm64
  -subtarget:iphone|iphonesimulator -build-mode:static -no-entry-point`.
  Xcode links it with `SDL3.xcframework`. `ios/main.c` calls the exported
  `tinymonopole_main`, which starts the Odin runtime, then `SDL_RunApp` →
  `UIApplicationMain` → `SDL_EnterAppMainCallbacks`.
- **Orientation:** the app is locked to portrait. Landscape Domains are drawn
  rotated by the renderer (`src/game/view.odin`); the player turns the
  phone. On desktop the window resizes to each Domain's orientation instead,
  and `O` switches to "phone mode" (portrait window, rotated Domains) to
  preview the phone.

Every SDL callback is `proc "c"`, so `App` stores an Odin `runtime.Context`
and each callback restores it first.

## Requirements

| Tool     | Version                                       |
|----------|-----------------------------------------------|
| Odin     | `dev-2026-12` or newer (the new-ABI release)  |
| SDL3     | 3.4.20 (matches `vendor:sdl3` in dev-2026-12) |
| Xcode    | 16 or newer                                   |
| XcodeGen | any recent (`brew install xcodegen`)          |
| iOS min  | 17.4                                          |
| Mac      | Apple Silicon (x86_64 simulators are excluded) |

No Rust: unlike Sinefield there is no network bridge.

## Desktop (fast iteration)

```sh
scripts/fetch_sdl_ios.sh                  # once, macOS: SDL3.xcframework into vendor/
scripts/run_desktop.sh                    # debug build + run
START_DOMAIN=1.2 scripts/run_desktop.sh   # start at a given Domain
scripts/run_desktop.sh release            # optimized, Domains embedded like the phone
```

Keys: click or Space taps. `R` restarts the Domain (free, no life lost),
`N`/`P` next/previous Domain (refills lives), `O` phone mode, `X`/`Z`
pixelated look (block size, including off / whole scene or stars only),
`Esc` quits.

## Playtest settings

`playtest.json5` at the repo root holds the knobs worth trying on the phone:
the pixelated look (4-point blocks; `0` for smooth), lives per Level, the starting Domain, and sound (`volume`,
`sfx_volume`, `mute`). It's compiled
into the game, so edit it and press Run in Xcode (or run
`scripts/run_desktop.sh`); no command line needed. On desktop the
`LIVES=` and `START_DOMAIN=` variables still work and win over the file.
Tests and `tools/shot` ignore the file and use the defaults.

Edit any file in `domains/` while the game runs: it reloads within half a
second and restarts the Domain. Debug builds show the Domain id, lives and attempt
count in the corner.

`run_desktop.sh` finds SDL3 in this order: `vendor/SDL3.xcframework`
(macOS, same SDL as the phone), Homebrew `sdl3`, then `pkg-config sdl3`
(Linux).

## Tests and tools

```sh
odin test tests/domains                      # no SDL needed
odin test tests/flow                         # links SDL3, opens no window
odin run tools/tune -- domains/1.2.json5 0.5 # play a Domain headless, tap at 0.5 s
odin run tools/shot -- 1.2 /tmp 393x852 0.5 0.2,1.0,2.0   # render frames to BMP
# optional last arg: lives left at the start, e.g. ... 0.5 2.4 1
odin run tools/audio_preview -- /tmp        # Level 1's sound to WAV, plus a cue list
```

`tools/shot` needs SDL3 but no display; it uses SDL's offscreen video driver
and software renderer.

## iOS

Needs an Apple Silicon Mac, Xcode, and XcodeGen. Odin must be `dev-2026-12`
or newer; the build scripts warn when it's older.

`scripts/build_ios_lib.sh` takes `iphonesimulator` (the default) or
`iphoneos`. Xcode runs it before every build and picks the right one for
the destination.

**Simulator**

```sh
scripts/fetch_sdl_ios.sh                     # once: vendor/SDL3.xcframework
scripts/build_ios_lib.sh iphonesimulator     # optional: check the Odin side alone
cd ios && xcodegen generate && open TinyMonopole.xcodeproj
```

Pick any iPhone simulator and press Run. Click to tap.

**iPhone**

1. `ios/project.yml` has Sinefield's `DEVELOPMENT_TEAM`. Change it if this
   app should use another team, and keep `PRODUCT_BUNDLE_IDENTIFIER`
   (`com.xsand10s.tinymonopole`) or make it unique to you.
2. `cd ios && xcodegen generate`, then open the project.
3. Pick the phone as the run destination and press Run.

**TestFlight:** see [docs/testflight.md](docs/testflight.md) for archiving,
uploading and inviting testers.

Re-run `xcodegen generate` after editing `project.yml`. Xcode doesn't see
your shell `PATH`: if the build says odin isn't found, create
`ios/local.env` (git-ignored) containing `ODIN=/path/to/odin`.

## Verified so far

On Linux (Odin dev-2026-12, SDL 3.4.20 built from source), 2026-12-06:

- `odin check src -vet -strict-style` passes for desktop, and for
  `-target:darwin_arm64` with `-subtarget:iphone` and `iphonesimulator`.
- `odin test tests/domains` passes: 1.1, 1.2 and 1.3 are solvable with one
  tap at any time (up to 60 s in), 1.4 with a second tap anywhere in its
  window, none is solvable by waiting, and an idle orb stays put.
- `scripts/run_desktop.sh` builds and runs (offscreen driver), including
  hot reload of a Domain file.
- Frames of 1.1 to 1.4 and the turns between them were rendered with
  `tools/shot` and checked by eye.

Not yet verified: a macOS desktop window, the iOS simulator, an iPhone. The
iOS static library can't be linked from Linux (Odin doesn't cross-link to
darwin), so `build_ios_lib.sh` is untested beyond the type check.

## Adding Android later

The code is split so Android needs build glue, not game code:

- `IS_ANDROID` and Back-button handling (`K_AC_BACK`) are in `app.odin`.
- Orientation is done in the renderer, so Android needs only a portrait
  lock in its manifest.
- SDL3 on Android runs through its Java `SDLActivity`, which loads
  `libmain.so` and calls `SDL_main`. Odin would build
  `-target:linux_arm64 -subtarget:android -build-mode:shared` and export
  `SDL_main` (calling `sdl.EnterAppMainCallbacks`), mirroring `ios_sdl_main`,
  likely inside a Gradle project from SDL's `android-project` template.
