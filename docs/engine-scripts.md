# Engine scripts

A game script reads one game. An engine script reads every game of an engine, or of one era of
an engine, that has no script of its own. One engine script is worth many game scripts, so look
for one before writing a script for a game, and think of one when two games' scripts turn out
nearly the same.

## Where they are

```
engines/<console>/<name>/engine-<name>.lua     the script
engines/<console>/<name>/README.md             notes (optional)
engines/<console>/<name>/engine-<name>.<label>.rec   recordings that test it (docs/recordings.md)
```

`<name>` is lower case with hyphens and says the engine and, where it matters, the era:
`system4-sact2`. `tools/build-lists.py` puts the script beside the console's game scripts in
`scripts/<console>/` and names it in `index.json` under `engines`.

## The header

```lua
-- reader: engine system4-sact2
-- reader: reads Dialogue, speakers and narration
-- reader: modules SACT2 MsgLogManager
```

- `engine` is the folder's name.
- `modules` lists modules a game must have, all of them, for the script to fit. A module is a
  part of the game the core names as it loads the game: an executable's name on consoles that
  have them, an engine library for a PC engine core. Case does not count.
- `games` lists game IDs the script fits, for engines a core cannot recognise:
  `-- reader: games ULJM05887 ULJM05821`. A script may have both lines.

## How Furoshiki chooses a script

1. The game's own script, `<ID>.lua`: the user's scripts folder first, then the installed ones.
2. Else an engine script that fits, by `modules` or `games`: the user's folder first.

A game's own script can build on an engine script. With the line `-- reader: uses <name>` among
its first comments, Furoshiki loads `engine-<name>.lua` first and runs the game's file after it,
in the same Lua state. The game's file may then hold only the game's `title`, `reads` and
`version` lines, which give the game its name on the shelf, or add what is the game's own.
`tools/check.py` wants the engine script named by `uses` to be in `engines/<console>/`.

## Rules

An engine script follows the rules for a game script (README.md), with these differences: it has
no `title` or `version` line, and instead of checking one build it must read nothing, quietly, in
a game it does not understand. Say in its first comment which games it was written and tried
with, and what is still a guess.

Furoshiki does not yet install engine scripts from the lists: today they reach users only in
builds that pack their scripts.
