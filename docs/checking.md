# Checking a script in the game

A script can pass `tools/check.py` and print the right lines in `watch`, yet still have bugs a
player hits right away. In a batch of 32 PS2 scripts, eight that passed every other check still
left words clickable under a menu, the backlog, or a hidden window. Run the checks below to catch
these bugs.

## Look up words on every kind of page

```sh
python tools/agent.py lookups --pictures .agent/shots
```

This command clicks the first and last kanji in every row of every text on screen and reports which
characters each lookup highlighted:

- `ok`: the popup opened and highlighted the clicked character.
- `none`: the dictionary had no entry there. This is normal for the second character of a compound,
  but many `none` results on one page mean the emitted text is wrong.
- `FAIL`: the popup did not open, or it highlighted the wrong characters.

Furoshiki needs a dictionary installed for this check. Run it once on each kind of page the game
has: a one-row message window, a multi-row message window, a full-screen text page, a choice, a
letter, a phone, or a chat.

**Inspect the screenshots too.** The command clicks the coordinates your script reported, so it
still passes if every cell is shifted by the same offset. In each screenshot, verify that the
highlight sits directly on the word drawn by the game.

## Look up a word split across two rows

Click the first character of a wrapped word. The whole word must appear in the popup, and the
highlight must cover both rows. Check furigana after the wrap, and verify that separate choice
answers stay separate. If no split word appears while playing, replay a synthetic one (such as 学 at
the end of a row and 校 on the next) and note this in the report.

- A soft wrap at the end of a full row only moves the next character down. Keep 学校 together in one
  `reader.emit` with one cell per character, do not insert a `\n` or a `false` cell, and count ruby
  offsets in the joined text. Some versions of
  Furoshiki stop a lookup at `\n`, and in a choice `\n` separates the answers.
- Keep real paragraph breaks and separate choice answers.
- Prefer the game's own marker for a wrapped row. If the game uses the same code for soft wraps and
  real breaks, check full rows, blank lines, and indents before deciding which rows to join.
- If the two parts of a word arrive in separate events, check when the script emits each part.
  Removing a line break will not merge two separate events.

## Check that covered text cannot be clicked

Run this check once over a dialogue line and once over a choice. Open each screen below in turn,
check a screenshot to confirm it opened, and then run `lookups --none`:

- the system menu
- the backlog (message history)
- the save, load, and options screens
- the hidden message window, if a button hides it

```sh
python tools/agent.py shot .agent/shots/menu.png
python tools/agent.py lookups --none
```

The command must report that nothing can be clicked. If the game leaves the text visible (for
example, a small menu beside the message), that text may stay clickable; note this in the report.

Close the screen again. The same text must return without being emitted a second time, and the next
line must still be read. A flag that stays set after a screen closes will silence the script.

In auto mode, the first press may only cancel auto mode, so trust the screenshot rather than the
button press.

## Play past the opening

Openings often use a separate window, font, or memory addresses, so a script may stop reading
afterward. Play on until you have tested all of these:

- normal play after the introduction ends
- a second scene or chapter loaded after the first
- a choice, if the game has them
- the menus, and the text again after you close them
- continuing from an in-game save made past the opening

Compare `watch` output with the screen throughout. If lines stop, check for an address that
changed with the scene or a code missing from the character table. If you cannot reach one of
these, report which one, where you stopped, and why.

## Read a new game and a continued one

- Start a new game and let the opening play without pressing buttons. Skipping the opening can miss
  lines shown before the first message window.
- Save inside the game, close it, start it again, and load that save. Some games store text
  elsewhere after loading a save, which a save state will not show.
- On consoles with save states, also save a state, advance, load it, and confirm the next line is
  read. The PS Vita has no save states, so an in-game save is the only test there.
