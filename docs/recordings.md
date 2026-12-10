# Recordings: testing a script with no game

A recording is a small text file of one short session with a game: what the game's script read
from the game, frame by frame, and the lines it produced. Replaying it runs the script again on
what it read then, with no game and no emulator, and compares the lines. It answers two
questions that otherwise need the game and a person to press through it:

- after a change to a script, does it still read the part that was recorded as it did?
- after a change to Furoshiki, do the scripts here still read as they did?

It does not show that a script reads the rest of its game, and a script that was changed to
read other places in memory cannot be answered from an old recording (the replay says so; make
the recording again).

## Make one

With the game running in Furoshiki, its script loaded and a line on screen
(`python tools/agent.py setup` and `start`, as for writing a script):

```sh
python tools/agent.py send "record <full path>/games/<console>/<game>/<ID>.opening.rec"
python tools/agent.py press east --times 10 --gap 2500     # play: ten lines or so
python tools/agent.py send "record stop"
```

`record` loads the script again and writes from there on; `record stop` ends the file. Then
check that it replays, and look at what it holds:

```sh
python tools/replay.py --show games/<console>/<game>/<ID>.opening.rec
```

It must say `same` and list the lines you saw in the game. Commit the file with the script.

Keep it short: a minute of play, about ten lines, with a choice if one is near. A recording of
a game that is read from plain text in memory is a few kilobytes. One of a PC game that reports
every character drawn is some hundred kilobytes for twenty pages; keep those to one scene.
Recording stops by itself at 16 MB.

## Its name and place

`<ID>.<label>.rec` beside the script it tests: `games/<console>/<game>/SLPM-12345.opening.rec`.
The label is lower-case letters, digits and hyphens and says which part of the game it is
(`opening`, `first-choice`, `battle`). A game can have several.

A game read by an engine script has its recording in its own folder all the same, under its
own ID: the file names the engine script it was made with. A recording that belongs to no one
game's folder goes beside the engine script as `engine-<name>.<label>.rec`.

Recordings are not installed by Furoshiki: `scripts/` does not get them.

## Replay them

```sh
python tools/replay.py          # every recording under games/ and engines/
```

One line a recording:

- `same`: the script produced the recorded lines, each in the frame it did then.
- `CHANGED`: with the first line that differs, as recorded and as produced now. Either the
  change was meant (make the recording again and say so in the pull request) or it broke the
  script.
- `NOT RUN`: the script does not load, or is not found.
- `the script now reads N time(s) from places the recording does not have`: the script reads
  other memory than when the recording was made. Make the recording again with the game.

The replay is done by `furoshiki-replay`, a small program in Furoshiki's folder from version
0.7 on (in the source tree it is built by `home/tools/build-desktop.sh reader-replay`).
`tools/replay.py` looks for it in the environment variable `FUROSHIKI_REPLAY`, on the `PATH`,
in the folder `python tools/agent.py setup` was told, and in a Furoshiki source tree beside
this repository.

## What is in the file

Only what the script asked the game for, and what it made of it:

- the game's ID, the script's file name, and each module's address, size and build number;
- the bytes of each memory read the script made, written again only when they changed. For
  most scripts that is a few pointers and the text on screen. A hook's address is read once
  (four bytes of the game's code) to see that it is mapped;
- the registers a hook read, and the frame each thing happened in;
- the lines the script produced (their text, speaker, window and reading aids), and for each
  layout a short number made from its rectangles.

No picture, no sound, no save and no other part of the game's memory. The text in it is the
text the game showed during that minute: the same lines a pull request's report quotes.

The format, line by line, is described at the top of `shared/reader/core/recording.h` in
Furoshiki's source.
