# General findings and workflow tips

Short, reusable techniques, traps, and shortcuts collected by contributors and agents while writing game scripts.

Keep this file scalable:
- Add only patterns that will help **future** games (never game-specific addresses or one-off notes).
- Put engine-specific formats in [engines.md](engines.md) and console-specific quirks in [consoles.md](consoles.md).
- Keep each entry to 2 to 4 lines.

## Finding text and pointers quickly

- **`text-diff` beats blind searching:** Take two snaps across a single line advance (`snap s1`, `press`, `snap s2`, `text-diff s1 s2`). In one pass it separates unwrapped text, wrapped text (with `\n`), typewriter buffers, and backlog entries.
- **Avoid stack buffers when reading per frame:** Buffers on the thread stack (often surrounded by `0xCC` padding) can shift by 4 or more bytes between lines. Instead, search the static data segment for a pointer to the heap copy of the same text, or a static `std::vector` (`begin`, `end`, `cap`) that holds the active message object.
- **Find menu-suppression flags in seconds:** Take one snap with dialogue visible and one with the in-game System Menu open, then diff the static data segment for `0 -> 1` flips. That usually narrows the candidates to 1 to 5 addresses immediately. Do the same for the backlog, a full screen (save, options) and the hidden window: each often has a flag of its own. Check that the flag goes back when the screen closes.
- **Text in memory may not be on screen:** Games often leave the last message, choice count, or finished page in memory after the window closes or a menu opens. Always gate each text on a flag that confirms it is visible.
- **Unsearchable lines may be video or images:** Openings, prologues, titles, and nameplates are often pre-rendered. Check the game's files for videos and watch a new game run without skipping before searching memory. Image-based speaker names usually have a numeric ID in memory that you can map to a name table.
- **LunaHook or Agent addresses from a sister release can still help:** One worked directly for another PS2 edition of ef. For a different game, look near the same structures, but locate every address fresh.
- **Check for missed lines against the game's own script:** When the script file can be walked, read on fast for a few minutes, then compare it with the `lines` table of Furoshiki's `reader.db`. A line that is missing between two that were read is a bug `watch` does not show: a delay before reading that a quick press beats, or a character the game adds or leaves out when it draws.
- **Reaching a choice:** Auto mode waits for voices and is slow. Press confirm at full speed (`agent.py send "speed 0"`, and `"speed 100"` for normal speed again), save states often, and check a screenshot at a choice before pressing: some games highlight no option at first, while others pick the first at once.

## Layout and Lua API gotchas

- **Leading fullwidth indents and `\n` wraps:** When a game inserts literal `\n` wrap markers and a leading fullwidth space (`　`, Shift-JIS `0x81 0x40`), strip the leading `　` from the emitted text while still advancing `x` by one cell on the first row. That keeps dictionary lookups and Anki cards clean while placing every overlay cell directly on its character.
- **Emit a choice after its message:** A later message clears the choice, so emit the message first. When a table loop emits or clears several windows, sort its keys: `pairs()` has no fixed order and will break recording replay.
- **Wait for a flag instead of full fade:** Character fade values can stop short once the game waits for input, so waiting for the max value may never emit. Check the wait or arrow flag instead.
- **Multi-part messages:** A game may pause mid-message for input or voice audio. After an input wait, emit only the new part. After a voice pause, wait until the full sentence finishes.
- **Pages with several messages:** Give each message its own window (`message1`, `message2`) so earlier messages on the page stay clickable.
- **Exact Lua API names:** Use `mem.cstr(addr, max)` (not `mem.cstring`), `text.sjis(...)` / `text.utf8(...)` / `text.utf16le(...)` (not `text.decode`), and `reader.hook(addr, function(regs) ... end)` (registers are passed via the `regs` parameter; there is no global `cpu`). Full reference: [script-api.md](script-api.md).
- **Skip `agent.py verify` save-state failures on cores without save states:** `verify` accepts `--gap` in either seconds (`1.5`) or milliseconds (`1500`), and skips save-state testing automatically on PS Vita.
