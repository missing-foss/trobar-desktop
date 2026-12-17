#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 missing-foss
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks tool/focus_probe.dart's output against when the focus was moved.

    check_focus_probe.py LOG FRONT_START FRONT_END BACK_START BACK_END

Times are epoch milliseconds. Between FRONT_START and FRONT_END the app was in
front: every probe line must show a window that is focused. Between BACK_START
and BACK_END another app was in front: every line must read as not focused,
which notify.dart takes to be either no window or a window that isn't focused
(the probe saw both on Windows). Each phase needs at least two lines, so a
probe that printed nothing fails rather than passing."""
import re
import sys

LINE = re.compile(r"^FOCUS_PROBE (\d+) (?:window=(true|false) focused=(true|false|null)|threw (\S+))$")


def check(lines, front, back):
    probe = []
    for raw in lines:
        m = LINE.match(raw.strip())
        if m:
            probe.append((int(m.group(1)), m.group(2), m.group(3), m.group(4)))
    errors = []
    for name, (start, end), ok in (
        ("front", front, lambda w, f: w == "true" and f == "true"),
        ("back", back, lambda w, f: w == "false" or f == "false"),
    ):
        seen = [p for p in probe if start <= p[0] <= end]
        if len(seen) < 2:
            errors.append(f"{name}: {len(seen)} probe line(s) in the window, need 2 or more")
        for t, w, f, threw in seen:
            if threw or not ok(w, f):
                errors.append(f"{name}: at {t} window={w} focused={f}" + (f" threw {threw}" if threw else ""))
        print(f"{name}: {len(seen)} line(s) checked")
    return errors


def main(argv):
    log, *times = argv[1:]
    fs, fe, bs, be = (int(t) for t in times)
    with open(log, encoding="utf-8", errors="replace") as f:
        errors = check(f.readlines(), (fs, fe), (bs, be))
    for e in errors:
        print("FAIL " + e)
    print("focus check: " + ("FAILED" if errors else "ok"))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
