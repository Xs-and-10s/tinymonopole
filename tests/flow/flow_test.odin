/*
Headless checks of the game flow: lives and where a death or an exit takes
you. Drives the real game.State with no window (it links SDL, but never
initialises it):

	odin test tests/flow

Domain 1.4 is the test bed for deaths: one tap and no second one puts you in
its black hole. Its `solution` finishes it.
*/
package flow_test

import "core:testing"

import game "../../src/game"

DT :: f32(1.0 / 60.0)

start_at :: proc(t: ^testing.T, s: ^game.State, id: string) {
	testing.expect(t, game.init(s), "game.init failed")
	i := game.domain_index(&s.lib, id)
	testing.expectf(t, i >= 0, "no Domain %s", id)
	game.enter_domain(s, i, false)
}

// Plays the current Domain from the moment it becomes playable, tapping at
// `taps` (seconds), until it is left by an exit or a death. Returns the
// phase that ended it (.Exiting or .Dying), then runs the transition out.
play :: proc(s: ^game.State, taps: []f32) -> game.Phase {
	for s.phase == .Entering do game.update(s, DT)
	tm: f32 = 0
	next := 0
	for s.phase == .Playing && tm < 20 {
		// Taps are in simulation time, as in the Domain files: the slow
		// motion of a mid-Domain turn stretches real time.
		for next < len(taps) && taps[next] <= s.sim.time {
			game.tap(s)
			next += 1
		}
		game.update(s, DT)
		tm += DT
	}
	ended := s.phase
	for s.phase == .Exiting || s.phase == .Dying do game.update(s, DT)
	return ended
}

die_in_1_4 :: proc(t: ^testing.T, s: ^game.State) {
	testing.expect_value(t, game.current(s).id, "1.4")
	testing.expect_value(t, play(s, {0.5}), game.Phase.Dying)
}

@(test)
deaths_restart_then_send_you_back :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.4")
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives)

	for left := game.DEFAULT_SETTINGS.lives - 1; left > 0; left -= 1 {
		die_in_1_4(t, s)
		testing.expect_value(t, game.current(s).id, "1.4")
		testing.expect_value(t, s.lives, left)
	}
	// The last life: back to the start of Level 1, with full lives.
	die_in_1_4(t, s)
	testing.expect_value(t, game.current(s).id, "1.1")
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives)
}

@(test)
lives_carry_over_within_a_level :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.4")
	die_in_1_4(t, s)
	testing.expect_value(t, play(s, game.current(s).solution), game.Phase.Exiting)
	testing.expect_value(t, game.current(s).id, "1.5")
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives - 1)
}

@(test)
finishing_the_level_refills_lives :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.4")
	die_in_1_4(t, s)
	// Jump to the last Domain keeping the lost life, then finish it.
	game.enter_domain(s, game.domain_index(&s.lib, LAST), false)
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives - 1)
	testing.expect_value(t, play(s, game.current(s).solution), game.Phase.Exiting)
	testing.expect_value(t, game.current(s).id, "1.1")
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives)
}

// The last Domain of Level 1 for now.
LAST :: "1.11"

// 1.9 is a checkpoint (Mark, 2026-12-07): arriving there refills lives, and
// losing the last life in it (or later in Level 1) restarts it, not 1.1.
@(test)
checkpoint_at_1_9 :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.4")
	die_in_1_4(t, s)
	game.enter_domain(s, game.domain_index(&s.lib, "1.8"), false)
	testing.expect_value(t, play(s, game.current(s).solution), game.Phase.Exiting)
	testing.expect_value(t, game.current(s).id, "1.9")
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives)

	f := game.current(s)
	testing.expect(t, len(f.fails) > 0, "1.9 needs a failing tap sequence")
	if len(f.fails) == 0 do return
	fail := f.fails[0]
	for left := game.DEFAULT_SETTINGS.lives - 1; left >= 0; left -= 1 {
		testing.expect_value(t, play(s, fail), game.Phase.Dying)
		testing.expect_value(t, game.current(s).id, "1.9")
		testing.expect_value(t, s.lives, left > 0 ? left : game.DEFAULT_SETTINGS.lives)
	}
	testing.expect_value(t, s.lib.domains[game.checkpoint_for(s, game.domain_index(&s.lib, "1.4"))].id, "1.1")
}

