# Kangoku Senkan 3

Keep the map and the dialogue window separate. Both can lead to the same scenario file.

**Static analysis only.** [LPK30012_43E5D705.lua](LPK30012_43E5D705.lua) targets `LPK-30012.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

## Where the text goes

`scenario/first.ks` lines 59–60 load `name.ks` and `define.ks`. The following line numbers refer to those source files in this build. Use them to locate the macro definitions.

| Point to inspect | Behavior to check |
| --- | --- |
| `name.ks` 812 and 852 | `NAME_W` and `NAME_M` write the `n` field to `message1`, then return to `message0` for the body. `NAME_TIPS_OFF` at 767 writes an empty name. |
| `name.ks` 935 | `MES_SIZE` selects the body frame. On the 1024 × 768 canvas, one regular frame is 1024 × 141 at (0, 627), with the name frame at (0, 599). The opacity setting `sf.msgopa_vol` selects frame variants. A frame change alone should not emit another line. |
| `define.ks` 3377 | `T_NEXT` waits for page advance and erases the message. Capture the complete text before the erase. The voice and auto-mode paths can put other commands between these events. |
| `define.ks` 1963 and 2059 | `SELECT_CENTER` draws the prompt and linked answers on `message0`. `SELECT_CLEAR` removes the selection. The Lua `choices` function currently returns only numbered answers. |

Frame origins exclude text margins and font advances. For actual cells, trace `system/MessageLayer.tjs` at `processCh` (line 1235), `setRuby` (2508) and `beginHyperLink` (1640). The [shared debugging notes](../../../docs/kirikiri.md#following-a-kirikiri-2-page) cover focus, history and saves.

## Scenario checkpoints

Paths are relative to `scenario/`. Counts include alternative branches and exclude commented lines. The final two columns give one-based source lines for the first `T_NEXT` and `SELECT_CENTER`.

| File | `T_NEXT` | `ruby` | Answers × calls | First wait | First choice |
| --- | ---: | ---: | --- | ---: | ---: |
| `newgame.ks` | 15,652 | 3 | 2 × 11 | 53 | 23729 |
| `select/movie_seen02.ks` | 1,337 | 0 | — | 11 | — |

## Two ways into the story

`sys_voice_ti.ks` lines 26–28 branch on `f.hon_sel`. The ordinary jump goes to `newgame.ks`. The other path goes to `select.ks` at the map label on line 45. That file uses images, layer visibility and stops, and can call back into `newgame.ks` at line 82. Verify which entry is reachable in this edition. The Lua choice parser only understands `SELECT_CENTER`.

## Live regression checks

1. Compare `newgame.ks` lines 159 and 203 for the two plate macros. The file has 4,194 `NAME_W` calls and 4,171 `VO` calls. A missing audio cue must not suppress a displayed name.
2. Check ruby at 3,081 and change message opacity while a line is visible. If the word moves, refresh its layout without counting it again.
3. Follow the movie setup at 14,750 and jump at 14,753. That jump targets `select/movie_seen02.ks`. Confirm that text continues and the last page of the main file is not repeated.
4. Compare the first two-link choice at 23,729 with the map. Clear the old dialogue layout while the map covers it. Track selectable links only after confirming they are on screen.
