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

## Visual language

The colours carry the rules, so they must read instantly.

| Thing        | Look                                                        | Rule                                  |
|--------------|-------------------------------------------------------------|---------------------------------------|
| Positive     | sunny orange `#FF991F`, light core `#FFD67A`                | repels positive, attracts negative    |
| Negative     | deep blue to indigo `#4D52F2`, light core `#999EFF`         | repels negative, attracts positive    |
| Neutral      | off-white `#EBE8DB`                                          | blocks, never pushes or pulls         |
| Black hole   | black disc, pale violet rim, specks spiralling in            | pulls you in whatever your charge     |
| Ground       | near-black slate floor with tiny twinkling stars             | nothing                               |

- The orb is drawn in its current polarity's colour, with a soft glow and a
  short trail that keeps the colour it had at each point, so you can see
  where you flipped. A flip pops the orb and sends out a ring in the new
  colour.
- Every charged thing has a faint **aura** in its colour that fades to
  nothing exactly where its force ends. You can read reach without text.
- Black holes cast a dark "shadow" over their pull radius, a little lensing
  glow, and specks spiralling in. The specks show that the pull doesn't care
  about charge.
- Gates are thicker than walls, have posts at both ends, and exit gates
  pulse. The gate you came in by (the entry gate) is dimmed.
- No text in play. Debug builds show the Field id in a corner, for
  development only.

## Structure

- The game is divided into **Levels**; a Level is a run of **Fields**
  (e.g. Field `1.2`). A Field may be one puzzle or several.
- Every Field ends at an **exit gate**. You pass through a gate by being the
  *opposite* charge to it, so it attracts you. While you share its charge it
  repels you and is solid.
- The Field you arrive in starts at the gate you left by, now an **entry
  gate**: it keeps its charge and position on screen, and you keep your
  polarity. It is a charged wall; you can't leave through it.
- The Field's edges are solid neutral walls. **(provisional)**
- Touching a black hole's core restarts the Field, polarity reset to the
  Field's start. There are no lives or score. **(provisional)**
- After the last Field of the slice, play continues from 1.1. **(provisional)**

### Orientation

Each Field is landscape or portrait, and the game sets it. The app is locked
to portrait, and **a landscape Field is drawn rotated a quarter turn**: the
player turns the phone counterclockwise (top to the left). Changing
orientation between Fields is a 0.7 s animation where the new Field swings
round into place, scaled to stay on screen.

This is done in our renderer rather than by asking iOS to rotate, so it's
instant, identical on iOS, Android and desktop, and needs no input mapping
(the only input is a tap anywhere). See `src/game/view.odin`.
**(provisional: one fixed direction; reading the accelerometer to pick the
side the player is holding is a later improvement)**

A mid-Field orientation change is sketched below (Field 1.8) but not built.

## Force model

The physics should feel good, not be real. All of it is in
`src/world/world.odin`, with the tuning constants at the top.

**Units.** World units, y down. A Field's short side is about 10 units. The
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
| wall | 0.18 (half thickness) | 30 | 3 |
| pole | 0.5  | 40 | 5 |
| gate | 0.2  | 40 | 6 |

**Black-hole gravity.** Toward the hole's centre, whatever your charge:

    accel = mass / (r^2 + 0.8^2)

with the softening `0.8` keeping it finite near the core, faded out
smoothly between 60% and 100% of its range (default 9) so it, too, has an
edge. Default mass 140; Field 1.2 uses 180. The core radius (0.65) is the
point of no return.

**Clamps and feel.**

- Drag: 25% of velocity per second, so motion settles and stays readable.
- Max speed: 22 units/s.
- Collisions push the orb out of solid things. Impacts bounce (0.55 off
  neutral things, 0.25 off charged ones) unless slower than 1.5 units/s, so
  resting contact never jitters.
- Contact friction scales with how hard forces press you into a surface
  (coefficient 0.9). This is what makes you **cling** to something that
  attracts you, even with a black hole tugging sideways.
- An exit gate counts as passed when you're within 0.06 of it while
  opposite in charge.

## Field files

