# Tiny Monopole: design

Living document. When a decision changes, change it here. Items marked
**(provisional)** are calls made to get the slice playable; Mark hasn't
confirmed them yet. They're collected under "Open questions" at the end.

## Concept

You are a small orb in a world where magnetic monopoles exist: things carry
a single positive or negative charge. Your orb is always positive or
negative, never both and never neutral.

**The only input is a tap anywhere on the screen, which flips your polarity.**
Like charges repel and opposite charges attract. Everything in the game comes
from when you flip.

## Terms

These words have one meaning each, in docs, code and level files.

- **Level**: a numbered group of Domains (Level 1).
- **Domain**: one playable area, the unit between gates (Domain `1.2`). It
  was called a "Field" before 2026-12-06.
- **Field**: an entity's area of effect around it, where it pushes or pulls
  you. A gate's field pulls you in when you're its opposite charge; a black
  hole's field pulls you whatever your charge. Never used for a Domain.
- **Range**: how far a field reaches, measured from the entity's surface to
  the orb's edge. The force fades to zero exactly at the range, which is
  where the entity's aura ends. It is the `range` key in Domain files.

## Visual language

The colours carry the rules, so they must read instantly.

| Thing        | Look                                                        | Rule                                  |
|--------------|-------------------------------------------------------------|---------------------------------------|
| Positive     | sunny orange `#FF991F`, light core `#FFD67A`                | repels positive, attracts negative    |
| Negative     | deep blue to indigo `#4D52F2`, light core `#999EFF`         | repels negative, attracts positive    |
| Neutral      | off-white `#EBE8DB`                                          | blocks, never pushes or pulls         |
| Pole         | disc in its charge's colour (bumpers small, big poles larger) | pushes or pulls like any charge        |
| Black hole   | black disc, pale violet rim, specks spiralling in            | pulls you in whatever your charge     |
| Rail         | faint bed with two lanes of drifting chevrons, orange and blue | fires each colour the way its chevrons point |
| Flipper      | tapered lip in its charge's colour, white hinge pin at the thick end | opposite: rolls you to its tip; same: swings and kicks you off |
| Turn line    | faint dashed neutral line, drifting                         | cross it and the screen turns          |
| Ground       | near-black slate floor with tiny twinkling stars             | nothing                               |

- The orb is drawn in its current polarity's colour, with a tight bright
  aura and a short trail that keeps the colour it had at each point, so you can see
  where you flipped. A flip pops the orb and sends out a ring in the new
  colour.
- Every glowing thing (the orb, charged walls, poles, gates) has an
  **aura**: a small, tight, bright glow hugging its surface, about 0.3 units
  wide. Changed 2026-12-06 from a large soft haze, at Mark's request.
- Separately, a charged thing's **field** is shown as a very faint wash in
  its colour that fades to nothing exactly at its range. You can still read
  range without text.
- Walls are thin, square-ended boxes (0.16 units thick), so they look rigid:
  something hard you bounce off, not a soft rounded stroke.
- Hitting something solid hard enough to bounce makes a **pop**: a white
  flash and a fast ring at the contact point, and the orb swells briefly.
- Black holes cast a dark "shadow" over their field, a tight lensing glow,
  and specks spiralling in. The specks show that the pull doesn't care
  about charge.
- A rail shows its rule as two lanes of chevrons: orange ones pointing the
  way it fires positive things, blue ones the way it fires negative things,
  each drifting the way it points. The lane in your current colour is
  bright and drifts fast; the other is dim and slow. So the bright arrows
  always show where the rail will send *you*, and a tap visibly turns them
  round.
- Gates are thicker than walls, with round posts at both ends as wide as the
  gate itself, and exit gates pulse. The gate you came in by (the entry
  gate) is dimmed.
- **Lives** are a row of small dots in the orb's current colour (they flip
  with it: orange when you're orange, blue when you're blue; Mark,
  2026-12-07), centred in the gap above the Domain (or below it, if that
  gap is wider), outside the play area so they
  never cover anything. Dots read the same with the phone turned. A full dot
  is a life left; a faint ring is one used. When a black hole takes you, the
  dot you're losing flares and drains while the orb spirals in. Losing the
  last one dims the Domain fully before you're sent back, and whenever lives
  refill the dots pop back in one after another. **(provisional: look and
  placement)**
- No text in play. Debug builds show the Domain id, try count and lives in a
  corner, for development only.

## Structure

- The game is divided into **Levels**; a Level is a run of **Domains**
  (e.g. Domain `1.2`). A Domain may be one puzzle or several.
- Every Domain ends at an **exit gate**. You pass through a gate by being the
  *opposite* charge to it, so it attracts you. While you share its charge it
  repels you and is solid.
- The Domain you arrive in starts at the gate you left by, now an **entry
  gate**: it keeps its charge and position on screen, and you keep your
  polarity. It is a charged wall; you can't leave through it.
