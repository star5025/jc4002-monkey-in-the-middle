# Monkey in the Middle (v1.1)

7x7 board, no walls. Three roles - one monkey and two humans - and a ball that
is thrown two cells at a time (straight or diagonal). The three roles follow
exactly the same rules; who is the monkey depends on who blundered last.

## Rules

- One action per player per turn: move one cell, pass, or use an item.
- Humans move 4 ways; the monkey also moves diagonally (8 ways).
- A pass travels 2 cells; a 1-cell handoff is only allowed to an adjacent human.
- The pass is intercepted if the monkey stands on the **midpoint or the landing cell**.
- Interception: the monkey scores +1, and **the thrower becomes the monkey**.
- Completed pass to another human: the thrower scores +1.
- Stepping onto a loose ball: the picker scores +1 and takes possession.
- The ball and items are collected **automatically** when you walk onto them.
- Target 8 points; the game is lost after 100 turns.

Items (bag holds 2, an unused item expires after 6 turns):

| Item | Command | Effect |
|---|---|---|
| `golden` | `use(golden)` | +2 points |
| `feint` | `use(feint)` | the next pass cannot be intercepted |
| `boots` | `use(boots,R,C)` | move 2 cells in a straight line (middle cell must be free) |

Passing back to the player who just passed to you scores nothing, so two players
cannot farm points by bouncing the ball between them.

## Running

```prolog
?- [web].            % browser version, or [game]. for the terminal
```

**Terminal**

```prolog
?- [game].
?- start.
```

**Browser** (board + command line + a permanent help panel)

```prolog
?- [web].
?- start_web.        % open http://127.0.0.1:8777/
?- stop_web.
```

The browser layer is only a shell: one request equals one `play_turn/1`, and no
rule lives there. The service listens on 0.0.0.0 but rejects anything that is not
127.x with a 403.

The card beside **Output** has two buttons. Both type a whole game into the
command box one command at a time and can be stopped halfway; neither writes
`transcript.txt` (only the URL form does).

| Button | What it plays |
|---|---|
| **Play a win** | the shortest route to 8 points, items skipped |
| **Play a loss** | the full walkthrough, which also ends 8-x against you |

The walkthrough is the interesting one: three kinds of item picked up and spent
(`golden` +2, `feint` before a throw, `boots` jump), a throw into empty space and
the pickup that follows, completed passes, and at least one interception with the
role swap. While a kind of item has not been shown yet it keeps the ball instead
of throwing it back — otherwise the two AI players trade passes and reach 8 points
in about ten turns, which is too short to demonstrate anything.

URL forms: `?demo=win&seed=1`, `?demo=full&seed=9`, `?demo=lose&seed=2&hold=300`.
`demo=full` is what the loss button runs; `demo=lose` is the older do-nothing
script (loiter in a corner, never touch the ball) and no longer has a button.

**Reproducibility.** `seed=N` fixes the shuffle, and every command re-seeds from
`(seed, turn)` because SWI keeps one random state per thread and the HTTP server
gives each request to whichever worker is free. A game is close to, but not
exactly, deterministic: if pyperplan fails once and the greedy fallback moves an
agent instead, the rest of the game forks. Two runs of the same seed therefore
show the same opening and a similar shape, not identical scores.

**Reproducibility.** `seed=N` fixes the shuffle, and every command re-seeds from
`(seed, turn)` because SWI keeps one random state per thread and the HTTP server
gives each request to whichever worker is free. A game is close to, but not
exactly, deterministic: if pyperplan fails once and the greedy fallback moves an
agent instead, the rest of the game forks. Two runs of the same seed therefore
show the same opening and a similar shape, not identical scores.

The interface is in English: `@` is you (white ring = human, amber ring = monkey),
the gold dashed ring marks the ball holder, items are drawn as `G` / `B` / `F`
with a coloured border on the same purple tile, and a small gold dot means the
ball lies under that character. All terminal output is English too, so it can be
copied straight into `transcript.txt`.

## Two pass predicates

| Predicate | Used by | Monkey on the midpoint |
|---|---|---|
| `legal_pass/2` | the player (`cmd(pass)`) | **still legal**, the pass will be intercepted |
| `safe_pass/2` | the AI and the PDDL `can-pass` set | **excluded**, the AI does not throw itself away |

Interception is decided only by `do_pass`; when it happens the **thrower** becomes
the monkey (not the last player who touched the ball), and the monkey stays on its
own cell instead of teleporting to the landing cell.

## PDDL

Two domains, chosen by role:

| Domain | Used by | Goal | Typical plan |
|---|---|---|---|
| `holder-domain.pddl` | the holder | `(ball-at <safe cell>)` | 1-7 steps |
| `chaser-domain.pddl` | the monkey | `(at m <ball cell or holder neighbour>)` | 1-6 steps |

- Plans are stored in `plan/2` and **consumed across turns** (both roles); a plan is
  discarded only when one of its preconditions stops holding.
- Pass legality is filtered on the Prolog side, because STRIPS cannot express
  "there is no monkey on the midpoint".
- If the planner fails, a greedy fallback moves the agent; every agent always acts.
- Planner lookup order: `PYPERPLAN_EXE` -> known local path -> `pyperplan` on PATH.

## Test entry points

| Predicate | Purpose |
|---|---|
| `selftest(N)` | play N random turns, check nothing crashes |
| `simstat(N)` | win rates for the rule layer (uses `pol/1`, no planner) |
| `baseline(N)` | win rate grouped by the player's starting role |
| `rolebal(N)` | points scored as human vs as monkey |

Most recent run (rule layer, 2 x 900 games pooled): **613 / 590 / 561**, chi-square 2.3, p 0.31.
Single 900-game batches still swing by 2-3 seats, so read the pooled figure, not one batch.
About 2% of games reach the 100-turn limit without a winner; average length is ~22 turns.

`handoff` accepts the four diagonal neighbours as well as the four orthogonal ones;
long passes are still 2 cells. Goals: highest score wins, ties are resolved randomly
(see `check_end/0` - the result is memoised so `finished/1` and `winner/1` never disagree).

## Known limitations

- The two defenders only coordinate at the **goal level** (a shared target cell);
  there is no joint plan.
- The monkey does not predict where a pass will land; it can only block a midpoint
  it happens to stand on.
- The AI keeps one item slot and uses it on the following turn.
- A free agent chooses among its 4 neighbours only; it does not plan a route.
- `feint` does not expire on its own; an item's usable life is one turn shorter
  than its nominal 6 because the pickup turn already counts.
- The web server binds 0.0.0.0 but only serves 127.x clients (everything else 403).
