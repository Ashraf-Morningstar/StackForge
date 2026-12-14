#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

bash "$ROOT_DIR/scripts/install_all.sh"

cd "$ROOT_DIR/learning-app"
if [[ ! -d "node_modules/express" ]]; then
  npm install --no-audit --no-fund
fi

echo "Starting StackForge Learning Studio at http://localhost:4545 ..."
if command -v open >/dev/null 2>&1; then
  open "http://localhost:4545" &
elif command -v xdg-open >/dev/null 2>&1; then
  xdg-open "http://localhost:4545" &
fi
node server.js
