#!/usr/bin/env python3
"""Move an episode's Thai lines onto a newer cut of the video.

One Pace sometimes re-edits an episode after its script was published. The
video's own English track then has other times than the script our Thai was
paired with. This finds how far each line moved, scene by scene, from the
wording and rhythm of both English scripts, and drops lines whose scene is gone.

usage: retime.py THAI_ASS OLD_ENGLISH_ASS VIDEO_ENGLISH_ASS OUT_ASS
Used for Wano 1-4. clean_subs.py knows only the old times, so run this after it.
VIDEO_ENGLISH_ASS: ffmpeg -i VIDEO -map 0:<English track> -c copy new.ass
"""
import bisect
import re
import sys

import clean_subs as c

JUMP = 2.5      # what a change of offset costs, in matching lines
NEAR = 0.35     # seconds within which two starts are the same line


def words(text):
    return set(re.findall(r"[a-z']+", text.lower()))


def script(path):
    rows = {(c.seconds(e["Start"]), c.seconds(e["End"]), c.plain(e["Text"]))
            for e in c.ass_events(path) if c.DIALOGUE.match(e["Style"])}
    return sorted(r for r in rows if words(r[2]))


def alike(a, b):
    return 2 * len(a & b) / (len(a) + len(b)) if a and b else 0


def offsets(old, new):
    """The offset and match score of every old line (Viterbi over offsets)."""
    old_w, new_w = [words(r[2]) for r in old], [words(r[2]) for r in new]
    starts = [r[0] for r in new]
    count = {}
    for (s, _, _), w in zip(old, old_w):
        for (t, _, _), v in zip(new, new_w):
            if len(w & v) >= 2 and alike(w, v) > 0.45 and abs(t - s) < 400:
                d = round(t - s, 1)
                count[d] = count.get(d, 0) + 1
    states = sorted(d for d in count
                    if sum(count.get(round(d + k / 10, 1), 0) for k in range(-3, 4)) >= 3)

    def score(i, d):
        s, e, _ = old[i]
        best, k = -0.4, bisect.bisect_left(starts, s + d - NEAR)
        while k < len(new) and starts[k] <= s + d + NEAR:
            gap = abs(starts[k] - s - d)
            fit = 0.5 - gap + 1.5 * alike(old_w[i], new_w[k])
            fit += 0.3 if abs(new[k][1] - e - d) < NEAR else 0
            best, k = max(best, fit), k + 1
        return best

    total, back = [0.0] * len(states), []
    for i in range(len(old)):
        top = max(range(len(states)), key=total.__getitem__)
        step, row = [], []
        for j, d in enumerate(states):
            stay = total[j] >= total[top] - JUMP
            step.append(j if stay else top)
            row.append((total[j] if stay else total[top] - JUMP) + score(i, d))
        back.append(step)
        total = row
    j, path = max(range(len(states)), key=total.__getitem__), []
    for i in range(len(old) - 1, -1, -1):
        path.append((states[j], score(i, states[j])))
        j = back[i][j]
    return path[::-1]


def stamp(t):
    cs = max(0, round(t * 100))
    return f"{cs // 360000}:{cs // 6000 % 60:02d}:{cs // 100 % 60:02d}.{cs % 100:02d}"


def retime(thai_path, old_path, new_path):
    old, new = script(old_path), script(new_path)
    path = offsets(old, new)
    old_starts, new_starts = [r[0] for r in old], [r[0] for r in new]
    head, rows, dropped = [], [], []
    with open(thai_path, encoding="utf-8") as fh:
        for line in fh:
            if not line.startswith("Dialogue:"):
                head.append(line)
                continue
            f = line.split(",", 4)
            s, e = c.seconds(f[1]), c.seconds(f[2])
            i = min(range(len(old)), key=lambda k: abs(old_starts[k] - s))
            d = path[i][0]
            # A scene is gone when hardly any line around this one still fits.
            around = [p[1] for p in path[max(0, i - 3):i + 4] if abs(p[0] - d) < 1]
            if sum(x > 0 for x in around) * 2 < len(around) or s + d < 0:
                dropped.append(line)
                continue
            k = min(range(len(new)), key=lambda n: abs(new_starts[n] - s - d))
            if abs(new_starts[k] - s - d) > 1:      # nobody speaks here now
                dropped.append(line)
                continue
            shift = new_starts[k] - s if abs(new_starts[k] - s - d) <= NEAR else d
            f[1], f[2] = stamp(s + shift), stamp(e + shift)
            rows.append((s + shift, ",".join(f)))
    rows.sort(key=lambda r: r[0])
    return head, [r[1] for r in rows], dropped, path, old, new


if __name__ == "__main__":
    head, rows, dropped, *_ = retime(*sys.argv[1:4])
    with open(sys.argv[4], "w", encoding="utf-8") as fh:
        fh.writelines(head + rows)
    print(f"{len(rows)} lines moved, {len(dropped)} dropped with their scenes")