@(test)
level_start_is_numeric :: proc(t: ^testing.T) {
	testing.expect_value(t, game.level_of("1.4"), "1")
	testing.expect_value(t, game.level_of("12.10"), "12")
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.6")
	testing.expect_value(t, s.lib.domains[game.level_start(s, "1.6")].id, "1.1")
}

// The title screen holds the Domain still; the first tap only dismisses it
// (no flip), and once it has faded out play goes on as usual.
@(test)
title_tap_dismisses_without_flipping :: proc(t: ^testing.T) {
	settings := game.DEFAULT_SETTINGS
	settings.title = true
	s := new(game.State, context.temp_allocator)
	testing.expect(t, game.init(s, settings), "game.init failed")
	testing.expect_value(t, game.current(s).id, "1.1")
	for _ in 0 ..< 120 do game.update(s, DT)
	testing.expect(t, s.title.on, "title should be up")
	testing.expect_value(t, s.sim.time, 0) // held still
	charge := s.sim.charge
	game.tap(s)
	for _ in 0 ..< 60 do game.update(s, DT)
	testing.expect(t, !s.title.on, "title should be gone")
	testing.expect_value(t, s.sim.charge, charge)
	// Then 1.1 plays as usual from its start.
	testing.expect_value(t, play(s, {0.5}), game.Phase.Exiting)
}

// The end card (end_card.odin): after the Level's last gate it sits over
// 1.1 with the run's time and lives, ignores taps for a moment, then the
// next tap dismisses it without flipping and 1.1 plays as usual.
@(test)
end_card_after_the_level :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.1")
	played: f32 = 0
	for game.current(s).id != LAST || played == 0 {
		before := s.time
		id := game.current(s).id
		testing.expectf(t, play(s, game.current(s).solution) == .Exiting, "%s's solution failed", id)
		played += f32(s.time - before)
		if played > 300 do break
		if s.title.on do break
	}
	// Into 1.11 now; lose a life on the way to show it on the card.
	testing.expect_value(t, game.current(s).id, LAST)
	if len(game.current(s).fails) > 0 do testing.expect_value(t, play(s, game.current(s).fails[0]), game.Phase.Dying)
	testing.expect_value(t, play(s, game.current(s).solution), game.Phase.Exiting)

	testing.expect_value(t, game.current(s).id, "1.1")
	testing.expect(t, s.title.on && s.title.card == .Level_Clear, "end card should be up")
	testing.expect_value(t, s.title.level, "1")
	testing.expect_value(t, s.title.lives_left, game.DEFAULT_SETTINGS.lives - 1)
	testing.expectf(t, s.title.level_time > 5 && s.title.level_time < 120, "level time %v", s.title.level_time)
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives)

	// A tap straight away (still finishing the Level) doesn't dismiss it.
	charge := s.sim.charge
	game.tap(s)
	for _ in 0 ..< 30 do game.update(s, DT)
	testing.expect(t, s.title.on && !s.title.leaving, "early tap should be ignored")
	for _ in 0 ..< 60 do game.update(s, DT)
	testing.expect_value(t, s.sim.time, 0) // held still
	game.tap(s)
	for _ in 0 ..< 60 do game.update(s, DT)
	testing.expect(t, !s.title.on, "end card should be gone")
	testing.expect_value(t, s.sim.charge, charge)
	testing.expect(t, s.level_time < 2, "the clock restarts for the new run")
	testing.expect_value(t, play(s, {0.5}), game.Phase.Exiting)
}

@(test)
end_card_time_format :: proc(t: ^testing.T) {
	buf: [16]u8
	testing.expect_value(t, game.format_time(42.37, buf[:]), "0:42.3")
	testing.expect_value(t, game.format_time(247.9, buf[:]), "4:07")
	testing.expect_value(t, game.format_time(600, buf[:]), "10:00")
}

