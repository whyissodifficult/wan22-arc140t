# Wan 2.2 TI2V-5B on Intel Arc 140T (31.5 GB unified memory)

A measured, reproducible configuration for **image-to-video generation on an
Intel Arrow Lake-H iGPU** — no discrete GPU, no cloud, no quantization tricks
beyond a single GGUF model file.

This repository exists because the numbers do not exist anywhere else.
Intel's own benchmarks target Arc Pro B60/B70 discrete cards (32–48 GB).
Community reports for Arc iGPUs running video diffusion are effectively absent.
Everything below was measured on one laptop.

---

## TL;DR

| Item | Value |
|---|---|
| GPU | Intel Arc 140T (Arrow Lake-H, 8 Xe2 cores, 128 EU) |
| Memory | 31.5 GB LPDDR5X, **unified** (CPU and GPU share one pool) |
| Runtime | PyTorch 2.13.0+xpu, ComfyUI 0.27.1, Windows 11 |
| Video model | Wan 2.2 TI2V-5B, **Q8_0 GGUF** (5.03 GB) |
| Text encoder | UMT5-XXL fp8_e4m3fn (6.27 GB) |
| VAE | wan2.2_vae (1.31 GB) |
| **Total weights** | **12.61 GB** |
| Output | 832×480, 33 frames, 16 fps (2.0 s) |
| Sampling | 20 steps, cfg 7.5, shift 8.0, euler/simple |
| Wall time | **~90 s per clip** |
| Peak VRAM | 11.8–12.3 GB |
| Peak free RAM | 2.9–3.2 GB (see warning below) |

---

## 1. The constraint that defines everything

The Arc 140T is an **integrated** GPU with **unified memory architecture (UMA)**.
This is not the same as a discrete GPU:

| | Discrete GPU | This machine |
|---|---|---|
| VRAM | 12 GB **separate** | carved out of the 31.5 GB pool |
| System RAM | 32 GB **separate** | same pool |
| **Total** | **44 GB across two pools** | **31.5 GB in one pool** |

A model advertised as "fits in 12 GB VRAM" assumes the weights can live in a
dedicated pool while the OS uses a different one. On UMA they compete for the
same bytes.

**Practical weight ceiling on this machine:**

```
31.5 GB total
 - 10 GB  Windows + browser + background apps
 -  3 GB  Python runtime, driver, load-time copies
 --------------------------------
 ≈ 18 GB  theoretical
 ×  0.8   safety margin
 --------------------------------
 ≈ 14 GB  reliable weight ceiling
```

Wan 2.2 5B at **fp16 is 16.89 GB** (model + encoder + VAE) — it exceeds the
ceiling by ~2.9 GB and produces a **full system freeze** (display driver TDR
reset, black screen). Reproduced twice.

At **Q8_0 GGUF it is 12.61 GB** — 1.4 GB of headroom. This is the only
configuration that completes.

---

## 2. Two settings that decide success or failure

### 2.1 Shared GPU Memory slider → 50 %

Intel Graphics Software → *Shared GPU Memory Override*.

This slider caps how much of system RAM the GPU may claim. It does **not**
create memory; lowering it only makes the GPU pool smaller.

| Slider | GPU cap | System gets | Observed |
|---|---|---|---|
| 75 % | 23.6 GB | ~8 GB | RAM hits 100 %, black screen |
| 65 % | 20.5 GB | ~11 GB | RAM hits 100 % |
| **50 %** | **15.75 GB** | **~15.75 GB** | **peaks at 90 %, stable** |

Measured at 55 %: still reaches 100 % under Wan 2.2 5B load. **50 % is the
sweet spot** for a 12.6 GB weight stack.

### 2.2 Launch flags

```
main.py --enable-dynamic-vram --reserve-vram 4
```

- `--enable-dynamic-vram` — allocate on demand instead of claiming up front
- `--reserve-vram 4` — hold 4 GB back for activations; without this the
  system freezes at the first sampling step

**Do not pass `--disable-smart-memory`.** It prevents ComfyUI from ever
unloading a model. After running one workflow, the next one stacks on top and
memory climbs to 96 % regardless of resolution — this was the original cause
of every "out of memory" report during development.

---

## 3. Why Q8_0 and not fp16

| Variant | Size | Peak system RAM | Result |
|---|---|---|---|
| fp16 safetensors | 9.31 GB | 100 % | black screen |
| **Q8_0 GGUF** | **5.03 GB** | **~90 %** | completes |

GGUF dequantizes layer-by-layer during execution, so the resident footprint
stays near the file size instead of expanding to full precision.

The loader node is **`UnetLoaderGGUF`** from ComfyUI-GGUF. It scans
`models/diffusion_models` and `models/unet`. Note that the stock
`UNETLoader` cannot read `.gguf` — using it silently falls back to whatever
safetensors happens to be selected first, which produces a confusing
`too many values to unpack (expected 4)` error because a 5-D video latent is
fed to a 4-D image UNet.

---

## 4. The pipeline is two stages, and they cannot be merged

```
Stage 1  Z-Image-Turbo fp8 (11.3 GB stack)
         text -> 832x480 still image
              |  save PNG
              v
Stage 2  Wan 2.2 5B Q8 (12.6 GB stack)
         still image -> 33-frame video
```

Combined the two stacks need **23.9 GB of weights + ~12 GB of OS/runtime =
35.9 GB**, which does not fit in 31.5 GB. They must run as separate
ComfyUI sessions:

