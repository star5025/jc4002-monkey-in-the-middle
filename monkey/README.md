# Monkey in the Middle (v2.0)

7x7 board, no walls. Three roles - one monkey and two humans - and a ball that
is thrown two cells at a time (straight or diagonal). The three roles follow
exactly the same rules; who is the monkey depends on who blundered last.

## Rules

- One action per player per turn: move one cell, pass, or use an item.
- Humans move 4 ways; the monkey also moves diagonally (8 ways).
- A pass travels 2 cells; a 1-cell handoff is only allowed to an adjacent human
  (all 8 neighbours) and cannot be intercepted.
- A 2-cell pass is intercepted if the monkey stands anywhere on the narrowest
  part of its flight: the **midpoint, the landing cell, or either of the two
  cells beside the midpoint**.
- Interception: the monkey scores +1, and **the thrower becomes the monkey**.
- Completed pass to another human: the thrower scores +1.
- Passing straight back to the player who just threw to you scores nothing
  (the chain resets when the ball goes loose, is intercepted, or is picked up).
- Stepping onto a loose ball: the picker scores +1 and takes possession.
- The ball and items are collected **automatically** when you walk onto them.
- Target 8 points; the game is lost after 100 turns.

Items (bag holds 2, an unused item expires after 6 turns):

| Item | Command | Effect |
|---|---|---|
| `golden` | `use(golden)` | +2 points |
| `feint` | `use(feint)` | the next pass cannot be intercepted |
| `boots` | `use(boots,R,C)` | move 2 cells in a straight line (both steps in the same direction, middle cell must be free) |
| `magnet` | `use(magnet)` | the next 2 steps pull in every item on the 8 neighbouring cells and a loose ball |
| `spring` | `use(spring,R,C)` | jump 1–2 cells in any direction to an empty cell (it may leap over other pieces) |

`magnet` fires on your next two **steps** (any move, including a `boots` or
`spring` landing). On each step a loose ball in the 8 neighbouring cells is
pulled onto your cell and picked up normally (+1, and a monkey swaps roles just
as if it had stepped on it); then every ground item in those cells is pulled in
row-major order as long as there is room (bag < 2 for you, the single item slot
for an AI), and once the bag/slot is full the remaining items stay where they
are. Using the magnet is your action for that turn and does not move you: the
two pulls happen on your next two steps. `spring` lands only on an empty cell
and cannot land on a piece, but may jump over one; landing counts as a step, so
it collects items and triggers a magnet like walking there. The AI players use
the same five items through their single item slot on the following turn: the
monkey's spring jumps towards the ball, a human's away from the monkey.
A new item appears every third turn while fewer than two lie on the floor; its
kind is drawn uniformly from the five.

## Running

```prolog
?- [web].            % browser version, or [game]. for the terminal
```

**Terminal**

```prolog
?- [game].
?- start.
```

Commands are read line by line; both `move(2,3)` and `move(2,3).` work.

**Browser** (header + auto-fitting board + command/interactive controls + output/help panels)

```prolog
?- [web].
?- start_web.        % open http://127.0.0.1:8777/
?- stop_web.
```

The browser layer is only a shell: one request equals one `play_turn/1`, and no
rule lives there. The service listens on 0.0.0.0 but rejects anything that is not
127.x with a 403.

The page has a dark/light theme (follows the system on first load, remembered
after a manual toggle), a full-width header with a game-speed button (1x / 2x /
4x), an English / 中文 switch, a 10-step guide and the **Demo** menu. Command
mode accepts typed commands with method-template completion; Interactive mode
uses an on-screen pad or WASD / arrow keys; when you are the monkey, a second
2×2 cluster of diagonal buttons (Q / E / Z / C) appears beside the pad for
8-way moves. Items in the bag also appear as buttons beside the pad: golden,
feint and magnet are one click, while boots and spring arm a target mode and
highlight the legal landing cells (24 cells for the spring: 1–2 cells in any
direction). When you are human and hold the ball, a Pass button appears
beside the pad too: click it, then a highlighted cell, to throw 2 cells or hand
off to an adjacent human (the monkey cannot pass, so the button is hidden).
The pad and action buttons can be hidden. Output and
How to play share the right column with a draggable splitter (double-click to
reset); a second vertical divider between the board and the info panel resizes
those two areas the same way, and a third one between the game area and the
right Output / How to play column widens or narrows that column (double-click
or ArrowLeft / ArrowRight to reset any of them). By default the board gets the
maximum size and the info panel its minimum width (244 px). The info panel never
scrolls sideways: when it is narrow (or its vertical scrollbar takes room) the
ball / current-holder card wraps onto two lines and long values ellipsize
instead of being clipped on the right.
Item pickups and scores raise small toasts, a win/lose modal ends the
game, and `/api/cmd` returns per-character snapshots so the board redraws one
character at a time (you -> h1 -> h2). The backend log stays in English.

