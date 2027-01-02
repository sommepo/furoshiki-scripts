# Common game engines

Before searching memory from scratch, check whether the game shares an engine with a title already in `games/`. Games on the same engine usually share text encoding, control codes, speaker-name storage, and layout behaviour, even across different consoles. Remember: never copy addresses from another build; use the reference scripts only to understand the data layout and decoding logic.

## Check the game's files before the publisher

List the files on the disc or in the installed game first. They tell you more than the publisher's name: CHAOS;HEAD NOAH on the PS Vita is part of a MAGES. series but runs on rUGP, and planetarian and Little Busters! are both Prototype ports that store text differently.

| Files in the game | Engine |
| --- | --- |
| `*.rio`, `*.rio.ici` | rUGP |
| `*.mpk`, or `gamedata/*.cpk` with scripts starting with `SC3` | MAGES. |
| Archives starting with `mrgd00`, scripts packed with `MZX0` | HuneX |
| `SCRIPT.PAK`, `FONT.PAK`, `BGCG.PAK` | Prototype |
| `BG.AFS`, `CHR.AFS`, `EV.AFS`, `MAC.AFS` | Regista (other developers also use AFS archives) |
| `global-metadata.dat` | Unity |
| `SCRIPT.LPK` and other `*.LPK` (PC) | Lucifen |
| `nscript.dat`, `0.txt` or `00.txt`, often with `arc.nsa` (PC) | NScripter |

## KID / 5pb. / MAGES. (Infinity, Science Adventure, Navel Vita ports)

- **Reference scripts:** `games/ps1/memories-off/SLPS-02296.lua`, `games/ps2/never7/SLPS-25256.lua`, `games/ps2/ever17/SLPM-65421.lua`, `games/ps2/remember-11/SLPM-65550.lua`, `games/ps2/cross-channel/SLPM-65547.lua`, `games/psp/steins-gate/ULJM05887.lua`, `games/psp/chaos-head-love-chu-chu/ULJM05821.lua`, `games/psp/dunamis15/ULJM06119.lua`, `games/vita/oretachi-ni-tsubasa-wa-nai/PCSG00299.lua`, `games/vita/steins-gate-hiyoku-renri/PCSG00146.lua`, `games/vita/steins-gate-phenogram/PCSG00250.lua`, `games/vita/steins-gate-0/PCSG00673.lua`, `games/vita/chaos-child/PCSG00555.lua`, `games/switch/steins-gate/0100F160092D2000.lua`
- **Typical encoding:** Shift-JIS on PS1/PS2/PSP/Vita; UTF-8 or custom glyph-index streams on newer MAGES. Switch ports.
- **What to look for:** A fixed dialogue buffer or script pointer plus a visible-character counter and a window-open flag. Older KID titles use `%N` / `%P` / `%K` or `0x01`-prefixed control codes for line breaks, pauses, and ruby (`[base/ruby]` or `%R`). Speakers are often stored in a separate small buffer or prefixed with `「` / `【Name】`. On 5pb./MAGES. PS Vita ports such as `PCSG00299`, the live message struct (state, speaker ID, and Shift-JIS text with literal `\n` wrap markers and leading `　` indent) is held in a fixed-size heap buffer reachable from a static task vector in `reader.module("data")`, with speakers indexed into a fixed-stride (`0x50`) Shift-JIS name table in `data`. The four Science Adventure games on the PS Vita in the list store cell numbers of a font instead, in an order of each game's own, so each needs its own `.charset`. Their phones, mails and chats are separate texts, and some of their narration is a film (`movie*.cpk`). CROSS†CHANNEL uses KID's `%` commands, but its structures in memory are not those of Ever17.
- In `games/psp/11eyes-crossover/ULJM05574.lua`, a page can hold several messages. The message flag drops briefly between them. Follow the drawn glyph count to tell when the page clears, skipping ruby records when mapping glyphs to characters.

