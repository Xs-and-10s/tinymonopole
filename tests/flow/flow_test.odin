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
