# Furoshiki scripts: instructions for coding agents

This repository holds the game scripts that [Furoshiki](https://github.com/sommepo/furoshiki)
reads Japanese games with: one Lua file a game, in a folder named after the game,
`games/<console>/<game>/<game ID>.lua` (`games/psp/steins-gate/ULJM05887.lua`). A script
finds the text the game shows in the emulator's memory and reports it, so that the player can
look words up in the game's own picture. Furoshiki installs them from here.

When you are asked to add support for a game, follow the steps below from start to end. They
need nothing but Furoshiki, Python 3.9 or newer, and the user's own dump of the game. They work
on Windows, Linux and macOS. Nothing here downloads games, BIOS files, keys or firmware.

## What "done" means

A script is ready to submit once you have verified all of the following in the running game (steps 3
to 6 explain how). If anything is missing, state it in the report.

1. From a new game, each line is emitted once, in full, when it appears, with its speaker and furigana.
2. If the game has choices, at least one is emitted as a choice and cursor movement is tracked.
3. `lookups` passes on every kind of page the game has, and the screenshots show the highlight on the word.
4. `lookups --none` passes under the menu, backlog, save screen, and hidden message window.
5. Reading continues after those screens close and in a game loaded from an in-game save.
6. A recording replays as `same`, and `check.py` reports 0 problems.
7. The report quotes lines from `watch` and the output of both `lookups` commands.

## Rules

- **Never commit anything taken from a game**: dumps, extracted files, text, screenshots,
  memory snaps, fonts or glyph pictures. Your working files go in `.agent/`, which Git
  ignores. A script holds addresses and decoding logic, and a character table (step 3) the
  game's codes and the characters they stand for, nothing more.
- **Say what was seen and how.** "Read the first ten lines of the prologue in Furoshiki, as
  the game showed them" is a report; "should work" is not. Never report a step as done that
  you did not see.
- **Don't push, open a pull request or post anything without the user's word.** Make the
  branch and the commit, then show them the report.
- Bind every script to the build it was written for (step 5): a script that reads the wrong
  addresses on another release is worse than none.
- **Only a script that reads the game is offered.** If you could not make it read the game's
  lines (the text was not found, the game would not start, you ran out of time), stop and tell
  the user what is missing. Do not open a pull request with a draft, a skeleton or code that
  is not called yet, and do not describe the script as doing more than you saw it do.
- **A script must read the message window across the whole game.** Players expect text to the end.
  Do not depend on one scene's address or text, and do not build a character table with only the
  characters seen so far. Pull requests with these limits are not merged until the script reads
  the whole game.
- **Everything in the script is for this game's build, found in it.** A script of another
  console or release of the same game (the Switch trilogy for the 3DS one) is a guide to how
  the engine works, never a source of addresses, layout numbers, actions or data files. Copy
  nothing from it that you did not find again, and see work, in this build.
- **A `reader.action` must do what its label says**, changing the game, and you must have seen
  it do that in the game. An action that only returns a message is a lie to the player.
- **Leave names dictionaries (`names-*.zip`) out.** The maintainer makes each game's from VNDB
  after the merge.

## 1. What you need from the user

- The path to their dump of the game (a disc image or a cartridge or package file).
- Furoshiki's folder. It must be **version 0.3.2 or newer** (older versions lack the commands
  below); replaying a recording (step 5) needs 0.7 or newer. Furoshiki also needs a Japanese
  dictionary installed for word lookups.
- Confirmation that any required BIOS or firmware is set up in Furoshiki (PlayStation, PS2, PS
  Vita, and Switch keys). If a game fails to start, ask the user to launch it once in Furoshiki
  and fix any error it shows.
- For a Switch game, confirmation that their Furoshiki build includes a Switch core, since
  published releases do not.

Ask for what you were not given. Then:

```sh
python tools/agent.py setup "<Furoshiki's folder>"
python tools/agent.py start "<the dump>"
```

`start` prints the game's ID, its console, whether a script is loaded already and where its
script is here (`script_here`). If one is there, the game is supported: say so, and ask
whether to improve that script instead. (On Linux and macOS use `python3`. `--home DIR` gives Furoshiki a
folder of its own for the test, but then the BIOS must be put there too.)

### Check Agent scripts, LunaHook, and known engines first

