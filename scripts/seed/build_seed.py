#!/usr/bin/env python3
"""Builds Maria's built-in library CSV + Swift seed file and validates timing.

Usage: python3 scripts/seed/build_seed.py [--check]
"""
import csv, hashlib, io, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import library as lib  # noqa: E402

COLUMNS = ["type", "practice_id", "title", "subtitle", "kind", "start", "end", "duration", "text", "caption",
           "breath", "bell", "style", "voice", "soundscape", "tags", "collection", "symbol", "color", "priority",
           "date", "mood_before", "mood_after", "source", "weekdays", "time"]

WPM = {"meditative": 120, "calm": 135, "neutral": 150, "motivational": 160, "prayerful": 115, "sleepy": 105}
KIND_STYLE = {"sleep": "sleepy", "body_scan": "sleepy", "prayer": "prayerful", "movement": "neutral", "focus": "neutral",
              "break": "meditative", "meditation": "meditative", "mindfulness": "meditative", "timer": "meditative",
              "visualization": "calm"}
BELL_GAP = 2.5


def clock(seconds):
    seconds = int(round(seconds))
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h}:{m:02d}:{s:02d}" if h else f"{m}:{s:02d}"


def pieces(text):
    out = []
    pos = 0
    for m in re.finditer(r"\[([^\]]*)\]", text):
        inner = m.group(1).strip().lower()
        dur = None
        if inner in ("pause", "break"):
            dur = 1.5
        elif inner in ("breath", "breathe"):
            dur = 3
        else:
            mm = re.match(r"(pause|break|silence|wait)\s*[:=]?\s*([\d.]+)\s*s?$", inner)
            if mm:
                dur = float(mm.group(2))
        if dur is None:
            continue
        before = text[pos:m.start()].strip()
        if before:
            out.append(("text", before))
        out.append(("pause", dur))
        pos = m.end()
    rest = text[pos:].strip()
    if rest:
        out.append(("text", rest))
    return out


def estimate(text, style):
    total = 0.0
    for kind, value in pieces(text):
        if kind == "pause":
            total += value
        else:
            words = [w for w in value.split() if any(c.isalnum() for c in w)]
            total += len(words) * 60 / WPM[style]
            norm = value.replace("...", "…")
            total += sum(1 for c in norm if c in ".!?") * 0.35 + norm.count("…") * 0.6
    return total


def validate(p, segments, cues):
    problems = []
    pstyle = p["style"] or KIND_STYLE.get(p["kind"], "calm")
    speech = []
    t = 0
    for s in segments:
        style = s["style"] or pstyle
        spoken = estimate(s["text"], style)
        delay = BELL_GAP if "start" in s["bell"] else 0
        if spoken:
            speech.append((t + delay, t + delay + spoken, s["title"]))
            if spoken + delay > s["seconds"] + 0.5:
                problems.append(f"{p['practice_id']}/{s['title']}: speech {spoken + delay:.1f}s > {s['seconds']}s")
        t += s["seconds"]
    total = t
    for at, text in cues:
        if at >= total:
            problems.append(f"{p['practice_id']}: cue at {at} after end {total}")
        # style at cue time
        acc = 0
        style = pstyle
        for s in segments:
            if acc <= at:
                style = s["style"] or pstyle
            acc += s["seconds"]
        speech.append((at, at + estimate(text, style), f"cue@{clock(at)}"))
    speech.sort()
    for a, b in zip(speech, speech[1:]):
        if b[0] < a[1] - 0.75:
            problems.append(f"{p['practice_id']}: overlap {b[2]} starts {a[1] - b[0]:.1f}s before {a[2]} ends")
    return problems, total


def build():
    rows = []
    problems = []
    summary = []
    for p, segments, cues, notes in lib.PRACTICES:
        errs, total = validate(p, segments, cues)
        problems += errs
        summary.append(f"{p['practice_id']:26s} {clock(total):>6s}  {len(segments)} segments, {len(cues)} cues")
        row = {c: "" for c in COLUMNS}
        row.update({k: v for k, v in p.items() if k in COLUMNS})
        row["duration"] = clock(total)
        rows.append(row)
        t = 0
        for s in segments:
            r = {c: "" for c in COLUMNS}
            r.update(type="segment", practice_id=p["practice_id"], title=s["title"], kind=s["kind"],
                     start=clock(t), end=clock(t + s["seconds"]), text=s["text"], caption=s["caption"],
                     breath=s["breath"], bell=s["bell"], style=s["style"])
            rows.append(r)
            t += s["seconds"]
        for at, text in cues:
            r = {c: "" for c in COLUMNS}
            r.update(type="cue", practice_id=p["practice_id"], start=clock(at), text=text)
            rows.append(r)
        for title, text in notes:
            r = {c: "" for c in COLUMNS}
            r.update(type="note", practice_id=p["practice_id"], title=title, text=text)
            rows.append(r)
    ids = {p["practice_id"] for p, *_ in lib.PRACTICES}
    for title, detail, refs, symbol, color, style in lib.SITUATIONS:
        for ref in refs.split(";"):
            if ref not in ids:
                problems.append(f"situation {title}: unknown practice {ref}")
        r = {c: "" for c in COLUMNS}
        r.update(type="situation", practice_id=refs, title=title, text=detail, symbol=symbol, color=color, style=style)
        rows.append(r)

    buf = io.StringIO()
    w = csv.DictWriter(buf, fieldnames=COLUMNS, lineterminator="\n")
    w.writeheader()
    w.writerows(rows)
    text = buf.getvalue()
    return text, problems, summary


def main():
    text, problems, summary = build()
    print("\n".join(summary))
    if problems:
        print("\nPROBLEMS:")
        print("\n".join("  - " + p for p in problems))
    if "--check" in sys.argv:
        sys.exit(1 if problems else 0)
    version = hashlib.sha1(text.encode()).hexdigest()[:12]
    with open(os.path.join(ROOT, "docs", "examples", "maria-library.csv"), "w") as f:
        f.write(text)
    if '"""#' in text:
        raise SystemExit("seed contains raw string terminator")
    swift = (
        "// Generated by scripts/seed/build_seed.py – edit scripts/seed/library.py instead.\n"
        "// swiftlint:disable all\n\n"
        "/// Maria's built-in library in the public CSV import format (the same format an AI produces).\n"
        "public enum SeedLibrary {\n"
        f"    public static let version = \"{version}\"\n\n"
        "    public static let csv = #\"\"\"\n"
        f"{text}"
        "\"\"\"#\n"
        "}\n"
    )
    with open(os.path.join(ROOT, "Packages", "MariaCore", "Sources", "MariaCore", "SeedLibrary.swift"), "w") as f:
        f.write(swift)
    print(f"\nwrote seed version {version}, {len(text.splitlines())} lines")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
