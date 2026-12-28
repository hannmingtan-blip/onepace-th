#!/usr/bin/env python3
"""Rebuild the Thai subtitles from machine-translated ASS + English sources.

The original translation pass flattened every English event, including karaoke,
sign animation frames and vector drawings, into plain dialogue. Timings still
match the English files exactly, so each Thai line is paired with its source
event and kept only if that event is dialogue. Machine-translated signs are
dropped too: they were mostly wrong. Retranslated episodes keep their signs.

usage: clean_subs.py THAI_DIR ENGLISH_DIR OUT_DIR
ENGLISH_DIR: "main/Release/Final Subs" of one-pace/one-pace-public-subtitles
"""
import collections
import json
import multiprocessing
import os
import re
import sys

DIALOGUE = re.compile(
    r"^(Main|Thoughts|Flashback|Secondary|Narrator|Roger|Gold|Musical|Scream|Dried|"
    r"Rock Concert|We Go Roger Main)", re.I)
CAPTION = re.compile(r"^(Captions|Sign|Title|Note|Country Sign|Special-Captions)", re.I)
THAI = re.compile("[\u0e00-\u0e7f]")
# Output the translator invents when fed drawing commands.
GARBAGE = re.compile(r"สืบค้นเมื่อ|^\s*M\s*-?\s*\d|(\d+[\s.]+){6,}|⁇")
# Names the translator left in Latin script.
NAMES = [(re.compile(p, re.I), t) for p, t in [
    (r"\bDonquixot(?:e|o|ie) Doflamingo\b", "ดองกิโฮเต้ โดฟลามิงโก้"),
    (r"\bDonquixot(?:e|o|ie)\b", "ดองกิโฮเต้"), (r"\bDoflamingo\b", "โดฟลามิงโก้"),
    (r"\bDoffy\b", "ดอฟฟี่"),
    (r"\bTheStraw Hats?\b", "กลุ่มหมวกฟาง"), (r"\bStraw Hats\b", "กลุ่มหมวกฟาง"),
    (r"\bStraw Hat Luffy\b", "ลูฟี่หมวกฟาง"), (r"\bStraw Hat\b", "หมวกฟาง"),
    (r"\bLuffy\b", "ลูฟี่"), (r"\bSanji\b", "ซันจิ"), (r"\bUsop+\b", "อุซป"),
    (r"\bFranky\b", "แฟรงกี้"), (r"\bBrook\b", "บรู๊ค"), (r"\bKin'emon\b", "คินเอม่อน"),
    (r"\bTra[fph]+al?[gr]*ar Law\b", "ทราฟัลการ์ ลอว์"), (r"\bTraf\b", "ทราฟ"),
    (r"\bPekoms\b", "เพโคมส์"), (r"\bGerma\b", "เจอร์ม่า"), (r"\bHody Jones\b", "โฮดี้ โจนส์"),
    (r"\bHody\b", "โฮดี้"), (r"แมรี่\s*Geoise\b", "แมรี่จัวส์"), (r"\bGeoise\b", "จัวส์"),
    (r"\bEbisu\b", "เอบิสึ"), (r"\bMonet\b", "โมเน่"), (r"\bDiamante\b", "ดิอามันเต้"),
    (r"\bShanks\b", "แชงค์"), (r"\bSaboo?\b", "ซาโบ"), (r"\bSakazuki\b", "ซากาซึกิ"),
    (r"\bHawkins\b", "ฮอว์กินส์"), (r"\bKomurasaki\b", "โคมุราซากิ"),
    (r"\bPerospero\b", "เพรอสเพโร่"), (r"\bTrebolo\b", "เทรโบล"), (r"\bPica\b", "ปีก้า"),
    (r"\bElizabell?o\b", "เอลิซาเบลโล่"), (r"\bHyogoro\b", "เฮียวโกโร่"),
    (r"\bGarp\b", "การ์ป"), (r"\bKatakuri\b", "คาตาคุริ"), (r"\bWhitebeard\b", "หนวดขาว"),
    (r"\bBartolomeo?\b", "บาร์โทโลเมโอ"), (r"\bBege\b", "เบจ"), (r"\bChiffon\b", "ชิฟฟ่อน"),
    (r"\bHaki\b", "ฮาคิ"), (r"\bVergo\b", "เวอร์โก้"), (r"\bLaugh Tale\b", "ลาฟเทล"),
]]
# Name mistranslations, corrected only when the paired English has the name.
GLOSSARY = [(re.compile(e), re.compile(t), r) for e, t, r in [
    (r"\bLaw\b", "ก[ฎฏ]หมาย", "ลอว์"),
    (r"\bLuffy\b", "ลู(?:ฟฟ|ฟ)ี่?", "ลูฟี่"),
    (r"\bSanji\b", "ซานจิ", "ซันจิ"),
    (r"\bZoro\b", "โซโร่", "โซโร"),
    (r"\bUsopp\b", "อุ๊บส์|อุ๊บป+|ยูเอปป?์?|ยูซอปป?์?|ยูโซปป?์?|ยูสปัป|ยูซ็อพ", "อุซป"),
    (r"\bBrook\b", "บรูค", "บรู๊ค"),
    (r"\bFranky\b", "แฟรงค์กี้", "แฟรงกี้"),
    (r"\bJinbe\b", "จินเบ[ะ้่]|จินบี้?", "จินเบ"),
    (r"\bShirahoshi\b", "ชิรา(?:ฮิ)?ชิ", "ชิราโฮชิ"),
    (r"\bStraw Hat", "หมวกสตราว์|หมวกสทรอว์|หมวกสตราว|หมวกสตรา|หมวกรัดรูป", "หมวกฟาง"),
    (r"\bBig Mom\b", "แม่ใหญ่|แม่ตัวโต|บิ๊กแม่|บิ๊กมาม่า", "บิ๊กมัม"),
    (r"\bKaido\b", "ไคโด[ะ้่]", "ไคโด"),
    (r"\bDoflamingo\b", "โดเฟล(?:อม)?มิงโก้?", "โดฟลามิงโก้"),
    (r"\bDoffy\b", "ดัฟฟี่", "ดอฟฟี่"),
    (r"\bSabo\b", "ซาโบ[ะ้่]", "ซาโบ"),
    (r"\bBege\b", "เบค", "เบจ"),
    (r"\bWano\b", "วาโน่|วาโน(?!ะ)", "วาโนะ"),
    (r"\bKin.emon\b", "คินเอมอน|คินมูน|คินเนมอน", "คินเอม่อน"),
    (r"\bMomonosuke\b", "โม(?:โม|โอ)?โนะ?[สซ]ึ?ุ?เกะ", "โมโมโนะสุเกะ"),
    (r"\bBlack Leg\b", "ขาสีดำ", "ขาดำ"),
    (r"\bUsoland\b", "ยูโอแลนด์", "อุโซแลนด์"),
    (r"\bGum-Gum\b", "หมากฝรั่ง", "ยางยืด"),
    (r"\bRubber\b", "รูเบอร์-รูเบอร์|รูเบอร์|แปรงทาสี", "ยางยืด"),
    (r"-sama\b", "-?ซามา", "ซามะ"),
]]
HERE = os.path.dirname(os.path.abspath(__file__))
HEADER = """[Script Info]
ScriptType: v4.00+
PlayResX: 1920
PlayResY: 1080
WrapStyle: 0

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, OutlineColour, BackColour, Bold, Alignment, MarginV, BorderStyle, Outline, Shadow
Style: Thai,Helvetica,54,&H00FFFFFF,&H00000000,&H80000000,1,2,60,1,3,1
Style: Sign,Helvetica,42,&H00FFFFFF,&H00000000,&H80000000,1,8,40,1,3,1

[Events]
Format: Layer, Start, End, Style, Text
"""


