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
| Ground       | near-black slate floor with tiny twinkling stars (one block each) | nothing                          |

- **Pixelated look (Mark, 2026-12-07).** The game is drawn pixelated: the
  scene goes into a low-res texture and is blown up with nearest-neighbour
  sampling, in 4-point blocks (`pixel: 4`, `pixel_scope: "scene"`, the
  defaults in `src/game/settings.odin` and `playtest.json5`). The life dots
  stay sharp. Thin lines are widened to one block so they don't vanish, and
  every star is at least one block. `pixel: 0` brings back the smooth look
  for comparison; `pixel_scope: "stars"` pixelates only the starfield.
  Desktop keys: `X` steps the block size, `Z` swaps the scope.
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
- **Open edges.** Where an edge is open, the thin frame stops at a small
  neutral post on each side of the gap, and the floor darkens toward the
  gap over about a unit, so "no wall" reads as "nothing there". Leave
  through it and the orb carries on out, shrinking and fading, while the
  life dot drains. **(provisional: look)**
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
- The Domain's edges are solid neutral walls, except where a Domain from
  1.9 on leaves part of an edge **open** (a `void` in its file). Leaving
  through an open edge costs a life.
- **Lives** (Mark, 2026-12-06). You start each Level with 3 lives.
  Touching a black hole's core, or leaving through an open edge, costs one.
  If you have any left, the Domain restarts (polarity reset to the Domain's
  start). Losing the last one sends you back to the latest **checkpoint**
  of the current Level that you've reached, or else its first Domain, with
  a full 3 again. Domain 1.9 is Level 1's checkpoint (Mark, 2026-12-07), so
  running out in the hard Domains doesn't mean replaying the tutorial.
  The count is `lives` in `playtest.json5`; on desktop
  `LIVES=5 scripts/run_desktop.sh` overrides it. To be tuned in playtesting.
  - Lives carry over from Domain to Domain within a Level; finishing a
    Domain doesn't give one back.
  - Lives refill whenever an exit leads into the first Domain of a Level
    or into a checkpoint. That covers 1.8 to 1.9, and the end of Level 1:
    1.11's exit loops back to 1.1, which counts as starting Level 1 again,
    so you get a full 3.
  - The desktop dev keys N and P (skip Domain) refill lives; R (restart)
    doesn't cost one. Neither exists on the phone.
  - There is no score.
  - **Stuck detection** (2026-12-07, `src/game/stuck.odin`): when the orb
    has stopped, or is creeping to a stop, somewhere no tap can ever move
    it again, it pulses three times (a white ring, a low tick and a soft
    buzz each, over 1.2 s) and fizzles out where it sits, costing a life
    like any other death. It's exact, not a timer: from the orb's state the
    game plays two futures side by side, as you are and flipped, and only
    calls it stuck if your colour makes no difference anywhere along the
    rest of the path, the path reaches nothing, and the orb comes to rest.
    A slow crawl that still gets somewhere never counts. It also waits
    until the orb has been crawling (under 0.6 units/s) for 1.5 s.
    Where it can happen in Level 1: 1.1 after a double tap at launch 0.13
    to 0.15 s apart; rarely 1.5, 1.7, 1.8, 1.9, 1.11 (about 6% of random
    1.9 plays that stop tapping, mostly as orange in the upper left).
    1.9's common case (an extra tap in the first flight, then stopping,
    about 1 random run in 3) was tuned away before TestFlight: the launch
    gate's field now reaches up the table (range 9, strength 30) and draws
    a blue floater down onto the orange flipper, whose kick then sends you
    out of the open corner (a quick, readable lost life instead of a
    15-second stall). `stuck:
    false` in `playtest.json5` turns it off. No restart gesture (long
    press) unless Mark asks for one.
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
of Level 1 as built combines a rail, an orbit and a black hole, and turns the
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
one too. The exit leads to 1.9. (Its gate moved up from y 12-17 to
11.5-15 on 2026-12-07 so that you arrive in 1.9's bottom right corner; the
solution and window are unchanged.)

