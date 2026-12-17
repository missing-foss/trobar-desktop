#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

# Package the Linux x64 release tarball: the Flutter bundle, the license files,
# and XDG desktop integration (#21 — menu launcher + hicolor icon + install.sh,
# since macOS/Windows ship icons in their runners but Linux had none).
# Transcoding is done server-side now, so nothing else is bundled — no ffmpeg,
# no GPL redistributable to maintain (#15). Run from desktop/:
#
#   packaging/package-linux.sh <version>
#
# e.g. packaging/package-linux.sh 0.6.2
# The user then extracts and runs ./install.sh (XDG user-install, no root).
set -euo pipefail

VERSION="${1:?usage: package-linux.sh <version>}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE="$HERE/build/linux/x64/release/bundle"
OUT="trobar-desktop-$VERSION-linux-x64"

# #24: the local_notifier plugin links libnotify at build time. Fail early with
# a clear message rather than a deep CMake error if the -dev headers are absent.
if ! pkg-config --exists libnotify 2>/dev/null; then
  echo "error: libnotify-dev is required to build (local_notifier, #24)." >&2
  echo "  Debian/Ubuntu: sudo apt install libnotify-dev" >&2
  echo "  Fedora:        sudo dnf install libnotify-devel" >&2
  exit 1
fi

# window_manager's nativeapi compiles its window library at build time, with
# clang (gcc is not used), against GTK 3, X11 and Xi. Fail early here too.
if ! command -v clang >/dev/null 2>&1 || ! pkg-config --exists xi 2>/dev/null; then
  echo "error: clang and libxi-dev are required to build (window_manager)." >&2
  echo "  Debian/Ubuntu: sudo apt install clang libxi-dev" >&2
  echo "  Fedora:        sudo dnf install clang libXi-devel" >&2
  exit 1
fi

(cd "$HERE" && flutter build linux --release)

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -r "$BUNDLE"/. "$STAGE/"
mkdir -p "$STAGE/licenses"
cp "$HERE/THIRD_PARTY_NOTICES.md" "$STAGE/licenses/"
cp "$HERE/LICENSE" "$STAGE/licenses/LICENSE"

# XDG desktop integration (#21): staged under share/ in the standard hicolor
# layout; install.sh wires them into the user's ~/.local at install time.
mkdir -p "$STAGE/share/applications" "$STAGE/share/icons/hicolor/512x512/apps"
cp "$HERE/packaging/org.missing_foss.trobar_desktop.desktop" "$STAGE/share/applications/"
cp "$HERE/packaging/icons/org.missing_foss.trobar_desktop.png" "$STAGE/share/icons/hicolor/512x512/apps/org.missing_foss.trobar_desktop.png"
cp "$HERE/packaging/install-linux.sh" "$STAGE/install.sh"
chmod +x "$STAGE/install.sh"

tar czf "$OUT.tar.gz" -C "$STAGE" .
echo "wrote $OUT.tar.gz"