Fields are data: one JSON5 file per Field in `fields/`, embedded in the game
at compile time and hot-reloaded on desktop. The format is in
[levels.md](levels.md). Each file carries a `solution` (tap times) that the
headless tests play to prove it can be finished, and the tests also check
that waiting without tapping can't finish it.

## Level 1

Each Field introduces or combines one idea, with no tutorial text.
Difficulty ramps gently; orientation alternates so turning the phone becomes
part of the rhythm.

### Built

**1.1 "Flip" (landscape).** You start on the left, positive, clinging to a
negative entry gate. A neutral-walled corridor leads right to a positive
gate. One tap: you turn negative, the wall throws you off and the gate pulls
you through. Teaches: tap flips colour; like repels, opposite attracts; the
gate is the goal. Timing doesn't matter.

**1.2 "Slingshot" (portrait).** You arrive at the bottom left through 1.1's
positive gate, still negative and clinging to it. The exit is a *negative*
gate on the right of the top edge (it has to be negative: one tap makes you
positive). A black hole sits up and to the right of you. One tap: the gate
throws you right, the hole bends you round its far side and up the right
wall into the gate. Teaches: black holes pull whatever your colour, and a
near miss is a slingshot. Timing doesn't matter.

### Sketches (not built)

New body kinds these need are marked *new*.

**1.3 "Railgun" (landscape).** *New: rail*, a corridor with a charge
gradient along it (drawn as chevrons): it fires positive things one way and
negative things the other. You rest inside a rail that pins you against its
closed end; one tap reverses it and fires you the length of the screen into
the gate. Teaches: rails, and that a rail's direction is yours to choose.
One tap.

**1.4 "Changeover" (portrait).** A rail fires you up toward a gate of the
*same* charge the rail needs you to be. Flip after leaving the rail, not
before (flip early and the rail drags you back). First Field where timing
matters, with a forgiving window, and where a second tap matters. Two taps.

**1.5 "Bumpers" (landscape).** Neutral blocks hide a straight line to the
gate; orange and blue *poles* (pinball bumpers) sit around them. Your
colour decides which bumpers kick you away and which you curve toward, so
one colour sends you around the obstacle and the other into a dead end
(from which a tap recovers you). Teaches: neutral things only block;
choosing a route by colour.

**1.6 "Orbit" (portrait).** A large positive pole in the middle. You're
launched past it while negative and fall into a loop around it. Tap at the
right point of the loop to turn positive and be flung off tangentially
toward the gate. Missing just means another lap. Teaches: orbits and escape
timing.

**1.7 "Flippers" (landscape).** *New: flipper*, a short charged lip on a
hinge, low on each side, pinball style. Same charge as you and it kicks you
up its angle; opposite and you cling and roll down to its tip. Combine:
cling, roll to the tip, flip to be kicked up past a black hole's slingshot
into the gate.

**1.8 "Turnabout" (portrait, then landscape).** The finale combines a rail,
an orbit and a black hole, and turns the screen mid-Field: *new: turn
trigger*, a line that when crossed rotates the Field (the same quarter-turn
animation, with a brief slow-motion so the player can turn the phone). The
exit gate leads to Level 2.

## Not in the slice yet

Sound and haptics, a menu, saving progress, Android build glue (the code is
kept portable; see README), accelerometer-based landscape side.

## Open questions for Mark

1. **Landscape direction and rotation approach.** The game locks the phone
   to portrait and draws landscape Fields rotated, phone turned
   counterclockwise. OK, or should iOS rotate the interface (slower, OS
   animation, different per platform)?
2. **Black holes.** Touching the core restarts the Field. Or should it be
   softer (e.g. spat back out at the entry gate)?
3. **Getting stuck.** Every Field so far can always be recovered by tapping.
   Do you want a restart gesture anyway (e.g. two-finger tap), knowing it
   breaks "one input"?
4. **Edges.** Field edges are solid neutral walls. Alternatively, leaving the
   Field could restart it, which allows more open-looking Fields.
5. **End of the slice** loops back to 1.1 with no end card. Fine for now?
