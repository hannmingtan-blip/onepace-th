#!/usr/bin/env python3
"""Write Sources/Resources/catalog.json, the catalog bundled with the app.

usage: build_catalog.py ARCS_JSON DESCRIPTIONS_JSON EPISODES_DIR IDS_DIR
The first three come from ladyisatis/one-pace-metadata (branch v2). IDS_DIR has
one file per CRC holding the onepace.net/go redirect for that episode.
"""
import json
import os
import re
import sys

here = os.path.dirname(os.path.abspath(__file__))
arcs_path, titles_path, episodes_dir, ids_dir = sys.argv[1:5]
arc_th, title_th = {}, {}
for line in open(f"{here}/catalog_th.txt", encoding="utf-8"):
    f = line.rstrip("\n").split("|")
    if f[0] == "arc":
        arc_th[int(f[1])] = (f[2], f[3])
    elif f[0] == "title":
        title_th[int(f[1]), int(f[2])] = f[3]
title_en = {(int(d["arc"]), int(d["episode"])): d["title"]
            for d in json.load(open(titles_path, encoding="utf-8"))["en"]}
out = []
for arc in sorted(json.load(open(arcs_path, encoding="utf-8"))["en"], key=lambda a: a["part"]):
    part, episodes = arc["part"], []
    for ep in arc["episodes"]:
        crc, number = ep["standard"], int(ep["episode"])
        link = open(f"{ids_dir}/{crc}").read() if crc else ""
        match = re.search(r"pixeldrain\.net/u/(\w+)", link)
        # No direct file but a verification page: the app looks it up on tap.
        if not match and "/go/verify" not in link:
            print("no video, left out:", arc["title"], number, file=sys.stderr)
            continue
        meta = open(f"{episodes_dir}/{crc}.yml", encoding="utf-8").read()
        episodes.append({"number": number, "code": ep["episode"], "crc": crc, "file": match[1] if match else "",
                         "seconds": int(re.search(r"^duration: (\d+)", meta, re.M)[1]),
                         "title": title_en.get((part, number), ""),
                         "titleTH": title_th.get((part, number), "")})
    if episodes:
        out.append({"part": part, "name": arc["title"], "nameTH": arc_th[part][0],
                    "saga": arc["saga"], "about": arc["description"],
                    "aboutTH": arc_th[part][1], "episodes": episodes})
with open(f"{here}/../Sources/Resources/catalog.json", "w", encoding="utf-8") as fh:
    json.dump(out, fh, ensure_ascii=False, separators=(",", ":"))
print(len(out), "arcs", sum(len(a["episodes"]) for a in out), "episodes")
