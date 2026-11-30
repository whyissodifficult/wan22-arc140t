# Wan 2.2 TI2V-5B on Intel Arc 140T (31.5 GB unified memory)

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![GPU](https://img.shields.io/badge/GPU-Intel%20Arc%20140T-0071C5)](https://www.intel.com/content/www/us/en/products/docs/discrete-gpus/arc.html)
[![Backend](https://img.shields.io/badge/backend-PyTorch%20XPU-EE4C2C)](https://pytorch.org/)
[![Model](https://img.shields.io/badge/model-Wan2.2--5B%20Q8__0-FF6B35)](https://huggingface.co/QuantStack/Wan2.2-TI2V-5B-GGUF)

![Wan 2.2 5B image-to-video on Intel Arc 140T](assets/fire-i2v.gif)

*A 2-second 832×480 clip generated entirely on an Intel Arc 140T iGPU —
20 sampling steps, ~90 seconds, no discrete GPU, no cloud.*

A measured, reproducible configuration for **image-to-video generation on an
Intel Arrow Lake-H integrated GPU**. Everything below was measured on one
laptop; nothing is estimated.

Intel's own Arc benchmarks target **Pro B60/B70 discrete cards (32–48 GB)**.
Community reports for Arc **iGPUs** running video diffusion are effectively
absent. That gap is why this repository exists.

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
| Wall time | **~90 s per clip** |
| Peak VRAM | 11.8 – 12.3 GB |
| Peak free RAM | 2.9 – 3.2 GB (**this is the real limit**) |

---

## 1. The constraint that defines everything

The Arc 140T is an **integrated** GPU with **unified memory architecture**.
This is not the same as a discrete GPU:

| | Discrete GPU | This machine |
|---|---|---|
| VRAM | 12 GB **separate** | carved from the 31.5 GB pool |
| System RAM | 32 GB **separate** | same pool |
| **Total** | **44 GB across two pools** | **31.5 GB in one pool** |

A model advertised as "fits in 12 GB VRAM" assumes weights live in a dedicated
pool while the OS uses a different one. On UMA they compete for the same bytes.

**Weight ceiling on this machine:**

```
31.5 GB total
 - 10 GB  Windows + browser + background
 -  3 GB  Python runtime, driver, load-time copies
 --------------------------------
 ≈ 18 GB  theoretical
 ×  0.8   safety margin
 --------------------------------
 ≈ 14 GB  reliable weight ceiling
```

Wan 2.2 5B at **fp16 is 16.89 GB** (model + encoder + VAE) — 2.9 GB over the
ceiling, and the failure mode is a **full system freeze** (display driver TDR
reset, black screen). Reproduced twice.

At **Q8_0 GGUF it is 12.61 GB** — 1.4 GB of headroom. This is the only
configuration that completes.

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
| 55 % | 17.3 GB | ~14 GB | RAM still hits 100 % under Wan 2.2 5B |
| **50 %** | **15.75 GB** | **~15.75 GB** | **peaks at 90 %, stable** |

### 2.2 Launch flags

```
main.py --enable-dynamic-vram --reserve-vram 4
```

- `--enable-dynamic-vram` — allocate on demand instead of claiming up front
- `--reserve-vram 4` — hold 4 GB back for activations; without it the system
  freezes at the first sampling step

**Do not pass `--disable-smart-memory`.** It prevents ComfyUI from ever
unloading a model. After one workflow the next one stacks on top and memory
climbs to 96 % **regardless of resolution** — reproducing at 256×256. This was
the original cause of every "out of memory" report during development.

---

## 3. Why Q8_0 and not fp16

| Variant | Size | Peak system RAM | Result |
|---|---|---|---|
| fp16 safetensors | 9.31 GB | 100 % | black screen |
| **Q8_0 GGUF** | **5.03 GB** | **~90 %** | completes |

GGUF dequantizes layer-by-layer during execution, so the resident footprint
stays near the file size instead of expanding to full precision.

The loader must be **`UnetLoaderGGUF`** from ComfyUI-GGUF (it scans both
`models/diffusion_models` and `models/unet`). The stock `UNETLoader` cannot
read `.gguf`; it silently falls back to whichever safetensors is first in its
list, and then a 5-D video latent hits a 4-D image UNet producing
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
which does not fit in 31.5 GB. They must run as separate ComfyUI sessions:

```
start -> run stage 1 -> stop -> start -> run stage 2
```

`scripts/start-comfyui.bat` (and `.sh`) handle this: they poll the port and
only open the browser once the server is actually listening, so you never see
a blank page during the 2–4 minute model load.

---

## 5. Measured: motion capacity depends on subject type

**This is the most transferable result here.** All clips used identical
settings — 832×480, 33 frames, 20 steps, shift 8.0, one image-to-video model.
Only the subject changed.

| Subject | Type | MM (px/f) | AR | WarpErr | Verdict |
|---|---|---|---|---|---|
| **Fire** | fluid | **34.50** | **100 %** | 27.1 | ✅ best case |
| Human, head turn | soft tissue | 10.38 | 40.6 % | 10.52 | ⚠️ usable, drifts |
| Landscape, camera push | no subject | 1.82 | 0 % | 6.66 | ❌ micro-jitter |
| Sphere rolling | rigid body | 0.35 | 0 % | 0.60 | ❌ fully static |

### What the numbers mean

**MM** — mean over frame pairs of the 95th-percentile flow magnitude.
Using P95 rather than the mean keeps a small moving object visible against a
large static background.

**AR** — share of frame pairs whose P95 exceeds the VBench threshold
`τ = 6.0 × min(H,W) / 256` (11.25 px at 480p). VBench Dynamic Degree passes
when at least `round(4 × N/16)` frames exceed τ.

**WarpErr** — mean L1 error (0–255) after warping frame *t* to *t+1* using its
own flow field. Low means structure is preserved; high means the frame is
being deformed rather than moved.

**SignFlips** — how often the frame-averaged flow reverses sign. A clean
translation flips ~0 times; jitter flips constantly.

### The rule

> **The model moves what it expects to move.**
> fluid > soft tissue > no subject > rigid body

A flame has no canonical shape, so deformation *is* correct behaviour and
WarpErr 27.1 is combustion, not corruption. A sphere has a canonical shape, so
anything other than translation reads as broken — and the model simply refuses
to animate a "static object": MM 0.35, WarpErr 0.60, i.e. a near-perfect copy
of the first frame. Adding `static camera` makes it worse.

### The camera-motion trap

Asking for a camera push on a subject-free landscape produces neither motion
nor push, only **jitter**:

```
MM 1.82   AR 0 %   SignFlips 27/33   DirConsistency 0.69
```

The model cannot reconstruct perspective from a single frame, so it oscillates
in place. cfg 8 makes it worse (WarpErr 16.09, the whole frame slides); cfg 5.5
makes it stop (WarpErr 6.66 but MM 1.82). **There is no usable setting for
camera push from one still.**

---

## 6. Metrics methodology — reproduce the numbers yourself

Every number in section 5 comes from `scripts/motion_metrics.py`.

```bash
pip install -r scripts/requirements.txt

# single clip, human readable
python scripts/motion_metrics.py clip.mp4

# single clip, JSON
python scripts/motion_metrics.py clip.mp4 --json

# compare several clips as a markdown table
python scripts/batch_compare.py a.mp4 b.mp4 c.mp4

# contact sheet of evenly spaced frames
python scripts/extract_frames.py clip.mp4 -o sheet.png -n 5
```

Implementation notes that matter for reproducibility:

- Dense optical flow is **Farnebäck** (`cv2.calcOpticalFlowFarneback`,
  `pyr_scale=0.5, levels=3, winsize=15, iterations=3, poly_n=5, poly_sigma=1.1`).
  RAFT would be more accurate but adds a GPU dependency; Farnebäck is
  deterministic and runs on CPU.
- Frames are sampled at **8 fps** by default (`--sample-fps`), matching
  VBench's own sampling.
- Flow is computed on **grayscale** frames in **BGR→GRAY** order, so absolute
  numbers shift slightly if you compute on RGB.
- The 5 % cut for P95 uses `int(flat.size * 0.05)` pixels, floor-rounded.

**If your numbers differ by more than ~5 %, something in the pipeline differs**
— check grayscale conversion order, sampling fps, and resolution before
concluding the model behaves differently.

---

## 7. Pitfalls encountered (each cost hours)

| Symptom | Actual cause | Fix |
|---|---|---|
| RAM pinned at 96 % regardless of resolution | `--disable-smart-memory` | remove the flag |
| Black screen, driver TDR reset | weights > 14 GB ceiling | Q8 GGUF instead of fp16 |
| `too many values to unpack (expected 4)` | `UNETLoader` loaded an image model; 5-D latent into 4-D UNet | use `UnetLoaderGGUF` |
| `per_batch = 0` after loading a workflow | UI did not round-trip the widget | set it manually |
| `Cannot handle this data type: (1,1,768,3)` | `VHS_VAEDecodeBatched` cannot decode a 3-D video VAE | use built-in `VAEDecode` |
| `Context compaction failed` (unrelated, DSH) | default 65 536-token headroom exceeds the window | set `modelPolicies[].headroomTokens` |

**AnimateDiff v3 does not work here.** `v3_sd15_mm.ckpt` is missing its
mid-block temporal layers, and AnimateDiff-Evolved has no code path to load the
matching Domain Adapter LoRA (`v3_sd15_adapter.ckpt` — 256 LoRA tensors on UNet
spatial attention). Output is pure noise. v2 works fine.

---

## 8. Reproduction

```
1. Shared GPU Memory slider = 50 %
2. scripts\start-comfyui.bat          (or ./scripts/start-comfyui.sh)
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

## 9. Status

- [x] Wan 2.2 5B Q8 working end-to-end, reproducible
- [x] Motion metrics for four subject classes
- [x] Metric scripts published
- [ ] cfg sweep at fixed seed (6.0 / 7.0 / 7.5 / 8.0) with full metrics
- [ ] frame-count sweep (25 / 33 / 41 / 49)
- [ ] resolution ceiling test (832×480 → 1024×576)
- [ ] comparison against Wan 2.1 T2V-1.3B and LTX-Video 2B on the same box

Additional data pending.

---

## License

Code and workflows: **MIT** — see [LICENSE](LICENSE).

Documentation (this README and `assets/`): **CC-BY-4.0**.

No third-party assets included. The sample clip and still are generated by the
models described above.
