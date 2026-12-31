# Taimanin Yukikaze Animation

Follow the active scenario across movie playback. The movie script contains thousands of page waits of its own.

**Static analysis only.** [LBK30068_3431A848.lua](LBK30068_3431A848.lua) targets `LBK-30068.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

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
| `newgame.ks` | 12,048 | 0 | 2 × 4, 3 × 1 | 51 | 6939 |
| `select/movie_seen02.ks` | 6,835 | 0 | — | 12 | — |

## Map, dialogue and animation

`sys_voice_ti.ks` lines 26–28 include both a normal jump and a map path through `select.ks`. The latter has calls into `newgame.ks` at lines 46 and 80. Map images and layer stops need separate verification before treating them as answer rows.

The main scenario loads movie data at 13,715 and jumps at 13,718 to `select/movie_seen02.ks`. This second script contains its own names and thousands of waits. A movie-start event must not permanently disable text capture. Keep the movie image separate from the message layer.

## Live regression checks

- Check `newgame.ks` 6,939 first. It has three answers, while the other four prompts have two. At 26,445 a suffix follows the closing bracket. Confirm that the last label ends at the attribute boundary.
- Alternate between the map and an ordinary choice. Hide the old layout on entry and check that the first selected story line has the right plate.
- Change opacity during animation and skip to the next page. Use a fresh serial for the new dialogue, never for each video frame. The main file has no standard ruby tags, so its ruby handling still needs independent verification.
