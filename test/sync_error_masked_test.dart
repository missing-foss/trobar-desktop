// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// desktop#156: a sync that fails on the server's side shows a plain sentence
// for what can be named, never the exception with the server's address in
// it; Copy error copies the exception in full, masked as in the sync log.
// The device-info line that a failed reload shows gets the same.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trobar_desktop/app_prefs.dart';
import 'package:trobar_desktop/card_store.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/main.dart';
import 'package:trobar_desktop/models.dart';

import 'paired_card.dart';

const _host = 'music.example.test';
const _config = DeviceConfig(serverUrl: 'https://$_host:8443', token: 't0k3n-abc');

/// How each case fails a request, as the real client would throw it.
final Map<String, Object Function(http.Request)> _failures = {
  'no network': (req) => http.ClientException(
      "Failed host lookup: '$_host' (OS Error: No address associated with hostname, errno = 7)",
      req.url),
  'connection refused': (req) => http.ClientException(
      'Connection refused (OS Error: Connection refused, errno = 111), '
      'address = 192.0.2.7, port = 8443',
      req.url),
  'no answer in time': (_) => TimeoutException('no answer'),
  'unknown': (req) => StateError('unexpected answer from ${req.url}'),
};

void main() {
  late Directory root;
  late Directory prefsDir;
  late List<String> paths;
  late List<String> copied;

  setUp(() async {
    root = pairedCardSync('trobar_156');
    prefsDir = Directory.systemTemp.createTempSync('trobar_156_prefs');
    paths = [];
    copied = [];
    await AppPrefs.load(file: File('${prefsDir.path}/prefs.json'));
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
    prefsDir.deleteSync(recursive: true);
  });

  /// A server that answers [failing] with [fail] (an exception, or a
  /// status), and everything else as it should.
  http.Client server(String failing, Object Function(http.Request) fail) =>
      MockClient((req) async {
        paths.add(req.url.path);
        if (req.url.path == failing) {
          final f = fail(req);
          if (f is int) return http.Response('{"error": "x"}', f);
          throw f;
        }
        if (req.url.path == '/api/device/info') {
          return http.Response('{"name": "Card"}', 200);
        }
        return http.Response('{"status": "ok"}', 200);
      });

  Future<void> pumpUntil(WidgetTester tester, bool Function() done, String what) async {
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (done()) return;
    }
    fail('still waiting after about 10 s for $what');
  }

  bool syncIdle() => find.byIcon(Icons.sync).evaluate().isNotEmpty;

  /// Every piece of text on screen.
  List<String> shown() => [
        for (final w in find.byType(RichText).evaluate().map((e) => e.widget as RichText))
          w.text.toPlainText(),
      ];

  /// [texts] hold no address, no token, and (unless [card] is false: the
  /// card screen names its own card) no path to the card on this computer.
  ///
  /// The screen also shows no request path ([screen]); what is copied keeps
  /// it, as the sync log does.
  void expectNothingRevealed(Iterable<String> texts, String what,
      {bool card = true, bool screen = false}) {
    for (final t in texts) {
      for (final secret in [
        _host, '://', '192.0.2.7', '8443', _config.token,
        if (card) root.path,
        if (screen) '/api/',
      ]) {
        expect(t, isNot(contains(secret)), reason: '$what: "$t" holds "$secret"');
      }
    }
  }

  Future<AppLocalizations> open(WidgetTester tester, http.Client client) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(root: root, config: _config, autoSync: false, client: client),
      ));
    });
    await pumpUntil(tester, () => paths.contains('/api/device/info'), 'the card to load');
    return AppLocalizations.of(tester.element(find.byType(CardScreen)));
  }

  Future<void> copyError(WidgetTester tester) async {
    await tester.runAsync(() async => tester.tap(find.byIcon(Icons.copy).first));
    await pumpUntil(tester, () => copied.isNotEmpty, 'the error to be copied');
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  final cases = <String, Object Function(http.Request)>{
    ..._failures,
    'a 503 from the server': (_) => 503,
  };

  for (final MapEntry(key: name, value: fail) in cases.entries) {
    testWidgets('a sync stopped by $name shows no address, and copies it masked',
        (tester) async {
      final l = await open(tester, server('/api/device/changes', fail));
      await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
      await pumpUntil(tester, () => paths.contains('/api/device/changes'), 'the changes');
      await pumpUntil(tester, syncIdle, 'the sync to end');
      await pumpUntil(tester, () => find.text(l.syncInterrupted(0, 0)).evaluate().isNotEmpty,
          'Interrompue');

      final expected = switch (name) {
        'unknown' => null,
        'a 503 from the server' => l.syncServerFailed(503),
        _ => l.syncServerUnreachable,
      };
      if (expected != null) {
        expect(find.text(expected), findsOneWidget);
      } else {
        // As reported, masked: the type and message stay, the address goes.
        expect(find.textContaining('unexpected answer from <address>'), findsOneWidget,
            reason: shown().join(' | '));
      }
      expectNothingRevealed(shown(), 'the window', card: false, screen: true);

      await copyError(tester);
      expectNothingRevealed(copied, 'the copied error');
      if (name != 'a 503 from the server') {
        // The detail is the exception, not the sentence again.
        expect(copied.single, isNot(l.syncServerUnreachable));
        expect(copied.single, contains(name == 'no answer in time' ? 'TimeoutException' : 'unknown' == name ? 'StateError' : 'ClientException'));
      }

      final outcome = await tester.runAsync(() => readSyncOutcome(root));
      expectNothingRevealed([outcome!.error!, ?outcome.errorDetail], 'the outcome on the card');
      await finish(tester);
    });
  }

  testWidgets('after a reopen, Copy still gives the failed sync\'s exception, masked',
      (tester) async {
    var l = await open(tester, server('/api/device/changes', _failures['no network']!));
    await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
    await pumpUntil(tester, () => paths.contains('/api/device/changes'), 'the changes');
    await pumpUntil(tester, syncIdle, 'the sync to end');
    await finish(tester);

    // A fresh screen: only the outcome stored on the card is left to copy.
    paths.clear();
    l = await open(tester, server('/none', (_) => 500));
    await pumpUntil(tester, () => find.text(l.syncInterrupted(0, 0)).evaluate().isNotEmpty,
        'the stored outcome');
    expect(find.text(l.syncServerUnreachable), findsOneWidget);
    await copyError(tester);
    expect(copied.single, isNot(l.syncServerUnreachable));
    expect(copied.single, startsWith('ClientException'));
    expect(copied.single, contains('Failed host lookup'));
    expectNothingRevealed(copied, 'the copied error');
    await finish(tester);
  });

  testWidgets('a device-info reload that fails says so plainly, and copies it masked',
      (tester) async {
    final l = await open(tester, server('/api/device/info', _failures['no network']!));
    await pumpUntil(tester, () => find.text(l.syncServerUnreachable).evaluate().isNotEmpty,
        'the reload error');
    expectNothingRevealed(shown(), 'the window', card: false, screen: true);
    await copyError(tester);
    expect(copied.single, startsWith('ClientException'));
    expect(copied.single, contains('Failed host lookup'));
    expectNothingRevealed(copied, 'the copied error');
    await finish(tester);
  });

  testWidgets('an outcome written before the error was worded shows masked', (tester) async {
    await tester.runAsync(() => writeSyncOutcome(
        root,
        SyncOutcome(
            syncedAt: DateTime.utc(2026, 12, 1),
            interrupted: true,
            error: "ClientException with SocketException: Failed host lookup: '$_host', "
                'uri=https://$_host:8443/api/device/changes')));
    final l = await open(tester, server('/none', (_) => 500));
    await pumpUntil(tester, () => find.text(l.syncInterrupted(0, 0)).evaluate().isNotEmpty,
        'the last outcome');
    expect(find.textContaining('Failed host lookup'), findsOneWidget);
    expectNothingRevealed(shown(), 'the window', card: false, screen: true);
    await copyError(tester);
    expectNothingRevealed(copied, 'the copied error');
    await finish(tester);
  });
}