def seconds(t):
    h, m, s = t.split(":")
    return int(h) * 3600 + int(m) * 60 + float(s)


def plain(text):
    text = re.sub(r"\{[^}]*\}", "", text)
    return re.sub(r"\s+", " ", re.sub(r"\\[Nnh]", " ", text)).strip()


def ass_events(path):
    events, active, fields = [], False, []
    with open(path, encoding="utf-8-sig", errors="replace") as fh:
        for line in fh:
            if line.startswith("["):
                active = line.strip() == "[Events]"
            elif active and line.startswith("Format:"):
                fields = [f.strip() for f in line[7:].split(",")]
            elif active and line.startswith("Dialogue:"):
                values = line.rstrip("\r\n")[9:].strip().split(",", len(fields) - 1)
                events.append(dict(zip(fields, values)))
    return events


def thai_events(path):
    return [(e["Start"], e["End"], e["Text"]) for e in ass_events(path)]


def fix_text(text, english=""):
    text = plain(text)
    if THAI.search(text):
        for pattern, name in NAMES:
            text = pattern.sub(name, text)
    text = text.replace("\u0e4d\u0e32", "\u0e33")      # ํ+า -> ำ
    for source, wrong, right in GLOSSARY:
        if source.search(english):
            text = wrong.sub(right, text)
    text = re.sub(r"\s*\(?พ\.ศ\.$|Name$|color$", "", text)  # translator residue
    return re.sub("\u0e4d([\u0e48-\u0e4b])\u0e32", "\\1\u0e33", text)


