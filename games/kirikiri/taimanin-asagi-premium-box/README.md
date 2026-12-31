# Taimanin Asagi Premium Box

Keep the six story files separate. A group of adjacent choice calls in the third file represents alternative menus.

**Static analysis only.** [LPK10007_D15DCF1C.lua](LPK10007_D15DCF1C.lua) targets `LPK-10007.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

## Where the text goes

`scenario/first.ks` lines 55–56 load `name.ks` and `define.ks`. The following line numbers refer to those source files in this build. Use them to locate the macro definitions.

| Point to inspect | Behavior to check |
| --- | --- |
| `name.ks` 783 and 813 | `NAME_W` and `NAME_M` write the `n` field to `message1`, then return to `message0` for the body. `NAME_TIPS_OFF` at 748 writes an empty name. |
| `name.ks` 876 | `MES_SIZE` selects the body frame. On the 1024 × 768 canvas, one regular frame is 985 × 144 at (18, 615), with the name frame at (31, 564). Check the active `f.mes_size` branch before using the frame for lookups. |
| `define.ks` 3374 | `T_NEXT` waits for page advance and erases the message. Capture the complete text before the erase. The voice and auto-mode paths can put other commands between these events. |
| `define.ks` 1963 and 2058 | `SELECT_CENTER` draws the prompt and linked answers on `message0`. `SELECT_CLEAR` removes the selection. The Lua `choices` function currently returns only numbered answers. |

Frame origins exclude text margins and font advances. For actual cells, trace `system/MessageLayer.tjs` at `processCh` (line 1235), `setRuby` (2508) and `beginHyperLink` (1640). The [shared debugging notes](../../../docs/kirikiri.md#following-a-kirikiri-2-page) cover focus, history and saves.

## Scenario checkpoints

Paths are relative to `scenario/`. Counts include alternative branches and exclude commented lines. The final two columns give one-based source lines for the first `T_NEXT` and `SELECT_CENTER`.

| File | `T_NEXT` | `ruby` | Answers × calls | First wait | First choice |
| --- | ---: | ---: | --- | ---: | ---: |
| `newgame.ks` | 6,336 | 0 | 2 × 6, 3 × 1 | 49 | 1535 |
| `newgame01.ks` | 1,120 | 0 | — | 46 | — |
| `newgame02.ks` | 3,561 | 4 | 1 × 4, 2 × 4, 3 × 1 | 50 | 13587 |
| `newgame03.ks` | 8,761 | 33 | 2 × 4 | 45 | 7324 |
| `newgame04.ks` | 2,256 | 0 | 2 × 4 | 48 | 784 |
| `newgame05.ks` | 8,389 | 2 | 2 × 4 | 44 | 22566 |
| `select/movie_seen01.ks` | 1,867 | 0 | 2 × 1 | 44 | 7902 |
| `subgame.ks` | 0 | 0 | 1 × 10, 2 × 6 | — | 112 |

## Six story files and two detours

`sys_voice_ti.ks` lines 30–40 map `f.hon_sel` values 1–6 to `newgame.ks` followed by `newgame01.ks` through `newgame05.ks`. Keep the active storage name with the page position. Two stories can share the same start label.

- `newgame.ks` line 444 and `newgame05.ks` line 22,908 both transfer to `select/movie_seen01.ks`. Keep the return context with the caller. A movie can still display KAG dialogue.
- `newgame02.ks` lines 13,587–13,643 contain nine choice calls with the same prompt under different flag conditions. They range from one to three answers. Only the executed branch determines what can be selected. Never concatenate adjacent alternatives.
- `newgame03.ks` line 29,271 jumps to `subgame.ks`. That file makes choices without ordinary page waits. Run `choices` before requiring a `T_NEXT`.

## Live regression checks

1. Check the wide frame near `newgame.ks` 3,177 and return to a normal page. Refresh the layout on both changes.
2. In `newgame03.ks` check adjacent ruby spans starting with the early example at 135. Compare a one-answer subgame menu with the three-answer branch in `newgame02.ks`.
3. Reload across stories and verify the first utterance is counted once. Check `newgame05.ks` with a name containing a digit. Preserve the entire name field.
