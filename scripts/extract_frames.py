#!/usr/bin/env python3
"""Extract evenly spaced frames and tile them into one contact sheet.

Usage:
    python extract_frames.py clip.mp4 -o sheet.png -n 5
    python extract_frames.py clip.mp4 -o sheet.png -n 5 --scale 0.5
"""

import argparse

import cv2
import numpy as np
from PIL import Image


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("video")
    ap.add_argument("-o", "--out", default="contact_sheet.png")
    ap.add_argument("-n", "--count", type=int, default=5)
    ap.add_argument("--scale", type=float, default=0.5)
    args = ap.parse_args()

    cap = cv2.VideoCapture(args.video)
    total = int(cap.get(cv2.CAP_PROP_FRAME_COUNT)) or 0
    if total <= 0:
        raise SystemExit("cannot read frame count")
    idxs = [round(i * (total - 1) / max(1, args.count - 1)) for i in range(args.count)]
    wanted = set(idxs)
    picked = []
    i = 0
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        if i in wanted:
            picked.append((i, cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)))
        i += 1
    cap.release()

    if not picked:
        raise SystemExit("no frames extracted")

    imgs = [Image.fromarray(f) for _, f in picked]
    w, h = imgs[0].size
    sheet = Image.new("RGB", (w * len(imgs), h))
    for k, im in enumerate(imgs):
        sheet.paste(im, (k * w, 0))
    if args.scale and args.scale != 1.0:
        sheet = sheet.resize((int(sheet.width * args.scale), int(sheet.height * args.scale)),
                             Image.LANCZOS)
    sheet.save(args.out)
    print("frames %s -> %s (%dx%d)" % ([i for i, _ in picked], args.out, sheet.width, sheet.height))


if __name__ == "__main__":
    main()