// Haptics (haptics.odin): 1.7's flipper kick buzzes, firmly; 1.2's slingshot
// past the black hole rumbles, faintly (below the lightest bounce); and the
// knobs turn them off.
@(test)
haptics_on_kicks_and_near_holes :: proc(t: ^testing.T) {
	run :: proc(t: ^testing.T, id: string, settings: game.Settings) -> (taps: int, hardest, rumble: f32) {
		s := new(game.State, context.temp_allocator)
		testing.expect(t, game.init(s, settings), "game.init failed")
		game.enter_domain(s, game.domain_index(&s.lib, id), false)
		for s.phase == .Entering do game.update(s, DT)
		f := game.current(s)
		next := 0
		for s.phase == .Playing && s.sim.time < 20 {
			for next < len(f.solution) && f.solution[next] <= s.sim.time {
				game.tap(s)
				next += 1
			}
			game.update(s, DT)
			rumble = max(rumble, game.haptic_rumble(s))
			for h in game.take_haptics(s) {
				taps += 1
				hardest = max(hardest, h.intensity)
			}
		}
		return
	}
	on := game.DEFAULT_SETTINGS
	taps, hardest, _ := run(t, "1.7", on)
	testing.expect(t, taps > 0 && hardest >= 0.6, "1.7's kick should buzz")
	_, _, rumble := run(t, "1.2", on)
	testing.expectf(t, rumble > 0.05 && rumble < 0.25, "1.2's slingshot rumble %v", rumble)

	off := on
	off.haptics = false
	taps, _, rumble = run(t, "1.7", off)
	testing.expect_value(t, taps, 0)
	testing.expect_value(t, rumble, 0)
	quiet := on
	quiet.rumble_strength = 0
	_, _, rumble = run(t, "1.2", quiet)
	testing.expect_value(t, rumble, 0)
}

// Death haptics (haptics.odin): into a hole, a rumble that builds and then a
// thump; off an edge, one sharp hit and no rumble; on the last life, a long
// rumble after either that fades out.
@(test)
haptics_on_deaths :: proc(t: ^testing.T) {
	Felt :: struct {
		spiral_start, spiral_peak, hit, game_over: f32,
		game_over_frames: int,
	}
	die :: proc(s: ^game.State, taps: []f32) -> (f: Felt) {
		for s.phase == .Entering do game.update(s, DT)
		next := 0
		for s.phase == .Playing && s.sim.time < 20 {
			for next < len(taps) && taps[next] <= s.sim.time {
				game.tap(s)
				next += 1
			}
			game.update(s, DT)
			// Only what comes with the death counts, not the bounces before.
			hs := game.take_haptics(s)
			if s.phase == .Dying do for h in hs do f.hit = max(f.hit, h.intensity)
		}
		for i in 0 ..< 240 {
			game.update(s, DT)
			r := game.haptic_rumble(s)
			if s.phase == .Dying && !s.collapsed && f.spiral_start == 0 do f.spiral_start = r
			if s.phase == .Dying && !s.collapsed do f.spiral_peak = max(f.spiral_peak, r)
			if s.phase != .Dying && r > 0 {
				f.game_over = max(f.game_over, r)
				f.game_over_frames += 1
			}
			for h in game.take_haptics(s) do f.hit = max(f.hit, h.intensity)
			_ = i
		}
		return
	}
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.4")
	hole := die(s, {0.5})
	testing.expectf(t, hole.spiral_start > 0.2 && hole.spiral_peak > hole.spiral_start, "spiral %v", hole)
	testing.expectf(t, hole.hit >= 0.95, "thump %v", hole.hit)
	testing.expect_value(t, hole.game_over_frames, 0) // lives left: no game over

	// The last life, into the hole: the game-over rumble follows.
	s.lives = 1
	last := die(s, {0.5})
	testing.expectf(t, last.game_over > 0.4 && last.game_over_frames > 30, "game over %v", last)

	// Off an open edge (1.9's failing taps): a sharp hit, no spiral.
	s2 := new(game.State, context.temp_allocator)
	start_at(t, s2, "1.9")
	f := game.current(s2)
	if len(f.fails) == 0 do return
	drop := die(s2, f.fails[0])
	testing.expect(t, s2.fell_out, "1.9's fail should be off an edge")
	testing.expectf(t, drop.hit >= 0.9 && drop.spiral_peak == 0, "drop %v", drop)
}