**1.9 "Pinball" (portrait).** *The first hard Domain, and Level 1's
checkpoint. Combines: a gate launch (1.1), flippers (1.7), the mid-flight
tap (1.4); first open edge.* You arrive in a pocket in the bottom right
corner through 1.8's positive gate, blue. A blue flipper is hinged on the
left wall near the bottom and an orange one on the pocket's wall, tips
pointing in; a slanted wall cuts across the top right corner; the exit is
a *negative* gate low on the right edge, with a short range (1.5), and the
top left corner is open: no wall along the first 3 units of the top edge
or the first 6 of the left edge.

- *Solution (3 taps).* Tap 1 (any time): orange, the gate fires you up,
  the slanted wall banks you down across the table, and the blue flipper
  catches you and rolls you to its tip (about 5 s in all). Tap 2 (at the
  tip, any time): blue, the flipper kicks you up and right at the exit,
  which pushes you away while you're blue. Tap 3, in flight, 0.2 to
  0.45 s after the kick: orange, and the exit pulls you in.
- *Failure modes.* Miss tap 3 (too soon, too late, or not at all) and the
  exit throws you up and left, off the slanted wall and out of the open
  corner: a life. Tests play all three.
- *Forgiving parts.* A tap during the long first flight is safe: you float
  near the top, and another tap brings you back down onto the flipper. A
  kick from short of the tip mostly still works.

How it differs from the sketch (2026-12-07): the sketch had an orange
bumper to land on after the kick, a black hole, and the drain between the
flippers. In the simulation the bumper catch and the hole made the outcome
swing wildly with tiny changes to the layout (the same problem as 1.5's
second bumper): a layout that worked stopped working when its numbers
were rounded to two decimals. So the third tap became a 1.4-style
mid-flight tap into the exit, which holds up, and the open edge moved from
between the flippers to the top left corner, because there's no gravity:
nothing ever fell into a drain at the bottom. The layout was chosen by
searching thousands in the simulation and keeping one whose solution,
window and failures survive every coordinate being nudged by up to 0.03.
The orange flipper is part of the table's shape: its field bends the kick
toward the exit, and without it every kick misses. The exit's place puts
1.10's entry on its top edge (landscape x 10 to 13.5), not its left edge
as sketched below. The exit leads to 1.10.

**1.10 "Relay" (landscape).** *The second hard Domain. Combines: rails
(1.3), a bridge with open edges above and below, black hole (1.2), and two
quick timed taps (1.4, harder).* You arrive on the top edge through 1.9's
negative gate, orange, pinned in a short rail that fires blue down. Below
it a slanted wall points left, across a bridge: the middle of the Domain
has no wall above or below it, with an orange pole over the open top and a
black hole on the open bottom. On the far side a corner wall and a rail up
the left side that fires orange up, and the exit, a *positive* gate, in
the top left corner.

- *Solution (3 taps).* Tap 1 (any time): blue, the rail fires you down
  and the slanted wall throws you left across the bridge. Tap 2, as you
  reach the far side (1.12 to 1.33 s after tap 1): orange, so the left
  rail fires you up instead of down. Tap 3, right away (0.15 to 0.35 s
  after tap 2): blue, and the exit pulls you in. Taps 2 and 3 are a quick
  double tap with its own rhythm, which is what makes it hard.
- *Failure modes, all a life.* No tap 2: the left rail pushes you down and
  the hole takes you. Tap 2 too early, over the bridge: the hole. Too
  late: you bounce back over the bridge and out. Stay orange (no tap 3, or
  too late): the exit throws you back across the bridge and out the bottom
  or into the hole. Tests play all four.

