#!/usr/bin/env python3
"""Replays every recording through its script, with no game and no emulator.

    python tools/replay.py [--show] [PATH...]

A recording (games/<console>/<game>/<ID>.<label>.rec, or engine-<name>.<label>.rec in an
engine's folder) holds what a script read from its game during one session and the lines it
produced (docs/recordings.md). The replay runs the script again on what it read then and
compares the lines: "same", or "CHANGED" with the first line that differs.

With no PATH: every recording under games/ and engines/. --show prints each recording's lines
as the script produces them now.

The work is done by furoshiki-replay, a small program in Furoshiki's folder (from 0.7). It is
looked for in the environment variable FUROSHIKI_REPLAY, on the PATH, in the folder
`python tools/agent.py setup` was told, then in a Furoshiki source tree beside this repository
(../furoshiki/home/build-desktop, where it is named reader-replay). The exit status is 0 when every recording gave
the same output.
"""
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def tool():
    named = os.environ.get("FUROSHIKI_REPLAY")
    if named:
        return named
    names = ("furoshiki-replay", "furoshiki-replay.exe", "reader-replay", "reader-replay.exe")
    for name in names:
        found = shutil.which(name)
        if found:
            return found
    # In Furoshiki's own folder, which `python tools/agent.py setup` was told.
    folders = []
    try:
        program = json.loads((ROOT / ".agent" / "config.json").read_text(encoding="utf-8")).get("program")
        if program:
            folders.append(Path(program).parent)
    except (OSError, ValueError):
        pass
    # In a Furoshiki source tree beside this repository.
    folders.append(ROOT.parent / "furoshiki" / "home" / "build-desktop")
    for folder in folders:
        for name in names:
            if (folder / name).is_file():
                return str(folder / name)
    sys.exit("furoshiki-replay is not found: say where Furoshiki is (python tools/agent.py setup PATH) "
             "or set FUROSHIKI_REPLAY to the program (docs/recordings.md)")


def main():
    arguments = sys.argv[1:]
    show = [a for a in arguments if a == "--show"]
    paths = [a for a in arguments if a != "--show"]
    folders = [str(p) for p in (ROOT / "games", ROOT / "engines") if p.is_dir()]
    command = [tool(), *show]
    if paths:
        for folder in folders:
            command += ["--scripts", folder]
        command += paths
    else:
        command += folders
    sys.exit(subprocess.run(command).returncode)


if __name__ == "__main__":
    main()