- The Domain's edges are solid neutral walls. **(provisional)**
- **Lives** (Mark, 2026-12-06). You start each Level with 3 lives.
  Touching a black hole's core costs one. If you have any left, the Domain
  restarts (polarity reset to the Domain's start). Losing the last one sends
  you back to the first Domain of the current Level, with a full 3 again.
  The count is `LIVES` in `src/game/game.odin`; try another without editing
  code with `LIVES=5 scripts/run_desktop.sh`. To be tuned in playtesting.
  - Lives carry over from Domain to Domain within a Level; finishing a
    Domain doesn't give one back.
  - Lives refill whenever an exit leads into the first Domain of a Level.
    That covers the end of Level 1 for now: 1.8's exit loops back to 1.1,
    which counts as starting Level 1 again, so you get a full 3.
  - The desktop dev keys N and P (skip Domain) refill lives; R (restart)
    doesn't cost one. Neither exists on the phone.
  - There is no score. Stuck detection and going out of bounds costing a
    life were floated (2026-12-06) but are not built.
- After the last Domain of the slice, play continues from 1.1. **(provisional)**

### Orientation

Each Domain is landscape or portrait, and the game sets it. The app is locked
to portrait, and **a landscape Domain is drawn rotated a quarter turn**: the
player turns the phone counterclockwise (top to the left). Changing
orientation between Domains is a 0.7 s animation where the new Domain swings
round into place, scaled to stay on screen.

This is done in our renderer rather than by asking iOS to rotate, so it's
instant, identical on iOS, Android and desktop, and needs no input mapping
(the only input is a tap anywhere). See `src/game/view.odin`.
**(provisional: one fixed direction; reading the accelerometer to pick the
side the player is holding is a later improvement)**

**Turning mid-Domain.** A Domain can show only part of itself at a time:
its `region`, whose edges are the solid walls and whose shape sets the
orientation. A **turn line** switches the region when the orb crosses it
(one way, once per attempt), and the view swings round to the new region
over 0.9 s while the game runs at 30% speed, so the player can turn the
phone. Taps still work during it. Outside the region nothing is drawn,
except during the turn, when you see the new part come round. Dying after a
turn swings the view back to the start. Domain 1.8 uses this.

## Force model

The physics should feel good, not be real. All of it is in
`src/world/world.odin`, with the tuning constants at the top.

**Units.** World units, y down. A Domain's short side is about 10 units. The
orb's radius is 0.35. The simulation steps at a fixed 120 Hz, so it's
deterministic and frame-rate independent.

**Charge force.** For each charged body, take the gap `g` from the orb's
edge to the body's nearest surface point (bodies are discs or thick
segments). If `g < range`:

    accel = strength * (1 - g / range)^2 * (q_orb * q_body)

along the line from the body's nearest point to the orb. `q` is +1 or -1,
so like charges push away and opposite charges pull. The force is strongest
at contact and smoothly reaches zero at `range`, which is exactly where the
aura ends. Walls and gates act from their nearest point, so a long charged
wall pushes perpendicular to itself, like a field line.

| Kind | radius | strength (peak accel) | range |
|------|--------|-----------------------|-------|
| wall | 0.08 (half thickness) | 30 | 3 |
| pole | 0.5  | 40 | 5 |
| gate | 0.2  | 40 | 6 |

**Black-hole gravity.** Toward the hole's centre, whatever your charge:

    accel = mass / (r^2 + 0.8^2)

with the softening `0.8` keeping it finite near the core, faded out
smoothly between 60% and 100% of its range (default 9) so it, too, has an
edge. Default mass 140; Domain 1.2 uses 200. The core radius (0.65) is the
point of no return.

**Rails.** Inside a rail's bed (between its ends, within `radius` of its
centre line) the orb gets a constant acceleration along the rail: toward
`b` if it has the rail's charge, toward `a` if not. Default 22. It is
constant rather than fading, so every unit of rail adds speed; a 12-unit
rail takes you from rest to the speed cap. Outside the bed it does nothing,
and the bed itself is not solid: rails are lined with ordinary neutral
walls.

**Flippers.** A flipper is a short charged segment from its hinge (`a`) to
its tip (`b`), solid, with a wall-like field (strength 30, range 2.5).
While you're its opposite colour and resting on it, it **rolls you to its
tip** at a steady 3 units/s and stops you there: contact friction drags you
toward that rolling speed instead of toward rest, like a conveyor belt,
slowing to zero over the last 0.4 units, so you settle exactly at the tip
and stay however long you wait. Flip to its colour while on it and it
**swings**: you're kicked straight off its surface at up to 17 units/s,
scaled by how far along it you are (full at the tip, nothing at the hinge;
never less than the usual 6 units/s release kick). The swing is drawn (the
lip snaps up 26° and falls back) but physically the flipper doesn't move;
the kick is the swing.