def kind(event):
    text = plain(event["Text"])
    if re.search(r"\\p[1-9]", event["Text"]) or not re.search(r"[A-Za-z]", text):
        return None
    if DIALOGUE.match(event["Style"]):
        return "Thai"
    long_enough = seconds(event["End"]) - seconds(event["Start"]) >= 1
    if CAPTION.match(event["Style"]) and long_enough and re.search(r"[A-Za-z]{3}", text):
        return "Sign"
    return None


def load_by_hand():
    """Exact English line -> hand-written Thai, replacing the machine output."""
    with open(os.path.join(HERE, "by_hand.txt"), encoding="utf-8") as fh:
        return dict(l.rstrip("\n").split("|", 1) for l in fh if "|" in l)


def read_retranslated(path):
    """The lines, and the English file named by an optional first "# " line."""
    with open(path, encoding="utf-8") as fh:
        lines = fh.read().splitlines()
    if lines[0].startswith("# "):
        return lines[1:], lines[0][2:]
    return lines, None


def retranslated(path, english):
    """One Thai line per unique kept English event, in script_lines() order."""
    lines, _ = read_retranslated(path)
    source = script_lines(english)
    if len(lines) != len(source):
        raise ValueError(f"{path}: {len(lines)} lines, expected {len(source)}")
    return [(s, e, k, t) for (s, e, k, _), t in zip(source, lines)]


def read_timed(path):
    """Rows of a file headed "# timed": the video uses a script that is not in
    the public repository, so each line carries its own start,end,style."""
    with open(path, encoding="utf-8") as fh:
        lines = fh.read().splitlines()
    if lines[0] != "# timed":
        return None
    return [tuple(line.split(",", 3)) for line in lines[1:]]


def script_lines(english):
    rows, seen = [], set()
    for event in english:
        style, text = kind(event), plain(event["Text"])
        row = (event["Start"], event["End"], style, text)
        if style and row not in seen:
            seen.add(row)
            rows.append(row)
    rows.sort(key=lambda r: (seconds(r[0]), seconds(r[1])))
    return rows


