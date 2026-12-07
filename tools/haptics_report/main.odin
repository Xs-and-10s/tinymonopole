/*
Plays every Domain's solution headless and prints what the haptics would do:
how many taps (bounces and kicks), the hardest, and the black hole rumble's
peak and how many frames it runs. For tuning src/game/haptics.odin without a
phone.

	odin run tools/haptics_report
*/
package haptics_report
import "core:fmt"
import game "../../src/game"
main :: proc() {
	DT :: f32(1.0/60.0)
	s := new(game.State)
	game.init(s)
	for f, i in s.lib.domains {
		game.enter_domain(s, i, false)
		for s.phase == .Entering do game.update(s, DT)
		next := 0; n := 0; maxr: f32 = 0; maxi: f32 = 0; frames := 0; rush, rum: f32 = 0, 0
		for s.phase == .Playing && s.sim.time < 20 {
			for next < len(f.solution) && f.solution[next] <= s.sim.time { game.tap(s); next += 1 }
			game.update(s, DT)
			r := game.haptic_rumble(s); if r > 0 do frames += 1
			maxr = max(maxr, r)
			src := game.layer_source(s); rush = max(rush, src.rush); rum = max(rum, src.rush*src.rumble)
			for h in game.take_haptics(s) { n += 1; maxi = max(maxi, h.intensity) }
		}
		fmt.printf("%s haptics %d max %.2f  rumble max %.3f frames %d  rush %.2f k %.2f\n", f.id, n, maxi, maxr, frames, rush, rum)
	}
}
