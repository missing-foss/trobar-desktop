// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later

// A temporary card that is paired: its `.trobar/device.json` reads back, as
// a sync requires before it compares anything. Invented server and token.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trobar_desktop/app_prefs.dart';
import 'package:trobar_desktop/card_store.dart';

/// A new temporary folder named from [prefix], paired.
Directory pairedCardSync(String prefix) {
  final dir = Directory.systemTemp.createTempSync(prefix);
  File('${dir.path}/$configDirName/$configFileName')
    ..createSync(recursive: true)
    ..writeAsStringSync('{"server_url": "http://srv", "token": "t0k"}\n');
  return dir;
}

/// [pairedCardSync], for an async setUp.
Future<Directory> pairedCard(String prefix) async => pairedCardSync(prefix);

/// The app's settings for one test, off the card as the app keeps them, so
/// what lands beside them (a sync's logs) is not among the card's files.
Future<AppPrefs> loadPrefsOffCard() async {
  final dir = Directory.systemTemp.createTempSync('trobar_prefs');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return AppPrefs.load(file: File('${dir.path}/prefs.json'));
}