The board draws characters, the ball and the five items as inline SVG icons:
the monkey face and human figure show each seat's role (the same style for you
and the AI seats), and the cell of the character you control is highlighted with
a bright ring and glow (blue as human, amber as monkey). The same icons are
reused in the item bar and the help legend; the rules, logs and `transcript.txt`
still use the letters `@ M h o g` on the board (the item kind is named in the
log) and the item initials `G B F M S`.

The page is responsive. Below 1181 px the three columns stack: the board takes
the full width (up to 560 px), the info panel sits beside it when there is room
or wraps underneath, and the Output / How to play column moves below the
controls (the page scrolls vertically). Between 1181 and 1432 px the right
column starts at 320 px instead of 380 px so the board keeps more room. Below
600 px the header buttons compact onto one row, dropdown menus span the header
width, the move pad shrinks to 56 px (48 px at 360 px and below), and the Pass
and item buttons wrap under the pad; the board padding is reduced as well.
Interface text cannot be selected with the mouse (the command box stays
selectable for editing); cards, cells and scrollbars share the theme colours.
When a command or an interactive action breaks a rule, the page explains why
with a red toast at the top (and a red shake on the command box, move pad or
cell): illegal command syntax, off-board or occupied targets, a human trying a
diagonal, passing without the ball, using an item that is not held or has no
legal target, clicking a cell that is not highlighted, and moves after the game
is over. Rejected commands keep their text in the command box; the Output log
still shows the server's original reply.

The **Demo** menu has two entries. Both type a whole game into the command box
one command at a time and can be stopped halfway; neither writes
`transcript.txt` (only the URL form does).

| Button | What it plays |
|---|---|
| **Play a win** | the shortest route to 8 points, items skipped (seed 8) |
| **Play a loss** | a short rule showcase, which also ends 8-x against you (seed 12) |

The showcase is the interesting one. It is kept short on purpose (25 commands,
about 40% of the old 55-command script): it picks up and spends up to three
kinds of item, preferring the two newer ones (`magnet`, `spring`) when they are
on the floor, then `boots`, `golden`, `feint`; it stops detouring for items
after turn 14 and lets go of the ball after turn 11. Along the way it throws
into empty space (loose-ball pickup), passes, gets a pass intercepted (role
swap), and seed 12 in particular uses `spring` to jump onto the ball and steal
it (h1 turns chaser for several turns, so the chaser plans show), uses `boots`
for the two-cell jump, and the AI throws a `feint`. Seed 12 ends 8-3-1
(h1 8, h2 3, you 1) after 25 commands / 26 turns.

Both button demos need a working `pyperplan`: the backend looks for
`PYPERPLAN_EXE`, then `~/.jc4002-venv/bin/pyperplan`, then the PATH. If the
planner cannot be started the backend silently switches to the greedy fallback
and the seeded games replay differently (seed 8 no longer wins), so start the
server with `PYPERPLAN_EXE` set if pyperplan is not in its default place.

URL forms: `?demo=win&seed=8`, `?demo=full&seed=12`, `?demo=lose&seed=2&hold=300`.
`demo=full` is what the loss button runs; `demo=lose` is the older do-nothing
script (loiter in a corner, never touch the ball) and no longer has a button.
Preview overrides that are not persisted: `?theme=light|dark`, `?lang=zh|en`,
`?speed=1|2|4`, `?split=0.18..0.82`.

**Reproducibility.** `seed=N` fixes the shuffle, and every command re-seeds from
`(seed, turn)` because SWI keeps one random state per thread and the HTTP server
gives each request to whichever worker is free. `pyperplan_runner.pl` also pins
`PYTHONHASHSEED=6` for the planner process: Python randomises string hashes per
process, so without it pyperplan picked a different (equally short) route on
every run and the same seed replayed a different game. With the hash seed pinned
the same seed and the same commands replay identically (the win demo always ends
8–7–4 for you–h1–h2, the rule showcase always ends 8–3–1); the only remaining
fork is a planner failure that switches an agent to the greedy fallback.
The **New game** button (and the end-of-game button) asks for a fresh random
seed (1–999999) each time, so every new game shuffles the three starting seats
and the initial ball holder differently; the player is still the monkey on
turn 1. Without a seed the server pins seed 0 and every opening would be the
same, which is why the page always sends one.

The interface is in English: `@` is you (white ring = human, amber ring = monkey),
the gold dashed ring marks the ball holder, items are drawn as `G` / `B` / `F`
with a coloured border on the same purple tile, and a small gold dot means the
ball lies under that character. When a cell holds more than one thing (a
character standing on an item, a loose ball lying on an item, or all three),
the character / ball stays in the centre and every item that cannot take the
centre is drawn as a small coloured badge in the bottom-left corner, so
nothing is hidden. All terminal output is English too, so it can be
copied straight into `transcript.txt`.

## Two pass predicates

| Predicate | Used by | Monkey on midpoint / landing | Monkey on side cell |
|---|---|---|---|
| `legal_pass/2` | the player (`cmd(pass)`) | **still legal**, the pass will be intercepted | **still legal**, intercepted |
| `safe_pass/2` | the AI and the PDDL `can-pass` set | **excluded**, the AI does not throw itself away | still allowed — a lunge the thrower cannot always anticipate |

