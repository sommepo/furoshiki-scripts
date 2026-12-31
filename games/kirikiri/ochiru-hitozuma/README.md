# Ochiru Hitozuma

Read the final list of visible answers. One menu is built in a macro and can change on a return visit.

**Static analysis only.** [HITOZUMA_ANIM_167818B3.lua](HITOZUMA_ANIM_167818B3.lua) targets `hitozuma_anim.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

## How a page forms

This is a KiriKiri Z build. The inspected archive uses opaque entry names. Locate the sections by the symbols below. Line numbers start at 1 within each matching source unit.

1. `initbase` clears layers, stops video and makes `message0` current. `initscene` at line 25 selects free line mode, enables the break after a name and the erase after a page, disables automatic indentation and loads both message pages.
2. In the unit beginning with the line-mode constants, `parseDispname` (563) processes the plate, `parseCh` (634) handles characters and `parseR` (694) can dispatch `parseP` (831) on a blank line after text. A command-only line or a second empty line is different. Pass a single completed paragraph to Lua. The parser discards blank lines and cannot split several paragraphs received together.
3. A separate `vo` command can precede a standalone `【name】` plate. Use the plate for the speaker. For `ruby`, check that each reading stays with the next character after joining physical lines.

## Choice paths

Four direct two-answer calls appear at the following scene labels. Search for the label at the top of the scenario, then the indicated lines.

| Scene | Answer declarations | Selection |
| --- | --- | ---: |
| `S001h` | 1,319–1,320 | 1,321 |
| `S001m` | 1,010–1,011 | 1,012 |
| `S002g` | 294–295 | 296 |
| `S002k` | 472–473 | 474 |

There is also a **conditional menu**. In the same unit as `initscene`, lines 198–207 define a heading and six candidate rows. Five carry one-time flags and another depends on a condition. Look at `S003a` line 675 and the calls in the `S004` scenes. The current Lua parser does not expand that macro, evaluate conditions or emit the heading. Passing the raw definition would incorrectly include unavailable options.

Trace the resolved list at `showSelect` (5,594) and `hideSelect` (5,617) in the main window code. It sends the selection to both front and back layers. Emit just the visible list and compare its order after a return visit.

## Rendering and recovery

- The configuration unit’s `scWidth` and `scHeight` values specify 1024 × 768. Check the active viewport and `MyCustomMessageLayer` before assigning cells. `CustomQuickMenu.onCurrentMessageVisibleChanged` at 474 is a useful place to inspect hiding.
- In the unit defining `MsgwinRender` and `RenderMsgwinPlugin`, compare `redrawMessageText` (190), `drawHistory` (559), `onEraceMessage` (743) and `onStopMessage` (748). A stopped renderer and a cleared message are different events. A history redraw can reuse old text.
- Load a save across a movie transition and compare the line-mode state in `onStore` (37) and `onRestore` (59). Verify that the same page can be shown again without counting a new line. Check that the next narration does not retain the previous voice or name.
