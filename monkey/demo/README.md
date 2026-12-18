# Demo replay (demo)

## Files

| File | Purpose |
|---|---|
| `record.pl` | Plays three automatic games, captures the board every turn and writes `frames.js` |
| `frames.js` | Frame data (`window.GAMES = [...]`): board, scores, roles, holder for each turn |
| `replay.html` | Replay page: board, scores, turn counter, pause / step / 1x-2x-4x speed / switch game |

## Regenerating

```prolog
?- [record].
?- main.        % overwrites frames.js
```

## Watching the replay

The page reads `frames.js` through `<script src="frames.js">`, so **double-clicking
the HTML file works** - no server needed.

## Recording it as video

There is no ffmpeg / PIL / imageio on this machine, so no MP4 can be encoded here.
Use the system recorder instead:

1. Double-click `replay.html`;
2. Press **Win + Alt + R** (Xbox Game Bar) to start, press again to stop;
3. The file ends up in `%USERPROFILE%\Videos\Captures\`.

## Board symbols

| Symbol | Meaning |
|---|---|
| `@` | you (white ring = human, amber ring = monkey) |
| `M` | AI monkey |
| `h` | AI human |
| `o` | loose ball |
| `g` | item on the floor |
| gold dashed ring | current holder |

## Note

`frames.js` was regenerated on 2026-12-18 with the v2.0 rules (8-point target,
back-pass rule, 3-cell interception zone). Re-run `main.` after any rule change.
