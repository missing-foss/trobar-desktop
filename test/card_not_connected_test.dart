// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A sync with the card not there (unplugged, or its pairing unreadable)
// compares nothing: no missing-tracks question, nothing excluded on the
// server, not even the changes asked for. It says the card isn't connected.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trobar_desktop/api_client.dart';
import 'package:trobar_desktop/app_prefs.dart';
import 'package:trobar_desktop/card_store.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/main.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_engine.dart';

import 'paired_card.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');

void main() {
  late Directory root;
  late Directory prefsDir;
  late List<String> paths;
  setUp(() async {
    root = pairedCardSync('trobar_absent');
    // Outside the card: the card goes away during these tests.
    prefsDir = Directory.systemTemp.createTempSync('trobar_absent_prefs');
    paths = [];
    await AppPrefs.load(file: File('${prefsDir.path}/prefs.json'));
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
    prefsDir.deleteSync(recursive: true);
  });

  /// A server that believes two tracks are on the card, and records every
  /// request path.
  http.Client server() => MockClient((req) async {
    paths.add(req.url.path);
    if (req.url.path == '/api/device/info') {
      return http.Response('{"name": "Card"}', 200);
    }
    if (req.url.path == '/api/device/changes') {
      return http.Response(
        jsonEncode({
          'to_download': [],
          'to_delete': [],
          'downloaded': [
            {'track_id': 7, 'relative_path': 'A/B/07 - One.flac', 'size': 1},
            {'track_id': 8, 'relative_path': 'A/B/08 - Two.flac', 'size': 1},
          ],
        }),
        200,
      );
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
    'a manual sync with the card pulled out asks nothing and says it is not connected',
    (tester) async {
      final l = await open(tester, autoSync: false);
      await tester.runAsync(() => root.delete(recursive: true));
      await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
      await pumpUntil(
        tester,
        () => find.textContaining(l.syncCardNotConnected).evaluate().isNotEmpty,
        'the not-connected message',
      );
      await pumpUntil(tester, syncIdle, 'the sync to end');
      // Interrupted, as a stop or a card pulled out mid-sync is: not a failure.
      expect(find.text(l.syncInterrupted(0, 0)), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(l.missingTitle(2)), findsNothing);
      expect(paths, isNot(contains('/api/device/changes')));
      expect(paths, isNot(contains('/api/device/missing-tracks')));
      await finish(tester);
    },
  );

  testWidgets(
    'with "always leave them deleted", a card whose pairing is gone excludes nothing',
    (tester) async {
      AppPrefs.instance.missingPolicy = 'exclude';
      // The folder is there (a mount point left behind, say) but holds no
      // pairing: it isn't the paired card.
      await open(
        tester,
        autoSync: true,
        beforeSync: () => configFileFor(root).delete(),
      );
      await pumpUntil(
        tester,
        () => paths.contains('/api/device/info') && syncIdle(),
        'the automatic sync to end',
      );
      expect(paths, isNot(contains('/api/device/missing-tracks')));
      expect(paths, isNot(contains('/api/device/changes')));
      await finish(tester);
    },
  );

  group('the engine refuses an absent card', () {
    ChangeSet changes() => ChangeSet.fromJson({
      'to_download': [],
      'to_delete': [],
      'downloaded': [
        {'track_id': 7, 'relative_path': 'A/B/07 - One.flac', 'size': 1},
      ],
    });
    SyncEngine engine() =>
        SyncEngine(ApiClient(_config, httpClient: server()), root);

    test('a paired card is ready, and its missing track is found', () async {
      expect(await engine().cardReady(), isTrue);
      expect(await engine().findMissing(changes()), hasLength(1));
    });

    test('a folder that is gone', () async {
      await root.delete(recursive: true);
      expect(await engine().cardReady(), isFalse);
      await expectLater(
        engine().findMissing(changes()),
        throwsA(isA<CardNotConnected>()),
      );
      await expectLater(
        engine().run(changes()),
        throwsA(isA<CardNotConnected>()),
      );
    });

    test('a folder with no pairing', () async {
      await configFileFor(root).delete();
      expect(await engine().cardReady(), isFalse);
      await expectLater(
        engine().findMissing(changes()),
        throwsA(isA<CardNotConnected>()),
      );
      await expectLater(
        engine().run(changes()),
        throwsA(isA<CardNotConnected>()),
      );
    });

    test('a pairing that does not read back', () async {
      await configFileFor(root).writeAsString('not json');
      expect(await engine().cardReady(), isFalse);
      await expectLater(
        engine().findMissing(changes()),
        throwsA(isA<CardNotConnected>()),
      );
    });
  });
}
