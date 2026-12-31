# The Gang Rape Club

Distinguish a line wait from a page clear. Earlier rows can stay visible when a new row arrives.

**Static analysis only.** [LPK30004_CF322320.lua](LPK30004_CF322320.lua) targets `LPK-30004.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

## Where the text goes

`scenario/first.ks` lines 55–56 load `name.ks` and `define.ks`. The following line numbers refer to those source files in this build. Use them to locate the macro definitions.

| Point to inspect | Behavior to check |
| --- | --- |
| `name.ks` 683 and 713 | `NAME_W` and `NAME_M` write the `n` field to `message1`, then return to `message0` for the body. `NAME_TIPS_OFF` at 648 writes an empty name. |
| `name.ks` 745 | `MES_SIZE` selects the body frame. On the 800 × 600 canvas, one regular frame is 746 × 128 at (23, 454), with the name frame at (97, 427). Check the active `f.mes_size` branch before using the frame for lookups. |
| `define.ks` 3214 | `T_NEXT` waits for page advance and erases the message. Capture the complete text before the erase. The voice and auto-mode paths can put other commands between these events. |
| `define.ks` 1963 and 2048 | `SELECT_CENTER` draws the prompt and linked answers on `message0`. `SELECT_CLEAR` removes the selection. The Lua `choices` function currently returns only numbered answers. |

Frame origins exclude text margins and font advances. For actual cells, trace `system/MessageLayer.tjs` at `processCh` (line 1103), `setRuby` (2360) and `beginHyperLink` (1508). The [shared debugging notes](../../../docs/kirikiri.md#following-a-kirikiri-2-page) cover focus, history and saves.

## Scenario checkpoints

Paths are relative to `scenario/`. Counts include alternative branches and exclude commented lines. The final two columns give one-based source lines for the first `T_NEXT` and `SELECT_CENTER`.

| File | `T_NEXT` | `ruby` | Answers × calls | First wait | First choice |
| --- | ---: | ---: | --- | ---: | ---: |
| `anime/movie_seen01.ks` | 1,514 | 0 | — | 22 | — |
| `newgame.ks` | 14,618 | 17 | 2 × 9 | 48 | 3997 |

## Wide text retains earlier rows

`sys_voice_ti.ks` line 25 enters `newgame.ks`. At line 1,272 the scenario switches to `MES_WIDE`. The first `L_NEXT` is at 1,279. Eighteen line waits occur between 1,279 and 1,573, and another occurs at 50,811. They are separate from the ordinary page waits in the table.

`define.ks` line 3,228 implements `L_NEXT` with a line wait and a row advance. Earlier rows may remain visible. The Lua parser returns at the first wait and always uses the same message window. A cumulative snapshot can therefore repeat the first piece or replace an earlier clickable row.

## Live regression checks

1. Advance through 1,279, 1,283 and 1,286 one click at a time. If the core gives the entire page, retain each completed piece and emit only the new suffix. Assign distinct windows to pieces that remain visible. Clear all pieces on a real erase.
2. Check the first ruby at 903 and the first two-answer prompt at 3,997. Compare hit positions in wide mode and the normal bottom frame.
3. Follow the jump at 6,498 into `anime/movie_seen01.ks`. Scope the visible pieces to the new page and test a return from history mid-animation.
