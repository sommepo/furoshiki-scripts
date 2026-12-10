#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Make a first draft of a game's script from lines that something else read: OCR, a text
hook, or a person typing what is on the screen.

    python tools/draft.py line "岡部「聞こえるか、まゆり」"   # while that line is on screen
    python tools/draft.py show                           # where the lines seen so far were found
    python tools/draft.py write [--out FILE]             # the draft script
    python tools/draft.py clear                          # forget the lines of the running game

Furoshiki must be running the game with its control channel open (tools/agent.py start).
`line` is called once for each of a few lines, each while the game shows it. It searches the
game's memory for the line in the encodings games use (Shift-JIS, EUC-JP, UTF-8, UTF-16), in
pieces, so that a misread character or the game's own markup inside the line does not hide it.
For every place found it notes where that text begins and which words of memory point at it.
`write` then looks for what held every line:

- a fixed place, where each line was found in turn (the game copies the line it shows there), or
- a pointer, a word of memory that pointed at each line in turn (the game shows text where it
  is stored and keeps its address).

It writes a script that reads that place once a frame and reports the text when it has changed
and stood still for a few frames. The draft has no speaker rules beyond 【name】, no places of
the characters on screen and no choices: a person or an agent finishes it (AGENTS.md). Three
lines are the least `write` takes; lines from different scenes, with and without a speaker,
make a better draft. What is seen is kept in .agent/draft/<game ID>.json.
"""
import argparse
import importlib.util
import json
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("agent", ROOT / "tools" / "agent.py")
agent = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent)

DRAFTS = agent.STATE / "draft"
# What splits a line into pieces to search for: spaces, punctuation and brackets, where OCR
# errs most and where games put their own markup.
SPLIT = re.compile(r"[\s　、。，．！？!?「」『』（）()\[\]【】《》…‥―─ー・:：~〜]+")
MIN_PIECE = 3      # characters: shorter pieces are found all over memory
PIECES = 3         # the longest pieces of a line are searched for
HITS = 48          # places kept for one piece in one encoding
BACK = 512         # bytes looked back from a piece for the start of its text
POINTERS = 24      # pointers kept for one start
LEAST = 3          # lines `write` needs
DECODERS = {"sjis": "text.sjis", "eucjp": "text.eucjp", "utf8": None,
            "utf16le": "text.utf16le", "utf16be": "text.utf16be"}


def pieces_of(text):
    found = sorted({p for p in SPLIT.split(text) if len(p) >= MIN_PIECE}, key=len, reverse=True)
    return found[:PIECES] or [text.strip()]


def start_of(data, offset, encoding):
    """Where the text that holds data[offset] begins: after the zero that ends what is before it."""
    low = max(0, offset - BACK)
    if encoding.startswith("utf16"):
        at = offset
        while at - 2 >= low and data[at - 2:at] != b"\0\0":
            at -= 2
        return at
    at = data.rfind(b"\0", low, offset)
    return offset if at < 0 and low > 0 else at + 1


def offset_of(address, regions):
    at = 0
    for region in regions:
        if region["base"] <= address < region["base"] + region["size"]:
            return at + address - region["base"]
        at += region["size"]
    return None


def pointers_into(data, regions, ranges):
    """The 4-byte words of memory that point into one of RANGES ([(first, last)], each from a
    text's beginning to the piece found in it): [(the word's address, what it holds)]. An
    8-byte pointer is found by its low half."""
    if not ranges:
        return []
    low, high = min(r[0] for r in ranges), max(r[1] for r in ranges)
    out, at = [], 0
    for region in regions:
        size = region["size"]
        if region.get("state") != 3:
            words = memoryview(data)[at:at + size - size % 4].cast("I")
            for index, value in enumerate(words):
                if low <= value <= high and any(first <= value <= last for first, last in ranges):
                    out.append((region["base"] + index * 4, value))
                    if len(out) >= POINTERS * 8:
                        return out
        at += size
    return out


def observe(text, channel):
    path, regions = agent.snapshot(channel, "draft")
    data = path.read_bytes()
    hits, seen = [], set()
    for piece in pieces_of(text):
        for encoding, needle in agent.patterns(piece, list(agent.ENCODINGS)):
            at, count = 0, 0
            while count < HITS:
                at = data.find(needle, at)
                if at < 0:
                    break
                address, region = agent.address_of(at, regions)
                if address is not None and region.get("state") != 3:
                    start = address - (at - start_of(data, at, encoding))
                    if (encoding, start) not in seen:
                        seen.add((encoding, start))
                        begin = at - (address - start)
                        end = data.find(b"\0\0" if encoding.startswith("utf16") else b"\0", at, at + 1024)
                        hits.append({"encoding": encoding, "piece": piece, "address": address,
                                     "start": start, "pointers": [],
                                     "bytes": data[begin:end if end >= 0 else at + 1024].hex()})
                    count += 1
                at += 1
    # One pass over memory for every word that points into a found text, at its beginning or
    # anywhere before the piece (a game's text often has a few bytes of its own in front).
    found = pointers_into(data, regions, [(hit["start"], hit["address"]) for hit in hits])
    for hit in hits:
        hit["pointers"] = [[where, value] for where, value in found
                           if hit["start"] <= value <= hit["address"]][:POINTERS]
    return hits


def store(game):
    return DRAFTS / f"{game}.json"


def load(game):
    try:
        return json.loads(store(game).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {"game": game, "lines": []}


def running(channel):
    now = agent.status(channel)
    if not now.get("title_id"):
        raise SystemExit("No game is running: python tools/agent.py start GAME_FILE")
    return now


def cmd_line(args):
    channel = agent.Channel()
    now = running(channel)
    kept = load(now["title_id"])
    kept["title"] = now.get("title", "")
    began = time.monotonic()
    hits = observe(args.text, channel)
    kept["lines"] = [line for line in kept["lines"] if line["text"] != args.text]
    kept["lines"].append({"text": args.text, "frame": now.get("frame", 0), "hits": hits})
    DRAFTS.mkdir(parents=True, exist_ok=True)
    store(now["title_id"]).write_text(json.dumps(kept, ensure_ascii=False), encoding="utf-8")
    by = {}
    for hit in hits:
        by[hit["encoding"]] = by.get(hit["encoding"], 0) + 1
    found = ", ".join(f"{count} as {encoding}" for encoding, count in sorted(by.items())) or "nowhere"
    print(f"line {len(kept['lines'])} of {now['title_id']}: found {found} "
          f"({time.monotonic() - began:.1f} s)")
    if not hits:
        print("Not found in any encoding. Is the line still on screen? A game with its own "
              "character table cannot be drafted this way yet (docs/consoles.md).")
    elif len(kept["lines"]) < LEAST:
        print(f"{LEAST - len(kept['lines'])} more line(s), then: python tools/draft.py write")


def candidates(kept):
    """What held the lines: [(how many lines, kind, encoding, address)], the best first. A fixed
    place counts for a line when that line's text began there; a pointer when it pointed at
    where the line's text began."""
    lines = kept["lines"]
    fixed, pointer = {}, {}
    for index, line in enumerate(lines):
        for hit in line["hits"]:
            fixed.setdefault((hit["encoding"], hit["start"]), set()).add(index)
            for where, value in hit["pointers"]:
                pointer.setdefault((hit["encoding"], where), {})[index] = value
    out = []
    for (encoding, address), which in fixed.items():
        out.append((len(which), "fixed", encoding, address))
    for (encoding, address), which in pointer.items():
        # A pointer that pointed at the same place for every line is a pointer to a fixed
        # place, which the fixed candidates already have.
        if len(set(which.values())) > 1 or len(which) == 1:
            out.append((len(which), "pointer", encoding, address))
    # Most lines first; of two that held as many, the pointer (text read where the game
    # keeps it has its markup and is there before it is drawn), then the lower address.
    out.sort(key=lambda c: (-c[0], c[1] != "pointer", c[3]))
    return out


