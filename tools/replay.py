#!/usr/bin/env python3
"""Replays every recording through its script, with no game and no emulator.

    python tools/replay.py [--show] [PATH...]

A recording (games/<console>/<game>/<ID>.<label>.rec, or engine-<name>.<label>.rec in an
engine's folder) holds what a script read from its game during one session and the lines it
produced (docs/recordings.md). The replay runs the script again on what it read then and
compares the lines: "same", or "CHANGED" with the first line that differs.

With no PATH: every recording under games/ and engines/. --show prints each recording's lines
as the script produces them now.

The work is done by Furoshiki's reader-replay program. It is looked for in the environment
variable FUROSHIKI_REPLAY, then on the PATH, then in a Furoshiki source tree beside this
repository (../furoshiki/home/build-desktop). The exit status is 0 when every recording gave
the same output.
"""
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
    found = shutil.which("reader-replay")
    if found:
        return found
    for name in ("reader-replay", "reader-replay.exe"):
        beside = ROOT.parent / "furoshiki" / "home" / "build-desktop" / name
        if beside.is_file():
            return str(beside)
    sys.exit("reader-replay is not found: set FUROSHIKI_REPLAY to it (docs/recordings.md)")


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