**Clamps and feel.**

- Drag: 25% of velocity per second, so motion settles and stays readable.
- Max speed: 22 units/s.
- Collisions push the orb out of solid things. Impacts bounce (0.8 off
  neutral things, so walls give a crisp pop; 0.3 off charged ones) unless
  slower than 0.6 units/s into the surface, so resting contact never
  jitters.
- Contact friction scales with how hard forces press you into a surface
  (coefficient 0.9). This is what makes you **cling** to something that
  attracts you, even with a black hole tugging sideways. Friction is
  applied before the orb moves each step, so it is truly static: a clinging
  orb stays exactly where it is however long you wait. (Until 2026-12-06 it
  was applied after the move, which let a sideways pull creep the orb along
  about 0.05 units a second; in 1.2 the black hole slowly dragged an idle
  orb off the entry gate until no tap could save it.)
- **Release kick.** When a flip makes something you're resting on repel
  you, you get an instant 6 units/s push straight off its surface on top of
  its field. Launches start at speed instead of easing out of contact, like
  letting go of a bubble under water.
- An exit gate counts as passed when you're within 0.06 of it while
  opposite in charge.

## Domain files

Domains are data: one JSON5 file per Domain in `domains/`, embedded in the game
at compile time and hot-reloaded on desktop. The format is in
[levels.md](levels.md). Each file carries a `solution` (tap times) that the
headless tests play to prove it can be finished, and the tests also check
that waiting without tapping can't finish it.

## Level 1

Each Domain introduces or combines one idea, with no tutorial text.
Difficulty ramps gently; orientation alternates so turning the phone becomes
part of the rhythm.

### Built

**1.1 "Flip" (landscape).** You start on the left, positive, clinging to a
negative entry gate. A neutral-walled corridor leads right to a positive
gate; the walls run all the way from gate to gate, so the gates read as
fixed ends of the corridor rather than paddles. One tap: you turn negative, the wall throws you off and the gate pulls
you through. Teaches: tap flips colour; like repels, opposite attracts; the
gate is the goal. Timing doesn't matter.

**1.2 "Slingshot" (portrait).** You arrive at the bottom left through 1.1's
positive gate, still negative and clinging to it. The exit is a *negative*
gate on the right of the top edge (it has to be negative: one tap makes you
positive). A black hole sits up and to the right of you. One tap: the gate
throws you right, the hole bends you round its far side, you bounce with a
pop off the right wall, and the gate pulls you in. Teaches: black holes pull
whatever your colour, and a near miss is a slingshot. Timing doesn't
matter, and the Domain stays winnable however long you wait before tapping
(the tests check a tap after 60 s, and that an idle orb doesn't move in
120 s).

**1.3 "Railgun" (landscape).** *New: rail.* You arrive top left through
1.2's negative gate, positive, inside a rail that runs two thirds of the way
across the top. The rail fires negative things right and positive things
left, so while you're orange it pins you against the gate you came in by:
the bright orange chevrons all point at you. One tap: you turn blue, the
blue chevrons light up pointing right, the gate kicks you off and the rail
accelerates you the whole length of its bed. You leave it at the speed cap,
fly across open space, curve slightly down past a black hole below your line
and hit the positive gate on the right edge. Teaches: rails, and that a
rail's direction is yours to choose. One tap; timing doesn't matter. A
second tap is punished: flip back to orange in flight and the rail brakes
you, the exit gate pushes you away, and the hole takes you. That sets up
1.4, where the second tap is the point. (Mark considered making 1.3 itself
need a mid-flight tap; on 2026-12-07 he chose to keep 1.3 one tap and put
that in 1.4, so each Domain introduces one idea.)

