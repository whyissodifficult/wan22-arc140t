#!/usr/bin/env python3
"""Run motion_metrics over several clips and print a markdown table.

Usage:
    python batch_compare.py a.mp4 b.mp4 c.mp4
    python batch_compare.py --glob "output/*.mp4" --json
"""

import argparse
import glob
import json

from motion_metrics import compute

COLS = [
    ("MM_px_per_frame", "MM"),
    ("AR_percent", "AR %"),
    ("WarpErr", "WarpErr"),
    ("MF_mean_px", "MF"),
    ("SignFlips", "Flips"),
    ("vbench_dynamic_degree", "VBench"),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("videos", nargs="*")
    ap.add_argument("--glob", dest="pattern", default=None)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    paths = list(args.videos)
    if args.pattern:
        paths.extend(sorted(glob.glob(args.pattern)))
    if not paths:
        raise SystemExit("no videos given")

    rows = []
    for p in paths:
        try:
            rows.append(compute(p))
        except SystemExit as exc:
            print("skip %s: %s" % (p, exc))

    if args.json:
        print(json.dumps(rows, indent=1))
        return

    head = "| file | " + " | ".join(label for _, label in COLS) + " |"
    sep = "|---" * (len(COLS) + 1) + "|"
    print(head)
    print(sep)
    for r in rows:
        cells = []
        for key, _ in COLS:
            v = r[key]
            cells.append("yes" if v is True else "no" if v is False else str(v))
        print("| %s | %s |" % (r["file"], " | ".join(cells)))


if __name__ == "__main__":
    main()
