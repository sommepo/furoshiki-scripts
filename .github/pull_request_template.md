### The game

- Title (Japanese and English):
- Console and game ID:
- Build (`python tools/agent.py lua reader.build_id`):
- Release or disc version:

### What is read

<!-- The message window, speakers, furigana, choices, other screens. -->

### Lines read in the game

<!-- Required. Paste at least five lines exactly as `python tools/agent.py watch` printed them
while you played, with their speakers, and a choice if the part played has one. A pull request
without them is not merged. -->

```
```

### Recording

<!-- Asked for, not yet required: a short recording beside the script
(`<ID>.opening.rec`, docs/recordings.md), so that later changes can be checked without the game. -->

- [ ] A recording is included, and `python tools/replay.py` says `same` for it.
- [ ] No recording. Why:

### Where the text is on screen

- [ ] The script gives `reader.layout` for every window it reads, and each character's cell
      was checked against a picture of the game (`python tools/agent.py status --all`).
- [ ] It has no layout. Why the places could not be found:

### Lookups

<!-- Required. Paste the final line of `python tools/agent.py lookups` for each kind of page (one
row, multiple rows, full page, choice) and of `python tools/agent.py lookups --none` for the menu,
backlog, save screen, and hidden window over both a line and a choice (docs/checking.md). Label
each line with its page or screen, and note any that the game lacks. -->

```
```

- [ ] I inspected the lookup screenshots, and the highlight sits on the word as drawn by the game.

### What was tried in the game

<!-- State the last scene or chapter read past the opening (docs/checking.md,
"Play past the opening"). Include results for loading an in-game save and for savestate save and
load. If you stopped in the opening, explain why. -->

### Not covered

<!-- Screens, modes or routes the script does not read, and what was not reached. -->

### Checks

- [ ] `python tools/check.py` says 0 problems (and no warning, or the warning is explained above).
- [ ] Only files in `games/<console>/<game>/`, and notes in `docs/`, are changed, and no `names-*.zip` (the maintainer makes it).
- [ ] The script is not tied to one scene, and any character table covers the whole game, not only
      the characters seen.
- [ ] Every address, layout number and action was found in this build, not copied from another
      release's script, and every `reader.action` was seen changing the game.
- [ ] I read this description against the script: it claims nothing the script doesn't do.