Before searching memory from scratch, always check whether 0xDC00's **Agent** scripts or
**LunaTranslator's LunaHook** tables already know the game's hook addresses:

```sh
python tools/agent.py hooks
```

If `hooks` says no local hooks folder is present yet, fetch them once into `.agent/hooks/` (ignored
by Git) with `python tools/agent.py fetch-hooks`, then run `hooks` again.

If a line starts with `[core-hooks.json]`, Furoshiki has converted that entry, and passing
`--draft games/<console>/<game>/<ID>.lua` writes a starter Lua file you can load with `try`. You
still need to add the build check, speakers, choices, and `reader.layout`. Files downloaded by
`fetch-hooks` are not converted, so `--draft` cannot use them directly. Read them anyway: the
address, register, and control codes save search time. PS2 and Dreamcast
cores run no hooks: there, use a code hook only as a clue to where the text is kept, and read the text
from `reader.on_frame`.
**Whenever a script is adapted from Agent or LunaHook, preserve the source project and the
original script's `@author` credit in the top comment of the `.lua` file.**

If no Agent or LunaHook entry matches (or if a Vita hook does not fire in Vita3K), check
[docs/engines.md](docs/engines.md), [docs/consoles.md](docs/consoles.md), and
[docs/findings.md](docs/findings.md) before searching memory from scratch: they collect reusable
patterns for known engines, console quirks, and fast `text-diff` / pointer-finding workflows.

## 2. Reach the game's text

```sh
python tools/agent.py shot .agent/shots/1.png      # look at it
python tools/agent.py press east                  # PlayStation circle, Nintendo A
python tools/agent.py buttons                     # this console's button names
```

Press through the logos and the title screen into the game until a line of dialogue or
narration is on screen. Look at every picture you take: what is on screen decides your next
press. `east` and `south` are the usual confirm and cancel; Start often skips logos. Wait a
second or two after each press: `--times N --gap MS` presses several times.

## 3. Find the text in memory

`python tools/draft.py line "<the line on screen>"` does the steps below by itself for the
usual case (a line the game keeps as plain text behind a pointer): run it for five or six
lines in a row, then `python tools/draft.py write` writes a first script to finish by hand.
It prints what it found and what it could not; when it finds no pointer that holds for every
line, go on by hand as below.

Take three to six characters of the line on screen (kanji and kana, no punctuation):

```sh
python tools/agent.py find "未来を"
```

It searches the whole memory in Shift-JIS, EUC-JP, UTF-8 and UTF-16 and prints each address
with what is around it. Several hits are usual: the game's whole script, a copy being
drawn, an old line. To tell them apart, go on a line and look again:

```sh
python tools/agent.py snap a        # memory now
python tools/agent.py press east    # the next line
python tools/agent.py snap b
python tools/agent.py snap c        # again, with nothing pressed
python tools/agent.py text-diff a b --same c   # changed Japanese text runs across encodings
python tools/agent.py changed a b --same c     # 4-byte pointers / counters that changed
python tools/agent.py read 0x08A96F7B 64 --enc sjis
python tools/agent.py lua "mem.u32(0x0894A000)"
```

`text-diff` extracts changed Japanese string runs (Shift-JIS, UTF-8, UTF-16LE/BE) directly so you
can spot the live dialogue buffer in one step. `changed` lists the 4-byte words that changed with
the line and then stood still: the pointer to the current message, the count of characters shown,
the window's state. `read` and `lua` (any expression of the script API, run in the game) check what
each is.

When `find` finds nothing for text clearly visible on screen, first check whether it is real text.
Words in an opening, prologue, or title are often part of a video or image, so no search will find
them. Try a line from the normal message window instead. If that matches, the first line is likely
a video or image; note it in the report and move on.

If a line in the message window is not found either, the game numbers its
characters in a font of its own. Its script then needs a **character table**,
`<ID>.charset` beside the script: UTF-8 text that says which character each of the game's
codes stands for, which the script reads with `reader.data("charset")`. The tables in
`games/ps1/final-fantasy-vii`, `games/ps2/persona-4` and `games/ps2/metal-gear-solid-2` show
the usual forms: the characters in the font's order, one string or row by row; a code and its
character on each line; a hash of a glyph's pixels and its character. To make one:

- Find the codes of the line on screen in memory (`snap` and `changed` while the line types
  out, or the 16-bit numbers between known control codes), then the font they index.
