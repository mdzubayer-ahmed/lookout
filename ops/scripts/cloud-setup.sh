#!/usr/bin/env bash
# Idempotent setup for cloud sessions (Ubuntu 24.04, JDK 21 preinstalled). Safe to run locally:
# every step is skipped when the tool is already there. Can also be pasted into the cloud environment's
# setup script so the result is cached between runs.
set -euo pipefail
FLUTTER_VERSION="3.47.7"   # same as the owner's machine and CI
FLUTTER_SHA256="af7455f540df951184c7953fbe3cf884766e7541dacf8571f9f582db03dd6230"   # releases_linux.json
FIREBASE_TOOLS_VERSION="15.32.1"   # same as .mcp.json
FLUTTER_HOME="${FLUTTER_HOME:-$HOME/flutter}"

link_bin() { # make tools visible to every new shell
  for b in flutter dart; do
    if [ -w /usr/local/bin ]; then ln -sf "$FLUTTER_HOME/bin/$b" "/usr/local/bin/$b"; fi
  done
  grep -q "$FLUTTER_HOME/bin" "$HOME/.bashrc" 2>/dev/null || echo "export PATH=\"$FLUTTER_HOME/bin:\$PATH\"" >> "$HOME/.bashrc"
  export PATH="$FLUTTER_HOME/bin:$PATH"
}

if ! command -v flutter >/dev/null 2>&1; then
  if [ ! -x "$FLUTTER_HOME/bin/flutter" ]; then
    echo "Installing Flutter $FLUTTER_VERSION (checksum-verified) ..."
    url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
    curl -fsSL "$url" -o /tmp/flutter.tar.xz
    echo "$FLUTTER_SHA256  /tmp/flutter.tar.xz" | sha256sum -c - >/dev/null || { echo "Flutter checksum mismatch"; exit 1; }
    tar -xJf /tmp/flutter.tar.xz -C "$(dirname "$FLUTTER_HOME")"
    rm -f /tmp/flutter.tar.xz
  fi
  git config --global --add safe.directory "$FLUTTER_HOME"
  link_bin
fi

flutter config --no-analytics >/dev/null 2>&1 || true
dart --disable-analytics >/dev/null 2>&1 || true
flutter --version | head -1

# gh for REST pull-request calls (ops/scripts/pr.sh)
if ! command -v gh >/dev/null 2>&1; then
  (apt-get update -qq && apt-get install -y -qq gh) >/dev/null 2>&1 || echo "WARN: could not install gh"
fi

# firebase-tools only when rules tests exist (the emulator needs Java, which the image has)
if [ -f test/rules/package.json ] && ! command -v firebase >/dev/null 2>&1; then
  npm install -g "firebase-tools@${FIREBASE_TOOLS_VERSION}" >/dev/null 2>&1 || echo "WARN: could not install firebase-tools"
fi

# Git and Claude hooks run from a copy of origin/main's ops/hooks kept inside the git dir, so neither a
# branch checked out here nor a worktree can change what guards its own pushes and commands.
common="$(git rev-parse --path-format=absolute --git-common-dir)"
mkdir -p "$common/ops-hooks"
git fetch -q origin main 2>/dev/null || true
for f in pre-push guard-bash.mjs on-rate-limit.sh statusline-usage.mjs; do
  git show "origin/main:ops/hooks/$f" > "$common/ops-hooks/$f" 2>/dev/null || cp "ops/hooks/$f" "$common/ops-hooks/$f"
done
chmod +x "$common/ops-hooks/pre-push" "$common/ops-hooks/on-rate-limit.sh"
git config core.hooksPath "$common/ops-hooks"

if [ -f pubspec.yaml ]; then flutter pub get >/dev/null && echo "pub get ok"; fi
echo "cloud-setup: done"
