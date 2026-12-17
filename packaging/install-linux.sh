#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

# XDG user-install for Trobar — no root needed. Run from the extracted tarball:
#
#   ./install.sh
#
# Installs the app under ~/.local/lib/trobar-desktop, drops an icon into the
# hicolor theme, and registers a menu launcher (Exec pointed at the installed
# binary). Uninstall: rm -rf the three paths echoed at the end.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

# #48: the binary links libnotify at load time (the local_notifier plugin), so
# the app won't even start if it's missing — surface that now with a fix rather
# than let the user hit a cryptic "cannot open shared object" at launch. Warn,
# don't block: the install itself is fine; only running needs the lib.
# ldconfig is often outside a normal user's PATH (Fedora Atomic keeps it in
# /usr/sbin), so look there too, and in the usual library folders: a check that
# can't run must never read as "not installed".
libnotify_state() {
  local ldc dir
  ldc="$(command -v ldconfig || true)"
  for dir in /usr/sbin /sbin; do
    [ -z "$ldc" ] && [ -x "$dir/ldconfig" ] && ldc="$dir/ldconfig"
  done
  for dir in /usr/lib64 /lib64 /usr/lib /lib /usr/lib/*-linux-gnu /lib/*-linux-gnu; do
    [ -e "$dir/libnotify.so.4" ] && { echo found; return; }
  done
  # Read once, whole: a grep that stops at the first match would cut
  # ldconfig off, and under pipefail a found library would read as missing.
  local listing
  if [ -n "$ldc" ] && listing="$("$ldc" -p 2>/dev/null)"; then
    case "$listing" in
      *libnotify.so.4*) echo found ;;
      *) echo missing ;;
    esac
  else
    echo unknown
  fi
}
case "$(libnotify_state)" in
  missing)
    echo "WARNING: libnotify.so.4 not found — Trobar won't start until you install it:" >&2
    echo "  Debian/Ubuntu: sudo apt install libnotify4" >&2
    echo "  Fedora:        sudo dnf install libnotify" >&2
    echo >&2
    ;;
  unknown)
    echo "Note: couldn't check for libnotify.so.4, which Trobar needs to start." >&2
    echo "  If Trobar doesn't start, install it (Debian/Ubuntu: libnotify4, Fedora: libnotify)." >&2
    echo >&2
    ;;
esac

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APPDIR="$HOME/.local/lib/trobar-desktop"
APPS_DIR="$DATA_HOME/applications"
HICOLOR="$DATA_HOME/icons/hicolor"
ICON_DIR="$HICOLOR/512x512/apps"
DESKTOP="$APPS_DIR/org.missing_foss.trobar_desktop.desktop"
ICON="$ICON_DIR/org.missing_foss.trobar_desktop.png"

mkdir -p "$APPDIR" "$APPS_DIR" "$ICON_DIR"

# App payload: everything in the tarball except the packaging helpers.
rm -rf "${APPDIR:?}"/*
for item in "$HERE"/*; do
  case "$(basename "$item")" in
    share|install.sh) continue ;;
    *) cp -r "$item" "$APPDIR/" ;;
  esac
done

install -m644 "$HERE/share/icons/hicolor/512x512/apps/org.missing_foss.trobar_desktop.png" "$ICON"

# Register the launcher with Exec resolved to the installed binary.
sed "s|^Exec=.*|Exec=$APPDIR/trobar_desktop|" \
    "$HERE/share/applications/org.missing_foss.trobar_desktop.desktop" > "$DESKTOP"
chmod 644 "$DESKTOP"

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS_DIR" 2>/dev/null || true
command -v gtk-update-icon-cache  >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$HICOLOR" 2>/dev/null || true

echo "Installed Trobar:"
echo "  app      $APPDIR"
echo "  launcher $DESKTOP"
echo "  icon     $ICON"
