#!/data/data/com.termux/files/usr/bin/bash
# StackForge Auto-Installer for Android (Termux)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "============================================================================"
echo "  StackForge Android (Termux) Auto-Installer"
echo "============================================================================"

pkg update -y
pkg install -y nodejs-lts python git php golang sqlite clang curl

npm install -g yarn pnpm typescript ts-node vite jest prisma --no-audit --no-fund || true
python3 -m pip install --upgrade fastapi uvicorn django pytest || true

cd "$ROOT_DIR/learning-app"
npm install --no-audit --no-fund

echo "Starting StackForge Learning Studio on http://localhost:4545 ..."
node server.js
