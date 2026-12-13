#!/usr/bin/env python3
"""Builds Maria's built-in library CSV + Swift seed file and validates timing.

Usage: python3 scripts/seed/build_seed.py [--check]
"""
import csv, hashlib, io, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import library as lib  # noqa: E402

COLUMNS = ["type", "practice_id", "title", "subtitle", "kind", "start", "end", "duration", "text", "caption",
           "breath", "bell", "style", "voice", "soundscape", "tags", "collection", "symbol", "color", "priority",
           "date", "mood_before", "mood_after", "source", "weekdays", "time"]

# Voice pace per style: words per minute at the voice's speed, and the extra pause Maria leaves after
# each sentence (the app speaks sentence by sentence). Mirrors VoiceStyle in MariaCore.
PACE = {"meditative": (116, 0.7), "calm": (131, 0.4), "neutral": (150, 0.15), "motivational": (160, 0.0),
        "prayerful": (111, 0.8), "sleepy": (102, 1.0)}
GERMAN_PACE = 0.88  # German words take longer to speak (mirrors AppLanguage.paceFactor)
KIND_STYLE = {"sleep": "sleepy", "body_scan": "sleepy", "prayer": "prayerful", "movement": "neutral", "focus": "neutral",
              "break": "meditative", "meditation": "meditative", "mindfulness": "meditative", "timer": "meditative",
              "visualization": "calm"}
BELL_GAP = 2.5
COLLECTIONS_DE = {"Anchors": "Anker", "World Traditions": "Traditionen der Welt", "Visualize": "Visualisieren",
                  "Quick Resets": "Kurze Neustarts", "Evenings & Sleep": "Abend & Schlaf", "Breathwork": "Atemarbeit",
                  "Ultra-Rest": "Ultra-Rest", "Mornings": "Morgens", "Focus": "Fokus"}

EN_SMALL = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
            "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
EN_TENS = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
DE_SMALL = ["null", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf",
            "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn"]
DE_TENS = ["", "", "zwanzig", "dreißig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig"]


