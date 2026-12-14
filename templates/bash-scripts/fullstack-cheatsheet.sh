#!/usr/bin/env bash
set -euo pipefail

echo "=== Full-Stack Developer Environment Quick Check ==="
for cmd in node npm python go git docker; do
  if command -v "$cmd" >/dev/null 2>&1; then
    echo "[OK] $cmd -> $(command -v "$cmd")"
  else
    echo "[MISSING] $cmd"
  fi
done
