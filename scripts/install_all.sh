#!/usr/bin/env bash
# StackForge Auto-Installer & Cross-Platform Setup (macOS / Linux)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPORT_TXT="$ROOT_DIR/install_report.txt"
OS="$(uname -s)"

echo "============================================================================"
echo "  StackForge Cross-Platform Auto-Installer ($OS)"
echo "============================================================================"

has_cmd() { command -v "$1" >/dev/null 2>&1; }

install_pkg() {
  local pkg="$1"
  if [[ "$OS" == "Darwin" ]]; then
    if ! has_cmd brew; then
      echo "[ERROR] Homebrew not installed. Install from https://brew.sh and re-run."
      return 1
    fi
    brew list "$pkg" >/dev/null 2>&1 || brew install "$pkg"
  elif has_cmd apt-get; then
    sudo apt-get update -y >/dev/null 2>&1 || true
    sudo apt-get install -y "$pkg"
  elif has_cmd dnf; then
    sudo dnf install -y "$pkg"
  elif has_cmd pacman; then
    sudo pacman -S --noconfirm --needed "$pkg"
  else
    echo "[WARN] Unsupported package manager for $pkg"
    return 1
  fi
}

echo "[1/5] Ensuring core runtimes..."
for tool in git curl node python3 go java dotnet php composer; do
  if has_cmd "$tool"; then
    echo "  [OK] $tool -> $(command -v "$tool")"
  else
    echo "  [INFO] Installing $tool..."
    case "$tool" in
      node) install_pkg nodejs || install_pkg node || true ;;
      python3) install_pkg python3 || install_pkg python || true ;;
      java) install_pkg openjdk@21 || install_pkg openjdk-21-jdk || true ;;
      dotnet) install_pkg dotnet || true ;;
      *) install_pkg "$tool" || true ;;
    esac
  fi
done

echo "[2/5] Installing global Node.js frameworks & package managers..."
if has_cmd npm; then
  npm install -g yarn pnpm typescript ts-node vite webpack webpack-cli create-next-app @angular/cli create-vue @tailwindcss/cli @nestjs/cli prisma jest playwright vercel netlify-cli --no-audit --no-fund || true
fi

echo "[3/5] Installing Python frameworks..."
if has_cmd python3; then
  python3 -m pip install --user django fastapi uvicorn pytest || true
fi

echo "[4/5] Installing StackForge Learning Studio dependencies..."
if [[ -f "$ROOT_DIR/learning-app/package.json" ]]; then
  (cd "$ROOT_DIR/learning-app" && npm install --no-audit --no-fund)
fi

echo "[5/5] Writing cross-platform report..."
{
  echo "StackForge ($OS) Setup Report - $(date)"
  for c in git node npm yarn pnpm tsc python3 go java dotnet php composer docker kubectl nginx; do
    if has_cmd "$c"; then
      echo "[OK]      $c -> $(command -v "$c")"
    else
      echo "[MISSING] $c"
    fi
  done
} > "$REPORT_TXT"

echo "Done! Report saved to $REPORT_TXT"