def clean(thai, english, stats, by_hand):
    by_time = collections.defaultdict(list)
    for event in english:
        by_time[event["Start"], event["End"]].append(event)
    groups = collections.defaultdict(list)
    for start, end, text in thai:
        groups[start, end].append(text)

    out, seen, untranslated = [], set(), []
    for (start, end), texts in groups.items():
        source = [e for e in by_time[start, end] if plain(e["Text"])]
        paired = len(source) == len(texts)
        kinds = [kind(e) for e in source]
        for i, text in enumerate(texts):
            if paired:
                style, english_text = kinds[i], plain(source[i]["Text"])
            else:
                # Cannot pair one to one: accept only if all sources agree.
                style = kinds[0] if kinds and len(set(kinds)) == 1 else None
                english_text = "" if style != "Thai" else " ".join(
                    dict.fromkeys(plain(e["Text"]) for e in source))
                stats["unpaired"] += 1
            if style != "Thai":
                stats["dropped"] += 1
                continue
            text = fix_text(text, english_text)
            if english_text in by_hand:
                text = by_hand[english_text]
            elif GARBAGE.search(text) or not THAI.search(text):
                stats["dropped"] += 1
                untranslated.append((start, end, english_text, text))
                continue
            if (start, end, text) in seen:
                stats["duplicate"] += 1
                continue
            seen.add((start, end, text))
            out.append((start, end, style, text))
            stats["kept_" + style] += 1
    return out, untranslated


def build(job):
    """Clean one episode; runs in a worker process."""
    name, thai_path, sources, out_path = job
    stats = collections.Counter()
    thai = thai_events(thai_path) if os.path.exists(thai_path) else []
    fresh = os.path.join(HERE, "retranslated", name + ".txt")
    timed = read_timed(fresh) if os.path.exists(fresh) else None
    if os.path.exists(fresh) and not timed:
        wanted = read_retranslated(fresh)[1]
        if wanted:
            sources = [p for p in sources if os.path.basename(p) == wanted]
            if not sources:
                raise ValueError(f"{fresh}: no English file {wanted}")
    times = {(s, e) for s, e, _ in thai}
    english = max((ass_events(p) for p in sources),
                  key=lambda c: len(times & {(e["Start"], e["End"]) for e in c}))
    missing = []
    if timed:
        rows = timed
        stats["retranslated"] += len(rows)
    elif os.path.exists(fresh):
        rows = retranslated(fresh, english)
        stats["retranslated"] += len(rows)
    else:
        rows, missing = clean(thai, english, stats, load_by_hand())
    with open(out_path, "w", encoding="utf-8") as fh:
        fh.write(HEADER)
        for start, end, style, text in rows:
            fh.write(f"Dialogue: 0,{start},{end},{style},{text}\n")
    return name, missing, stats


def main():
    thai_dir, english_dir, out_dir = sys.argv[1:4]
    os.makedirs(out_dir, exist_ok=True)
    sources = collections.defaultdict(list)
    for name in sorted(os.listdir(english_dir)):
        m = re.match(r"\[One Pace\]\[[^]]*\] (.+?) (\d+)(?: [^\[]*)?\[\d+p\]\.ass$", name)
        if m:
            key = re.sub("[^a-z0-9]", "", m[1].lower()) + "-" + str(int(m[2]))
            sources[key].append(os.path.join(english_dir, name))
    jobs = []
    # Episodes translated from scratch have no machine translation to clean.
    fresh = {f[:-4] + ".ass" for f in os.listdir(os.path.join(HERE, "retranslated"))
             if f.endswith(".txt")}
    for name in sorted(fresh | set(os.listdir(thai_dir))):
        if name.endswith(".ass"):
            if not sources[name[:-4]]:
                sys.exit(f"no English source for {name}")
            jobs.append((name[:-4], os.path.join(thai_dir, name),
                         sources[name[:-4]], os.path.join(out_dir, name)))
    stats, leftovers = collections.Counter(), {}
    with multiprocessing.Pool() as pool:
        for name, missing, counts in pool.imap_unordered(build, jobs):
            stats.update(counts)
            if missing:
                leftovers[name] = missing
    json.dump(leftovers, sys.stdout, ensure_ascii=False, indent=1)
    print(dict(stats), file=sys.stderr)


if __name__ == "__main__":
    main()
