# Domain file format (proposal)

One file per Domain, in `domains/`, named after its id (`domains/1.2.json5`).
The game finds Domains by the `id` inside, not by file name.

The format is **JSON5**: JSON with comments, unquoted keys and trailing
commas. Odin's `core:encoding/json` parses it straight into the structs in
`src/world/world.odin`, so there is no hand-written parser to maintain, and
any editor can syntax-highlight it.

## How it's loaded

- **Phone and release builds:** every file in `domains/` is embedded in the
  binary at compile time (`#load_directory`). No bundle resources, and a
  Domain can't go missing at run time. Xcode's pre-build step rebuilds the
  Odin library each time, so edited Domains are picked up on the next Run.
- **Desktop dev builds** (`scripts/run_desktop.sh`): the game reads `domains/`
  from disk and **reloads within half a second of a save**, restarting the
  current Domain. A file with an error logs it and the game keeps the old
  data until you fix it.
- **Tests** (`odin test tests/domains`): every Domain must parse and validate,
  its `solution` must reach an exit, not tapping must not, and every exit
  must lead to a Domain that exists.

## Example

```json5
// Domain 1.2: "Slingshot"
{
  id: "1.2",
  orientation: "portrait",          // "landscape" or "portrait"
  size: [9.5, 20],                  // world units; must match the orientation
  start: { at: [0.55, 17.5], charge: "neg" },
  bodies: [
    { kind: "gate", role: "entry", charge: "pos", a: [0, 15.75], b: [0, 19.25] },
    { kind: "hole", at: [4.0, 15.0], strength: 180 },
    { kind: "gate", charge: "neg", a: [5.75, 0], b: [9.25, 0] },  // exit
  ],
  solution: [0.5],                  // tap times (s) that solve it; for tests
}
```

## Reference

Coordinates are world units with **y pointing down** (like the screen). The
short side of a Domain is about 10 units; phones are about 2.17:1, so
`[20, 9.5]` (landscape) and `[9.5, 20]` (portrait) fill the screen with a
small margin. The Domain's edges are always solid neutral walls.

### Domain

| Key           | Type                     | Notes                                                                                   |
|---------------|--------------------------|-----------------------------------------------------------------------------------------|
| `id`          | string                   | `"1.2"`. Required.                                                                      |
| `orientation` | `landscape` / `portrait` | The game sets the screen to this.                                                       |
| `size`        | `[w, h]`                 | The whole Domain, world units.                                                          |
| `region`      | `[x, y, w, h]`           | Optional. The part in play at the start (its edges are the walls, and the screen shows it). Default `[0, 0, w, h]`. Landscape needs `w >= h`; portrait `h > w`. |
| `start`       | `{at, charge}`           | Where the orb starts and its polarity (`pos` or `neg`). Put it touching the entry gate. |
| `bodies`      | list                     | Everything in the Domain.                                                               |
| `solution`    | list of seconds          | Tap times that finish it. Tests only.                                                   |
| `window`      | `[from, to]` seconds     | Optional. The last tap of `solution` works anywhere this long after the tap before it. Tests check it. |
| `windows`     | list of `[from, to]`     | Optional, one per `solution` tap (`[0, 0]` for untimed). Tap *i* works anywhere this long after tap *i-1*, the later taps keeping their gaps. Tests check each. Times are simulation time, which a mid-Domain turn's slow motion stretches on the clock. |
| `fails`       | list of tap lists        | Optional. Mistakes the Domain punishes: each tap sequence must cost a life (black hole or open edge). Tests check it. |
| `checkpoint`  | bool                     | Optional. Losing your last life here, or in a later Domain of the same Level, restarts you here instead of at the Level's first Domain. Arriving here refills lives. |

### Bodies

Every body has a `kind`. Keys left out take the kind's default.

| Key        | Applies to       | Meaning                                                                        |
|------------|------------------|--------------------------------------------------------------------------------|
| `kind`     | all              | `wall`, `pole`, `gate`, `hole`, `rail`, `flipper`, `turn`, `void`              |
| `charge`   | wall, pole, gate, rail, flipper | `pos`, `neg`, or `neutral` (default). Gates and flippers must be charged. Rails: the charge fired from `a` to `b` (default `pos`); the other charge goes from `b` to `a`. |
| `a`, `b`   | wall, gate, rail, flipper, turn, void | The segment's two ends (a rail's centre line; a flipper's hinge and tip; a turn line; an open stretch of edge). |
| `at`       | pole, hole       | Centre.                                                                        |
| `radius`   | all              | Disc radius, or half a segment's thickness. Holes: the core you mustn't touch. Rails: half the bed's width. |
| `strength` | all              | Peak acceleration at contact (charges), mass (holes), or a rail's constant push. |
| `range`    | all but rail     | How far the body's field reaches, from its surface to the orb's edge.          |
| `role`     | gate             | `exit` (default) or `entry` (the gate you came in by; a charged wall).         |
| `next`     | exit gate        | Id of the Domain it leads to. Empty: back to the start of the slice.           |
| `region`   | turn             | `[x, y, w, h]`: the part in play once the orb crosses the line. Its shape sets the new orientation. |

Defaults:

| kind | radius | strength | range |
|------|--------|----------|-------|
| wall | 0.18   | 30       | 3     |
| pole | 0.5    | 40       | 5     |
| gate | 0.2    | 40       | 6     |
| hole | 0.65   | 140      | 9     |
| rail | 0.6    | 22       | (none: acts only inside its bed) |
| flipper | 0.14 | 30      | 2.5   |
| turn | (none: a line, not solid, no field) | | |
| void | (none: an opening, not solid, no field) | | |

A rail is not solid and has no walls of its own: line it with neutral walls,
and close one end with a gate or wall if it should pin you.

A `void` is an **open edge**: a stretch of an edge of the region in play (or
of a turn's region) with no wall. It must lie exactly along that edge. The
orb passes through it, and once its centre is past the edge it's out: that
costs a life, like a black hole.

## Growing the format

New kinds slot in as new `kind` values with their own keys, as `rail`,
`flipper` and `turn` did. (The sketch had flippers as `at`, `angle`,
`length`; `a`/`b` matches every other segment. A turn's orientation comes
from its region's shape rather than a separate key, so they can't
disagree.) If a Level ever wants a visual editor, this format is simple
enough to export to from one.

## Tuning loop

1. `scripts/run_desktop.sh` (or `START_DOMAIN=1.2 scripts/run_desktop.sh`).
2. Edit `domains/1.2.json5` and save; the Domain restarts with the change.
3. `odin run tools/tune -- domains/1.2.json5 0.5` plays it headless with a
   tap at 0.5 s and prints the orb's path and outcome.
4. `odin test tests/domains` before committing.
