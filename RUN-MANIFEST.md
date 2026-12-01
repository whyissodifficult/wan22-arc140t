# Run manifest — 2026-12-01

Every clip below uses the same first frame (`fire_00001_.png` from stage 1)
so results are comparable. **Do not change the first frame mid-sweep.**

Launch once per batch (model load is the expensive part; clips in one session share it):

```bat
set COMFY_ROOT=D:\ComfyUI\ComfyUI_Windows_portable
scripts\start-comfyui.bat
```

## 0. The harvester starts with ComfyUI

\`start-comfyui-wan.bat\` launches ComfyUI **and** the harvester together.
The harvester polls the API **every 1 s** and records:

- free system RAM and free VRAM over time  (-> peak / min values)
- per-job wall time  (queued -> finished)

Data lands in \`harvest.jsonl\` next to the bat. It flushes every 10 samples,
so even a hard kill keeps what was collected, and it stops by itself ~30 s
after ComfyUI dies. **You never watch Task Manager.**

**Circuit breaker (on by default):** when free RAM drops below 1.6 GB the
harvester aborts the running prompt and records the exact value. This is the
safe way to find the ceiling instead of risking a driver freeze. Raise the
threshold (\`--trip-gb 2.5\`) for margin, or pass \`--no-trip\` to record only.

## Batch A — variance (3 clips, one session)

Purpose: prove the fire numbers are not a single lucky draw. **Different
seeds, identical everything else.**

| # | workflow | seed | cfg | frames | prefix |
|---|---|---|---|---|---|
| 1 | sweep-var42.json | 42 | 7.5 | 33 | sweep_var42 |
| 2 | sweep-var43.json | 43 | 7.5 | 33 | sweep_var43 |
| 3 | sweep-var44.json | 44 | 7.5 | 33 | sweep_var44 |

Run all three. Metrics are computed afterwards; memory peaks come from
harvest-A.jsonl.

## Batch B — cfg sweep (3 clips, one session)

Purpose: the motion-vs-distortion curve. **Same seed 42, only cfg changes.**

| # | workflow | seed | cfg | frames |
|---|---|---|---|---|
| 4 | sweep-cfg6.json  | 42 | 6.0 | 33 |
| 5 | sweep-cfg7.json  | 42 | 7.0 | 33 |
| 6 | sweep-cfg8.json  | 42 | 8.0 | 33 |

(7.5 already exists as the reference clip.)

## Batch C — frame-count sweep (3 clips, one session)

Purpose: does shorter actually mean less drift? Lengths must be 8n+1.

| # | workflow | seed | cfg | length | seconds @16fps |
|---|---|---|---|---|---|
| 7 | sweep-len25.json | 42 | 7.5 | 25 | 1.6 |
| 8 | sweep-len41.json | 42 | 7.5 | 41 | 2.5 |
| 9 | sweep-len49.json | 42 | 7.5 | 49 | 3.1 |

## Batch D — dropped

1024x576 would push VRAM to the ~14 GB edge and risk a driver TDR freeze.
Instead the **circuit breaker** in harvest.py does this safely: when free
RAM drops below 1.6 GB it aborts the running prompt and records the exact
value. That number is the finding, without the freeze.

```bat
python scripts\harvest.py --trip-gb 1.6
```

Raise the threshold (`--trip-gb 2.5`) for a more conservative run, or pass
`--no-trip` to record only.

## What to send back

For each clip: filename, and whatever memory/VRAM peaks you noted. Metrics
(MM / AR / WarpErr / Div / SignFlips / DirConsistency) are computed with
`scripts/motion_metrics.py`, then README sections 5, 7 and 10 are updated
in one commit.