// Stuck detection (stuck.odin). In 1.1 a double tap at launch with the
// second tap 0.13 to 0.15 s after the first leaves the orb coasting to a stop
// mid-corridor, out of both gates' reach: it pulses a warning, then fizzles
// out for a life and 1.1 restarts.
@(test)
stuck_costs_a_life :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.1")
	for s.phase == .Entering do game.update(s, DT)
	next := 0
	taps := []f32{0.5, 0.64}
	warned := false
	for s.phase == .Playing && s.sim.time < 30 {
		for next < len(taps) && taps[next] <= s.sim.time {
			game.tap(s)
			next += 1
		}
		game.update(s, DT)
		if s.stuck.warning do warned = true
	}
	testing.expect(t, warned, "should warn before it fizzles")
	testing.expect_value(t, s.phase, game.Phase.Dying)
	testing.expect(t, s.stuck.fizzled, "should be a stuck fizzle")
	for s.phase == .Dying do game.update(s, DT)
	testing.expect_value(t, game.current(s).id, "1.1")
	testing.expect_value(t, s.lives, game.DEFAULT_SETTINGS.lives - 1)

	// Off in playtest.json5: it just sits there.
	off := game.DEFAULT_SETTINGS
	off.stuck = false
	s2 := new(game.State, context.temp_allocator)
	testing.expect(t, game.init(s2, off), "init")
	game.enter_domain(s2, game.domain_index(&s2.lib, "1.1"), false)
	testing.expect_value(t, play(s2, taps), game.Phase.Playing)
}

// 1.9 (tuned 2026-12-07): an extra tap during the first long flight turns
// you blue, and the launch gate's long field draws you back down, onto the
// orange flipper's tip, instead of leaving you floating out of reach. Tap
// and it kicks you back into play.
@(test)
float_in_1_9_comes_back :: proc(t: ^testing.T) {
	for extra in ([]f32{0.6, 1, 1.5, 2, 3}) {
		s := new(game.State, context.temp_allocator)
		start_at(t, s, "1.9")
		launch := game.current(s).solution[0]
		for s.phase == .Entering do game.update(s, DT)
		taps := []f32{launch, launch + extra}
		next := 0
		for s.phase == .Playing && s.sim.time < 20 {
			for next < len(taps) && taps[next] <= s.sim.time {
				game.tap(s)
				next += 1
			}
			game.update(s, DT)
		}
		testing.expectf(t, s.phase == .Playing && !s.stuck.warning, "extra tap at +%v: %v", extra, s.phase)
		// Caught at the orange flipper's tip; a tap and it kicks you.
		tip := game.current(s).bodies[4].b
		testing.expectf(t, abs(s.sim.pos.x - tip.x) < 0.5 && abs(s.sim.pos.y - tip.y) < 0.5, "extra tap at +%v: on the orange flipper? %v", extra, s.sim.pos)
		game.tap(s)
		for _ in 0 ..< 3 do game.update(s, DT)
		testing.expectf(t, s.sim.kicked == 4, "extra tap at +%v: the orange flipper should kick", extra)
	}
}

// A slow crawl that still gets somewhere never counts: in 1.1, taps 0.15 s
// apart at launch leave the orb creeping back to the entry gate's field for
// seconds. Every Domain's solution, too, plays through untouched.
@(test)
slow_progress_is_not_stuck :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	start_at(t, s, "1.1")
	for s.phase == .Entering do game.update(s, DT)
	taps := []f32{0.5, 0.65}
	next := 0
	for s.sim.time < 25 && s.phase == .Playing {
		for next < len(taps) && taps[next] <= s.sim.time {
			game.tap(s)
			next += 1
		}
		game.update(s, DT)
		testing.expect(t, !s.stuck.warning, "1.1's slow crawl back must not warn")
		if s.stuck.warning do return
	}
	for f, i in s.lib.domains {
		s.title = {} // 1.11's exit puts up the end card, which would hold the next start
		game.enter_domain(s, i, false)
		testing.expectf(t, play(s, f.solution) == .Exiting && !s.stuck.warning, "%s's solution", f.id)
	}
}
