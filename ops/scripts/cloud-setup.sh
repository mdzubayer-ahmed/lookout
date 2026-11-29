#!/usr/bin/env bash
# Idempotent setup for cloud sessions (Ubuntu 24.04, JDK 21 preinstalled). Safe to run locally:
# every step is skipped when the tool is already there. Can also be pasted into the cloud environment's
# setup script so the result is cached between runs.
set -euo pipefail
FLUTTER_VERSION="${FLUTTER_VERSION:-3.47.7}"   # same as the owner's machine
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
    echo "Installing Flutter $FLUTTER_VERSION ..."
    url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
    if curl -fsSL "$url" -o /tmp/flutter.tar.xz; then
      tar -xJf /tmp/flutter.tar.xz -C "$(dirname "$FLUTTER_HOME")"
      rm -f /tmp/flutter.tar.xz
    else
      echo "Tarball not found; cloning the stable branch instead."
      git clone -q --depth 1 -b stable https://github.com/flutter/flutter.git "$FLUTTER_HOME"
    fi
  fi
  git config --global --add safe.directory '*'
  link_bin
fi

flutter config --no-analytics >/dev/null 2>&1 || true
dart --disable-analytics >/dev/null 2>&1 || true
flutter --version | head -1

# gh for REST pull-request calls (ops/scripts/pr.sh)
if ! command -v gh >/dev/null 2>&1; then
  (apt-get update -qq && apt-get install -y -qq gh) >/dev/null 2>&1 || echo "WARN: could not install gh"
fi

# firebase-tools only when rules tests exist (emulator needs Java, which the image has)
if [ -f test/rules/package.json ] && ! command -v firebase >/dev/null 2>&1; then
  npm install -g firebase-tools@15 >/dev/null 2>&1 || echo "WARN: could not install firebase-tools"
fi

if [ -f pubspec.yaml ]; then flutter pub get >/dev/null && echo "pub get ok"; fi
echo "cloud-setup: done"