def cmd_show(args):
    channel = agent.Channel()
    kept = load(running(channel)["title_id"])
    lines = kept["lines"]
    print(f"{kept['game']}: {len(lines)} line(s)")
    for count, kind, encoding, address in candidates(kept)[:args.limit]:
        print(f"  {count}/{len(lines)} lines  {kind:7}  {encoding:8}  0x{address:08X}")


def row_break(kept, kind, encoding, address):
    """What the game writes where a line of the text ends, learned from the lines given with
    their line breaks: the same few characters between two rows, every time. None when the
    lines had no breaks, or what is between rows differs."""
    seen = set()
    for line in kept["lines"]:
        rows = [row.strip("　 ") for row in line["text"].split("\n") if row.strip("　 ")]
        if len(rows) < 2:
            continue
        for hit in line["hits"]:
            if hit["encoding"] != encoding or "bytes" not in hit:
                continue
            if kind == "fixed" and hit["start"] != address:
                continue
            if kind == "pointer" and not any(where == address for where, _ in hit["pointers"]):
                continue
            text = bytes.fromhex(hit["bytes"]).decode(agent.ENCODINGS[encoding], "replace")
            for first, second in zip(rows, rows[1:]):
                a, b = text.find(first), text.find(second)
                if a >= 0 and b > a + len(first):
                    seen.add(text[a + len(first):b].strip("　"))
    seen.discard("")
    return seen.pop() if len(seen) == 1 else None


def records(channel, address):
    """Words of memory that point just before ADDRESS: when ADDRESS is inside a record the game
    allocates, one of them is where the game keeps that record's address."""
    path, regions = agent.snapshot(channel, "draft")
    found = pointers_into(path.read_bytes(), regions, [(address - 0x400, address)])
    return [(where, address - value) for where, value in found if where != address][:16]


