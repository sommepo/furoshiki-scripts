# KiriKiri script bring-up

**Untested in game.** Each [game file](../games/kirikiri/) loads independently.
There is no dependency on an engine Lua file. Each script checks its game ID,
reads a page, parses the title's tags, and emits a message or choice.

## Where to connect the real core

1. Confirm the ID with `tools/agent.py start`. These filenames come from
   [Start and IdOf](https://github.com/sommepo/furoshiki/blob/845059ca14dbdba8db7a0b953a53ee169f0ba01d/shared/identify/kirikiri.h)
   on the installed executable and starting archive. Check `reader.build_id`
   separately when the core provides it. An archive fingerprint cannot identify
   a changed patch archive.
2. Start with `read_page(previous)` in one game. It is the same isolated
   function in all ten files so that the verified input code can be reused.
   The current test harness supplies a module called `KAG_PAGE_V1`. **No public
   core supplies it**, so these scripts currently emit nothing in Furoshiki.
   The test contains two little-endian 32-bit values, serial and byte count,
   followed by a complete UTF-8 page. Zero length means hidden.
3. Check the new core's actual memory regions, version, bounds and encoding.
   Like [Rance 01](../games/system4/rance-01/RANCE01.lua), track each presentation
   by serial. If there is an event ring, drain all new slots in order and
   reset partial text on overflow or load. The current callback assumes
   one complete page per poll. For UTF-16LE use the reader's conversion
   function before counting characters.
4. Check what the core exposes. The [KAG parser](https://github.com/2468785842/krkr2/blob/e144de1d44bbf23e2ae5396fad0b8dc59bb02288/cpp/core/script/kag/KAGParserEx.cpp)
   may expand a macro before its caller receives a tag. If the core reports
   original tags, send only the executed branch through the current wait to
   `parse_page`. For Z, pass one paragraph or a complete selection. If it
   provides rendered runs, use those directly and assemble visible lines
   before emitting. Never parse the whole scenario as the current page.
5. Follow the [NScripter reader](../engines/nscripter/nscripter/engine-nscripter.lua)
   for separate message and choice windows. Align one cell per emitted code
   point after dropping the speaker, indent and ruby readings. Use false for
   a line break. Clear layouts under menus and restore them without counting
   the text twice. Confirm actual cursor indices before calling `reader.cursor`.

## Checks

From the repository root run the synthetic tests with Lua 5.4.

```sh
lua5.4 tools/test-kirikiri.lua games/kirikiri/*/*.lua
python tools/check.py --lua luac5.4
```

The first command also accepts one path. It mocks the reader and the proposed
page input. After integration, follow [the live checks](checking.md) for each
game. Verify a new game, a loaded save, speakers followed by narration, wrapped
text, choice navigation, hidden windows and backlog. Record real `watch`,
`lookups`, `lookups --none` and replay results before requesting a merge.

## Per-game notes

Each README links to its standalone Lua script. The notes describe the installed Japanese versions with the English patch archives removed. Source references use one-based lines in the local CP932 scripts, including blank lines and comments. A tag count describes source occurrences, including mutually exclusive branches. It does not establish reachability or runtime behavior.

| Game | First debugging target |
| --- | --- |
| [Cara the Bloodlord](../games/kirikiri/cara-the-bloodlord/README.md) | Movie scenario jumps and voice-independent name plates |
| [Kangoku Senkan 3](../games/kirikiri/kangoku-senkan-3/README.md) | Map entry versus linked story answers |
| [Kangoku Senkan Premium Box](../games/kirikiri/kangoku-senkan-premium-box/README.md) | Parameterized waits, movie scripts and empty names |
| [Ochiru Hitozuma](../games/kirikiri/ochiru-hitozuma/README.md) | Free line mode and a conditional six-candidate menu |
| [Taimanin Asagi Premium Box](../games/kirikiri/taimanin-asagi-premium-box/README.md) | Six stories, flag-dependent choices and subgame dispatch |
| [Taimanin Kurenai](../games/kirikiri/taimanin-kurenai/README.md) | Compact multi-character ruby and automatic indentation |
| [Taimanin Murasaki Kunoichi Kairai Dorei ni Otsu](../games/kirikiri/taimanin-murasaki/README.md) | Main story versus sample, subgame and smaller canvas |
| [Taimanin Yukikaze Animation](../games/kirikiri/taimanin-yukikaze-animation/README.md) | Map transitions and a separate animated scenario |
| [The Gang Rape Club](../games/kirikiri/the-gang-rape-club/README.md) | Wide text that remains on screen over several waits |
| [Witch of Steel Annerose](../games/kirikiri/witch-of-steel-annerose/README.md) | Five visible links with repeated jump targets |

## Following a KiriKiri 2 page

The eight KiriKiri 2 builds share a useful split between scenario commands and rendering. These are **source locations** for debugging. The two KiriKiri Z builds use different line-mode and rendering code described in their own notes.

| Trace point | 1024 × 768 builds | 800 × 600 builds |
| --- | ---: | ---: |
| `MessageLayer.tjs` · `clear` | 639 | 511 |
| `processCh` / `setRuby` | 1,235 / 2,508 | 1,103 / 2,360 |
| `beginHyperLink` / `setFocusToLink` | 1,640 / 2,249 | 1,508 / 2,104 |
| `restore` | 2,830 | 2,678 |
| `MainWindow.tjs` · `waitClick` | 3,819 | 3,810 |
| `showHistory` / `hideHistory` | 2,364 / 2,376 | 2,355 / 2,367 |
| `hideMessageLayerByUser` | 3,034 | 3,025 |
| `restoreBookMark` | 2,236 | 2,227 |

Both files live under `system/`. Follow the active layer across the name draw, dialogue draw and click wait. Compare one manual advance with one auto advance. A voice event can occur on either side of the wait. Commit only the completed visible text and retire its cells on erase. A name plate can be hidden in wide mode, so check visibility separately from the name macro.

For choices, the scripts currently discard the prompt. The game draws it before the links. If the core can distinguish it, give it a separate window so it remains readable without shifting the answer indices. Match focus to the visible link order before calling `reader.cursor`. Do not use the jump target as the key.

The current `on_state_loaded` handler covers emulator state loads. Check whether an ordinary in-game bookmark restore produces that callback. If it does not, use a core restore signal to reset stale page state. Treat a temporary history overlay differently. Clear the layout while covered and restore it without recounting the line.
