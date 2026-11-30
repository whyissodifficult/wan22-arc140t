#!/usr/bin/env python3
"""VBench-style motion metrics for a generated video.

Computes optical-flow based motion and distortion statistics so that the
numbers quoted in README.md can be reproduced and checked by anyone.

Metrics
-------
MM          mean over frame pairs of the top-5% flow magnitude, i.e. the
            average of the largest 5% of pixel displacements (px/frame).
            This is what upstream VBench computes (srt[-cut:].mean()), not
            a single quantile point. Robust to large static areas: a mostly
            still frame with one moving object still reports its displacement.
MR          MM normalised by the short image side, in percent.
MF          mean flow magnitude over all pixels (px/frame).
MX          largest single-pixel flow magnitude seen in any frame pair.
AR          share of frame pairs whose P95 exceeds the VBench threshold.
VBench      pass/fail per VBench Dynamic Degree. VBench source
            (vbench/dynamic_degree.py, set_params) uses
            count_num = round(4 * count / 16) -- a rounding, not a ceiling.
            Threshold is tau = 6.0 * min(H, W) / 256.
WarpErr     mean L1 error (0-255) after warping frame t to t+1 with its own
            flow field. Low = structure preserved, high = the frame is being
            deformed rather than moved.
Div         mean absolute flow divergence. High values mean local expansion
            or compression, i.e. object shape is changing.
FrameDiff   mean absolute pixel difference between consecutive frames.
GlobalShift mean magnitude of the frame-averaged flow vector (px/frame).
DirCons     |mean(per-frame mean flow vector)| divided by
            mean(per-frame |mean flow vector|). 1.0 = the frame-average
            direction is stable across the clip (clean pan); near 0 = the
            frame-average vector changes direction or magnitude wildly.
            NOT a per-pixel consistency measure.
SignFlips   number of times the frame-averaged flow changes sign, per axis.
            A pure camera push flips ~0 times; a jittering clip flips often.

Usage
-----
    python motion_metrics.py clip.mp4
    python motion_metrics.py clip.mp4 --json
    python motion_metrics.py clip.mp4 --sample-fps 8 --json

Requires: opencv-python, numpy
"""

import argparse
import json
import sys

import cv2
import numpy as np

VBENCH_FRAMES_PER_SAMPLE = 4.0 / 16.0  # VBench: round(4 * count / 16), NOT ceil
VBENCH_THRESHOLD_COEFF = 6.0
VBENCH_THRESHOLD_REF = 256.0


def read_gray(path, sample_fps=8):
    cap = cv2.VideoCapture(path)
    if not cap.isOpened():
        raise SystemExit("cannot open video: %s" % path)
    fps = cap.get(cv2.CAP_PROP_FPS) or 0.0
    step = max(1, int(round(fps / sample_fps))) if fps else 1
    frames = []
    idx = 0
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        if idx % step == 0:
            frames.append(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY))
        idx += 1
    cap.release()
    if len(frames) < 2:
        raise SystemExit("need at least 2 frames")
    return frames, fps


def compute(path, sample_fps=8):
    frames, fps = read_gray(path, sample_fps)
    n = len(frames)
    h, w = frames[0].shape
    short = min(h, w)
    tau = VBENCH_THRESHOLD_COEFF * short / VBENCH_THRESHOLD_REF

    gx, gy = np.meshgrid(np.arange(w), np.arange(h))
    gx = gx.astype(np.float32)
    gy = gy.astype(np.float32)

    p95s, means, maxes = [], [], []
    werrs, divs, diffs = [], [], []
    mu_list, mv_list = [], []

    for a, b in zip(frames[:-1], frames[1:]):
        flow = cv2.calcOpticalFlowFarneback(a, b, None, 0.5, 3, 15, 3, 5, 1.1, 0)
        mag = np.hypot(flow[..., 0], flow[..., 1])
        flat = mag.ravel()
        cut = max(1, int(flat.size * 0.05))
        srt = np.sort(flat)
        p95s.append(float(srt[-cut:].mean()))
        means.append(float(flat.mean()))
        maxes.append(float(srt[-1]))
        mu_list.append(float(flow[..., 0].mean()))
        mv_list.append(float(flow[..., 1].mean()))

        warped = cv2.remap(a, gx + flow[..., 0], gy + flow[..., 1],
                           cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        werrs.append(float(np.abs(warped.astype(np.float32) - b.astype(np.float32)).mean()))

        du = np.gradient(flow[..., 0], axis=1)
        dv = np.gradient(flow[..., 1], axis=0)
        divs.append(float(np.abs(du + dv).mean()))

        diffs.append(float(np.abs(a.astype(np.float32) - b.astype(np.float32)).mean()))

    mu = np.array(mu_list)
    mv = np.array(mv_list)
    gmag = np.hypot(mu, mv)
    mean_vec = np.array([mu.mean(), mv.mean()])
    # numerator: magnitude of the clip-average vector
    # denominator: mean over frames of |per-frame mean vector|
    dir_cons = float(np.linalg.norm(mean_vec) / max(1e-9, gmag.mean()))

    flips = int(np.sum(np.sign(mu[1:]) * np.sign(mu[:-1]) < 0))
    flips += int(np.sum(np.sign(mv[1:]) * np.sign(mv[:-1]) < 0))

    mm = float(np.mean(p95s))
    pairs = len(p95s)
    active = int(sum(1 for v in p95s if v > tau))
    # Upstream check_move() compares count >= count_num with no floor, so a
    # count_num of 0 always passes. Keep the same behaviour instead of
    # clamping to 1 -- clamping would silently disagree with VBench on very
    # short clips.
    need = int(round(VBENCH_FRAMES_PER_SAMPLE * n))

    return {
        "file": path.split("\\")[-1].split("/")[-1],
        "frames_sampled": n,
        "fps": round(float(fps), 2),
        "resolution": "%dx%d" % (w, h),
        "sample_fps": sample_fps,
        "threshold_px": round(tau, 2),
        "MM_px_per_frame": round(mm, 3),
        "MR_percent": round(mm / short * 100.0, 3),
        "MF_mean_px": round(float(np.mean(means)), 3),
        "MX_max_px": round(float(np.max(maxes)), 1),
        "AR_percent": round(active / max(1, pairs) * 100.0, 1),
        "vbench_dynamic_degree": bool(active >= need),
        "vbench_frames_needed": need,
        "WarpErr": round(float(np.mean(werrs)), 2),
        "Div": round(float(np.mean(divs)), 4),
        "FrameDiff": round(float(np.mean(diffs)), 2),
        "GlobalShift_px": round(float(gmag.mean()), 3),
        "DirConsistency": round(dir_cons, 3),
        "SignFlips": flips,
    }


def main(argv=None):
    ap = argparse.ArgumentParser(description="VBench-style motion metrics")
    ap.add_argument("video", help="path to an mp4/mov file")
    ap.add_argument("--json", action="store_true", help="emit JSON")
    ap.add_argument("--sample-fps", type=float, default=8.0,
                    help="frames sampled per second (default 8)")
    args = ap.parse_args(argv)

    try:
        res = compute(args.video, args.sample_fps)
    except SystemExit as exc:
        print(str(exc), file=sys.stderr)
        return 2

    if args.json:
        print(json.dumps(res, indent=1))
    else:
        width = max(len(k) for k in res)
        for k, v in res.items():
            print("%-*s  %s" % (width, k, v))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
