#!/usr/bin/env bash
# ComfyUI launcher for Intel XPU (Linux equivalent of start-comfyui.bat)
# Waits for the port to be listening before opening a browser.
#
# Locates the ComfyUI portable root from either this script's own directory
# or one/two levels up, or from $COMFY_ROOT.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${PORT:-8188}"

find_root() {
  for cand in "${COMFY_ROOT:-}" "$HERE" "$HERE/.." "$HERE/../.."; do
    [ -n "$cand" ] || continue
    if [ -x "$cand/python_standalone/bin/python3" ]; then
      (cd "$cand" && pwd)
      return 0
    fi
  done
  return 1
}

ROOT="$(find_root || true)"
if [ -z "${ROOT:-}" ]; then
  echo "[ERROR] cannot locate python_standalone/bin/python3" >&2
  echo "        looked in: $HERE, $HERE/.., $HERE/../.." >&2
  echo "        set COMFY_ROOT to your ComfyUI portable folder and retry" >&2
  exit 1
fi

PY="$ROOT/python_standalone/bin/python3"
CF="$ROOT/ComfyUI"

echo "root   : $ROOT"
echo "python : $PY"
echo "flags  : --enable-dynamic-vram --reserve-vram 4"
echo "port   : $PORT"

if command -v ss >/dev/null 2>&1 && ss -ltn "sport = :$PORT" | grep -q LISTEN; then
  echo "[ERROR] port $PORT already in use" >&2
  exit 1
fi

echo "[1/2] waiting for port $PORT before opening the browser ..."
(
  for _ in $(seq 1 375); do
    if (exec 3<>/dev/tcp/127.0.0.1/$PORT) 2>/dev/null; then
      exec 3<&- 3>&-
      command -v xdg-open >/dev/null && xdg-open "http://127.0.0.1:$PORT" || true
      exit 0
    fi
    sleep 0.8
  done
  echo "timeout waiting for port" >&2
) &

echo "[2/2] starting server ..."
cd "$CF"
exec "$PY" -s main.py --enable-dynamic-vram --reserve-vram 4 --port "$PORT"