```
start -> stage 1 -> stop -> start -> stage 2
```

A repo-local launcher handles this: it polls the port and only opens the
browser once the server is actually listening.

---

## 5. Measured: motion capacity depends on subject type

This is the most transferable result in this repository. All clips used the
same settings (832×480, 33 frames, 20 steps, shift 8.0) and one image-to-video
model. Only the subject changed.

Metrics (computed with dense Farnebäck optical flow at 8 fps sampling):

- **MM** — mean over frames of the 95th-percentile flow magnitude, px/frame
- **AR** — share of frames whose P95 exceeds the VBench threshold
  `τ = 6.0 × min(H,W)/256` (= 11.25 px at 480p)
- **WarpErr** — mean L1 error after warping frame *t* to *t+1* with its own
  flow field; low means structure is preserved
- **VBench** — pass/fail per VBench *Dynamic Degree* (needs ≥12 of 49 frames
  above τ)

| Subject | Type | MM | AR | WarpErr | Verdict |
|---|---|---|---|---|---|
| **Fire** | fluid | **34.50** | **100 %** | 27.1 | ✅ best case |
| Human, head turn | soft tissue | 10.38 | 40.6 % | 10.52 | ⚠ usable, drifts |
| Landscape, camera push | no subject | 1.82 | 0 % | 6.66 | ❌ micro-jitter |
| Sphere rolling | rigid body | 0.35 | 0 % | 0.60 | ❌ fully static |

### What this means

**The model moves what it expects to move.** A flame has no canonical shape,
so deformation *is* the correct behaviour and WarpErr 27.1 is not a defect —
it is combustion. A sphere has a canonical shape, so anything it does other
than translate reads as broken, and the model simply refuses to animate a
"static object".

Practical rule:

> **fluid > soft tissue > no-subject > rigid body**

For a rigid body the failure is not corruption, it is **inaction**: MM 0.35,
WarpErr 0.6, i.e. a near-perfect copy of the first frame. Adding
`static camera` to the prompt makes it worse — the model treats it as
"nothing in this shot should move".

### The camera-motion trap

Asking for a camera push (`the camera pushes forward`) on a subject-free
landscape produces neither motion nor push. It produces **jitter**:

```
MM 1.82, AR 0 %, SignFlips 27 (of 33 frames),
DirectionConsistency 0.69 (1.0 would be a pure translation)
```

The model cannot reconstruct perspective from a single frame, so it oscillates
in place. Raising cfg to 8 makes it worse (WarpErr 16.09, the frame slides);
lowering cfg to 5.5 makes it stop (WarpErr 6.66 but MM 1.82). There is no good
setting for camera push on a single still.

---

## 6. Pitfalls encountered (each cost hours)

| Symptom | Actual cause | Fix |
|---|---|---|
| RAM pinned at 96 % regardless of resolution | `--disable-smart-memory` | remove the flag |
| Black screen, driver reset | weights > 14 GB ceiling | Q8 GGUF instead of fp16 |
| `too many values to unpack (expected 4)` | `UNETLoader` loaded an image model; 5-D video latent into 4-D UNet | use `UnetLoaderGGUF` |
| `per_batch = 0` on load | UI did not round-trip the widget value | set it manually to 8 |
| `Cannot handle this data type: (1,1,768,3)` | VHS batched VAE decode cannot handle a 3-D video VAE | use the built-in `VAEDecode` |
| `Context compaction failed` (unrelated, DSH) | default 65 536-token headroom exceeds the window | set `modelPolicies[].headroomTokens` |

Also worth knowing: **AnimateDiff v3 does not work here.** The motion module
`v3_sd15_mm.ckpt` is missing its mid-block temporal layers, and
AnimateDiff-Evolved has no path to load the matching Domain Adapter LoRA
(`v3_sd15_adapter.ckpt`, 256 LoRA tensors on UNet spatial attention). Output
is pure noise. v2 works.

---

## 7. Reproduction

```
1. Shared GPU Memory slider = 50 %
2. launch:  python.exe -s main.py --enable-dynamic-vram --reserve-vram 4 --port 8188
3. load workflows/stage1-t2i-fire.json   -> run   -> produces <prefix>_00001_.png
4. stop ComfyUI completely (verify python.exe is gone)
5. relaunch with the same flags
6. load workflows/stage2-i2v-fire.json
7. point LoadImage at the PNG from step 3
8. run
```

Model files expected under `ComfyUI/models/`:

```
diffusion_models/Wan2.2-TI2V-5B-Q8_0.gguf         5.03 GB
text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors  6.27 GB
vae/wan2.2_vae.safetensors                        1.31 GB
```

---

## 8. Status / open items

- [x] Wan 2.2 5B Q8 fully working, reproducible
- [x] Motion metrics for four subject classes
- [ ] cfg sweep at fixed seed (6.0 / 7.0 / 7.5 / 8.0) with full metrics
- [ ] frame-count sweep (25 / 33 / 41 / 49)
- [ ] resolution ceiling test (832×480 → 1024×576)
- [ ] comparison against Wan 2.1 T2V-1.3B and LTX-Video 2B on the same box

Additional data pending.

---

## License / provenance

All numbers measured locally on a single machine over several evenings.
Workflows are exported ComfyUI graphs. No third-party assets included.
