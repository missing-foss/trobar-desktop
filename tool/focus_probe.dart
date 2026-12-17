// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
//
// A build target for the release workflow's macOS focus check, never shipped:
// `flutter build macos -t tool/focus_probe.dart`. It makes the calls
// lib/notify.dart makes and prints what they return, four times a second for
// 40 s, as `FOCUS_PROBE <epoch ms> window=<bool> focused=<bool|null>`.
// packaging/macos-focus-check.sh moves the focus and checks the lines.

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  for (var i = 0; i < 160; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      final window = WindowManager.instance.getCurrent();
      stdout.writeln(
          'FOCUS_PROBE $now window=${window != null} focused=${window?.isFocused}');
    } catch (e) {
      stdout.writeln('FOCUS_PROBE $now threw ${e.runtimeType}');
    }
  }
  await stdout.flush();
  exit(0);
}