TEMPLATE = '''-- reader: no hooks
-- reader: title {title}
-- reader: reads Dialogue (a draft made from {count} lines; not finished by a person)
-- reader: version {game}
-- reader: no layout a draft: where the text is on the screen is not known yet
-- reader: draft
--
-- A first draft made by tools/draft.py from {count} lines that were read off the screen, each
-- searched for in the game's memory.
-- {found}
{record}-- Still to do by a person or an agent: check it over more of the game, the speaker's name,
-- the game's own markup in the text, the characters' places on screen, choices.
{build}
local TEXT = 0x{address:08X}   -- {what}
local LIMIT = 1024           -- bytes read at most
local SHOWN_FRAMES = 6       -- a line is reported once it has not changed for this long

local function line()
{read}
    if not raw or #raw == 0 then return nil end
    return {decode}
end

local last, seen, since = nil, nil, 0
reader.on_frame(function()
    local now = line()
    if now ~= seen then
        seen, since = now, reader.frame()
        return
    end
    if not now or now == last or reader.frame() - since < SHOWN_FRAMES then return end
    last = now
{rows}    -- A speaker's name in front of the line, as many games write it.
    local speaker, said = now:match("^【(.-)】(.*)$")
    reader.emit({{ text = said or now, speaker = speaker, id = text.hash(now) }})
end)
'''


def cmd_write(args):
    channel = agent.Channel()
    now = running(channel)
    kept = load(now["title_id"])
    lines = kept["lines"]
    if len(lines) < LEAST:
        raise SystemExit(f"{len(lines)} line(s) seen; {LEAST} are the least: python tools/draft.py line TEXT")
    found = candidates(kept)
    if not found or found[0][0] < len(lines):
        best = f"{found[0][0]} of {len(lines)}" if found else "none"
        raise SystemExit(f"No place held every line ({best} at most): the game may keep its text packed, "
                         "or in a character table of its own. python tools/draft.py show lists what was found.")
    count, kind, encoding, address = found[0]
    wide = encoding.startswith("utf16")
    reader_call = "mem.wstr" if wide else "mem.cstr"
    if kind == "pointer":
        read = (f"    local at = mem.u32(TEXT)\n    if not at or at == 0 then return nil end\n"
                f"    local raw = {reader_call}(at, LIMIT)")
        what = "a pointer to the line being shown"
        said = (f"A word of memory at 0x{address:08X} pointed at each of them in turn, as "
                f"{agent.ENCODINGS[encoding]} text.")
    else:
        read = f"    local raw = {reader_call}(TEXT, LIMIT)"
        what = "the line being shown"
        said = f"Each of them was at 0x{address:08X} in turn, as {agent.ENCODINGS[encoding]} text."
    decode = f"{DECODERS[encoding]}(raw)" if DECODERS[encoding] else "raw"
    build = agent.ask('lua reader.build_id', channel).strip()
    build_check = ""
    if build and build != "nil":
        build_check = (f'\nif reader.build_id ~= "{build}" then\n'
                       f'    error("this draft is for the build {build} of {now["title_id"]}, the game is " .. '
                       f'tostring(reader.build_id), 0)\nend\n')
    rows, record = "", ""
    mark = row_break(kept, kind, encoding, address)
    if mark and "\n" not in mark and '"' not in mark and "\\" not in mark and len(mark) <= 8:
        plain = "".join("%" + c if not c.isalnum() else c for c in mark)
        rows = (f'    -- The game writes {mark} where a row ends (seen between the rows of the lines given).\n'
                f'    now = now:gsub("{plain}", "\\n")\n')
    if kind == "pointer":
        near = records(channel, address)
        if near:
            listed = ", ".join(f"0x{where:08X} (+0x{offset:X})" for where, offset in near)
            record = ("-- If that word is inside a record the game allocates, its address changes from one\n"
                      "-- session to the next. These words point just before it, and one of them may be where\n"
                      f"-- the game keeps the record's address: {listed}.\n")
    script = TEMPLATE.format(title=kept.get("title") or now["title_id"], count=len(lines), game=now["title_id"],
                             found=said, build=build_check, address=address, what=what, read=read,
                             decode=decode, rows=rows, record=record)
    out = Path(args.out) if args.out else DRAFTS / f"{now['title_id']}.lua"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(script, encoding="utf-8")
    print(f"{out}: {kind} at 0x{address:08X}, {encoding}, from {len(lines)} lines")
    others = [c for c in found[1:] if c[0] == len(lines)]
    if others:
        print(f"{len(others)} other place(s) held every line too (python tools/draft.py show)")
    print(f"Try it: python tools/agent.py try {out} --force")


def cmd_clear(args):
    channel = agent.Channel()
    game = running(channel)["title_id"]
    store(game).unlink(missing_ok=True)
    print(f"forgot the lines of {game}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("line", help="a line that is on screen now")
    p.add_argument("text")
    p.set_defaults(run=cmd_line)
    p = sub.add_parser("show", help="where the lines were found")
    p.add_argument("--limit", type=int, default=12)
    p.set_defaults(run=cmd_show)
    p = sub.add_parser("write", help="write the draft script")
    p.add_argument("--out")
    p.set_defaults(run=cmd_write)
    p = sub.add_parser("clear", help="forget the running game's lines")
    p.set_defaults(run=cmd_clear)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    sys.exit(main())
