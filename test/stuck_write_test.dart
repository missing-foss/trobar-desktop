// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A card pulled out in the middle of a write can leave that write neither
// done nor failed, for good: on a real player the sync then froze on its
// progress, and Stop did nothing. While a write to the card is waited on,
// the card is checked for; once it is gone, the write is given up as failed,
// and the sync ends as for any card pulled out.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:trobar_desktop/api_client.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_engine.dart';

import 'paired_card.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');

/// A write that never finishes and never fails.
class _StuckSink implements IOSink {
  final _never = Completer<void>();
  @override
  void add(List<int> data) {}
  @override
  Future<void> flush() => _never.future;
  @override
  Future<void> close() => _never.future;
  @override
  Future<void> get done => _never.future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A real file's sink whose close takes [delay]: a slow card, still there.
class _SlowSink implements IOSink {
  _SlowSink(this._inner, this.delay);
  final IOSink _inner;
  final Duration delay;
  @override
  void add(List<int> data) => _inner.add(data);
  @override
  Future<void> flush() => _inner.flush();
  @override
  Future<void> close() async {
    await Future<void>.delayed(delay);
    await _inner.close();
  }

  @override
  Future<void> get done => _inner.done;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A target that takes writes and never finishes them: dart:io's own
/// [IOSink] over it behaves as over a card that stopped answering.
class _NeverConsumer implements StreamConsumer<List<int>> {
  @override
  Future<void> addStream(Stream<List<int>> stream) {
    stream.listen((_) {});
    return Completer<void>().future;
  }

  @override
  Future<void> close() => Completer<void>().future;
}

/// Past [ApiClient.flushEvery], so the download flushes before its close.
final _big = List<int>.filled(ApiClient.flushEvery * 2, 7);

http.Client _files(
  Map<int, List<int>> files, {
  void Function(int id)? onFile,
}) => MockClient.streaming((req, _) async {
  if (req.url.path.startsWith('/api/device/file/')) {
    final id = int.parse(req.url.pathSegments.last);
    onFile?.call(id);
    return http.StreamedResponse(Stream.value(files[id]!), 200);
  }
  return http.StreamedResponse(Stream.value('{"status":"ok"}'.codeUnits), 200);
});

ApiClient _api(http.Client client, IOSink Function(File, FileMode) openSink) =>
    ApiClient(
      _config,
      httpClient: client,
      cardCheckEvery: const Duration(milliseconds: 20),
      cardCheckTimeout: const Duration(milliseconds: 100),
      openSink: openSink,
    );

void main() {
  late Directory card;
  setUp(() async => card = await pairedCard('trobar-stuck-'));
  tearDown(() async {
    if (await card.exists()) await card.delete(recursive: true);
  });

  group('a download whose write is stuck', () {
    test('is given up once the card is gone', () async {
      var checks = 0;
      final api = _api(
        _files({
          1: [1, 2, 3],
        }),
        (_, _) => _StuckSink(),
      );
      final download = api.downloadTrack(
        1,
        File(p.join(card.path, 'x.part')),
        cardGone: () async => ++checks >= 3,
      );
      await expectLater(
        download.timeout(const Duration(seconds: 5)),
        throwsA(isA<FileSystemException>()),
      );
      expect(checks, 3);
    });

    test('is given up when the check for the card does not answer', () async {
      final api = _api(
        _files({
          1: [1, 2, 3],
        }),
        (_, _) => _StuckSink(),
      );
      final download = api.downloadTrack(
        1,
        File(p.join(card.path, 'x.part')),
        cardGone: () => Completer<bool>().future,
      );
      await expectLater(
        download.timeout(const Duration(seconds: 5)),
        throwsA(isA<FileSystemException>()),
      );
    });

    test(
      'through a real sink, a stuck flush is given up as a failed write',
      () async {
        final api = _api(
          _files({1: _big}),
          (_, _) => IOSink(_NeverConsumer()),
        );
        final download = api.downloadTrack(
          1,
          File(p.join(card.path, 'x.part')),
          cardGone: () async => true,
        );
        await expectLater(
          download.timeout(const Duration(seconds: 5)),
          throwsA(isA<FileSystemException>()),
        );
      },
    );

    test('a slow write to a card that is there finishes', () async {
      var checks = 0;
      final api = _api(
        _files({
          1: [1, 2, 3],
        }),
        (f, m) =>
            _SlowSink(f.openWrite(mode: m), const Duration(milliseconds: 150)),
      );
      final dest = File(p.join(card.path, 'x.part'));
      final written = await api.downloadTrack(
        1,
        dest,
        cardGone: () async {
          checks++;
          return false;
        },
      );
      expect(written, 3);
      expect(await dest.readAsBytes(), [1, 2, 3]);
      expect(
        checks,
        greaterThan(0),
        reason: 'the card was checked while the write was waited on',
      );
    });
  });

  test(
    'a card pulled out while its write is stuck ends the sync as card lost',
    () async {
      final five = ChangeSet(
        toDownload: [
          for (var i = 1; i <= 5; i++)
            TrackChange(
              trackId: i,
              relativePath: 'Alice Ray/Lanternes/0$i - Song.flac',
              size: 10,
            ),
        ],
        toDelete: const [],
        downloaded: const [],
      );
      final asked = <int>[];
      final api = _api(
        _files(
          {for (var i = 1; i <= 5; i++) i: List.filled(10, i)},
          onFile: (id) {
            asked.add(id);
            if (id == 3) card.deleteSync(recursive: true);
          },
        ),
        (f, m) =>
            f.path.contains('03 - Song') ? _StuckSink() : f.openWrite(mode: m),
      );
      final result = await SyncEngine(
        api,
        card,
        wait: (_) async {},
      ).run(five).timeout(const Duration(seconds: 20));
      expect(result.cardLost, isTrue);
      expect(result.downloadedCount, 2);
      expect(asked, [1, 2, 3]);
    },
  );
  test(
    'a card pulled out while a flush is stuck, through a real sink, ends the sync as card lost',
    () async {
      final five = ChangeSet(
        toDownload: [
          for (var i = 1; i <= 5; i++)
            TrackChange(
              trackId: i,
              relativePath: 'Alice Ray/Lanternes/0$i - Song.flac',
              size: i == 3 ? _big.length : 10,
            ),
        ],
        toDelete: const [],
        downloaded: const [],
      );
      final asked = <int>[];
      final api = _api(
        _files(
          {for (var i = 1; i <= 5; i++) i: i == 3 ? _big : List.filled(10, i)},
          onFile: (id) {
            asked.add(id);
            if (id == 3) card.deleteSync(recursive: true);
          },
        ),
        (f, m) => f.path.contains('03 - Song')
            ? IOSink(_NeverConsumer())
            : f.openWrite(mode: m),
      );
      final result = await SyncEngine(
        api,
        card,
        wait: (_) async {},
      ).run(five).timeout(const Duration(seconds: 20));
      expect(result.cardLost, isTrue);
      expect(result.downloadedCount, 2);
      expect(asked, [1, 2, 3]);
    },
  );
}
