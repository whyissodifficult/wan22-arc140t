#!/usr/bin/env bash
# Download and verify the three model files this repo needs.
#   ./scripts/fetch-models.sh [MODELS_DIR] [--mirror]
set -euo pipefail

MODELS_DIR="${1:-./ComfyUI/models}"
MIRROR_HOST="huggingface.co"
for a in "$@"; do [ "$a" = "--mirror" ] && MIRROR_HOST="hf-mirror.com"; done

fetch() {
  repo="$1"; file="$2"; dest="$3"; want="$4"
  target="$MODELS_DIR/$dest"
  mkdir -p "$(dirname "$target")"
  if [ -f "$target" ] && [ "$(stat -c%s "$target" 2>/dev/null || stat -f%z "$target")" = "$want" ]; then
    echo "[ok]      $dest ($want bytes)"
    return
  fi
  url="https://$MIRROR_HOST/$repo/resolve/main/$file?download=true"
  echo "[fetch]   $url"
  curl -L --fail --retry 5 --retry-delay 3 -C - -o "$target" "$url" || {
    echo "[error]   $dest download failed; retry with --mirror" >&2; return 0; }
  got=$(stat -c%s "$target" 2>/dev/null || stat -f%z "$target")
  if [ "$got" != "$want" ]; then
    echo "[MISMATCH] $dest is $got bytes, expected $want" >&2
  else
    echo "[ok]      $dest ($got bytes)"
  fi
}

fetch "QuantStack/Wan2.2-TI2V-5B-GGUF" "Wan2.2-TI2V-5B-Q8_0.gguf" \
      "diffusion_models/Wan2.2-TI2V-5B-Q8_0.gguf" 5400179040
fetch "Comfy-Org/Wan_2.1_ComfyUI_repackaged" "split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" \
      "text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" 6735906897
fetch "Comfy-Org/Wan_2.2_ComfyUI_Repackaged" "split_files/vae/wan2.2_vae.safetensors" \
      "vae/wan2.2_vae.safetensors" 1409400960