How it differs from the sketch: the sketch had an orbit round a big blue
pole for the third tap. Orbits are chaotic (1.6 and 1.8 needed careful
sweeps), and the entry moved to the top edge, so the third tap became the
second half of a double tap into the exit instead. The orange pole over
the bridge mostly matters for early swaps. Like 1.9, the layout came from
a search in the simulation and keeps both windows when every coordinate
is nudged by up to 0.03. The right third of the Domain is empty because
the entry has to sit where 1.9's exit was. The exit leads to 1.11.

**1.11 "Horizon" (portrait, then landscape), the end of Level 1.**
*Combines: rails (1.3), flippers (1.7), the turn (1.8), open edges and a
timed tap past a pole.* You come out of 1.10's gate blue, high on the
right of a tall column (the top left corner of the landscape screen you
just left), pinned in a short rail as in 1.8. A corner wall sits in the
top left, the left side is open for part of its height, and a blue
flipper waits low on the left. Under the rail a slanted wall, and below
the middle a turn line. Past it, the screen turns (in slow motion) to a
landscape strip along the bottom, open above and below in the middle,
with an orange pole over the gap and a negative exit at the far end.

- *Solution (3 taps).* Tap 1: orange, the rail fires you left, the corner
  wall drops you down the left side, and the flipper catches you and
  rolls you to its tip. Tap 2 (at the tip, any time): blue, the flipper
  kicks you up and right, the wall under the rail bounces you straight
  down across the turn line, and in the strip a slanted wall sends you
  along it toward the exit. Tap 3, as you pass the pole, 2.0 to 2.2 s
  after the kick in simulation time (the slow motion of the turn adds
  about 0.6 s on the clock, so about 2.6 to 2.8 s as you feel it):
  orange. The pole's pull before and its push after cancel out, and the
  exit pulls you in. Level complete; the exit loops back to 1.1.
- *Failure modes.* Stay blue and the pole pulls you out the open top of
  the strip. Swap early and it pushes you out the open bottom. Kick
  before you land and you drift out the open left side of the column.

How it differs from the sketch: the sketch had a five-tap chain through
a big black hole, two bumpers and a decoy pole. Bumper catches and hole
slingshots are chaotic in the simulation (the same lesson as 1.9), and a
four-tap version with a second rail firing you down across the turn line
never held up either. This version keeps only parts that behave the same
every time: rails, walls, the flipper and the turn. All of the tension
is in the last tap, which is the only timed one, and it works the same
whenever you make the kick and survives every coordinate being nudged by
up to 0.03. The strip runs along the bottom rather than the top, and the
exit is at its far end rather than its near end, because that's where
the kick naturally goes.

### Proposed: the hard end of Level 1

**Status: sketch, approved by Mark 2026-12-07 to build one at a time. 1.9
and 1.10 are built (see "1.9 "Pinball"" and "1.10 "Relay"" above, which
replace their sketches here), and so is 1.11 (see "1.11 "Horizon"",
which replaces its sketch).**
Layouts, numbers and windows are targets; as with 1.5 and 1.7, the
simulation will move things, and anything that turns chaotic gets
simplified before it's committed.

Domains 1.1 to 1.8 teach one idea each and are forgiving: a mistake almost
always sends you back to the gate you came in by, for free. That makes
Level 1 quick and easy, and the 3 lives are rarely touched. Three more
Domains, 1.9 to 1.11, close Level 1 by combining what you've learned into
something hard, and they are where mistakes cost lives:

- **They introduce no new body.** Every piece is one you've already met.
  The new thing is how the pieces combine, and the stakes.
- **Open edges.** Part of the Domain's edge has no wall. Leave through it
  and you lose a life, exactly as if a black hole had taken you. This is
  the only engine addition the three need (see "Engine support" below).