## Prototype / Visual Arts (RealLive, Siglus, LucaSystem)

- **Reference scripts:** `games/ps2/kanon/SLPS-20121.lua`, `games/ps2/planetarian/SLPM-66472.lua`, `games/ps2/little-busters/SLPM-55203.lua`, `games/vita/rewrite/PCSG00414.lua`, `games/vita/flowers/PCSG00459.lua`, `games/vita/flowers-natsu-hen/PCSG00739.lua`, `games/vita/flowers-aki-hen/PCSG00981.lua`, `games/vita/flowers-fuyu-hen/PCSG01187.lua`, `games/psp/flowers/ULJM06390.lua`, `games/psp/grisaia-no-kajitsu/ULJM06232.lua`, `games/switch/aiyoku-no-eustia/01001CC017BB2000.lua`
- **Typical encoding:** Shift-JIS or UTF-16LE (LucaSystem / Prototype Switch ports frequently use UTF-16LE).
- **What to look for:** A single current-line buffer updated as each line begins, often accompanied by a backlog ring buffer. Look for embedded ruby and colour escape sequences (`$`-prefixed or `$[...$/...$]` on LucaSystem). Little Busters! (PS2) and FLOWERS (PSP) store hiragana as single bytes (`0xA1` to `0xDF`), so a plain Shift-JIS search misses a line with kana in it: search for kanji only. planetarian draws straight from `SCRIPT.PAK` in memory, so what to find is the pointer into it. Rewrite (PS Vita) keeps its objects on a heap: find them through the heap's list of blocks, by size and class. The FLOWERS games (PS Vita) keep every screen as a task at a fixed place, with a pointer to its name: search for `task::` and then for pointers to each name, and one state word at the same distance from every name says which screens are up. Their message and choice windows keep the rows as drawn (UTF-16 codes, x, furigana marks), so the places need no measuring; they draw furigana before its word in the same row and add a space of their own after `？` and `！`. Words lettered in pictures (balloons, centred lines) are in the scenario as a command of their own, for the message history.

## Chunsoft / Spike Chunsoft (Sound Novels, Danganronpa, Zero Escape)

- **Reference scripts:** `games/ps1/kamaitachi-no-yoru/SLPS-01794.lua`, `games/ps1/otogirisou/SLPS-01645.lua`, `games/nds/nine-hours-nine-persons-nine-doors/BSKJ.lua`, `games/psp/428-shibuya/ULJS00219.lua`, `games/psp/danganronpa/NPJH50372.lua`, `games/3ds/virtues-last-reward/000400000005DE00.lua`, `games/vita/virtues-last-reward/PCSG00020.lua`, `games/vita/danganronpa-1-2-reload/PCSG00202.lua`, `games/switch/danganronpa-v3/01001AB0140F2000.lua`, `games/switch/the-hundred-line/0100D9D021782000.lua`
- **Typical encoding:** Shift-JIS on PS1/DS/PSP; UTF-8 or UTF-16LE on Vita/Switch.
- **What to look for:** Danganronpa titles separate the active dialogue buffer from speaker IDs (a small integer indexing a character-name table) and use `<CLT N>` colour tags that should be stripped. Sound novels often keep a full-page text buffer; track the page/cursor index so only newly revealed text is emitted. Zero Escape Vita (`PCSG00020`) uses UTF-8 with `<N>` line breaks and `<K>`/`<P>`/`<F:...>` formatting tags (strip `<[^>]+>` after converting `<N>`), with a static struct holding the UTF-8 speaker pointer, box visibility flag, and dialogue box pixel rect.
- **Virtue’s Last Reward on 3DS** keeps the UTF-8 message and speaker in separate HUD objects. Strip markup and read only additions at successive waits on the same page.

## Atlus (Shin Megami Tensei, Persona)

