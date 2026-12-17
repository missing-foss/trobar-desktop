// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A sync's progress: a track counts once it's on the card, bytes are
// reported as they're written, and the card's free space is measured
// again after each track.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'paired_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trobar_desktop/api_client.dart';
import 'package:trobar_desktop/app_prefs.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/main.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_engine.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');
const _mib = 1 << 20;
const _big = 1 << 40; // a card with room for everything

/// [size] bytes, in chunks of 64 KiB, with the length said.
http.StreamedResponse _file(int size) {
  Iterable<List<int>> chunks() sync* {
    for (var at = 0; at < size; at += 1 << 16) {
      yield List.filled(size - at < 1 << 16 ? size - at : 1 << 16, 7);
    }
  }

  return http.StreamedResponse(Stream.fromIterable(chunks()), 200,
      contentLength: size);
}

ApiClient _server(Map<int, int> sizes) =>
    ApiClient(_config, httpClient: MockClient.streaming((req, body) async {
      if (req.url.path.startsWith('/api/device/file/')) {
        return _file(sizes[int.parse(req.url.pathSegments.last)]!);
      }
      return http.StreamedResponse(
          Stream.value(utf8.encode('{"status":"ok"}')), 200);
    }));

void main() {
  late Directory card;
  setUp(() async => card = await pairedCard('trobar-progress-'));
  tearDown(() => card.delete(recursive: true));

  test('a download reports its bytes as they reach the file', () async {
    final seen = <(int, int?)>[];
    final dest = File('${card.path}/x.part');
    final api = _server({5: 2 * _mib + 1000});
    final n = await api.downloadTrack(5, dest, onWritten: (w, s) {
      expect(dest.lengthSync(), greaterThanOrEqualTo(w), reason: 'ahead of the file');
      seen.add((w, s));
    });
    expect(n, 2 * _mib + 1000);
    expect(seen, [(_mib, 2 * _mib + 1000), (2 * _mib, 2 * _mib + 1000), (2 * _mib + 1000, 2 * _mib + 1000)]);
  });

  test('a resumed download reports the whole file, not the rest', () async {
    final dest = File('${card.path}/x.part')..writeAsBytesSync(List.filled(_mib, 7));
    final seen = <(int, int?)>[];
    final api = ApiClient(_config, httpClient: MockClient.streaming((req, body) async {
      expect(req.headers['Range'], 'bytes=$_mib-');
      final rest = _file(_mib ~/ 2);
      return http.StreamedResponse(rest.stream, 206, contentLength: _mib ~/ 2);
    }));
    final n = await api.downloadTrack(5, dest,
        resumeFrom: _mib, onWritten: (w, s) => seen.add((w, s)));
    expect(n, _mib + _mib ~/ 2);
    expect(seen, [(_mib + _mib ~/ 2, _mib + _mib ~/ 2)]);
  });

  test('a track counts once written; bytes and free space follow', () async {
    final sizes = {1: 3 * _mib, 2: _mib ~/ 2};
    var measures = 0;
    final engine = SyncEngine(_server(sizes), card,
        space: (_) async => (free: _big - ++measures, total: _big));
    final seen = <SyncProgress>[];
    final result = await engine.run(
        ChangeSet(toDownload: [
          for (final e in sizes.entries)
            TrackChange(trackId: e.key, relativePath: 'A/0${e.key}.flac', size: e.value)
        ], toDelete: const [], downloaded: const []),
        onProgress: seen.add);
    expect(result.downloadedCount, 2);

    // Track 1 starts with nothing counted, and is counted only at its end.
    expect(seen.first.current, 1);
    expect(seen.first.done, 0);
    expect(seen.first.bytesWritten, 0);
    expect(seen.first.bytesTotal, 3 * _mib + _mib ~/ 2);
    final firstDone = seen.indexWhere((p) => p.done == 1);
    expect(seen.take(firstDone).every((p) => p.current == 1 && p.done == 0), isTrue);
    expect(seen.take(firstDone).map((p) => p.fileWritten), containsAll([_mib, 2 * _mib]));
    expect(seen[firstDone].fileWritten, 3 * _mib);

    // Within a track, bytes only grow.
    for (var i = 1; i < firstDone; i++) {
      expect(seen[i].bytesWritten, greaterThanOrEqualTo(seen[i - 1].bytesWritten));
    }

    // Free space, measured again after each track, rides on what follows.
    expect(seen.take(firstDone).every((p) => p.space == null), isTrue);
    expect(seen[firstDone].space, (free: _big - 2, total: _big));
    final second = seen.firstWhere((p) => p.current == 2);
    expect(second.done, 1);
    expect(second.bytesWritten, 3 * _mib);
    expect(second.space, (free: _big - 2, total: _big));
    expect(seen.last.done, 2);
    expect(seen.last.bytesWritten, 3 * _mib + _mib ~/ 2);
    expect(seen.last.space, (free: _big - 3, total: _big));
  });

  test('a response without a length takes the track\'s known size', () async {
    final engine = SyncEngine(
        ApiClient(_config, httpClient: MockClient.streaming((req, body) async {
          if (req.url.path.startsWith('/api/device/file/')) {
            final r = _file(2 * _mib);
            return http.StreamedResponse(r.stream, 200); // no Content-Length
          }
          return http.StreamedResponse(Stream.value(utf8.encode('{"status":"ok"}')), 200);
        })),
        card,
        space: (_) async => null);
    final seen = <SyncProgress>[];
    await engine.run(
        ChangeSet(toDownload: const [
          TrackChange(trackId: 1, relativePath: 'A/01.flac', size: 2 * _mib),
        ], toDelete: const [], downloaded: const []),
        onProgress: seen.add);
    final within = seen.where((p) => p.fileWritten == _mib);
    expect(within, isNotEmpty);
    expect(within.every((p) => p.fileSize == 2 * _mib), isTrue);
  });

  test('an unknown size leaves the totals unsaid', () async {
    final engine = SyncEngine(_server({1: 1000, 2: 1000}), card,
        space: (_) async => null);
    final seen = <SyncProgress>[];
    await engine.run(
        ChangeSet(toDownload: const [
          TrackChange(trackId: 1, relativePath: 'A/01.flac', size: 1000),
          TrackChange(trackId: 2, relativePath: 'A/02.mp3', transcode: true),
        ], toDelete: const [], downloaded: const []),
        onProgress: seen.add);
    expect(seen.every((p) => p.bytesTotal == null), isTrue);
    // The server said the transcoded file's length, so the track's own is known.
    expect(seen.last.fileSize, 1000);
  });

  testWidgets('the card bar follows the sync, track by track', (tester) async {
    final root = pairedCardSync('trobar_live_space');
    addTearDown(() => root.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await AppPrefs.load(file: File('${root.path}/prefs.json'));
      AppPrefs.instance.orphanPolicy = 'keep';
    });
    final first = File('${root.path}/A/01.flac');
    final hold = Completer<void>();
    final client = MockClient.streaming((req, body) async {
      final path = req.url.path;
      if (path == '/api/device/file/1') return _file(1000);
      if (path == '/api/device/file/2') {
        await hold.future; // track 2 waits, so the screen is caught mid-sync
        return _file(1000);
      }
      final answer = path == '/api/device/info'
          ? {'name': 'Card'}
          : path == '/api/device/changes'
              ? {
                  'to_download': [
                    for (final id in [1, 2]) {'track_id': id, 'relative_path': 'A/0$id.flac', 'size': 1000}
                  ],
                  'to_delete': [],
                  'downloaded': [],
                }
              : {'status': 'ok'};
      return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(answer))), 200);
    });
    // 40 GB free until track 1 is on the card, then 39.
    Future<({int free, int total})?> space(Directory _) async =>
        (free: first.existsSync() ? 39000000000 : 40000000000, total: 64000000000);

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(root: root, config: _config, client: client, space: space),
      ));
    });
    Future<void> until(bool Function() done, String what) async {
      for (var i = 0; i < 500; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        if (done()) return;
      }
      fail('still waiting for $what');
    }

    bool shown(String text) => find.text(text).evaluate().isNotEmpty;
    await until(() => shown('40.0 GB free of 64.0 GB'), 'the card to load');
    await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
    await until(() => shown('Track 2 of 2'), 'track 2 to start');
    expect(find.text('39.0 GB free of 64.0 GB'), findsOneWidget);
    expect(find.text('40.0 GB free of 64.0 GB'), findsNothing);

    hold.complete();
    await until(() => find.byIcon(Icons.sync).evaluate().isNotEmpty, 'the sync to end');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });

  for (final (lang, track, line) in [
    ('en', 'Track 2 of 11', '42 of 115 MB · this sync: 1242 of 3400 MB'),
    ('fr', 'Morceau 2 sur 11', '42 sur 115 Mo · cette synchro : 1242 sur 3400 Mo'),
  ]) {
    testWidgets('the running sync says the track and its megabytes ($lang)', (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: Builder(
                builder: (context) => Column(
                    children: syncProgressLines(
                        context,
                        const SyncProgress(1, 11, 'Alice Ray/Lanterns/02 - Harbour.flac',
                            current: 2,
                            fileWritten: 42000000,
                            fileSize: 115000000,
                            bytesWritten: 1242000000,
                            bytesTotal: 3400000000))))),
      ));
      await tester.pumpAndSettle();
      expect(find.text(track), findsOneWidget);
      expect(find.text('Alice Ray/Lanterns/02 - Harbour.flac'), findsOneWidget);
      expect(find.text(line), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(find.byKey(syncFileBarKey));
      expect(bar.value, closeTo(42 / 115, 1e-9));
    });
  }
}
