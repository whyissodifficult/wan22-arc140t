# Wan 2.2 TI2V-5B on Intel Arc 140T (31.5 GB unified memory)

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![GPU](https://img.shields.io/badge/GPU-Intel%20Arc%20140T-0071C5)](https://www.intel.com/)
[![Backend](https://img.shields.io/badge/backend-PyTorch%20XPU-EE4C2C)](https://pytorch.org/)
[![Model](https://img.shields.io/badge/model-Wan2.2--5B%20Q8__0-FF6B35)](https://huggingface.co/QuantStack/Wan2.2-TI2V-5B-GGUF)

> **Version lock.** Everything below holds only for this combination:
> Intel driver `32.0.101.9175` · Windows 11 `26100` · PyTorch `2.13.0+xpu` ·
> ComfyUI `0.27.1` · Python `3.12.13`. XPU behaviour is driver-sensitive —
> a different driver build should be treated as an untested configuration,
> not as "should be about the same".

![Wan 2.2 5B image-to-video on Intel Arc 140T](assets/fire-i2v.gif)

*A 2-second 832×480 clip generated entirely on an Intel Arc 140T iGPU —
20 sampling steps, roughly 90 seconds, no discrete GPU, no cloud.*

A working configuration for **image-to-video generation on an Intel Arrow
Lake-H integrated GPU**, with the optical-flow measurements used to pick it.

Everything below is a **single-run measurement on one machine**, not a
benchmark suite. Read section 7 before quoting any number from this repo.

Intel's own Arc video benchmarks target **Pro B60/B70 discrete cards
(32–48 GB)**. Community reports for Arc **iGPUs** running video diffusion are
effectively absent, which is why this repository exists.

---

## TL;DR

| Item | Value |
|---|---|
| GPU | Intel Arc 140T — Arrow Lake-H, 8 Xe2 cores, 128 EU |
| Driver | **32.0.101.9175** |
| CPU | Intel Core Ultra 9 285H |
| Memory | 32 GB LPDDR5X-8533, 8×4 GB Samsung, **unified (UMA)** |
| OS | Windows 11 build **26100** (10.0.26100) |
| Runtime | PyTorch **2.13.0+xpu**, ComfyUI **0.27.1**, Python 3.12.13 |
| Video model | Wan 2.2 TI2V-5B, **Q8_0 GGUF** — 5.03 GB |
| Text encoder | UMT5-XXL fp8_e4m3fn — 6.27 GB |
| VAE | wan2.2_vae — 1.31 GB |
| **Total weights** | **12.61 GB** |
| Output | 832×480, 33 frames, 16 fps = 2.0 s |
| Sampling | 20 steps, cfg 7.5, shift 8.0, euler + simple |
| Wall time | **~90 s per clip** (cold start, see §7.3) |
| Peak VRAM | 11.8 – 12.3 GB |
| **Min** free RAM observed at peak (Task Manager, ~1 s sampling) | 2.9 – 3.2 GB — the real limit |

---

## 1. The constraint that defines everything

The Arc 140T is an **integrated** GPU with unified memory. This is not the
same as a discrete GPU:

| | Discrete GPU | This machine |
|---|---|---|
| VRAM | 12 GB **separate** | carved from the 31.5 GB pool |
| System RAM | 32 GB **separate** | same pool |
| **Total** | **44 GB across two pools** | **31.5 GB in one pool** |

A model advertised as "fits in 12 GB VRAM" assumes weights live in a dedicated
pool while the OS uses a different one. On UMA they compete for the same bytes.

**Weight ceiling on this machine** (derivation, not measurement):

```
31.5 GB total
 - 10 GB  Windows + browser + background
 -  3 GB  Python runtime, driver, load-time copies
 --------------------------------
 ≈ 18 GB  theoretical
 ×  0.8   safety margin
 --------------------------------
 ≈ 14 GB  working ceiling
```

Measured: Wan 2.2 5B at **fp16 is 16.89 GB** and produces a **full system
freeze** (display driver TDR reset, black screen). At **Q8_0 GGUF it is
12.61 GB** and completes. Two attempts at fp16 both froze; the ceiling figure
is consistent with that but is not itself a measured boundary.

---

## 2. Two settings that decide success or failure

### 2.1 Shared GPU Memory slider → 50 %

Intel Graphics Software → *Shared GPU Memory Override*.

The slider caps how much of system RAM the GPU may claim. It does **not**
create memory; lowering it only shrinks the GPU pool.

| Slider | GPU cap | System gets | Observed |
|---|---|---|---|
| 75 % | 23.6 GB | ~8 GB | RAM hits 100 %, black screen |
| 65 % | 20.5 GB | ~11 GB | RAM hits 100 % |
| 55 % | 17.3 GB | ~14 GB | RAM still hits 100 % under this load |
| **50 %** | **15.75 GB** | **~15.75 GB** | **peaks at 90 %, stable** |

Four slider positions were tried; only 50 % completed. Not a sweep — a
sequence of failures ending at the one that worked.

### 2.2 Launch flags

```
main.py --enable-dynamic-vram --reserve-vram 4
```

- `--enable-dynamic-vram` — allocate on demand instead of claiming up front
- `--reserve-vram 4` — hold 4 GB back for activations; without it the first
  sampling step freezes the machine

**Do not pass `--disable-smart-memory`.** It prevents ComfyUI from ever
unloading a model. After one workflow the next one stacks on top and memory
climbs to 96 % **regardless of resolution** — reproduced at 256×256. This was
the cause of every "out of memory" report during development.

---

## 3. Why Q8_0 and not fp16

| Variant | Size | Peak system RAM | Result |
|---|---|---|---|
| fp16 safetensors | 9.31 GB | 100 % | black screen (×2) |
| **Q8_0 GGUF** | **5.03 GB** | **~90 %** | completes |

GGUF dequantizes layer-by-layer during execution, so the resident footprint
stays near the file size instead of expanding to full precision.

The loader must be **`UnetLoaderGGUF`** from ComfyUI-GGUF (it scans both
`models/diffusion_models` and `models/unet`). The stock `UNETLoader` cannot
read `.gguf`; it silently falls back to whichever safetensors is first in its
list, and a 5-D video latent then hits a 4-D image UNet producing
`too many values to unpack (expected 4)`.

---

## 4. The pipeline is two stages, and they cannot be merged

```
Stage 1  Z-Image-Turbo fp8      (11.3 GB stack)   text -> 832x480 still
             |  saved as PNG
             v
Stage 2  Wan 2.2 5B Q8          (12.6 GB stack)   still -> 33-frame clip
```

Together they need **23.9 GB of weights + ~12 GB OS/runtime = 35.9 GB**,
which does not fit in 31.5 GB. They must run as separate ComfyUI sessions.

`scripts/start-comfyui.bat` (and `.sh`) poll the port and only open the
browser once the server is actually listening, so you never see a blank page
during the 2–4 minute model load.

---

## 5. Measured: motion capacity depends on subject type

All four clips used identical settings — 832×480, 33 frames, 20 steps,
shift 8.0, one image-to-video model, one seed per clip. **Only the subject
changed.** One clip per class: these are single observations, not means.

| Subject | Type | MM (px/frame) | AR | WarpErr | Usable? |
|---|---|---|---|---|---|
| Fire | fluid | **33.5 – 39.5** (3 seeds) | **100 %** (3/3) | 23.7 – 29.4 | yes — deformation is the subject |
| Human, head turn | soft tissue | 10.38 | 40.6 % | 10.52 | marginal — anatomy drifts |
| Landscape, camera push | no subject | 1.82 | 0 % | 6.66 | no — jitters in place |
| Sphere rolling | rigid body | 0.35 | 0 % | 0.60 | no — near-static |

The "Usable?" column is a **judgement**, not a computed score. WarpErr for the
fire clip is high because a flame has no canonical shape and *should* deform;
comparing it directly against the rigid-body number is meaningless. The
computed columns are MM, AR and WarpErr; the last column is interpretation.

### Variance: three seeds, identical settings

The fire clip was re-run at seeds 42, 43 and 44 with everything else fixed
(832×480, 33 frames, 20 steps, cfg 7.5, same first frame):

| seed | MM | AR | WarpErr | SignFlips | DirCons |
|---|---|---|---|---|---|
| 42 | 33.50 | 100 % | 29.43 | 15 | 0.329 |
| 43 | 35.64 | 100 % | 23.74 | 0 | 0.985 |
| 44 | 39.46 | 100 % | 24.47 | 2 | 0.999 |

Two things follow:

- **AR is stable at 100 % across all three seeds.** "The fire moves" is a
  robust conclusion, not a single lucky draw.
- **MM is not.** It ranges 33.5 – 39.5 (spread 17.8 %), and WarpErr ranges
  23.7 – 29.4 (spread 20 %). Any single-run MM number quoted from this repo
  should be read as "roughly 33–40", not as a precise value.

An unexpected side effect: seeds 43 and 44 produce **coherent global motion**
(DirCons ≈ 0.99, SignFlips ≈ 0) while seed 42 produces **chaotic local motion**
(DirCons 0.33, SignFlips 15). Same settings, same first frame — the seed changes
the *structure* of the motion, not just its magnitude.

### The rule these four points suggest

> **The model moves what it expects to move.**
> fluid > soft tissue > no subject > rigid body

A sphere has a canonical shape, so anything other than translation reads as
broken — and the model refuses to animate it at all: MM 0.35, WarpErr 0.60, a
near-perfect copy of the first frame. Adding `static camera` makes it worse.

Four subject classes, one sample each. This is a hypothesis with four data
points, not an established law.

### cfg sweep — more cfg is free motion for fluids

Fire clip, seed 42, 33 frames, only cfg changed:

| cfg | MM (px/frame) | AR | WarpErr |
|---|---|---|---|
| 6.0 | 31.76 | 100 % | 29.39 |
| 7.0 | 33.04 | 100 % | 29.88 |
| 7.5 | 33.50 | 100 % | 29.43 |
| 8.0 | **35.03** | 100 % | 29.53 |

MM rises monotonically with cfg (+10.3 % from 6.0 to 8.0) while WarpErr stays
flat around 29.5. For a fluid, distortion **is** the subject, so raising cfg
buys motion at no structural cost. On a rigid body or a face the same table
would almost certainly look different — this result does not transfer.

### Frame-count sweep — for fire, longer is smoother

Fire clip, seed 42, cfg 7.5, only length changed:

| frames | seconds | MM | AR | WarpErr | SignFlips | DirCons |
|---|---|---|---|---|---|---|
| 25 | 1.6 | 36.15 | 100 % | 22.72 | 5 | 0.894 |
| 33 | 2.1 | 33.50 | 100 % | 29.43 | 15 | 0.329 |
| 41 | 2.6 | 36.73 | 100 % | 20.07 | 17 | 0.326 |
| 49 | 3.1 | 23.54 | 100 % | **15.13** | 2 | **0.999** |

This **contradicts** the intuitive "shorter clips drift less": at 49 frames the
flame develops a coherent global flow (DirCons 0.999, WarpErr 15.1), while
25 and 41 frames stay chaotic (DirCons ~0.3–0.9). For a fluid, a longer clip
gives the motion time to organise itself. Whatever the behaviour on human
subjects, do not assume it carries over.

### The camera-motion trap

Asking for a camera push on a subject-free landscape produces neither motion
nor push, only jitter:

```
MM 1.82   AR 0 %   SignFlips 27 (of max 32, i.e. 2*(pairs-1)*2 axes)   DirConsistency 0.69
```

The model cannot reconstruct perspective from a single frame. cfg 8 made it
worse (WarpErr 16.09, the whole frame slides); cfg 5.5 made it stop
(WarpErr 6.66 but MM 1.82). Neither setting produced usable camera motion.

---

## 6. Metrics methodology — reproduce the numbers yourself

Every number in section 5 comes from `scripts/motion_metrics.py`.

```bash
pip install -r scripts/requirements.txt

python scripts/motion_metrics.py clip.mp4            # human readable
python scripts/motion_metrics.py clip.mp4 --json      # machine readable
python scripts/batch_compare.py a.mp4 b.mp4 c.mp4     # markdown table
python scripts/extract_frames.py clip.mp4 -o sheet.png -n 5
```

Reproducibility details that matter:

- Dense optical flow is **Farnebäck**:
  `cv2.calcOpticalFlowFarneback(pyr_scale=0.5, levels=3, winsize=15,
  iterations=3, poly_n=5, poly_sigma=1.1)`. Deterministic, CPU-only.
- Frames are sampled at **8 fps** by default (`--sample-fps`). This matches
  **VBench's sampling interval only** — the flow estimator (Farnebäck vs RAFT)
  and the colour space (GRAY vs RGB) differ, so absolute numbers are not
  interchangeable with VBench's. See §7.5.
- Flow is computed on **grayscale** frames converted with `COLOR_BGR2GRAY`.
  Computing on RGB changes the absolute numbers.
- The P95 cut uses `int(flat.size * 0.05)` pixels, floor-rounded.

**VBench Dynamic Degree threshold.** The upstream implementation
(`vbench/dynamic_degree.py`, `set_params`) uses

```python
count_num = round(4 * (count / 16.0))
thres     = 6.0 * (scale / 256.0)
```

— a **round**, not a ceiling. At 17 sampled frames that is
`round(4.25) = 4` frames, where a ceiling would demand 5. This repo uses
`round` to match upstream; if you compare against a tool that uses `ceil`,
borderline clips can flip pass/fail.

**If your numbers differ by more than ~5 %**, check grayscale conversion
order, sampling fps and resolution before concluding the model behaves
differently.

---

## 7. Limitations

Quoting a number from this repo without these caveats misrepresents it.

### 7.1 One machine, three seeds for the fire class

Single machine, single GPU, single driver (`32.0.101.9175`), single PyTorch
build. The fire class now has **three seeds** (42/43/44, identical settings);
the other three classes still have one clip each. MM for fire spans 33.5 –
39.5 (17.8 % spread), so single-run MM is not a precise value — report ranges.
AR is 100 % on all three, which is the more stable conclusion. The other
classes remain single observations: treat the table as one hypothesis with
three data points for fire and one each for the rest.

### 7.2 Memory: 1.51 GB free still completes

A full nine-clip batch (three seeds, three cfg values, three lengths) ran with
**1.51 GB free system RAM observed at the low point** and no driver reset.
That contradicts the earlier assumption that a full pool freezes the machine.
The observed freezes happened while loading fp16 weights (a 16.89 GB one-shot
spike) and with the Shared GPU Memory slider at 75 % (which starves the OS
during normal operation), not during steady-state sampling. Treat "RAM at
100 %" as slow, not fatal; the load spike is the dangerous phase.

### 7.2b The fp16 ceiling is inferred, not swept

The `≈14 GB` weight ceiling comes from arithmetic plus two failed fp16
attempts. It was not found by bisecting model sizes. A different driver or a
different background workload on the same machine could shift it.

### 7.3 "90 s" is a cold-start wall time

The figure is **Run-to-file-on-disk on a cold ComfyUI process**, so it
includes loading 12.61 GB of weights from disk, the 20-step sampling loop, and
VAE decode. It is **not** instrumented per phase: no separate timings for
load / sample / decode were captured, and no warm-run comparison was recorded.
On UMA the load phase is a significant fraction of the total, so a warm run is
expected to be substantially faster — but that was not measured and is not
claimed here.

### 7.4 WarpErr is not a quality score

WarpErr measures how much a frame must deform to become the next frame. High
values are **correct** for fluids and **wrong** for rigid bodies. Do not rank
two clips of different subject types by WarpErr.

### 7.5 Metric choice

Farnebäck was chosen for determinism and CPU-only operation. RAFT (used by
VBench itself) would give more accurate flow, especially on large
displacements, and will produce different absolute MM values. Cross-tool
comparison of MM is not meaningful unless both sides use the same flow
estimator.

---

## 8. Pitfalls encountered

| Symptom | Actual cause | Fix |
|---|---|---|
| RAM pinned at 96 % regardless of resolution | `--disable-smart-memory` | remove the flag |
| Black screen, driver TDR reset | weights > ceiling | Q8 GGUF instead of fp16 |
| `too many values to unpack (expected 4)` | `UNETLoader` loaded an image model; 5-D latent into 4-D UNet | use `UnetLoaderGGUF` |
| `per_batch = 0` after loading a workflow | UI did not round-trip the widget | set it manually |
| `Cannot handle this data type: (1,1,768,3)` | `VHS_VAEDecodeBatched` cannot decode a 3-D video VAE | use built-in `VAEDecode` |

**AnimateDiff v3 does not work here.** `v3_sd15_mm.ckpt` is missing its
mid-block temporal layers, and AnimateDiff-Evolved has no code path to load the
matching Domain Adapter LoRA (`v3_sd15_adapter.ckpt` — 256 LoRA tensors on UNet
spatial attention). Output is pure noise. v2 works fine.

---

## 9. Dependencies

**Custom nodes required** (a clean ComfyUI install will fail with
`missing node type` without these):

| Node used in the workflows | Package | Needed by |
|---|---|---|
| `UnetLoaderGGUF` | [city96/ComfyUI-GGUF](https://github.com/city96/ComfyUI-GGUF) | stage 2 — loads the Q8_0 file |
| `VHS_VideoCombine` | [Kosinkadink/ComfyUI-VideoHelperSuite](https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite) | stage 2 — writes h264/mp4 |
| `Wan22ImageToVideoLatent` | **built-in** (ComfyUI ≥ 0.3.60) | stage 2 — 48-channel video latent |
| `ModelSamplingSD3` | **built-in** | stage 2 — shift 8.0 |
| `SaveImage`, `EmptyLatentImage`, `KSampler`, `CLIPLoader`, `VAELoader`, `UNETLoader` | **built-in** | stage 1 |

Both custom packs are available through ComfyUI-Manager. If you install
manually, put them under `ComfyUI/custom_nodes/` and restart.

## 9b. Reproduction

```bat
REM The launcher locates the ComfyUI portable root automatically when it sits
REM either in that root or in a scripts\ subfolder. Override if needed:
set COMFY_ROOT=D:\ComfyUI\ComfyUI_Windows_portable
scripts\start-comfyui.bat
```

Then:

```
1. Shared GPU Memory slider = 50 %
2. start the launcher
3. load workflows/stage1-t2i-fire.json  -> run -> produces <prefix>_00001_.png
4. stop ComfyUI completely (verify python.exe is gone)
5. relaunch with the same launcher
6. load workflows/stage2-i2v-fire.json
7. point LoadImage at the PNG from step 3
8. run
```

Model files expected under `ComfyUI/models/`:

```
diffusion_models/Wan2.2-TI2V-5B-Q8_0.gguf              5.03 GB
text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors   6.27 GB
vae/wan2.2_vae.safetensors                             1.31 GB
```

Sources:

- `QuantStack/Wan2.2-TI2V-5B-GGUF` — `Wan2.2-TI2V-5B-Q8_0.gguf`
- `Comfy-Org/Wan_2.1_ComfyUI_repackaged` — UMT5 encoder
- `Comfy-Org/Wan_2.2_ComfyUI_Repackaged` — wan2.2 VAE

---

## 10. Status

- [x] Wan 2.2 5B Q8 working end-to-end
- [x] seeds pinned to `fixed` in both workflow files
- [x] model download + size verification scripts
- [x] Motion metrics for four subject classes (one sample each)
- [x] Metric scripts published
- [x] repeat runs for the fire class (3 seeds): MM 33.5–39.5, AR 100 % on all three
- [ ] repeat runs for the other three classes
- [ ] instrumented per-phase timing (load / sample / decode)
- [x] cfg sweep at fixed seed: MM 31.8 -> 35.0, WarpErr flat ~29.5
- [x] frame-count sweep: longer is smoother for fire (49f: WarpErr 15.1, DirCons 0.999)
- [ ] resolution ceiling test (832×480 → 1024×576)
- [ ] comparison against Wan 2.1 T2V-1.3B and LTX-Video 2B on the same box

---

## License

Code and workflows: **MIT** — see [LICENSE](LICENSE).

Documentation and `assets/`: **CC-BY-4.0** — see [LICENSE-CC-BY-4.0](LICENSE-CC-BY-4.0).

No third-party assets included. The sample clip and still are generated by the
models described above.
