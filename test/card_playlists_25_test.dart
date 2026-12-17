// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// desktop#25: the last-sync line says how many playlists the sync wrote and
// how many of the card's own the server read, and, when some of their
// entries matched nothing, links to where those wait for review.

import 'dart:convert';
import 'dart:io';

import 'paired_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trobar_desktop/card_store.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/main.dart';
import 'package:trobar_desktop/models.dart';

const _config = DeviceConfig(serverUrl: 'http://srv/', token: 't0k');

void main() {
  late Directory root;
  setUp(() async {
    root = pairedCardSync('trobar_playlists25');
    await loadPrefsOffCard();
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// Real time for the card's I/O, then a frame, until [done] (about 10 s at
  /// most). A fixed wait would end the test while a sync still writes to the
  /// card on a slower machine, and on Windows that blocks deleting it.
  Future<void> pumpUntil(WidgetTester tester, bool Function() done, String what) async {
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (done()) return;
    }
    fail('still waiting after about 10 s for $what');
  }

  bool syncIdle() => find.byIcon(Icons.sync).evaluate().isNotEmpty;

  Future<AppLocalizations> open(WidgetTester tester, SyncOutcome outcome,
      {void Function(Uri)? openUrl}) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await writeSyncOutcome(root, outcome);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(
            root: root,
            config: _config,
            client: MockClient((_) async => http.Response('{"name": "Card"}', 200)),
            openUrl: openUrl),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    return AppLocalizations.of(tester.element(find.byType(CardScreen)));
  }

  testWidgets('the playlists line, and the unknown entries with a link to them',
      (tester) async {
    final opened = <Uri>[];
    final l = await open(
        tester,
        SyncOutcome(
            syncedAt: DateTime.now(), serverPlaylists: 3, playlists: 3, devicePlaylists: 2, unknownEntries: 4),
        openUrl: opened.add);
    expect(find.text('${l.syncServerPlaylists(3, 3)} · ${l.syncOwnPlaylistsRead(2)} ${l.syncUnknownEntries(4)}'),
        findsOneWidget);
    await tester.tap(find.text(l.reviewUnknownEntries));
    expect(opened, [Uri.parse('http://srv/#/devices')]);
  });

  testWidgets('everything understood: the line, and no link', (tester) async {
    final l = await open(
        tester, SyncOutcome(syncedAt: DateTime.now(), serverPlaylists: 1, devicePlaylists: 1));
    expect(find.text('${l.syncServerPlaylists(1, 0)} · ${l.syncOwnPlaylistsRead(1)}'), findsOneWidget);
    expect(find.text(l.reviewUnknownEntries), findsNothing);
  });

  testWidgets('no playlists either way: no line', (tester) async {
    final l = await open(tester, SyncOutcome(syncedAt: DateTime.now(), downloaded: 2));
    expect(find.textContaining(l.syncOwnPlaylistsRead(0)), findsNothing);
    expect(find.textContaining('from the server'), findsNothing);
    expect(find.textContaining(l.syncPlaylistsRewritten(0)), findsNothing);
    expect(find.text(l.syncSummary(2, 0)), findsOneWidget);
  });
  testWidgets('after a sync the card is read again, even when the server could not be reached before',
      (tester) async {
    // The server refuses the first info request, so the card opens without
    // its free space (a full reload reads it only once the server answers).
    // The sync then reads the card itself before it reports itself done.
    var infoCalls = 0;
    final client = MockClient((req) async {
      if (req.url.path == '/api/device/info') {
        return ++infoCalls == 1 ? http.Response('', 500) : http.Response('{"name": "Card"}', 200);
      }
      if (req.url.path == '/api/device/changes') {
        return http.Response(jsonEncode({'to_download': [], 'to_delete': [], 'downloaded': []}), 200);
      }
      return http.Response('{"status": "ok"}', 200);
    });
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(root: root, config: _config, client: client),
      ));
    });
    await pumpUntil(tester, () => infoCalls >= 1 && syncIdle(), 'the card to load');
    expect(find.textContaining('GB free of'), findsNothing); // the control

    await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
    await pumpUntil(tester, syncIdle, 'the sync to end');
    expect(find.textContaining('GB free of'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('a sync keeps its playlist counts on the card', (tester) async {
    final client = MockClient((req) async {
      if (req.url.path == '/api/device/info') return http.Response('{"name": "Card"}', 200);
      if (req.url.path == '/api/device/changes') {
        return http.Response(jsonEncode({'to_download': [], 'to_delete': [], 'downloaded': [],
          'playlists': [
          {'name': 'Mix', 'filename': 'Mix.m3u8', 'content': '#EXTM3U\n# Generated by Trobar\nA/B/01 - T.mp3\n'},
          {'name': 'Run', 'filename': 'Run.m3u8', 'content': '#EXTM3U\n# Generated by Trobar\nA/B/01 - T.mp3\n'},
          {'name': 'Walk', 'filename': 'Walk.m3u8', 'content': '#EXTM3U\n# Generated by Trobar\nA/B/01 - T.mp3\n'}]}), 200);
      }
      if (req.url.path == '/api/device/playlists') {
        return http.Response('{"playlists": 1, "tracks": 5, "matched": 1, "unknown": 4}', 200);
      }
      return http.Response('{"status": "ok"}', 200);
    });
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await File('${root.path}/Mine.m3u8').writeAsString('A/B/01 - T.mp3\nNobody/None/01 - X.mp3\n');
      // desktop#157: already on the card as the server sends it, so not rewritten.
      await File('${root.path}/Walk.m3u8').writeAsString('#EXTM3U\n# Generated by Trobar\nA/B/01 - T.mp3\n');
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(root: root, config: _config, client: client),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.sync));
    });
    await pumpUntil(tester, syncIdle, 'the sync to end');
    final kept = (await tester.runAsync(() => readSyncOutcome(root)))!;
    // Four different numbers, so none can stand in for another.
    expect([kept.serverPlaylists, kept.playlists, kept.devicePlaylists, kept.unknownEntries], [3, 2, 1, 4]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });
}