def number_words(n):
    """English and German words for 0…100 (mirrors NumberWords in MariaCore)."""
    if n < 20:
        return EN_SMALL[n], DE_SMALL[n]
    if n == 100:
        return "one hundred", "hundert"
    unit = n % 10
    en = EN_TENS[n // 10] + ("" if unit == 0 else "-" + EN_SMALL[unit])
    de = DE_TENS[n // 10] if unit == 0 else ("ein" if unit == 1 else DE_SMALL[unit]) + "und" + DE_TENS[n // 10]
    return en, de


NUMBER_TOKENS = {w for n in range(101) for w in number_words(n)}


def clock(seconds):
    seconds = int(round(seconds))
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h}:{m:02d}:{s:02d}" if h else f"{m}:{s:02d}"


def marker(inner):
    """Parses the inside of [..]: ("pause", seconds) or ("count", beats, interval) or None."""
    inner = inner.strip().lower()
    if inner in ("pause", "break"):
        return ("pause", 1.5)
    if inner in ("breath", "breathe"):
        return ("pause", 3.0)
    mm = re.match(r"(pause|break|silence|wait)\s*[:=]?\s*([\d.]+)\s*s?$", inner)
    if mm:
        return ("pause", float(mm.group(2)))
    mm = re.match(r"(count|countdown|zählen|zähle)\s+(\d+)(?:\s*(?:to|bis|-|–)\s*(\d+))?(?:\s+(?:every|alle)\s+([\d.]+)\s*s?)?$", inner)
    if mm:
        a = int(mm.group(2))
        b = int(mm.group(3)) if mm.group(3) else (1 if mm.group(1) == "countdown" else None)
        if b is None:
            a, b = 1, a
        interval = float(mm.group(4)) if mm.group(4) else 1.0
        return ("count", abs(b - a) + 1, max(0.5, interval))
    return None


def is_number(token):
    t = token.lower().strip(",.…;:!?-–—\"'“”„() ")
    return bool(t) and (t.isdigit() or t in NUMBER_TOKENS)


def split_enumerations(text):
    """Runs of 3+ numbers ("one… two… three", "1, 2, 3") are spoken one per second."""
    out = []
    tokens = re.split(r"(\s+)", text)
    words = [t for t in tokens if t.strip()]
    i = 0
    plain = []
    while i < len(words):
        j = i
        while j < len(words) and is_number(words[j]):
            j += 1
        if j - i >= 3:
            if plain:
                out.append(("text", " ".join(plain)))
                plain = []
            out.append(("count", j - i, 1.0))
            i = j
        else:
            plain.append(words[i])
            i += 1
    if plain:
        out.append(("text", " ".join(plain)))
    return out


def pieces(text):
    out = []
    pos = 0
    for m in re.finditer(r"\[([^\]]*)\]", text):
        parsed = marker(m.group(1))
        if parsed is None:
            continue
        before = text[pos:m.start()].strip()
        if before:
            out += split_enumerations(before)
        out.append(parsed)
        pos = m.end()
    rest = text[pos:].strip()
    if rest:
        out += split_enumerations(rest)
    return out


ABBREVIATIONS = {"dr", "mr", "mrs", "ms", "st", "vs", "etc", "eg", "ie", "ca", "bzw", "usw", "evtl", "ggf", "inkl", "bspw", "nr",
                 "min", "sek", "std"}


def sentences(text):
    """A period after a single letter or a common abbreviation ("z. B.", "Dr.") doesn't end a sentence; ! and ? always do.
    Mirrors SpeechScript.sentences in MariaCore."""
    out, current = [], ""
    i = 0
    while i < len(text):
        ch = text[i]
        current += ch
        if ch in ".!?":
            j = i + 1
            while j < len(text) and text[j] in "\"'”“»«)":
                current += text[j]
                j += 1
            word = re.search(r"[\w.]*$", text[:i]).group(0).replace(".", "")
            abbreviation = len(word) == 1 or word.lower() in ABBREVIATIONS
            if j < len(text) and text[j].isspace() and (ch != "." or not abbreviation):
                if current.strip():
                    out.append(current.strip())
                current = ""
            i = j
            continue
        i += 1
    if current.strip():
        out.append(current.strip())
    return out


def estimate(text, style, lang="en"):
    wpm, gap = PACE[style]
    if lang == "de":
        wpm *= GERMAN_PACE
    total = 0.0
    for piece in pieces(text):
        if piece[0] == "pause":
            total += piece[1]
        elif piece[0] == "count":
            total += piece[1] * piece[2]
        else:
            value = piece[1]
            words = [w for w in value.split() if any(c.isalnum() for c in w)]
            total += len(words) * 60 / wpm
            norm = value.replace("...", "…")
            total += sum(1 for c in norm if c in ".!?") * 0.35 + norm.count("…") * 0.6
            total += max(0, len(sentences(value)) - 1) * gap
    return total


def fit(p, segments, cues, lang):
    """Stretches segments whose speech would not fit (rounded up to 5 s) and shifts later cues.

    Returns the adjusted segments/cues, notes about stretched segments, and timing problems."""
    problems, stretched = [], []
    pstyle = p["style"] or KIND_STYLE.get(p["kind"], "calm")
    out_segments, shifts = [], []  # shifts: (original start, extra seconds added before later content)
    t = 0
    added = 0
    for s in segments:
        style = s["style"] or pstyle
        spoken = estimate(s["text"], style, lang)
        delay = BELL_GAP if "start" in s["bell"] else 0
        seconds = s["seconds"]
        need = spoken + delay + 0.5 if spoken else 0
        if need > seconds + 0.5:
            new_seconds = int(-(-need // 5) * 5)
            stretched.append(f"{p['practice_id']}/{s['title']}: {seconds}s → {new_seconds}s")
            s = dict(s, seconds=new_seconds)
        out_segments.append(s)
        added += s["seconds"] - seconds
        t += seconds
        shifts.append((t, added))
    out_cues = []
    for at, text in cues:
        extra = 0
        for boundary, total_added in shifts:
            if at >= boundary:
                extra = total_added
        out_cues.append((at + extra, text))
    return out_segments, out_cues, stretched, problems


def validate(p, segments, cues, lang="en"):
    problems = []
    pstyle = p["style"] or KIND_STYLE.get(p["kind"], "calm")
    speech = []
    t = 0
    for s in segments:
        style = s["style"] or pstyle
        spoken = estimate(s["text"], style, lang)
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
        acc = 0
        style = pstyle
        for s in segments:
            if acc <= at:
                style = s["style"] or pstyle
            acc += s["seconds"]
        speech.append((at, at + estimate(text, style, lang), f"cue@{clock(at)}"))
    speech.sort()
    for a, b in zip(speech, speech[1:]):
        if b[0] < a[1] - 0.75:
            problems.append(f"{p['practice_id']}: overlap {b[2]} starts {a[1] - b[0]:.1f}s before {a[2]} ends")
    return problems, total


def load_german():
    """scripts/seed/de/*.json: translated practices (same structure as the English ones) + situations.json."""
    folder = os.path.join(HERE, "de")
    practices, situations = {}, None
    if not os.path.isdir(folder):
        return practices, situations
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".json"):
            continue
        with open(os.path.join(folder, name)) as f:
            data = json.load(f)
        if name == "situations.json":
            situations = data
        else:
            for item in data:
                practices[item["practice_id"]] = item
    return practices, situations


def translate_collections(value):
    return ";".join(COLLECTIONS_DE.get(c, c) for c in value.split(";")) if value else value


def german_library(translations, situations):
    """The English library with German texts laid over it. Missing translations stay English."""
    problems = []
    out = []
    for p, segments, cues, notes in lib.PRACTICES:
        t = translations.get(p["practice_id"])
        if t is None:
            problems.append(f"de: {p['practice_id']} not translated yet")
            out.append((dict(p, collection=translate_collections(p["collection"])), segments, cues, notes))
            continue
        q = dict(p)
        for key in ("title", "subtitle", "text"):
            if (t.get(key) or "").strip():
                q[key] = t[key].strip()
        q["collection"] = translate_collections(p["collection"])
        if len(t.get("segments", [])) != len(segments):
            problems.append(f"de: {p['practice_id']} has {len(t.get('segments', []))} segments, expected {len(segments)}")
            out.append((q, segments, cues, notes))
            continue
        segs = []
        for s, ts in zip(segments, t["segments"]):
            s2 = dict(s)
            for key in ("title", "text", "caption"):
                if key in ts and (ts[key] or not s[key]):
                    s2[key] = ts[key].strip()
            segs.append(s2)
        tc = t.get("cues", [])
        cues2 = [(at, tc[i]["text"].strip() if i < len(tc) else text) for i, (at, text) in enumerate(cues)]
        tn = t.get("notes", [])
        notes2 = [((tn[i]["title"], tn[i]["text"]) if i < len(tn) else n) for i, n in enumerate(notes)]
        out.append((q, segs, cues2, notes2))
    sits = []
    for i, (title, detail, refs, symbol, color, style) in enumerate(lib.SITUATIONS):
        if situations and i < len(situations):
            sits.append((situations[i]["title"], situations[i]["detail"], refs, symbol, color, style))
        else:
            problems.append(f"de: situation {title} not translated yet")
            sits.append((title, detail, refs, symbol, color, style))
    return out, sits, problems


def build(practices=None, situations=None, lang="en"):
    practices = practices if practices is not None else lib.PRACTICES
    situations = situations if situations is not None else lib.SITUATIONS
    rows = []
    problems = []
    summary = []
    stretched_all = []
    for p, segments, cues, notes in practices:
        segments, cues, stretched, _ = fit(p, segments, cues, lang)
        stretched_all += stretched
        errs, total = validate(p, segments, cues, lang)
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
    ids = {p["practice_id"] for p, *_ in practices}
    for title, detail, refs, symbol, color, style in situations:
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
    return text, problems, summary, stretched_all


def check_german_file(path):
    """For translators: python3 scripts/seed/build_seed.py --check-de scripts/seed/de/<file>.json"""
    with open(path) as f:
        data = json.load(f)
    english = {p["practice_id"]: (p, segments, cues, notes) for p, segments, cues, notes in lib.PRACTICES}
    problems = []
    for item in data:
        pid = item.get("practice_id")
        if pid not in english:
            problems.append(f"{pid}: unknown practice_id")
            continue
        p, segments, cues, notes = english[pid]
        for key in ("title", "subtitle", "text"):
            if p.get(key) and not (item.get(key) or "").strip():
                problems.append(f"{pid}: {key} missing")
        tsegs = item.get("segments", [])
        if len(tsegs) != len(segments):
            problems.append(f"{pid}: {len(tsegs)} segments, expected {len(segments)} (same order, same count)")
            continue
        for i, (s, ts) in enumerate(zip(segments, tsegs)):
            en_marks = re.findall(r"\[[^\]]*\]", s["text"])
            de_marks = re.findall(r"\[[^\]]*\]", ts.get("text", ""))
            if [m.lower() for m in en_marks] != [m.lower() for m in de_marks]:
                problems.append(f"{pid} segment {i + 1} '{ts.get('title')}': keep the [..] markers exactly: {en_marks} vs {de_marks}")
            if s["text"].strip() and not ts.get("text", "").strip():
                problems.append(f"{pid} segment {i + 1}: text missing")
            if ts.get("seconds", s["seconds"]) != s["seconds"]:
                problems.append(f"{pid} segment {i + 1}: do not change seconds")
            pstyle = p["style"] or KIND_STYLE.get(p["kind"], "calm")
            style = s["style"] or pstyle
            delay = BELL_GAP if "start" in s["bell"] else 0
            en_time = estimate(s["text"], style, "en") + delay
            de_time = estimate(ts.get("text", ""), style, "de") + delay
            limit = max(s["seconds"], en_time)
            if de_time > limit + 0.5:
                problems.append(f"{pid} segment {i + 1} '{ts.get('title')}': German speech ~{de_time:.0f}s, "
                                f"segment is {s['seconds']}s (English ~{en_time:.0f}s) – shorten by ~{de_time - limit:.0f}s")
        if len(item.get("cues", [])) != len(cues):
            problems.append(f"{pid}: {len(item.get('cues', []))} cues, expected {len(cues)}")
        if len(item.get("notes", [])) != len(notes):
            problems.append(f"{pid}: {len(item.get('notes', []))} notes, expected {len(notes)}")
    print("\n".join(problems) if problems else f"OK – {len(data)} practices: structure, markers and timing fit")
    return 1 if problems else 0


def swift_literal(name, text):
    if '"""#' in text:
        raise SystemExit("seed contains raw string terminator")
    return f"    public static let {name} = #\"\"\"\n{text}\"\"\"#\n"


def main():
    if "--check-de" in sys.argv:
        sys.exit(check_german_file(sys.argv[sys.argv.index("--check-de") + 1]))
    text, problems, summary, stretched = build()
    translations, situations = load_german()
    de_practices, de_situations, de_missing = german_library(translations, situations)
    text_de, problems_de, _, stretched_de = build(de_practices, de_situations, "de")
    print("\n".join(summary))
    if stretched or stretched_de:
        print("\nSTRETCHED to fit the speech:")
        print("\n".join("  - " + s for s in stretched))
        print("\n".join("  - de: " + s for s in stretched_de))
    if de_missing:
        print(f"\nGERMAN: {len(de_missing)} items not translated yet (they stay English)")
    problems += ["de: " + p for p in problems_de]
    if problems:
        print("\nPROBLEMS:")
        print("\n".join("  - " + p for p in problems))
    if "--check" in sys.argv:
        sys.exit(1 if problems else 0)
    version = hashlib.sha1((text + text_de).encode()).hexdigest()[:12]
    with open(os.path.join(ROOT, "docs", "examples", "maria-library.csv"), "w") as f:
        f.write(text)
    with open(os.path.join(ROOT, "docs", "examples", "maria-library-de.csv"), "w") as f:
        f.write(text_de)
    swift = (
        "// Generated by scripts/seed/build_seed.py – edit scripts/seed/library.py (English) and\n"
        "// scripts/seed/de/*.json (German) instead.\n"
        "// swiftlint:disable all\n\n"
        "/// Maria's built-in library in the public CSV import format (the same format an AI produces).\n"
        "/// `csv` is English, `csvDE` German; practice ids are the same in both.\n"
        "public enum SeedLibrary {\n"
        f"    public static let version = \"{version}\"\n\n"
        + swift_literal("csv", text) + "\n" + swift_literal("csvDE", text_de) +
        "}\n"
    )
    with open(os.path.join(ROOT, "Packages", "MariaCore", "Sources", "MariaCore", "SeedLibrary.swift"), "w") as f:
        f.write(swift)
    print(f"\nwrote seed version {version}, {len(text.splitlines())} + {len(text_de.splitlines())} lines")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