- **More taps, tighter windows.** 3, 3 and 5 taps. A timed tap's window
  aims for 0.25 to 0.4 s (Level 1's were 0.4 to 0.75 s), never under
  0.25 s, because a tap on a phone isn't frame-exact.
- **Checkpoint at 1.9** (Mark, 2026-12-07). Lose your last life in 1.9,
  1.10 or 1.11 and you restart at 1.9 with 3 lives, not at 1.1, so running
  out doesn't mean replaying the tutorial. Arriving at 1.9 from 1.8 also
  refills lives. Engine: a Domain can be marked a checkpoint (`checkpoint:
  true`), and the last-life rule sends you to the latest checkpoint passed
  in the Level, else its first Domain.
- **Safe places to think.** Every Domain still has spots where you rest
  and can wait as long as you like (clinging to a bumper, sitting at a
  flipper's tip). Only the moves between them are timed, so it's hard but
  never rushed.
- **Mistakes cost a life, not a reset.** The failure that used to send you
  back to the entry gate now drops you into a hole or off an open edge.
  A first-time player should lose about one life per Domain, so 3 lives is
  tight but fair across the three; that's what playtesting will check.

Orientation keeps alternating: 1.8 ends landscape, 1.9 is portrait, 1.10
landscape, and 1.11 is portrait then turns landscape for its last move.

```
1.9 "Drain" (portrait)      1.10 "Relay" (landscape)
┌[− exit]─[+ entry]┐        ┌──────┐· · · · · · ·┌────[+ exit]───┐
│                 │        [−]rail 1▶      ●     │      ◉        │
│                 │        [−]════▶         pole │ rail 2▶  big  │
│    ●       ◎    │         └──────┘      ◎ hole └───────────────┘
│  bumper   hole  │                 · · · · · · ·
│                 │        bridge open above and below
│╲orange   blue╱  │
└─╲ · drain · ╱───┘

1.11 "Horizon" (portrait, then landscape after the turn)
┌[− exit]──────────────────────────╱ orange flipper┐  ← strip
┄┄┄┄┄┄┄┄┄┄┄┄ turn line ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┘
│  ◉ decoy          │
·            ● O1   ·
·      ◎ HOLE       ·   (sides open)
·  ◉ B1             ·
│   ◀══ rail ══[+ entry]
└───────────────────┘
```

(Rough; not to scale. ● orange, ◉ blue, ◎ black hole, · · open edge.)

**1.9 "Drain" (portrait).** *Combines: flippers (1.7), bumpers (1.5),
black hole (1.2); first open edge.* You arrive at the top through 1.8's
positive gate, blue. The bottom is a pinball table: an **orange flipper**
hinged in the bottom left corner and a **blue flipper** in the bottom
right, tips pointing in, and between the tips the bottom edge is open:
the drain. Halfway up on the left there's an orange bumper; a small black
hole sits on the right, and the exit is a *negative* gate on the left of
the top edge, beside the gate you came in by.

- *Solution (3 taps).* Tap 1: you turn orange, the gate drops you, and
  the blue flipper catches you and rolls you to its tip. Tap 2 (at the
  tip, any time): you turn blue, the flipper kicks you up and left, and
  the orange bumper pulls you in and holds you. Tap 3 (any time): orange,
  the bumper kicks you up, past the hole's pull, and the blue exit pulls
  you in.
- *Failure modes.* Kick before you reach the tip and the kick is too weak:
  you fall into the drain (a life). The hole bends a kick from the wrong
  side of the bumper back down toward the flippers.
- *The skill it adds: the nudge.* A fall isn't lost yet. Each flipper only
  catches the opposite colour, so if you're dropping toward the orange
  flipper, tap to be blue and it catches you; toward the blue one, be
  orange. A good player saves a bad kick with a mid-air tap, which no
  earlier Domain asks for. This is what makes two flippers worth it here,
  where 1.7 needed one.
- The exit's place (portrait x about 1 to 4 on the top edge) puts 1.10's
  entry on its left edge.

**1.10 "Relay" (landscape).** *Combines: rails (1.3), the mid-flight
tap (1.4), orbit (1.6), black hole (1.2); open edges top and bottom.* You
arrive on the left edge, orange, in a rail that fires blue right. The
middle third of the Domain is a bridge with no walls above or below it: a
black hole sits on the open bottom edge, an orange pole near the open top.
On the far side a second rail fires *orange* right (and blue back left),
and beyond it a big blue pole sits under an orange exit gate on the top
edge.

- *Solution (3 taps).* Tap 1: blue, rail 1 fires you right at full
  speed across the bridge; as blue, the orange pole above holds you up
  against the hole below. Tap 2, mid-flight, just before rail 2: orange,
  so rail 2 boosts you instead of braking you. Rail 2 hands you into an
  orbit round the big blue pole. Tap 3, on the right part of a lap: blue,
  the pole throws you up and the orange exit pulls you in.
- *Failure modes.* Tap 2 too early: you're orange over the bridge, the
  orange pole pushes you down and the hole takes you. Too late: rail 2
  brakes you and throws you back over the bridge with no speed, into the
  hole or off the bottom. Tap 3 at the wrong point of the orbit: you're
  flung off the open top edge, or back down into the bridge. A dead orbit
  decays onto the pole, and from there a tap still gets you a weak, safe
  launch to try again (as 1.6).
- *Windows.* Tap 2 about 0.3 s wide (it's the hard one). Tap 3 like 1.6's
  first lap, then shrinking.
- This is the 1.4 lesson with teeth: there, missing the second tap dropped
  you into a hole one Domain after you'd learned it. Here the window is
  between two bad outcomes.

**1.11 "Horizon" (portrait, then landscape), the end of Level 1.**
*Combines: everything; the turn (1.8) closes it.* You arrive low on the
right edge, blue, pinned in a short rail as in 1.8. A big black hole fills
the middle of the column, and the side edges are open for most of its
height. Round the hole sit a blue bumper (B1, low left) and an orange
bumper (O1, upper right). Above them a blue **decoy** pole guards the way
to a turn line near the top. Past the turn, the screen swings landscape
and a strip along the top opens out, with an orange flipper at its right
end and a negative exit gate at its far left end.

- *Solution (5 taps).* Tap 1: orange, the rail fires you left along the
  bottom and the hole curls you up onto B1, which holds you. Tap 2 (any
  time): blue, B1 kicks you up and right, a slingshot round the top of the
  hole onto O1, which holds you. Tap 3 (any time): orange, O1 kicks you up
  and left toward the decoy. Tap 4, mid-flight: blue, so the decoy pushes
  you up and over instead of grabbing you; you cross the turn line and the
  screen turns (in slow motion) to the top strip, where the orange flipper
  catches you and rolls you to its tip. Tap 5 (at the tip, any time):
  orange, the flipper kicks you down the strip and the blue exit pulls you
  in. Level complete.
- *Failure modes.* Tap 4 too early: the decoy pushes you away sideways,
  off the open edge. Too late: it pulls you in, and from it the hole takes
  you. Kicks from the wrong side of a bumper (from hitting it off-centre)
  go into the hole or off the sides; the layout should make each bumper's
  catch land you on the right side, so the timed taps are 1 and 4 only
  (tap 1 just has to be made; tap 4 has the window).
- *Rhythm.* Kick, hold, kick, hold, kick-dodge, turn, kick: three places
  to rest and breathe, two moments of real tension, and a payoff that
  shows off the turn once more.

**Engine support.** Built with 1.9: 1 (open edges), 2 (`fails`), 4
(checkpoints) and 5 (1.8 leads to 1.9). Built with 1.10: 3 (`windows`,
with `[0, 0]` for an untimed tap). Built with 1.11: 1.10 leads to 1.11,
whose exit loops back to 1.1. Windows and solutions are in simulation
time; the flow tests now tap in simulation time too, since a mid-Domain
turn's slow motion stretches the clock.

1. **Open edges.** A new body kind, `void`: a segment lying on an edge of
   the region in play, where that edge has no wall. Its validator checks
   it lies on an edge. Crossing it (the orb's centre past the edge) is a
   new outcome, `Out`, handled exactly like a black hole: lose a life,
   restart the Domain or, on the last life, go back to the start of the
   Level. Looks: the wall stops at a small neutral post on each side of
   the gap; beyond the gap the starry floor fades to black over about a
   unit, so "no wall" reads as "nothing there". Leaving shows the orb
   shrinking and fading as it goes, while the life dot drains (as with a
   hole). Regions from a turn line can have open edges too (1.11's column
   sides), so a `void` belongs to whichever region its segment lies on.
2. **Tests for failure modes.** An optional `fails` list in the Domain
   file: tap sequences that must cost a life (`[[0.5, 0.6], [0.5, 1.4]]`
   for "tap 2 too early" and "too late"). The tests play each one and check
   it ends in a hole or out of bounds. This pins down the failure modes
   described above, not just the solution.
3. **A window per timed tap.** `window` covers only the last tap now;
   1.10 and 1.11 have a hard tap in the middle. Proposed: `windows`, a
   list with one `[from, to]` (or `null` for untimed) per tap.
4. **Checkpoints**: the `checkpoint` key above, and the flow tests
   extended to cover it.
5. **1.8's exit** leads to 1.9 instead of back to 1.1, and 1.11's exit
   takes over the loop back to Level 1's start (refilling lives).

Nothing else is needed: the camera stays as it is (each Domain fits the
screen; 1.11's two parts use the existing turn).

**Later, not in this proposal.** Polish for the slice, which reads as
"real game" more than more Domains do: sound and haptics on flips, pops,
gate entry and life loss; a small screen shake and particle burst on gate
entry; a title screen; and a clear "Level complete" moment after 1.11.
Then one Domain teasing Level 2 with a new element, to show the game keeps
growing.

## Sound

Mark chose (2026-12-07) **sound effects only, no music**. Every sound is
synthesized in code (`src/game/audio.odin`), nothing loaded from disk, so no
asset licences. The mixer and iOS latency reading come from Sinefield. Style
matches the pixel look: chiptune-ish square, pulse and triangle waves and
noise.

Sound carries polarity the way colour does: positive is higher and brighter
(pulse waves), negative lower and rounder (triangle waves).

| Event                          | Sound                                                        |
|--------------------------------|--------------------------------------------------------------|
| Tap (polarity flip)            | Two-note blip, up a fourth to positive, down one to negative |
| An exit gate pulling you       | Live hum (two notes a fifth apart) climbing an octave as you near it |
| Gate entry                     | Bright four-note rising arpeggio                             |
| Wall or edge bounce            | Click, louder for harder hits; silent below 0.8 units/s      |
| Charged pole (bumper) bounce   | Springy "boing"                                              |
| Flipper kick                   | Thwack, louder the nearer the tip                            |
| On a rail                      | Live buzz, pitch rising with speed                           |
| Near a black hole              | Live low rumble, swelling as you near it, from 1.6× its range; plus a rush of air as you fly past fast |
| Into a black hole              | Falling "wah" into a thump                                   |
| Off an open edge               | Falling whistle                                              |
| Last life lost                 | Slow four-note fall, just after the above                    |
| Turn line (1.8, 1.11)          | Whoosh; sounds started during the slow-mo play 30% lower     |
| Level 1's last gate (1.11)     | Short fanfare instead of the arpeggio                        |

Playtest knobs in `playtest.json5`: `volume`, `sfx_volume` (0 to 1) and
`mute`. First playtest (Mark, 2026-12-07): wall hits louder, rail buzz
quieter, black hole rumble heard from 1.6 times its field's range, and
`sfx_volume` defaults to 0.6. On iOS the "ambient" audio session means the ringer switch silences
the game and the player's own music keeps playing.
`odin run tools/audio_preview -- out_dir` renders Level 1 and a few deaths
to WAV with no device, and prints when each sound starts.

## Juice

Started 2026-12-07 (`src/game/juice.odin`). Every effect lands on a sound
from the table above, at the same simulation step, so you see and hear it
together. **(provisional: all amounts, pending Mark's playtest)**

| Moment                     | What you see                                                         |
|----------------------------|----------------------------------------------------------------------|
| Domain starts or restarts  | Motes in the orb's colour gather into it as it fades in              |
| Tap                        | The orb sheds a few specks of the colour it just left (plus the existing ring) |
| Hard bounce                | Sparks off the surface (white off walls, the body's colour off charged things); hits over 3.5 units/s also shake the screen a little |
| Flipper kick               | Sparks in the flipper's colour and a shake, both bigger nearer the tip |
| Into an exit gate          | A short freeze (hit-stop, 0.05 s), the gate flashes white, sparks in its colour and white, a small shake |
| Into a black hole          | Freeze (0.08 s) and a shake; the orb sheds specks that are pulled in as it spirals; when it's swallowed (on the sound's thump) the hole spits a burst of specks and the screen shakes again, harder on your last life |
| Off an open edge           | Freeze, shake, and debris thrown back along the gap                   |
| Level complete (1.11's gate) | Longer freeze (0.12 s), a white screen flash, two shockwave rings (orange, then blue) across the screen, sparks in both colours that fly on over the next Domain, the stars streak outward, and the Domain holds for 1.2 s (the length of the fanfare) before it fades |

- **Tap timing is untouched.** The simulation never sees any of this.
  Hit-stop only happens when play in a Domain has ended (a gate, a hole,
  an edge), never on bounces or kicks, where it would shift the timed taps
  of 1.4, 1.9, 1.10 and 1.11. Particles run on the game's clock, so they
  slow down with the turn line's slow-mo.
- **Readable at pixel 4.** Particles are at least one block. Shake moves the
  picture in whole blocks, so it stays crisp, and it never moves the life
  dots.
- Playtest knobs in `playtest.json5`: `juice` (all of it on or off, to
  compare), `shake` and `particles` (0 to 2, 1 is the tuned amount),
  `hit_stop` and `flash` (on or off).
- `SIM_TAPS=1 odin run tools/shot -- ...` takes tap times in simulation
  time, like a Domain's `solution`, so frames of 1.8 and 1.11 line up.

## Title screen

Mark chose "Line" (2026-12-07) from eight candidates (frames in project
files `shots/title/`): TINY MONOPOLE on one line in off-white pixel lettering
(our own 5x7 font, one font block = one pixel-look block), set sideways along
Domain 1.1 so you turn the phone to read it, the same turn 1.1 asks of you.
Under it, TAP TO START fades in and out every 1.8 s (never fully dark).

- The live Domain sits under a dark scrim; the real orb is drawn over it, so
  it's the only bright orb. Orb-shaped O's were tried and dropped: they
  competed with the real orb.
- The Domain is held still while the title is up. The first tap only
  dismisses it (no flip); it fades out over 0.4 s and the lives row pops in.
- `title: false` in `playtest.json5` skips it. `tools/title_shot` renders it.

## End card

After the Level's last gate (1.11's), the Level-complete moment plays as
before (Juice), then 1.1 turns in under a scrim with a card over it, laid out
like the title, along the Domain (`src/game/end_card.odin`):

    LEVEL 1 CLEAR
    TIME 4:07          (M:SS; under a minute 0:42.3)
    LIVES ● ● ○        (pips in the orb's colour, as you went through the gate)
    LEVEL 2 COMING SOON
    TAP TO CONTINUE

- **TIME** is this run of the Level: from play starting in its first Domain
  to its last gate. Losing your last life before the checkpoint sends you
  back to 1.1 and restarts the clock; the 1.9 checkpoint keeps it running.
  Title and card time don't count; hit-stops and slow motion do.
- Taps are ignored for the first second, so the taps that finished the Level
  don't dismiss it unread; TAP TO CONTINUE appears once a tap counts. The
  tap only dismisses it (no flip), the lives row pops back in full, and
  1.1 plays as usual.
- Heading, time and lives sit in 1.1's corridor; the tease and prompt hang
  under its lower wall. The heading drops to half size on small phones.
- `end_card: false` in `playtest.json5` loops straight to 1.1 as before.
  `END_CARD=1 odin run tools/title_shot -- ...` renders it with sample stats.
- No best time yet: that needs saving progress, which isn't in the slice.

## Haptics

Started 2026-12-07 (`src/game/haptics.odin`; iOS side `ios/haptics.m`, Core
Haptics, since SDL3 has no phone haptics on iOS). Mark's first playtest (2026-12-07): about 22% stronger
than first tuned, as below.

| Moment | What you feel |
|---|---|
| Bounce off a wall | A crisp tick, as hard as the hit (intensity 0.25 to 0.97, same threshold and loudness as the tick sound), at most one per 0.05 s so rolling along a wall doesn't hum |
| Bounce off something charged | A softer, duller tap (0.37 to 0.97) |
| Flipper kick | A firm tap, 0.75 to 1, harder nearer the tip |
| Close pass by a black hole (Mark, 2026-12-07) | A faint, low continuous rumble that follows the audio rush (closeness times speed), weighted again by closeness so only close passes count: peaks about 0.19 on 1.2's slingshot, 0.14 on 1.3 and 1.7, barely there elsewhere. Always below the lightest bounce tap |
| Into a black hole (Mark, 2026-12-07) | A low rumble that builds from 0.25 to 0.6 as the orb spirals in, then a full-strength dull thump when it's swallowed (on the sound's thump and the burst) |
| Off an open edge | One sharp, firm hit (0.95), then nothing: a drop, where the hole is a pull |
| Losing your last life | After the thump or the drop, the longest and heaviest: a low rumble from 0.75 fading out over 1.4 s as the screen goes dark and play turns back to the checkpoint or 1.1 |

- Like the rest of the juice, haptics never touch the simulation.
- Knobs in `playtest.json5`: `haptics` (on/off), `haptic_strength` (0 to 2,
  deaths included), `rumble_strength` (0 to 2, the near-a-black-hole rumble
  alone).
- `odin run tools/haptics_report` prints, per Domain's solution, how many
  taps, the hardest, and the rumble's peak, without a phone.
- Haptics play with the ringer switch on silent. iPads have none.

## Not in the slice yet

A menu, saving progress, Android build glue (the code is
kept portable; see README), accelerometer-based landscape side.

## Open questions for Mark

1. **Landscape direction and rotation approach.** The game locks the phone
   to portrait and draws landscape Domains rotated, phone turned
   counterclockwise. OK, or should iOS rotate the interface (slower, OS
   animation, different per platform)?
2. ~~Black holes.~~ Decided 2026-12-06: lives (see Structure).
3. ~~Getting stuck.~~ Built 2026-12-07: stuck detection (see Structure).
   Level 1 can get stuck after all (slow drifts out of every field's
   reach). A restart gesture is still open if playtesters want one.
4. **Edges.** Domain edges are solid neutral walls. The proposed 1.9 to
   1.11 open parts of them, and leaving through an opening costs a life.
   OK to keep 1.1 to 1.8 fully walled (forgiving), with open edges only
   from 1.9 on?
6. **Approve the hard Domains** (1.9 "Drain", 1.10 "Relay", 1.11
   "Horizon")? Any to drop, swap or reorder before they're built?
7. ~~Where you restart after the last life.~~ Decided 2026-12-07: 1.9 is
   a checkpoint (see the hard-Domain proposal).
5. ~~End of the slice.~~ Decided 2026-12-07: an end card (see End card).
