# Kangoku Senkan Premium Box

Track the active story file as well as the label. This installation contains three main scripts and two movie scripts.

**Static analysis only.** [LPK10011_0A22E1D8.lua](LPK10011_0A22E1D8.lua) targets `LPK-10011.exe` with the Japanese `data.xp3`. No live core session was available. The script’s `read_page` expects the simulated `KAG_PAGE_V1` input. Start with the [core integration guide](../../../docs/kirikiri.md) before changing the parser.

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
| `movie_seen01.ks` | 925 | 0 | — | 34 | — |
| `movie_seen02.ks` | 2,415 | 2 | — | 23 | — |
| `newgame.ks` | 6,491 | 0 | 1 × 1, 2 × 6 | 47 | 5628 |
| `newgame01.ks` | 12,324 | 7 | 2 × 5, 3 × 1 | 55 | 11778 |
| `newgame02.ks` | 1,181 | 3 | — | 53 | — |

## Story dispatch and movie transitions

`sys_voice_ti.ks` lines 30–40 dispatch on `f.hon_sel`. Values 1–3 target the three main files in the table in order. The dispatcher also mentions three further numbered files that are absent from this archive. Those references alone do not establish additional playable stories.

| Starting file | Useful transition | What can go wrong |
| --- | --- | --- |
| `newgame.ks` | Movie jump at 17,964 to `movie_seen01.ks` | The early movie command at 119 contains nested array indices. Stopping at the first closing bracket leaks command text. |
| `newgame01.ks` | Movie jump at 7,552 to `movie_seen02.ks` | Reusing a single movie filename misses the second story. |
| `newgame02.ks` | First ruby at 1,714 | This file has page waits without a direct choice macro. Do not require a selection event to initialize the reader. |

## Known gap in `parse_page`

The 12,324 waits in `newgame01.ks` include three calls with `c_on=1`, at lines 9,995, 10,001 and 10,017. The Lua equality test for `[T_NEXT]` misses all three when given raw tags. The macro in `define.ks` still reaches a page wait and erase on this branch.

If the core delivers original tags, compare the parsed command name independently of its attributes. Test both bare and parameterized waits and reject longer command names that merely share the prefix. If the core delivers expanded events, look for the actual wait instead.

## Live regression checks

- In `newgame.ks` inspect the single answer at 5,742 and empty `NAME_M` attributes at 12,750 and 32,358. Clear a stale speaker even when a name command exists.
- In `newgame01.ks` verify all three answers at 21,397. Test the first and last entries with both a pointer and a controller.
- Switch stories, then load an earlier save. Scope any future line identity by storage and position. All three scripts can enter through the same start label.
