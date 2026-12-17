#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 missing-foss
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The release workflow's macOS focus check, run on the runner's desktop session
# after the release archive is packaged. It builds tool/focus_probe.dart (the
# calls lib/notify.dart makes), brings it to the front, then brings Finder to
# the front, and checks what the probe read in each phase. Any failure exits
# non-zero, so the job fails and no macOS archive is uploaded.
#
# Focus moves through LaunchServices (`open`), not AppleScript, so no
# Automation permission is needed on the runner.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build macos --release -t tool/focus_probe.dart
app=$(ls -d build/macos/Build/Products/Release/*.app | head -1)
[ -n "$app" ] || { echo "no .app found in Release/" >&2; exit 1; }
log="$PWD/focus-probe.log"
rm -f "$log"
now() { python3 -c 'import time; print(int(time.time() * 1000))'; }

open --stdout "$log" --stderr "$log" "$app"
sleep 6
open "$app"            # to the front
sleep 2; front_start=$(now)
sleep 5; front_end=$(now)
open -a Finder         # another app to the front
sleep 2; back_start=$(now)
sleep 5; back_end=$(now)

# The probe exits by itself after 40 s.
for _ in $(seq 1 40); do
  pgrep -f "$app/Contents/MacOS/" >/dev/null || break
  sleep 1
done
echo "--- probe output ---"
cat "$log"
python3 packaging/check_focus_probe.py "$log" "$front_start" "$front_end" "$back_start" "$back_end"