- **Reference scripts:** `games/ps2/shin-megami-tensei-nocturne/SLPM-65462.lua`, `games/ps2/digital-devil-saga/SLPM-65597.lua`, `games/ps2/persona-3/SLPM-66445.lua`, `games/ps2/persona-3-fes/SLPM-66690.lua`, `games/ps2/persona-4/SLPM-66978.lua`, `games/3ds/shin-megami-tensei-iv/0004000000088A00.lua`
- In Persona 3 FES the speaker's name is a separate row of laid-out glyphs in the message window.
  Check the signed spacing byte on each row. Answers and dialogue use different spacing.
- **Typical encoding:** Custom `.charset` tables on PS2 (`F2`/`F1` control opcodes, 16-bit glyph indices) or UTF-8/Shift-JIS on 3DS.
- **What to look for:** Message boxes use Atlus BMD/BF bytecode with `0xF1`/`0xF2` control tags (line breaks, wait-for-input, speaker ID, player-name substitution). Check `games/ps2/persona-4/` and `games/ps2/shin-megami-tensei-nocturne/` for how Atlus control opcodes and `.charset` files are decoded.

## Capcom (Ace Attorney / MT Framework / RE Engine)

- **Reference scripts:** `games/3ds/layton-vs-ace-attorney/0004000000078B00.lua`, `games/3ds/phoenix-wright-ace-attorney-trilogy/0004000000108800.lua`, `games/switch/phoenix-wright-ace-attorney-trilogy/0100CB000A142000.lua`, `games/switch/apollo-justice-trilogy/010020D01B890000.lua`, `games/switch/great-ace-attorney-chronicles/0100D7F00FB1A000.lua`
- **Typical encoding:** UTF-16LE on 3DS and Switch.
- **What to look for:** A fixed 2- or 3-line display buffer populated character by character, plus a speaker ID and message-box visibility flag. Because dialogue types out incrementally, wait for the line to stabilize (or hook the message-start function) rather than emitting partial strings every frame.

## Falcom (Trails / Kiseki, Tokyo Xanadu)

- **Reference scripts:** `games/psp/sora-no-kiseki-fc/ULJM05170.lua`, `games/vita/sora-no-kiseki-fc/PCSG00488.lua`, `games/switch/tokyo-xanadu/010080C01AA22000.lua`
- **Typical encoding:** Shift-JIS on PSP; UTF-8 on Vita/Switch.
- **What to look for:** Dialogue buffers with `#N` / `#C` / `#0W` control sequences (speed, colour, portrait, voice ID) and a separate speaker-name field. Strip `#` tags before emitting.

## Square / Square Enix (Final Fantasy, Dragon Quest, Star Ocean)

- **Reference scripts:** `games/ps1/final-fantasy-vii/SLPS-00700.lua`, `games/ps1/final-fantasy-ix/SLPS-02000.lua`, `games/ps2/final-fantasy-x/SLPS-25088.lua`, `games/ps2/dragon-quest-v/SLPM-65555.lua`, `games/switch/dragon-quest-iii-hd-2d/01003E601E324000.lua`, `games/switch/star-ocean-2r/010065301A2E0000.lua`
- **Typical encoding:** Custom `.charset` tables on PS1/PS2; UTF-16LE or UTF-8 on Switch (Unreal Engine / Unity).
- **What to look for:** Classic PS1/PS2 titles map characters through a custom font table; modern Switch remakes typically run on Unity (IL2CPP) or Unreal Engine with standard UTF-16LE `FString` / `System.String` objects.

## Unity / IL2CPP (Modern Switch and Vita titles)

