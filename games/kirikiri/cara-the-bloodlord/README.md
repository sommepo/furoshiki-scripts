# Cara the Bloodlord

Watch the transition into the animated scenario. A reader restricted to `newgame.ks` will lose dialogue there.

**Static analysis only.** [LPK30008_19B32096.lua](LPK30008_19B32096.lua) targets `LPK-30008.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

## Where the text goes

`scenario/first.ks` lines 57–58 load `name.ks` and `define.ks`. The following line numbers refer to those source files in this build. Use them to locate the macro definitions.

| Point to inspect | Behavior to check |
| --- | --- |
| `name.ks` 783 and 813 | `NAME_W` and `NAME_M` write the `n` field to `message1`, then return to `message0` for the body. `NAME_TIPS_OFF` at 748 writes an empty name. |
| `name.ks` 876 | `MES_SIZE` selects the body frame. On the 1024 × 768 canvas, one regular frame is 985 × 144 at (18, 615), with the name frame at (31, 564). Check the active `f.mes_size` branch before using the frame for lookups. |
| `define.ks` 3377 | `T_NEXT` waits for page advance and erases the message. Capture the complete text before the erase. The voice and auto-mode paths can put other commands between these events. |
| `define.ks` 1963 and 2059 | `SELECT_CENTER` draws the prompt and linked answers on `message0`. `SELECT_CLEAR` removes the selection. The Lua `choices` function currently returns only numbered answers. |

Frame origins exclude text margins and font advances. For actual cells, trace `system/MessageLayer.tjs` at `processCh` (line 1235), `setRuby` (2508) and `beginHyperLink` (1640). The [shared debugging notes](../../../docs/kirikiri.md#following-a-kirikiri-2-page) cover focus, history and saves.

## Scenario checkpoints

Paths are relative to `scenario/`. Counts include alternative branches and exclude commented lines. The final two columns give one-based source lines for the first `T_NEXT` and `SELECT_CENTER`.

| File | `T_NEXT` | `ruby` | Answers × calls | First wait | First choice |
| --- | ---: | ---: | --- | ---: | ---: |
| `newgame.ks` | 12,902 | 5 | 2 × 10 | 45 | 6977 |
| `select/movie_seen01.ks` | 974 | 0 | — | 22 | — |

## What to trace first

- `sys_voice_ti.ks` line 25 jumps to `newgame.ks`. Compare the first page wait at 45 with the first `NAME_W` at 89 and `NAME_M` at 171. There are 4,120 `NAME_W` calls and 4,119 `VO` calls in this file. Matching them by ordinal would shift later speakers.
- At 6,977, compare the prompt with the two links. The ten prompts in this file have ten distinct `text` values. If the question disappears, inspect the prompt draw before the first link. Keep the question outside the answer list so cursor indices remain valid.
- The movie load at 15,250 is followed by a jump at 15,253 to `select/movie_seen01.ks`. `seen_ani_init.ks` also names this file. A gallery replay can therefore reach the same text as story playback.

## Live regression checks

1. Advance from voiced text to narration. Confirm the old name disappears even during a shake. A moving layer may need new coordinates without another emission.
2. Compare the first main-script ruby at 50,135 with the highlighted base character. Check a wrapped line before assuming one source row equals one screen row.
3. Follow the movie jump, hide and restore the message, then load a save. Check that a redraw preserves the current text and a real advance gets a fresh serial.
