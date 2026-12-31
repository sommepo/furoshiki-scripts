# Witch of Steel Annerose

Keep one answer per visible row. Several answers in the five-way menus share a destination.

**Static analysis only.** [LBK30048_997A5E9A.lua](LBK30048_997A5E9A.lua) targets `LBK-30048.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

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
| `newgame.ks` | 13,631 | 9 | 2 × 7, 5 × 2 | 50 | 21730 |

## Five rows can share a destination

`sys_voice_ti.ks` line 25 enters `newgame.ks`. At 47,574 and 47,580 two five-answer prompts occur close together. The first sends four rows to the same target. The next sends three rows there. A clear and a fresh message setup separate the calls.

In `choices` keep the numbered display order. Deduplicating by jump label would collapse visible rows. The macro’s `text` attribute is drawn before the links and is omitted by the current Lua output. A future reader should preserve that prompt separately from the selectable rows.

## Live regression checks

1. Compare a regular two-link prompt at 21,730 with both five-link prompts. Trace the focus for each row, including rows with matching destinations. After a selection, confirm the previous links stop accepting lookups.
2. Observe the first ruby at 4,596 and the wide frame near 41,909. A layout calibrated only to the bottom frame will miss the wide text.
3. Near 66,591 a movie command uses nested array subscripts. Keep those arguments out of the message. This archive has no separate `movie_seen` scenario, so verify how text returns after playback before assuming a script switch.