Interception is decided only by `do_pass`; when it happens the **thrower** becomes
the monkey (not the last player who touched the ball), and the monkey stays on its
own cell instead of teleporting to the landing cell.

## PDDL

Two domains, chosen by role; three planning roles:

| Domain | Used by | Goal | Typical plan |
|---|---|---|---|
| `holder-domain.pddl` | the holder (move + pass) | `(ball-at <teammate cell or safe empty cell>)` | 1–4 steps (move* + pass) |
| `chaser-domain.pddl` | the monkey (move, 8-way edges) | `(at m <ball cell or holder neighbour>)` | 1–6 steps |
| `chaser-domain.pddl` | the off-ball supporter (move, 4-way edges) | `(at m <receiving cell / loose ball>)` | 1–8 steps |

- Prolog picks the goal; the planner only finds the route. The holder aims for
  the teammate's cell, so the plan is a route into passing range followed by a
  pass (`move` and `pass` are both exercised).
- Plans are stored in `plan/2` together with their goal in `plan_goal/2` and
  **consumed across turns**; a plan is discarded when a precondition stops
  holding, when the goal moves (logged as `plan obsolete`), or when a role swap
  clears every plan.
- Pass legality is filtered on the Prolog side, because STRIPS cannot express
  "there is no monkey on the midpoint".
- The supporter stays put when the holder can already throw a safe pass to it,
  or when the holder's stored plan is already walking towards its cell; this is
  goal-level coordination between the two AI humans.
- If the planner fails, a greedy fallback moves the agent; if the holder has no
  safe throw it forces a legal risky pass to the farthest empty cell; every agent
  always acts.
- Planner lookup order: `PYPERPLAN_EXE` -> `~/.jc4002-venv/bin/pyperplan` ->
  known Windows path -> `pyperplan` on PATH. If no planner is found the game
  prints a visible `[planner unavailable ...]` warning instead of falling back
  silently.

## Test entry points

| Predicate | Purpose |
|---|---|
| `selftest(N)` | play N random turns, check nothing crashes |
| `simstat(N)` | win rates for the rule layer (uses `pol/1`, no planner) |
| `baseline(N)` | win rate grouped by the player's starting role |
| `rolebal(N)` | points scored as human vs as monkey |

Fairness run of 1000 games (single batch, fixed seed 20261224, shared `pol/1`
policy for the three seats, no planner; raw rows in `../fairness/results_1000.tsv`,
analysis in `../fairness/fairness_report.md`; the driver in
`../fairness/fairness_1000.pl` reproduces the TSV byte for byte):

- seats: you 319 / h1 319 / h2 349 wins, 13 games hit the 100-turn limit (no
  winner). On the 987 decided games the win shares are 32.3% / 32.3% / 35.4%,
  chi-square 1.82 (df 2, p ≈ 0.40) against equal seats; average length 40.0
  turns (13-101, median 40), 18.0 points per game.
- starting monkey: 339 of 987 decided games (34.3%, expected 33.3%;
  chi-square 0.46, df 1, p ≈ 0.50); by seat 111/325, 119/343, 109/319.
- `baseline`: starting as monkey 111/329 (33.7%), starting as human 208/671
  (31.0%); difference 2.7 pp, chi-square 1.53 (p ≈ 0.22).
- `rolebal`: human 10,152 points (56.4%) vs monkey 7,838 (43.6%); per seat
  that is 5.08 vs 7.84 points per game - the monkey seat scores more per seat
  to offset being outnumbered, and steals/interceptions swap the roles.
- pass results: 5,395 delivered / 10,652 loose / 464 intercepted (16.5 per game).

The same seed reproduces the built-in `simstat(1000)`, `rolebal(1000)` and
`baseline(1000)` tables exactly. Earlier pooled runs (3 x 1800: chi-square 1.33,
p ≈ 0.51; rolebal 56.5% / 43.5%; baseline 36.8% / 31.7%; before the two items
38.4% / 29.2%) agree within sampling noise.

`handoff` accepts the four diagonal neighbours as well as the four orthogonal ones;
long passes are still 2 cells. Goals: highest score wins, ties are resolved randomly
(see `check_end/0` - the result is memoised so `finished/1` and `winner/1` never disagree).

## Known limitations

- The two defenders coordinate at the **goal level** (a shared receiving cell /
  the holder's plan target); there is no joint two-agent plan.
- The monkey's `safe_pass` filter ignores the two side cells of the interception
  zone, so an AI throw can still be picked off by a lunge; the plan is then
  discarded and replanned.
- The AI keeps one item slot and uses it on the following turn.
- `feint` does not expire on its own; an item's usable life is one turn shorter
  than its nominal 6 because the pickup turn already counts.
- The web server binds 0.0.0.0 but only serves 127.x clients (everything else 403).
