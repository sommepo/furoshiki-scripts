# Taimanin Kurenai

Preserve the base text inside compact ruby tags. A generic command stripper loses words here.

**Static analysis only.** [KR_D2867EAB.lua](KR_D2867EAB.lua) targets `対魔忍　紅.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

## Page and speaker handling

This KiriKiri Z build has opaque archive entry names. Use the class and function names below to find the right source unit before counting lines from 1.

- `initbase` clears layers and selects `message0`. `initscene` at line 25 sets free line mode, a break after the name, erase after page advance and **automatic indentation**. The configured canvas is 1024 × 768. An indent inserted during rendering need not correspond to a source character.
- In the unit starting with the line-mode constants, trace `parseDispname` (551), `parseCh` (622), `parseR` (682) and `parseP` (813). In free mode a blank line after text can trigger a page break. Command lines and consecutive blank lines are handled separately. Pass one completed paragraph at a time. Lua joins physical lines and discards blank ones.
- Character commands may carry a `voice` attribute, and scene commands can also have Japanese names. Only the standalone `【name】` row is treated as a speaker by the current parser. Check narration after a voiced line for stale names.

## Compact ruby

Start at `checkRubyTag` (897) and `extractRubyTag` (904) in the line-mode unit. In the observed apostrophe form, the base can span multiple characters. The Lua parser calls `add_ruby` once for the whole pair. Removing all bracketed tags first destroys the base. If the core supplies expanded text, use its reading spans directly to avoid adding the base twice.

The offline sample contained 21 compact pairs on 17 physical lines. Verify adjacent pairs and a line whose first visible character follows automatic indentation. Compare the highlighted characters with the emitted code-point offsets.

## Conditional effects and menu visibility

Each of these four story choices has two `seladd` rows followed by `select`. Find the scenario by its destination prefix because several files reuse the same starting label.

| Target prefix | Answer declarations | Selection |
| --- | --- | ---: |
| `S013a_` | 3,185–3,186 | 3,187 |
| `S015a_` | 621–622 | 623 |
| `S016a_` | 2,474–2,475 | 2,476 |
| `S017a_` | 2,552–2,553 | 2,554 |

The first row in each pair includes an expression that changes story state. Read only the labels. Let the game handle selection. In the main window unit, `showSelect` (5,539) updates both front and back layers. Check for duplicate delivery and clear the answer layout at `hideSelect` (5,562).

## Live regression checks

1. Toggle the quick menu during speech. Inspect `CustomQuickMenu.onCurrentMessageVisibleChanged` at 439 and restore the original layout on return.
2. In the unit defining `MsgwinRender` and `RenderMsgwinPlugin`, distinguish `redrawMessageText` (190) and `drawHistory` (548) from an erase at `onEraceMessage` (729). A redraw should not count as another line.
3. Load an in-game save just before a choice. Compare `LineMode.onStore` (37) and `onRestore` (57). Verify the cursor, answer order and next speaker after selection.