Possible later variant (Mark's idea, not built): charged rail *walls* that
pull an orb of the right charge forward faster and faster, instead of a
charge-gradient bed. They could combine with this rail; to be playtested
against this version first.

**1.4 "Changeover" (portrait).** You arrive at the bottom through 1.3's
positive gate, blue, pinned in a rail that fires orange up and blue down.
The exit is an *orange* gate slanted across the top right corner, and a
black hole waits on the left. The first tap turns you orange and fires you
up at the gate. Do nothing more and the gate bats you down-left into the
hole. Tap again once you're off the rail and you turn blue, so the gate pulls
you in instead (Mark's idea, 2026-12-07: the mid-flight tap is required and
the hole is the price of missing it). The window is forgiving: the second
tap works anywhere from 0.35 s to 1.1 s after the first, which is the whole
flight. Tapping straight away, deep in the rail, makes the rail drag you
back to the start to try again. Teaches: timing, and that a second tap
matters. Two taps.

**1.5 "Bumpers" (landscape).** *New: pole (bumper).* You arrive in the
top left corner through 1.4's slanted positive gate, blue. A blue bumper
sits low in the middle; the exit is a positive gate on the right half of
the top edge, hidden from the start by a neutral wall hanging from the top.
The first tap turns you orange and the gate fires you down at the bumper,
which pulls you in and holds you. Tap again and you're blue: the same bumper
kicks you off the side you're sitting on, up under the neutral wall, and
the gate pulls you in. Teaches: opposite pulls, same kicks; where you sit on
a bumper is where it fires you from; neutral things only block. The second
tap's timing doesn't matter once the bumper has you (tests check 1 s to
30 s). Tapping blue in mid-flight before you reach the bumper mostly sends
you back to the gate you came in by, to start again.

The sketch had orange *and* blue bumpers, with your colour choosing a route
round the block or into a dead end. In the simulation a second, orange
bumper pulled the orb off the good line from almost every position, and the
outcome swung wildly with a tap's timing, so 1.5 has a single bumper. Mark chose (2026-12-07) to keep one bumper.

**1.6 "Orbit" (portrait).** You arrive on the right edge through 1.5's
positive gate, blue. A big blue pole sits in the middle (strength 150 and
range 8 against a bumper's 40 and 5, so you loop round it instead of
landing on it). The first tap turns you orange and the gate fires you left
under the pole; it swings you up its left side, over the top and round, in
a loop that tightens and precesses each lap. Tap as you come up its left
side and you turn blue: the pole throws you off and the positive exit gate
at the top pulls you in. Tap at the wrong point and you're thrown back onto
the gate you came in by; tap to go round again. Each lap has a window
(about 0.6 to 1.4 s after the launch for the first, then roughly every
0.7 s, shrinking as the loop tightens); after about 7 s the loop decays
onto the pole, and a tap from there also returns you to the entry gate.
Teaches: orbits and escape timing. The sketch had a positive pole and a
negative orb; the colours are swapped because 1.5 delivers you blue.
Orbits work at the normal drag, so no per-Domain physics change was needed.

**1.7 "Flippers" (landscape).** *New: flipper.* You arrive on the left
edge through 1.6's positive gate, blue. A blue flipper is hinged in the
bottom right corner, its tip toward the middle; a black hole sits above
the middle, and the exit is a positive gate on the left half of the top
edge. The first tap turns you orange and the gate fires you right: the
hole bends you up, you bounce off the top and right walls, and the flipper
catches you and rolls you down to its tip, where you stay. Tap again and
you're blue: the flipper swings and kicks you up, past the hole's right
side, which slings you round into the gate. Kick too early, near the
hinge, and the kick is too weak: you drift back to the gate you came in by
to start again. Tap in mid-air on the way over and the hole takes you. The
second tap works from about the flipper's middle onward, and any time once
you're at the tip (tests check 3.6 s to 30 s after the first tap). Teaches:
flippers, and waiting for the tip. The sketch had a flipper low on each
side; one was enough, and the space between them only added ways to get
lost.

**1.8 "Turnabout" (portrait, then landscape).** *New: turn line.* The end
of Level 1 combines a rail, an orbit and a black hole, and turns the
screen part way through. The Domain is an L: a portrait column, then a
landscape strip along the bottom. You arrive on the right edge through
1.7's positive gate, blue, pinned in a short rail. The first tap turns you
orange and the rail fires you left, past a big blue pole that swings you
into an orbit (as in 1.6). Tap again as you come round the bottom and the
pole throws you right, across a dashed line: the screen turns (in slow
motion, so you can turn the phone), the strip opens out sideways, and the
gate at its far end pulls you in. Tap at the wrong point and you're thrown
back to the gate you came in by, or into the black hole in the bottom left
corner (which also catches you if the orbit decays onto the pole). The
first lap's window is 0.75 to 1.15 s after the launch; the second lap has
one too. The exit leads to Level 2, which doesn't exist yet, so for now
play goes back to the start of Level 1, with lives refilled.

## Not in the slice yet

Sound and haptics, a menu, saving progress, Android build glue (the code is
kept portable; see README), accelerometer-based landscape side.

## Open questions for Mark

1. **Landscape direction and rotation approach.** The game locks the phone
   to portrait and draws landscape Domains rotated, phone turned
   counterclockwise. OK, or should iOS rotate the interface (slower, OS
   animation, different per platform)?
2. ~~Black holes.~~ Decided 2026-12-06: lives (see Structure).
3. **Getting stuck.** Every Domain so far can always be recovered by tapping.
   Do you want a restart gesture anyway (e.g. two-finger tap), knowing it
   breaks "one input"?
4. **Edges.** Domain edges are solid neutral walls. Alternatively, leaving the
   Domain could restart it, which allows more open-looking Domains.
5. **End of the slice** loops back to 1.1 with no end card. Fine for now?