- **Reference scripts:** `games/switch/mahou-shoujo-no-majo-saiban/0100D20026E02000.lua`, `games/switch/star-ocean-2r/010065301A2E0000.lua`, `games/switch/super-mario-rpg/0100BC0018138000.lua`
- **Typical encoding:** UTF-16LE (`System.String` has length at `+0x10` and UTF-16LE characters starting at `+0x14` on 64-bit Switch, or `+0x08`/`+0x0C` on 32-bit Vita).
- **What to look for:** Check `python tools/agent.py hooks` first — 0xDC00's Agent scripts already cover a large number of Unity Switch/Vita games via TextMeshPro (`TMP_Text::set_text`) or Naninovel/Utage hooks. Strip Unity rich-text tags (`<color=...>`, `</color>`, `<size=...>`, `<ruby=...>`) before emitting.

## HuneX

- **Reference scripts:** `games/ps2/clannad/SLPM-66302.lua`, `games/ps2/ayakashibito/SLPM-66491.lua`, `games/ps2/tomoyo-after/SLPM-66611.lua`, `games/vita/tokeijikake-no-ley-line/PCSG01015.lua`, `games/vita/the-house-in-fata-morgana/PCSG00961.lua`
- **Typical encoding:** Shift-JIS.
- **What to look for:** A fixed buffer holds the raw message text alongside a state word whose bits indicate typing, waiting for input, and an active choice (`0x40` and `0x10` on PS2). On Vita, check the two bytes before the message for its length. In Fata Morgana, advancing can append a sentence to the same buffer. On PS2, choice strings are spaced 100 bytes apart and the cursor stays `0xFFFF` until a direction is pressed. Messages can pause mid-sentence to sync with voice audio, so wait until the full line finishes. Speakers appear either inline (`【name】`) or as a separate image selected by an ID.

## Regista

- **Reference scripts:** `games/ps2/i-o/SLPM-66272.lua`, `games/ps2/h2o/SLPM-66921.lua`, `games/ps2/himawari/SLPM-55245.lua`
- **Typical encoding:** Shift-JIS with `%` commands (`%N` for line breaks; `%K`, `%P`, `%O` for waits).
- **What to look for:** A single message buffer pairs with a table of drawn characters listing each character's x position and width. Two adjacent bytes flag whether the window is hidden and whether the menu or backlog is open, while the message and choice remain in memory. Choices start with an active byte, followed by the cursor (`0xFF` until the d-pad highlights an option) and the option count.

## Idea Factory / Otomate (STCM2)

- **Reference scripts:** `games/ps2/hakuouki/SLPM-55064.lua`, `games/ps2/clock-zero/SLPM-55281.lua`
- **Typical encoding:** Shift-JIS with `#` commands (`#n` for line breaks, `#Color[...]`, `#Speed[...]`).
- **What to look for:** An array of windows stores each window's name, text, and state. The speaker sits in its own buffer with a visibility flag, and choices use two structs for state and options. Because the option count stays in memory after a choice closes, always check the active flag.

## rUGP

- **Reference scripts:** `games/vita/chaos-head-noah/PCSG00434.lua`
- **Typical encoding:** Shift-JIS on the PS Vita.
- **What to look for:** The executable stores class names and Japanese descriptions that reveal every window type in the game. Start from those names and follow the object tree: an object keeps the same ID across scenes and save loads, even when its memory address changes.

## Higurashi Matsuri and Togainu no Chi (PS2)

- **Reference scripts:** `games/ps2/higurashi-matsuri-kakera-asobi/SLPM-66913.lua`, `games/ps2/togainu-no-chi/SLPM-66856.lua`
- **Typical encoding:** Shift-JIS with one-letter commands (`k` for wait, `r` for line break, `v` for voice, `b<reading>.<<base>>.` for furigana).
- **What to look for:** The whole script is in memory, and a scene object holds the layout of the drawn characters.

## KAG3 / Kirikiri port (PS2)

- **Reference scripts:** `games/ps2/fate-stay-night-realta-nua/SLPM-66512.lua` (`SLPM-66513.lua` is a copy)
- **Typical encoding:** Shift-JIS with `%` commands and `%[base%:reading%]` furigana.
- **What to look for:** Lines append to a single buffer until the page fills, so emit only newly added text. Text size is a user setting that shifts every character's position.

