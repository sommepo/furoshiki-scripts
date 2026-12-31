# Taimanin Murasaki Kunoichi Kairai Dorei ni Otsu

Test the main scenario, the subgame and the sample separately. They use overlapping tag names.

**Static analysis only.** [LBK30040_5841DFAD.lua](LBK30040_5841DFAD.lua) targets `LBK-30040.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

## Where the text goes

`scenario/first.ks` lines 72–73 load `name.ks` and `define.ks`. The following line numbers refer to those source files in this build. Use them to locate the macro definitions.

| Point to inspect | Behavior to check |
| --- | --- |
| `name.ks` 683 and 713 | `NAME_W` and `NAME_M` write the `n` field to `message1`, then return to `message0` for the body. `NAME_TIPS_OFF` at 648 writes an empty name. |
| `name.ks` 776 | `MES_SIZE` selects the body frame. On the 800 × 600 canvas, one regular frame is 746 × 128 at (23, 454), with the name frame at (97, 427). Check the active `f.mes_size` branch before using the frame for lookups. |
| `define.ks` 3214 | `T_NEXT` waits for page advance and erases the message. Capture the complete text before the erase. The voice and auto-mode paths can put other commands between these events. |
| `define.ks` 1963 and 2048 | `SELECT_CENTER` draws the prompt and linked answers on `message0`. `SELECT_CLEAR` removes the selection. The Lua `choices` function currently returns only numbered answers. |

Frame origins exclude text margins and font advances. For actual cells, trace `system/MessageLayer.tjs` at `processCh` (line 1103), `setRuby` (2360) and `beginHyperLink` (1508). The [shared debugging notes](../../../docs/kirikiri.md#following-a-kirikiri-2-page) cover focus, history and saves.

## Scenario checkpoints

Paths are relative to `scenario/`. Counts include alternative branches and exclude commented lines. The final two columns give one-based source lines for the first `T_NEXT` and `SELECT_CENTER`.

| File | `T_NEXT` | `ruby` | Answers × calls | First wait | First choice |
| --- | ---: | ---: | --- | ---: | ---: |
| `newgame.ks` | 8,765 | 33 | 2 × 4 | 45 | 7160 |
| `subgame.ks` | 0 | 0 | 1 × 10, 2 × 6 | — | 112 |

## Separate the main game from the sample

`sys_voice_ti.ks` line 25 enters `newgame.ks`. The archive also contains a sample with a different filename ending in `newgame.ks`. Counting both doubles the apparent number of main prompts. The extra `NAME_M2` spelling handled in Lua was found in the sample. Its appearance in regular play remains unverified.

## Live regression checks

1. Compare `newgame.ks` line 111 for a name plate with the early ruby at 135. When rubies are adjacent, verify the base offsets after dropping the initial indent. Use this build’s 800 × 600 frame when checking screenshots.
2. At 7,160 check the two linked answers. At 29,034 the story transfers to `subgame.ks`. The latter can present a single link, and its first observed choice at 112 targets the main file. Check that the prompt remains separate from the links.
3. Return from the subgame and restore an earlier save. A menu-only page has no `T_NEXT`. If it disappears from the reader, check whether the adapter waits exclusively for page advances.