- Many fonts follow an order of their own makers' (JIS order, the kana then the kanji): a few
  characters read off the screen fix the rest. Check every row you fill against the game.
- Map every character in the font, or every character the game's text files use, not only those
  seen on screen. If scenes or chapters use different fonts, the script must detect the active
  font and have a table for each.
- Check for duplicate characters in the table. One of the two may be wrong.
- A published table of the same game may exist (Agent's scripts, fan translation tools): use
  it only when its licence allows, and say where it came from in the table's first comment.
- A table holds codes and characters (and widths, if the script needs them), never the font's
  pictures.

## 4. Write the script

Read [docs/script-api.md](docs/script-api.md) and [docs/consoles.md](docs/consoles.md), and
one or two scripts of the same console in `games/<console>/` (a game of the same maker or
engine is the best start). Then write `games/<console>/<game>/<ID>.lua`, the folder named after
the game in lower case with hyphens, as its usual romanised or English name (`silent-hill-2`,
`kamaitachi-no-yoru`). A game's other discs or releases go in the same folder. The script has:

- the header lines (`-- reader: title`, `reads`, `version`, and `no hooks` when it uses none);
- a comment on how the game keeps its text and what is not covered;
- the build check: `python tools/agent.py lua reader.build_id`, and `error(...)` on any other.
  On the 3DS and the DS `reader.build_id` is nil: compare three or four instruction words of
  the game's code that the script depends on with `mem.u32`, as the scripts in `games/3ds/`
  do, and `error(...)` when one differs;
- the reading itself: on the PS2 and the Dreamcast from `reader.on_frame` only; elsewhere a
  frame callback or a hook. Emit a line once, when the game shows it, never earlier; the
  speaker in `speaker`; choices with `channel = "choice"`, after the message that stands under
  them, because a message that arrives later takes the choice away;
- a visibility check separate from the text buffer itself. Games often leave the last message or
  choice count in memory after the window closes. Find the visibility flags for the window, menu,
  backlog, and full-screen overlays (`docs/findings.md`), and call `reader.layout(window, nil)`
  whenever text is covered or hidden;
- where the text is, `reader.layout`: the box and each character's cell, so that the player
  can point at a word on the game's picture. This is expected of every script, not an extra.
  The game seldom keeps the places itself: they usually follow from where the box is, the size
  of a character's cell and where the rows break, measured from pictures (`agent.py shot`) and
  checked against several lines, as the scripts of the same console do. Only when they cannot
  be found, say why in a header line, `-- reader: no layout <why>`, and in the report.

## 5. Try it in the game

```sh
python tools/agent.py try games/<console>/<game>/<ID>.lua      # copied into Furoshiki, reloaded
python tools/agent.py verify games/<console>/<game>/<ID>.lua   # advance lines, test savestate, flag bugs
python tools/agent.py watch 30                                 # each line as it is read
```

`try` prints the script's error if it fails to load. In a second terminal, or between
`watch` runs, press through the game and compare what `watch` prints with your pictures:

- every line shown is read once, whole, when it appears (not before the player gets to it);
- names, numbers and the player's name come out as shown;
- a choice is reported as choices, and the game goes on after one;
- nothing is read on menus, save screens or the title, unless that is meant;
- after `send "state save 1"`, more lines, and `send "state load 1"`, it still reads;
- each character's cell sits on that character in the picture, for short and long lines, a
  line with a speaker and the answers of a choice: `python tools/agent.py status --all` lists
  the text on screen with each cell, and a picture taken at the same moment shows whether they
  match.
- text outside the message window is also read (full pages, centered text on black screens,
  letters, phones), or the report notes it is not.

Then run the checks in [docs/checking.md](docs/checking.md) to catch bugs that `watch` misses:

```sh
python tools/agent.py lookups --pictures .agent/shots   # on each kind of page
python tools/agent.py lookups --none                    # under each menu and with the window hidden
```

These checks cover words split across two rows, text left clickable under menus, and games loaded
from an in-game save.

Fix failures and run `try` again until all checks pass. Next, play past the opening
([docs/checking.md](docs/checking.md)): reach normal play, a second scene or chapter, and a choice
if the game has them. Report how far you played and what you could not reach.

When it reads, make a recording of a short stretch (a minute, ten lines or so, with a choice if
one is near): a small text file of what the script read from the game and the lines it
produced, kept beside the script. Later a change to the script, or to Furoshiki, is checked
against it with no game: [docs/recordings.md](docs/recordings.md).

```sh
python tools/agent.py send "record <full path>/games/<console>/<game>/<ID>.opening.rec"
python tools/agent.py press east --times 10 --gap 2500
python tools/agent.py send "record stop"
python tools/replay.py            # every recording here, replayed
```

## 6. Check and offer it

```sh
python tools/check.py
python tools/agent.py stop
```

`check.py` must say 0 problems. It fails a script that never reports text from a callback
(`reader.emit` from `reader.on_frame` or `reader.hook`), an action that changes nothing, and a
names dictionary that is not for a script of its folder; passing it does not show that the
script works, only the game does. A warning (a script without a layout and no
`-- reader: no layout` line) is to be fixed or explained. Make a branch named after the game and commit only the script, its recordings, and any required data
file not taken from the game. Then write the report for the user: the game and its ID, the build, what is read, whether the
characters' places on screen are given (and if not, why), what was seen and how far, what is
not covered. The report must quote **at least five lines exactly as `python tools/agent.py watch` printed them**
while playing (including speakers, and a choice if reached), plus the final line printed by each
`lookups` run and the page or menu tested.
This is what shows that the script reads the game. Before you send it, read the report
against the script line by line: every claim in it must be something the script does and you
saw. A pull request without those lines is not merged.

With their word, open the pull request. Only the maintainer can push here, so the branch goes to
the user's fork of this repository. If they have none, `gh repo fork --remote` makes it on GitHub
and points `origin` at it (this repository becomes `upstream`); without `gh`, ask them to press
Fork on GitHub and add it as a remote. Push the branch there, then
`gh pr create --repo sommepo/furoshiki-scripts` with the report, in the sections the pull
request's template has. Change nothing in `scripts/`: it is made from `games/` when the pull request is
merged, and CI refuses a pull request that edits it.

### Share reusable findings

Before finishing, pause and ask whether you learned anything that will save time on **future** games.
If so, donate a short (2 to 4 line) entry to the right doc file rather than bloating `AGENTS.md`:

- **Per-engine patterns** (the files that give the engine away, text encoding, control codes, speaker
  tables, buffer layouts) go in [docs/engines.md](docs/engines.md), with your script added to that
  engine's reference list. Add the script even when its engine is new or unknown.
- **Per-console quirks** (launch/firmware notes, register conventions, hook vs frame-read tradeoffs)
  go in [docs/consoles.md](docs/consoles.md).
- **General workflow tips and common traps** go in [docs/findings.md](docs/findings.md).

Keep donated notes concise and general (never put game-specific addresses into `docs/`). If you hit
a bug or paper cut in `tools/agent.py` or an emulator core, mention it in your report or PR
description so the tooling keeps improving.

## Where things are

| | |
| --- | --- |
| `games/<console>/<game>/<ID>.lua` | The scripts, a folder per game (with its names dictionary, and a `README.md` of notes if it has one) |
| `scripts/<console>/` | Made from `games/` by CI: what Furoshiki installs from, with each console's `index.json`. Never edited by hand |
| `docs/script-api.md` | Everything a script can call |
| `docs/consoles.md` | Each console's processor, screen space, quirks and usual encodings |
| `docs/checking.md` | How to check a script in the game: lookups, covered text, a continued game |
| `docs/engines.md` | Common VN/JRPG engines, control codes and reference scripts |
| `docs/findings.md` | Reusable cross-console workflow tips, memory-search techniques and traps |
| `tools/agent.py` | Drives Furoshiki while a script is written (`--help`) |
| `tools/draft.py` | From lines on screen to a first script: finds each in memory and what points at it |
| `tools/replay.py` | Replays every recording (`*.rec`) through its script with no game |
| `engines/<console>/<name>/engine-<name>.lua` | Engine scripts: one script for every game of an engine ([docs/engine-scripts.md](docs/engine-scripts.md)) |
| `docs/recordings.md` | Recordings: how to make one, what is in it, how they are replayed |
| `tools/check.py` | What CI checks on every pull request |
| `tools/build-lists.py` | Writes the lists (CI, after a merge) |