## Lucifen (PC)

- **Reference scripts:** `engines/lucifen/lucifen/engine-lucifen.lua`, which reads the games, and `games/lucifen/oretachi-ni-tsubasa-wa-nai/ORE_TUBA.lua`, which only gives a game its title and asks for the engine script.
- **Typical encoding:** UTF-8, as the core gives it.
- **What to look for:** Played in Furoshiki's Lucifen core, which has no processor to hook. The core shows a block of memory with each line, its speaker, its choices and every character's place, so a new game should need only a title script with `-- reader: uses lucifen`. Only Oretachi ni Tsubasa wa Nai has been tried.

## NScripter (PC)

- **Reference scripts:** `engines/nscripter/nscripter/engine-nscripter.lua`, which reads the games, and `games/nscripter/tsukihime/NS_DD3BC5CF.lua`, which only gives a game its title and asks for the engine script.
- **Typical encoding:** UTF-8, as the core gives it.
- **What to look for:** Played in Furoshiki's NScripter core, which has no processor to hook. The core shows a block of memory with the page's text, every character's place, the choices and the backlog, so a new game should need only a title script with `-- reader: uses nscripter`. A page fills the screen and is read in pieces, one for each click.

## Siglus (PC)

- **Reference scripts:** `engines/siglus/siglus/engine-siglus.lua`, which reads the game text. Both `games/siglus/tsukikana/SIGLUS_A2CA8989.lua` and `games/siglus/summer-pockets-reflection-blue/SIGLUS_67A89228.lua` select it by title.
- **Typical encoding:** UTF-8, as provided by the core.
- **What to look for:** Games run in Furoshiki's Siglus core, which has no processor to hook. The core exposes a block of memory containing the line, its speaker, each character's position, choices, phone messages, and the backlog, so a new game should only need a title script with `-- reader: uses siglus`. Some opening captions in Summer Pockets are absent from that block. Check again at the first message window.

## PC-98

- **Reference script:** `engines/pc98/pc98/engine-pc98.lua`, which reads every game that draws its text with the PC-98's built-in font. Individual games do not need their own scripts.
- **Typical encoding:** The built-in font's JIS codes, which the core reports as the game draws them.
- **What to look for:** Text that a game draws as graphics cannot be read this way. This is common in fan translations.

## Scripts with no shared engine

No other script here is known to share an engine with these games. Another title from the same developer might, so check the script first, but expect to search memory from scratch: `amagami`, `aoi-shiro`, `ar-tonelico`, `canvas`, `canvas-2`, `cartagra`, `duel-savior-destiny`, `ef`, `eien-no-aselia`, `eve-burst-error-plus`, `kimi-ga-nozomu-eien`, `kira-kira`, `koihime-musou`, `littlewitch-romanesque`, `otome-wa-boku-ni-koishiteru`, `phantom-of-inferno`, `quartett`, `school-days`, `shadow-hearts`, `shuffle`, `silent-hill-2`, `soul-link`, `super-robot-taisen-og`, `toheart`, `toheart-2`, `utawarerumono`, and `wind` in `games/ps2/`, plus `white-album-2` in `games/vita/`.

A few pairs are worth comparing. Metal Gear Solid 2 and 3 (`metal-gear-solid-2`, `metal-gear-solid-3`) work almost identically, each using a `.charset`. Kira Kira renders text the same way as Kimi ga Nozomu Eien at different addresses. The two Littlewitch games, Quartett! and Littlewitch Romanesque, share nothing.

On PSP, `games/psp/bullet-butlers/ULJM05941.lua` follows a message number to a
big-endian sequence of font indices and commands. The scenario header has one
byte length per message. The draw list supplies the speaker and cell positions,
but can retain the previous message's tail. Names use temporary glyph slots,
while ruby indexes a separate small font directly.
