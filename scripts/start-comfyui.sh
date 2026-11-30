#!/usr/bin/env bash
# ComfyUI launcher for Intel XPU (Linux equivalent of start-comfyui.bat)
# Waits for the port to be listening before opening a browser.
set -euo pipefail

ROOT="${1:-.}"
PORT="${PORT:-8188}"
PY="$ROOT/python_standalone/bin/python3"
CF="$ROOT/ComfyUI"

if [ ! -x "$PY" ]; then
  echo "[ERROR] python not found: $PY" >&2
  exit 1
fi

if command -v ss >/dev/null 2>&1 && ss -ltn "sport = :$PORT" | grep -q LISTEN; then
  echo "[ERROR] port $PORT already in use" >&2
  exit 1
fi

echo "[1/2] waiting for port $PORT before opening browser ..."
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
