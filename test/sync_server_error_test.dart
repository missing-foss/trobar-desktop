// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A sync the server fails (HTTP 500 on the changes) did not finish: it
// reads « Interrompue » with the error, like a card pulled out, never
// « Synchronisé ».

import 'dart:io';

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

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');

void main() {
  late Directory root;
  late Directory prefsDir;
  late List<String> paths;
  setUp(() async {
    root = pairedCardSync('trobar_500');
    prefsDir = Directory.systemTemp.createTempSync('trobar_500_prefs');
    paths = [];
    await AppPrefs.load(file: File('${prefsDir.path}/prefs.json'));
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
    prefsDir.deleteSync(recursive: true);
  });

  /// A server that fails the changes, and records every request path.
  http.Client server() => MockClient((req) async {
    paths.add(req.url.path);
    if (req.url.path == '/api/device/info') {
      return http.Response('{"name": "Card"}', 200);
    }
    if (req.url.path == '/api/device/changes') {
      return http.Response('{"error": "internal"}', 500);
    }
    return http.Response('{"status": "ok"}', 200);
  });

  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() done,
    String what,
  ) async {
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (done()) return;
    }
    fail('still waiting after about 10 s for $what');
  }

  bool syncIdle() => find.byIcon(Icons.sync).evaluate().isNotEmpty;

  Future<AppLocalizations> open(
    WidgetTester tester, {
    required bool autoSync,
    Future<void> Function()? beforeSync,
  }) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (beforeSync != null) await tester.runAsync(beforeSync);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CardScreen(
            root: root,
            config: _config,
            autoSync: autoSync,
            client: server(),
          ),
        ),
      );
    });
    await pumpUntil(
      tester,
      () => paths.contains('/api/device/info'),
      'the card to load',
    );
    return AppLocalizations.of(tester.element(find.byType(CardScreen)));
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  testWidgets(
    'a manual sync the server fails reads Interrompue with the error, not Synchronisé',
    (tester) async {
      final l = await open(tester, autoSync: false);
      await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
      await pumpUntil(
        tester,
        () => paths.contains('/api/device/changes'),
        'the changes to be asked for',
      );
      await pumpUntil(tester, syncIdle, 'the sync to end');
      await pumpUntil(
        tester,
        () => find.text(l.syncInterrupted(0, 0)).evaluate().isNotEmpty,
        'Interrompue',
      );
      expect(find.text(l.syncSummary(0, 0)), findsNothing);
      expect(find.textContaining('HTTP 500'), findsOneWidget);
      expect(paths, isNot(contains('/api/device/sync-completed')));
      final outcome = await tester.runAsync(() => readSyncOutcome(root));
      expect(outcome?.interrupted, isTrue);
      expect(outcome?.error, contains('HTTP 500'));
      await finish(tester);
    },
  );
}
