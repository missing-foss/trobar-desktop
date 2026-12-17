// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// Engine-level tests against a fake HTTP layer and a temp-dir "card" —
// covers the sync contract: atomic writes, real-bytes ack, delete + empty-dir
// pruning, the missing-file spot check, and the #11 path-traversal guard.

import 'dart:convert';
import 'dart:io';

import 'paired_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:trobar_desktop/api_client.dart';
import 'package:trobar_desktop/card_store.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_engine.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');

ApiClient _client(Map<int, List<int>> files, List<Map<String, dynamic>> acks,
    {Map<String, List<int>> artistImages = const {}, List<Uri>? imageRequests,
    Map<int, int> statuses = const {}, List<Map<String, dynamic>>? storage,
    void Function(int id)? onFile}) {
  return ApiClient(_config, httpClient: MockClient.streaming((req, body) async {
    if (req.url.path == '/api/device/artist-image') {
      imageRequests?.add(req.url);
      final img = artistImages[req.url.queryParameters['artist']];
      if (img == null) return http.StreamedResponse(const Stream.empty(), 404);
      return http.StreamedResponse(Stream.value(img), 200);
    }
    if (req.url.path.startsWith('/api/device/file/')) {
      final id = int.parse(req.url.pathSegments.last);
      onFile?.call(id);
      if (statuses[id] != null) return http.StreamedResponse(const Stream.empty(), statuses[id]!);
      final content = files[id];
      if (content == null) {
        return http.StreamedResponse(const Stream.empty(), 404);
      }
      return http.StreamedResponse(Stream.value(content), 200);
    }
    if (req.url.path == '/api/device/ack') {
      acks.add(jsonDecode(await utf8.decodeStream(body)) as Map<String, dynamic>);
      return http.StreamedResponse(Stream.value(utf8.encode('{"status":"ok"}')), 200);
    }
    if (req.url.path == '/api/device/storage') {
      storage?.add(jsonDecode(await utf8.decodeStream(body)) as Map<String, dynamic>);
      return http.StreamedResponse(Stream.value(utf8.encode('{"status":"ok"}')), 200);
    }
    return http.StreamedResponse(const Stream.empty(), 404);
  }));
}

/// A server that takes the device-playlists upload and records each body.
ApiClient _playlistServer(List<Map<String, dynamic>> uploads,
    {int status = 200, int unknown = 0}) {
  return ApiClient(_config, httpClient: MockClient((req) async {
    if (req.url.path == '/api/device/playlists') {
      uploads.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response(
          '{"playlists":1,"tracks":1,"matched":1,"unknown":$unknown}', status);
    }
    return http.Response('{"status":"ok"}', 200);
  }));
}

const _empty = ChangeSet(toDownload: [], toDelete: [], downloaded: []);

/// A server that answers the held report with [status] and [matched], and
/// records each body.
ApiClient _heldServer(List<Map<String, dynamic>> bodies, {int status = 200, int matched = 1}) =>
    ApiClient(_config, httpClient: MockClient((req) async {
      if (req.url.path == '/api/device/held') {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response('{"matched": $matched, "paths": []}', status);
      }
      return http.Response('{"status":"ok"}', 200);
    }));

TrackChange _track(int id, String path, {int? size}) =>
    TrackChange(trackId: id, relativePath: path, size: size);

void main() {
  late Directory card;

  setUp(() async {
    card = await pairedCard('trobar-test-');
  });

  tearDown(() async {
    await card.delete(recursive: true);
  });

  test('downloads land under their relative path and ack real bytes', () async {
    final acks = <Map<String, dynamic>>[];
    final engine = SyncEngine(_client({1: List.filled(1234, 7)}, acks), card);

    final result = await engine.run(ChangeSet(
      toDownload: [_track(1, 'Artist/Album/01 - One.flac')],
      toDelete: const [],
      downloaded: const [],
    ));

    expect(result.downloadedCount, 1);
    expect(result.firstError, isNull);
    final f = File(p.join(card.path, 'Artist', 'Album', '01 - One.flac'));
    expect(await f.length(), 1234);
    expect(acks, [
      {'track_id': 1, 'status': 'downloaded', 'bytes_on_device': 1234}
    ]);
    // no stray .part left behind
    expect(
        card
            .listSync(recursive: true)
            .whereType<File>()
            .where((e) => e.path.endsWith('.part')),
        isEmpty);
  });

  test('a server-transcoded (.mp3) track is downloaded like any other',
      () async {
    // Transcoding is server-side now: the server serves the already-converted
    // bytes under an .mp3 path, so the client just downloads them (#15).
    final acks = <Map<String, dynamic>>[];
    final engine = SyncEngine(_client({1: List.filled(42, 3)}, acks), card);

    final result = await engine.run(ChangeSet(
      toDownload: [_track(1, 'A/B/01 - X.mp3')],
      toDelete: const [],
      downloaded: const [],
    ));

    expect(result.downloadedCount, 1);
    expect(await File(p.join(card.path, 'A', 'B', '01 - X.mp3')).length(), 42);
    expect(acks, [
      {'track_id': 1, 'status': 'downloaded', 'bytes_on_device': 42}
    ]);
  });

  test('reports the audio Trobar does not manage as foreign_bytes', () async {
    Future<void> put(String rel, int n) async {
      final f = File(p.join(card.path, rel));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(List.filled(n, 1));
    }

    await put('Hand/Copied/01 - Mine.flac', 500); // copied by hand: counts
    await put('Hand/Copied/02 - Mine.MP3', 70); // any case of extension
    await put('Old/Kept.opus', 30); // kept after leaving the server: counts
    await put('.Trash-1000/files/gone.flac', 300); // hidden folder: not
    await put('Hand/Copied/cover.jpg', 100); // not audio
    await put('.trobar/x.flac', 9); // Trobar's own
    await put('Hand/Copied/._01 - Mine.flac', 4000); // macOS AppleDouble: not
    await put('A/B/01 - Managed.flac', 200); // the server counts it
    final storage = <Map<String, dynamic>>[];
    final engine = SyncEngine(_client({1: List.filled(1234, 7)}, [], storage: storage), card,
        space: (_) async => (free: 10, total: 100));

    await engine.run(ChangeSet(
      toDownload: [_track(1, 'N/M/01 - New.flac')], // written now: the server counts it
      toDelete: const [],
      downloaded: [_track(2, 'A/B/01 - Managed.flac')],
    ));

    expect(storage, [
      {'free_bytes': 10, 'total_bytes': 100, 'foreign_bytes': 600}
    ]);
  });

  test('a card that cannot be read is not measured, and sends no foreign_bytes', () async {
    final gone = Directory(p.join(card.path, 'unplugged'));
    final storage = <Map<String, dynamic>>[];
    final engine = SyncEngine(_client(const {}, [], storage: storage), gone,
        space: (_) async => (free: 10, total: 100));
    expect(await engine.foreignAudioBytes(_empty), isNull);
    await engine.api.reportStorage(freeBytes: 10, totalBytes: 100, foreignBytes: null);
    expect(storage.single.containsKey('foreign_bytes'), isFalse);
  });

  test('a failed download leaves no partial file and keeps syncing', () async {
    final acks = <Map<String, dynamic>>[];
    final engine =
        SyncEngine(_client({2: List.filled(10, 1)}, acks, statuses: {1: 403}), card); // id 1 refused

    final result = await engine.run(ChangeSet(
      toDownload: [
        _track(1, 'A/B/01 - Fails.flac'),
        _track(2, 'A/B/02 - Works.flac'),
      ],
      toDelete: const [],
      downloaded: const [],
    ));

    expect(result.downloadedCount, 1);
    expect(result.firstError, contains('01 - Fails.flac'));
    expect(File(p.join(card.path, 'A', 'B', '01 - Fails.flac.part')).existsSync(),
        isFalse);
    expect(File(p.join(card.path, 'A', 'B', '02 - Works.flac')).existsSync(),
        isTrue);
  });

  test('deletes remove the file, prune empty dirs, and ack removed', () async {
    final f = File(p.join(card.path, 'A', 'B', '01 - Gone.flac'));
    await f.parent.create(recursive: true);
    await f.writeAsBytes([1, 2, 3]);
    final keeper = File(p.join(card.path, 'A', 'C', 'stays.flac'));
    await keeper.parent.create(recursive: true);
    await keeper.writeAsBytes([1]);

    final acks = <Map<String, dynamic>>[];
    final engine = SyncEngine(_client({}, acks), card);
    final result = await engine.run(ChangeSet(
      toDownload: const [],
      toDelete: [_track(9, 'A/B/01 - Gone.flac')],
      downloaded: const [],
    ));

    expect(result.deletedCount, 1);
    expect(f.existsSync(), isFalse);
    expect(f.parent.existsSync(), isFalse); // A/B pruned
    expect(keeper.existsSync(), isTrue); // A survives (A/C not empty)
    expect(acks, [
      {'track_id': 9, 'status': 'removed'}
    ]);
  });

  test('a file the card held at pairing is kept when the server removes its track', () async {
    Future<File> put(String rel) async {
      final f = File(p.joinAll([card.path, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsBytes([1, 2, 3]);
      return f;
    }

    final own = await put('Mine/Alice Ray/phare.flac');
    final trobars = await put('Alice Ray/Lanterns/02 - Harbour.flac');
    await addAtPairing(card, ['Mine/Alice Ray/phare.flac']);
    final acks = <Map<String, dynamic>>[];
    final result = await SyncEngine(_client({}, acks), card).run(ChangeSet(
      toDownload: const [],
      toDelete: [_track(9, 'Mine/Alice Ray/phare.flac'), _track(10, 'Alice Ray/Lanterns/02 - Harbour.flac')],
      downloaded: const [],
    ));
    expect(own.existsSync(), isTrue);
    expect(trobars.existsSync(), isFalse); // the control: Trobar's own file goes
    expect(result.deletedCount, 1);
    // Both leave the device's list on the server; only the file stays.
    expect(acks, [
      {'track_id': 9, 'status': 'removed'},
      {'track_id': 10, 'status': 'removed'},
    ]);
  });

  test('an at-pairing list that cannot be read deletes nothing and acknowledges nothing', () async {
    final own = File(p.joinAll([card.path, 'Mine', 'Alice Ray', 'phare.flac']));
    await own.parent.create(recursive: true);
    await own.writeAsBytes([1, 2, 3]);
    await addAtPairing(card, ['Mine/Alice Ray/phare.flac']);
    // Cut short, as an interrupted write leaves it.
    await atPairingFileFor(card).writeAsString('{"paths": ["Mine/Ali');
    final acks = <Map<String, dynamic>>[];
    final result = await SyncEngine(_client({}, acks), card).run(ChangeSet(
      toDownload: const [],
      toDelete: [_track(9, 'Mine/Alice Ray/phare.flac')],
      downloaded: const [],
    ));
    expect(own.existsSync(), isTrue);
    expect(result.deletedCount, 0);
    expect(acks, isEmpty); // the server asks again next sync
  });

  test('findMissing flags exactly the absent downloaded tracks', () async {
    final present = File(p.join(card.path, 'A', 'B', '01 - Here.flac'));
    await present.parent.create(recursive: true);
    await present.writeAsBytes([1]);

    final engine = SyncEngine(_client({}, []), card);
    final missing = await engine.findMissing(ChangeSet(
      toDownload: const [],
      toDelete: const [],
      downloaded: [
        _track(1, 'A/B/01 - Here.flac'),
        _track(2, 'A/B/02 - Lost.flac'),
      ],
    ));

    expect(missing.map((t) => t.trackId), [2]);
  });

  test('findOrphans flags unmanaged files, spares .trobar and expected ones',
      () async {
    for (final rel in [
      'A/B/01 - Kept.mp3', // expected (downloaded)
      'A/B/01 - Kept.flac', // old-extension leftover after a format change
      'C/random-note.txt', // user's own file
      '.trobar/device.json', // pairing config — never an orphan
    ]) {
      final f = File(p.joinAll([card.path, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsBytes([1]);
    }

    final engine = SyncEngine(_client({}, []), card);
    final orphans = await engine.findOrphans(ChangeSet(
      toDownload: const [],
      toDelete: const [],
      downloaded: [_track(1, 'A/B/01 - Kept.mp3')],
    ));

    expect(orphans, ['A/B/01 - Kept.flac', 'C/random-note.txt']);

    // Both deleted and counted; one already gone isn't counted again.
    expect(await engine.deleteOrphans([...orphans, 'C/never-there.txt']), 2);
    expect(await engine.deleteOrphans(orphans), 0);
    expect(File(p.join(card.path, 'A', 'B', '01 - Kept.mp3')).existsSync(),
        isTrue);
    expect(File(p.join(card.path, 'A', 'B', '01 - Kept.flac')).existsSync(),
        isFalse);
    expect(Directory(p.join(card.path, 'C')).existsSync(), isFalse); // pruned
    expect(File(p.join(card.path, '.trobar', 'device.json')).existsSync(),
        isTrue);
  });

  test(
      'collectManifestPaths lists only audio files, spares playlists, '
      'artist.jpg, .trobar and other non-audio files (#85)', () async {
    for (final rel in [
      'A/B/01 - One.flac',
      'A/B/02 - Two.mp3',
      'A/B/03 - Three.m4a',
      'A/B/04 - Four.aiff',
      'A/B/05 - Five.AIF', // extensions are matched case-insensitively
      'A/B/06 - Six.alac', // not a real extension: ALAC lives in .m4a
      'A/artist.jpg',
      'Road Trip.m3u8', // a playlist Trobar itself wrote — not audio
      'C/random-note.txt', // the user's own unrelated file
      '.trobar/device.json',
      '.trobar/provenance.json',
    ]) {
      final f = File(p.joinAll([card.path, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsBytes([1]);
    }

    final engine = SyncEngine(_client({}, []), card);
    final held = await engine.collectManifestPaths();

    expect(held, [
      'A/B/01 - One.flac',
      'A/B/02 - Two.mp3',
      'A/B/03 - Three.m4a',
      'A/B/04 - Four.aiff',
      'A/B/05 - Five.AIF',
    ]);
  });

  test('readManifestTags sends the tags it can read, at the card path, and skips the rest', () async {
    Future<void> put(String rel, List<int> bytes) async {
      final f = File(p.joinAll([card.path, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes);
    }

    await put('Mine/Alice/phare.flac', File('test/fixtures/tags/tone.flac').readAsBytesSync());
    await put('Mine/Alice/phare.opus', File('test/fixtures/tags/tone.opus').readAsBytesSync());
    await put('Mine/untagged.flac', File('test/fixtures/tags/untagged.flac').readAsBytesSync());
    await put('Mine/broken.mp3', [1, 2, 3]);
    final engine = SyncEngine(_client({}, []), card);
    final tagged = await engine.readManifestTags(
        ['Mine/Alice/phare.flac', 'Mine/untagged.flac', 'Mine/broken.mp3', 'Mine/Alice/phare.opus', 'Mine/gone.ogg']);
    expect(tagged.map((e) => e['path']), ['Mine/Alice/phare.flac', 'Mine/Alice/phare.opus']);
    expect(tagged.first, {
      'path': 'Mine/Alice/phare.flac', 'artist': 'Alice Ray', 'album': 'Lanternes d’été', 'title': 'Phare',
      'duration': 3.5,
    });
  });

  group('a card that stops answering', () {
    final five = ChangeSet(
        toDownload: [for (var i = 1; i <= 5; i++) _track(i, 'Alice Ray/Lanternes/0$i - Song.flac')],
        toDelete: const [],
        downloaded: const []);
    final files = {for (var i = 1; i <= 5; i++) i: List.filled(10, i)};

    test('pulled out at the third download: two copied, the rest not tried, nothing else run', () async {
      final acks = <Map<String, dynamic>>[];
      final asked = <int>[];
      final storage = <Map<String, dynamic>>[];
      final api = _client(files, acks, storage: storage, onFile: (id) {
        asked.add(id);
        if (id == 3) card.deleteSync(recursive: true);
      });
      final result = await SyncEngine(api, card, wait: (_) async {}).run(five);
      expect(result.cardLost, isTrue);
      expect(result.downloadedCount, 2);
      expect(result.queued, 5);
      expect(result.firstError, isNull);
      expect(asked, [1, 2, 3]);
      expect([for (final a in acks) a['track_id']], [1, 2]);
      expect(storage, isEmpty);
      await card.create(); // for tearDown
    });

    test('a file that cannot be written on a card still there is an error, and the rest go on', () async {
      final acks = <Map<String, dynamic>>[];
      // A folder where track 2's file would go: its rename fails.
      await Directory(p.join(card.path, 'Alice Ray', 'Lanternes', '02 - Song.flac')).create(recursive: true);
      final result = await SyncEngine(_client(files, acks), card, wait: (_) async {}).run(five);
      expect(result.cardLost, isFalse);
      expect(result.firstError, contains('02 - Song.flac'));
      expect([for (final a in acks) a['track_id']], [1, 3, 4, 5]);
    });

    test('a download reaches the card before the server is told', () async {
      final events = <String>[];
      final api = ApiClient(_config, httpClient: MockClient.streaming((req, body) async {
        if (req.url.path.startsWith('/api/device/file/')) {
          return http.StreamedResponse(Stream.value([1, 2, 3]), 200);
        }
        if (req.url.path == '/api/device/ack') {
          final a = jsonDecode(await utf8.decodeStream(body)) as Map<String, dynamic>;
          events.add('ack ${a['track_id']}');
        }
        return http.StreamedResponse(Stream.value(utf8.encode('{"status":"ok"}')), 200);
      }));
      await SyncEngine(api, card, wait: (_) async {}, flushFile: (f) async {
        events.add('flush ${p.basename(f.path)} ${await f.length()}');
      }).run(ChangeSet(toDownload: [_track(1, 'A/B/01 - X.flac'), _track(2, 'A/B/02 - Y.flac')],
          toDelete: const [], downloaded: const []));
      expect(events, ['flush 01 - X.flac 3', 'ack 1', 'flush 02 - Y.flac 3', 'ack 2']);
    });

    test('flushFileToCard leaves the file as it was', () async {
      final f = File(p.join(card.path, 'x.flac'))..writeAsBytesSync([1, 2, 3]);
      await flushFileToCard(f);
      expect(f.readAsBytesSync(), [1, 2, 3]);
    });
  });

  group('reportHeld', () {
    Future<File> put(String rel, List<int> bytes) async {
      final f = File(p.joinAll([card.path, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes);
      return f;
    }

    final flac = File('test/fixtures/tags/tone.flac').readAsBytesSync();
    final wanted = ChangeSet(
        toDownload: [_track(1, 'Alice Ray/Lanternes/01 - Phare.flac')],
        toDelete: const [],
        downloaded: [_track(2, 'Bob Fenn/Lune/01 - Here.flac')]);

    test('sends the audio Trobar did not put there, with the tags it can read', () async {
      await put('Mine/phare.flac', flac);
      await put('Mine/broken.mp3', [1, 2, 3]);
      await put('Mine/notes.txt', [1]);
      await put('.Trash-1000/files/old.flac', flac);
      await put('Bob Fenn/Lune/01 - Here.flac', [1]); // Trobar's own
      final bodies = <Map<String, dynamic>>[];
      expect(await SyncEngine(_heldServer(bodies), card).reportHeld(wanted), isTrue);
      expect(bodies.single['paths'], ['Mine/broken.mp3', 'Mine/phare.flac']);
      expect(bodies.single['tagged'], [
        {'path': 'Mine/phare.flac', 'artist': 'Alice Ray', 'album': 'Lanternes d’été', 'title': 'Phare',
          'duration': 3.5}
      ]);
    });

    test('asks nothing with nothing to download or nothing of the person\'s', () async {
      final bodies = <Map<String, dynamic>>[];
      await put('Bob Fenn/Lune/01 - Here.flac', [1]);
      expect(await SyncEngine(_heldServer(bodies), card).reportHeld(wanted), isFalse); // only Trobar's file
      await put('Mine/phare.flac', flac);
      expect(await SyncEngine(_heldServer(bodies), card).reportHeld(
          ChangeSet(toDownload: const [], toDelete: const [], downloaded: wanted.downloaded)), isFalse);
      expect(bodies, isEmpty);
    });

    test('no match, an older server or a failing one: nothing to fetch again', () async {
      await put('Mine/phare.flac', flac);
      for (final (status, matched) in [(200, 0), (404, 1), (500, 1)]) {
        final bodies = <Map<String, dynamic>>[];
        expect(await SyncEngine(_heldServer(bodies, status: status, matched: matched), card).reportHeld(wanted),
            isFalse, reason: '$status');
        expect(bodies, hasLength(1));
      }
    });

    test("a file at a path this sync downloads is never sent as the person's own", () async {
      // Trobar's own download whose ack never reached the server: taken for
      // the person's, it would be theirs and never deleted by a sync.
      await put('Alice Ray/Lanternes/01 - Phare.flac', flac);
      await put('Mine/phare.flac', flac);
      final bodies = <Map<String, dynamic>>[];
      await SyncEngine(_heldServer(bodies), card).reportHeld(wanted);
      expect(bodies.single['paths'], ['Mine/phare.flac']);
      expect([for (final t in bodies.single['tagged'] as List) (t as Map)['path']], ['Mine/phare.flac']);
    });

    test('the tag cache keeps only the files of the last call', () async {
      await put('Mine/a.flac', flac);
      await put('Mine/b.flac', flac);
      final engine = SyncEngine(_heldServer([]), card);
      await engine.readManifestTags(['Mine/a.flac', 'Mine/b.flac']);
      expect((await readTagCache(card)).keys, unorderedEquals(['Mine/a.flac', 'Mine/b.flac']));
      await engine.readManifestTags(['Mine/a.flac']);
      expect((await readTagCache(card)).keys, ['Mine/a.flac']);
    });

    test('tags are read again only when a file changes', () async {
      final f = await put('Mine/phare.flac', flac);
      final engine = SyncEngine(_heldServer([]), card);
      expect((await engine.readManifestTags(['Mine/phare.flac'])).single['title'], 'Phare');
      // Same size and time, other bytes: the cache answers.
      final when = f.lastModifiedSync();
      f.writeAsBytesSync(List.filled(flac.length, 0));
      f.setLastModifiedSync(when);
      expect((await engine.readManifestTags(['Mine/phare.flac'])).single['title'], 'Phare');
      // Another size: read again, and these bytes have no tags.
      f.writeAsBytesSync(List.filled(100, 0));
      expect(await engine.readManifestTags(['Mine/phare.flac']), isEmpty);
      // A cache that can't be read only means reading.
      await put('Mine/phare.flac', flac);
      await tagCacheFileFor(card).writeAsString('{"files": ');
      expect((await engine.readManifestTags(['Mine/phare.flac'])).single['title'], 'Phare');
    });
  });

  test('every card walk leaves out what the system keeps there, the same way', () async {
    const music = [
      'Hand/01 - Mine.flac', // the person's
      // Trobar writes an artist with a leading dot to a dot folder.
      '.38 Special/Wild-Eyed Southern Boys/01 - Hold On Loosely.flac',
      'Hand/.Hidden Track.flac', // a name of the person's own
    ];
    for (final rel in [
      ...music,
      '.Trash-1000/files/old.flac', // a desktop's trash on the card
      '.Trash/old.flac',
      'Hand/._01 - Mine.flac', // the file macOS writes beside each copy
      'Hand/.DS_Store',
      '.Spotlight-V100/Store-V2/x.flac',
      '.fseventsd/x.flac',
      '.trobar/x.flac',
    ]) {
      final f = File(p.joinAll([card.path, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsBytes([1, 2, 3]);
    }
    final sorted = [...music]..sort();
    final engine = SyncEngine(_client({}, []), card);
    expect(await engine.findOrphans(_empty), sorted);
    expect(await engine.collectManifestPaths(), sorted);
    expect(await engine.foreignAudioPaths(_empty), sorted);
    expect(await engine.foreignAudioBytes(_empty), 9);
  });

  test('collectManifestPaths on a blank card returns an empty list',
      () async {
    final engine = SyncEngine(_client({}, []), card);
    expect(await engine.collectManifestPaths(), isEmpty);
  });

  test('a playlist already on the card as it is is not counted as written',
      () async {
    final engine = SyncEngine(_client({}, []), card);
    const marker = SyncEngine.m3uMarker;
    ChangeSet withPlaylist(String content) => ChangeSet(
          toDownload: const [],
          toDelete: const [],
          downloaded: const [],
          playlists: [
            PlaylistFile(name: 'Road Trip', filename: 'Road Trip.m3u8', content: content),
          ],
        );
    const first = '#EXTM3U\n$marker\n#PLAYLIST:Road Trip\nArt/Al/01 - One.mp3\n';
    expect((await engine.run(withPlaylist(first))).playlistCount, 1);
    final file = File(p.join(card.path, 'Road Trip.m3u8'));
    final before = file.lastModifiedSync();
    await Future<void>.delayed(const Duration(milliseconds: 1100));

    expect((await engine.run(withPlaylist(first))).playlistCount, 0,
        reason: 'unchanged: nothing written, nothing counted');
    expect(file.lastModifiedSync(), before);

    const second = '$first' 'Art/Al/02 - Two.mp3\n';
    expect((await engine.run(withPlaylist(second))).playlistCount, 1);
    expect(file.readAsStringSync(), second);
  });

  test('playlists: writes, updates, stale-deletes managed, spares foreign',
      () async {
    final acks = <Map<String, dynamic>>[];
    final engine = SyncEngine(_client({}, acks), card);
    const marker = SyncEngine.m3uMarker;

    // a stale Trobar playlist and a user-made playlist already on the card
    await File(p.join(card.path, 'Old Mix.m3u8'))
        .writeAsString('#EXTM3U\n$marker\nA/B/x.mp3\n');
    await File(p.join(card.path, 'My Own.m3u8'))
        .writeAsString('#EXTM3U\nA/B/y.mp3\n');

    const pl = PlaylistFile(
        name: 'Road Trip',
        filename: 'Road Trip.m3u8',
        content: '#EXTM3U\n$marker\n#PLAYLIST:Road Trip\nArt/Al/01 - One.mp3\n');
    final result = await engine.run(ChangeSet(
      toDownload: const [],
      toDelete: const [],
      downloaded: const [],
      playlists: const [pl],
    ));

    expect(result.playlistCount, 1);
    expect(await File(p.join(card.path, 'Road Trip.m3u8')).readAsString(),
        pl.content);
    expect(File(p.join(card.path, 'Old Mix.m3u8')).existsSync(), isFalse);
    expect(File(p.join(card.path, 'My Own.m3u8')).existsSync(), isTrue);

    // Neither the managed playlist nor the user's own (uploaded as theirs,
    // #24) is an orphan; a foreign file that isn't a playlist still is.
    await File(p.join(card.path, 'notes.txt')).writeAsString('x');
    final orphans = await engine.findOrphans(ChangeSet(
        toDownload: const [],
        toDelete: const [],
        downloaded: const [],
        playlists: const [pl]));
    expect(orphans, ['notes.txt']);
  });

  test("the user's own playlists are never orphans, at the root or deeper (#24)",
      () async {
    final own = {
      'Mine.m3u8': '#EXTM3U\nA/B/01 - One.mp3\n',
      'Sub/Dir/Walk.m3u': 'A/B/02 - Two.mp3\n',
    };
    for (final e in own.entries) {
      final f = File(p.joinAll([card.path, ...e.key.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsString(e.value);
    }
    // A Trobar playlist the server no longer sends is a leftover.
    final stale = File(p.join(card.path, 'Old Mix.m3u8'));
    await stale.writeAsString('#EXTM3U\n${SyncEngine.m3uMarker}\n#PLAYLIST:Old Mix\n');
    final engine = SyncEngine(_client({}, []), card);

    final orphans = await engine.findOrphans(_empty);

    expect(orphans, ['Old Mix.m3u8']);
    await engine.deleteOrphans(orphans);
    for (final rel in own.keys) {
      expect(File(p.joinAll([card.path, ...rel.split('/')])).existsSync(), isTrue,
          reason: rel);
    }
  });

  test('a playlist that cannot be read is not offered for deletion', () async {
    await File(p.join(card.path, 'Locked.m3u8')).writeAsString('x');
    final engine = SyncEngine(_client({}, []), card,
        readFile: (f) async => throw FileSystemException('denied', f.path));
    expect(await engine.findOrphans(_empty), isEmpty);
  });

  group('path-traversal guard (#11): server paths only write inside the root',
      () {
    // A file just OUTSIDE the card root; a crafted "../…" or absolute server
    // path resolves to it. Each test asserts it's never touched.
    File victimFile(String suffix) =>
        File(p.join(card.parent.path,
            'trobar-victim-${DateTime.now().microsecondsSinceEpoch}-$suffix'));

    test('a ".." download target is rejected; siblings still sync', () async {
      final victim = victimFile('dl.txt');
      await victim.writeAsString('original');
      addTearDown(() { if (victim.existsSync()) victim.deleteSync(); });

      final acks = <Map<String, dynamic>>[];
      final engine = SyncEngine(
          _client({1: utf8.encode('EVIL'), 2: List.filled(5, 1)}, acks), card);
      final result = await engine.run(ChangeSet(
        toDownload: [
          _track(1, '../${p.basename(victim.path)}'),
          _track(2, 'A/B/ok.flac'),
        ],
        toDelete: const [],
        downloaded: const [],
      ));

      expect(victim.readAsStringSync(), 'original'); // never overwritten
      expect(result.downloadedCount, 1); // only the in-root track
      expect(result.firstError, isNotNull); // surfaced
      expect(File(p.join(card.path, 'A', 'B', 'ok.flac')).existsSync(), isTrue);
    });

    test('an absolute download target is rejected', () async {
      final victim = victimFile('abs.txt');
      addTearDown(() { if (victim.existsSync()) victim.deleteSync(); });

      final engine = SyncEngine(_client({1: utf8.encode('EVIL')}, []), card);
      final result = await engine.run(ChangeSet(
        toDownload: [_track(1, victim.path)], // absolute path
        toDelete: const [],
        downloaded: const [],
      ));

      expect(victim.existsSync(), isFalse); // never created
      expect(result.downloadedCount, 0);
      expect(result.firstError, isNotNull);
    });

    test('a ".." playlist filename is skipped; good playlists still write',
        () async {
      final victim = victimFile('pl.m3u8');
      addTearDown(() { if (victim.existsSync()) victim.deleteSync(); });

      final engine = SyncEngine(_client({}, []), card);
      final good = const PlaylistFile(
          name: 'Good', filename: 'Good.m3u8', content: '#EXTM3U\n');
      final evil = PlaylistFile(
          name: 'Evil',
          filename: '../${p.basename(victim.path)}',
          content: 'EVIL');
      final result = await engine.run(ChangeSet(
        toDownload: const [],
        toDelete: const [],
        downloaded: const [],
        playlists: [evil, good],
      ));

      expect(victim.existsSync(), isFalse); // not written outside root
      expect(File(p.join(card.path, 'Good.m3u8')).existsSync(), isTrue);
      expect(result.playlistCount, 1); // only the safe one counted
    });

    test('a ".." delete target cannot remove a file outside the root',
        () async {
      final victim = victimFile('del.txt');
      await victim.writeAsString('keep me');
      addTearDown(() { if (victim.existsSync()) victim.deleteSync(); });

      final engine = SyncEngine(_client({}, []), card);
      final result = await engine.run(ChangeSet(
        toDownload: const [],
        toDelete: [_track(9, '../${p.basename(victim.path)}')],
        downloaded: const [],
      ));

      expect(victim.existsSync(), isTrue); // untouched
      expect(result.deletedCount, 0);
      expect(result.firstError, isNotNull);
    });

    test('a plain in-root path is unaffected by the guard', () async {
      final acks = <Map<String, dynamic>>[];
      final engine = SyncEngine(_client({1: List.filled(3, 9)}, acks), card);
      final result = await engine.run(ChangeSet(
        toDownload: [_track(1, 'Artist/Album/01 - Fine.flac')],
        toDelete: const [],
        downloaded: const [],
      ));
      expect(result.downloadedCount, 1);
      expect(result.firstError, isNull);
      expect(
          File(p.join(card.path, 'Artist', 'Album', '01 - Fine.flac'))
              .existsSync(),
          isTrue);
    });
  });

  test('artist images: honours device setting, size param, never overwrites',
      () async {
    for (final rel in ['Beck/Al/01 - x.mp3', 'Muse/Al/01 - y.mp3']) {
      final f = File(p.joinAll([card.path, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsBytes([1]);
    }
    // Muse already has a hand-placed picture
    await File(p.join(card.path, 'Muse', 'artist.jpg')).writeAsBytes([9, 9]);

    final requests = <Uri>[];
    final engine = SyncEngine(
        _client({}, [],
            artistImages: {'Beck': [7, 7, 7]}, imageRequests: requests),
        card,
        artistImages: 'small');
    await engine.run(const ChangeSet(
        toDownload: [], toDelete: [], downloaded: []));

    expect(await File(p.join(card.path, 'Beck', 'artist.jpg')).readAsBytes(),
        [7, 7, 7]);
    // hand-placed picture untouched, and no request was made for it
    expect(await File(p.join(card.path, 'Muse', 'artist.jpg')).readAsBytes(),
        [9, 9]);
    expect(requests.map((u) => u.queryParameters['artist']), ['Beck']);
    expect(requests.first.queryParameters['size'], 'small');

    // off (null) = no requests at all
    final requests2 = <Uri>[];
    await File(p.join(card.path, 'Beck', 'artist.jpg')).delete();
    final engineOff = SyncEngine(
        _client({}, [], imageRequests: requests2), card);
    await engineOff.run(const ChangeSet(
        toDownload: [], toDelete: [], downloaded: []));
    expect(requests2, isEmpty);
    expect(File(p.join(card.path, 'Beck', 'artist.jpg')).existsSync(), isFalse);
  });

  test('a failed playlist write reports the actual error', () async {
    // A directory where the playlist file should go makes the write fail.
    await Directory(p.join(card.path, 'Road Trip.m3u8')).create();
    const pl = PlaylistFile(
        name: 'Road Trip', filename: 'Road Trip.m3u8', content: '#EXTM3U\n');
    final result = await SyncEngine(_playlistServer([]), card).run(const ChangeSet(
        toDownload: [], toDelete: [], downloaded: [], playlists: [pl]));
    expect(result.firstError, startsWith('playlists: '));
    expect(result.firstError, isNot(contains(r'$e')));
    expect(result.firstError, contains('Road Trip.m3u8'));
  });

  group('playlists made on the device', () {
    const marker = SyncEngine.m3uMarker;
    Future<void> put(String rel, String text) async {
      final f = File(p.join(card.path, rel));
      await f.parent.create(recursive: true);
      await f.writeAsString(text);
    }

    test('are collected anywhere on the card, Trobar\'s own and .trobar/ left out',
        () async {
      await put('Road Trip.m3u8', '#EXTM3U\n#EXTINF:20,A - T\nA/B/01 - T.flac\n\n');
      await put('Playlists/Gym.m3u', 'A/B/02 - U.mp3\r\n../A/B/03 - V.mp3\r\n');
      await put('Mix.m3u8', '#EXTM3U\n$marker\n#PLAYLIST:Mix\nA/B/x.mp3\n');
      await put('.trobar/cache.m3u', 'A/B/x.mp3\n');
      await put('Later.m3u', '#EXTM3U\n#PLAYLIST:x\n$marker\nA/B/y.mp3\n');
      await put('notes.txt', 'A/B/z.mp3\n');
      final found = await SyncEngine(_playlistServer([]), card).collectUserPlaylists();
      expect({for (final pl in found) pl.path: pl.entries}, {
        'Later.m3u': ['A/B/y.mp3'], // the marker counts on line 2 only
        'Playlists/Gym.m3u': ['A/B/02 - U.mp3', '../A/B/03 - V.mp3'],
        'Road Trip.m3u8': ['A/B/01 - T.flac'],
      });
    });

    test('dot-files and hidden folders are left out (macOS ._ files)', () async {
      await put('Playlists/Gym.m3u', 'A/B/01 - T.flac\n');
      // An AppleDouble header: binary, then whatever the resource fork held.
      await File(p.join(card.path, 'Playlists', '._Gym.m3u'))
          .writeAsBytes([0, 5, 22, 7, 0, 2, 0, 0, ...utf8.encode('Mac OS X        \nA/B/x\nC/D/y\n')]);
      await put('.Trashes/501/Old.m3u', 'A/B/z.flac\n');
      final found = await SyncEngine(_playlistServer([]), card).collectUserPlaylists();
      expect(found.map((pl) => pl.path), ['Playlists/Gym.m3u']);
    });

    test('an unreadable playlist file means nothing is sent this sync', () async {
      await put('Road Trip.m3u8', 'A/B/01 - T.flac\n');
      await put('Locked.m3u', 'A/B/02 - U.flac\n');
      // Fails for root too (CI runs as root, which reads a mode-000 file).
      Future<List<int>> reader(File f) => p.basename(f.path) == 'Locked.m3u'
          ? throw FileSystemException('Permission denied', f.path)
          : f.readAsBytes();
      final uploads = <Map<String, dynamic>>[];
      final result = await SyncEngine(_playlistServer(uploads), card, readFile: reader).run(_empty);
      expect(uploads, isEmpty, reason: 'a partial set would delete Locked on the server');
      expect(result.devicePlaylistCount, 0);
      expect(result.firstError, contains('Locked.m3u'));
    });

    test('a BOM is ignored and a Latin-1 file is read as Latin-1', () async {
      await put('bom.m3u8', '\uFEFF#EXTM3U\n$marker\nA/B/x.mp3\n');
      await put('bare.m3u', '\uFEFFA/B/01 - T.flac\n');
      await File(p.join(card.path, 'old.m3u'))
          .writeAsBytes(latin1.encode('Bj\u00f6rk/Homogenic/01 - Hunter.mp3\n'));
      final found = await SyncEngine(_playlistServer([]), card).collectUserPlaylists();
      expect({for (final pl in found) pl.path: pl.entries}, {
        'bare.m3u': ['A/B/01 - T.flac'], // no BOM left on the first entry
        'old.m3u': ['Bj\u00f6rk/Homogenic/01 - Hunter.mp3'],
      });
    });

    test('every sync uploads them, the whole set', () async {
      await put('Road Trip.m3u8', 'A/B/01 - T.flac\n');
      final uploads = <Map<String, dynamic>>[];
      final result = await SyncEngine(_playlistServer(uploads), card).run(_empty);
      expect(result.devicePlaylistCount, 1);
      expect(result.firstError, isNull);
      expect(uploads, [
        {'playlists': [{'path': 'Road Trip.m3u8', 'entries': ['A/B/01 - T.flac']}]}
      ]);
      // An empty card still uploads: that is how a deleted playlist is removed.
      await File(p.join(card.path, 'Road Trip.m3u8')).delete();
      await SyncEngine(_playlistServer(uploads), card).run(_empty);
      expect(uploads.last, {'playlists': []});
    });

    test('what the server could not match is kept for the summary', () async {
      await put('Road Trip.m3u8', 'A/B/01 - T.flac\nNobody/None/01 - X.mp3\n');
      final result = await SyncEngine(_playlistServer([], unknown: 1), card).run(_empty);
      expect(result.devicePlaylistCount, 1);
      expect(result.deviceUnknownEntries, 1);
    });

    test('a server without the endpoint (404) is not an error', () async {
      await put('Road Trip.m3u8', 'A/B/01 - T.flac\n');
      final result = await SyncEngine(_playlistServer([], status: 404), card).run(_empty);
      expect(result.devicePlaylistCount, 0);
      expect(result.firstError, isNull);
    });

    test('another failure is reported without failing the sync', () async {
      final result = await SyncEngine(_playlistServer([], status: 500), card).run(_empty);
      expect(result.firstError, contains('device playlists'));
      expect(result.firstError, contains('500'));
    });

    test('a person\'s playlist is never overwritten by a Trobar one of the same name',
        () async {
      await put('Road Trip.m3u8', '#EXTM3U\nmine/a.mp3\n');
      const pl = PlaylistFile(
          name: 'Road Trip',
          filename: 'Road Trip.m3u8',
          content: '#EXTM3U\n$marker\n#PLAYLIST:Road Trip\nArt/Al/01 - One.mp3\n');
      await SyncEngine(_playlistServer([]), card).run(const ChangeSet(
          toDownload: [], toDelete: [], downloaded: [], playlists: [pl]));
      expect(await File(p.join(card.path, 'Road Trip.m3u8')).readAsString(),
          '#EXTM3U\nmine/a.mp3\n');
    });
  });

  group('tracks no longer on the server', () {
    Future<void> put(String rel) async {
      final f = File(p.join(card.path, rel));
      await f.parent.create(recursive: true);
      await f.writeAsBytes([1, 2, 3]);
    }

    test('the changes name them, and a server without the list gives none', () {
      final withGone = ChangeSet.fromJson({
        'to_download': [], 'to_delete': [], 'downloaded': [],
        'gone': [{'track_id': 5, 'relative_path': 'A/1.flac'}],
      });
      expect(withGone.gone.map((t) => (t.trackId, t.relativePath)), [(5, 'A/1.flac')]);
      expect(ChangeSet.fromJson({'to_download': [], 'to_delete': [], 'downloaded': []}).gone, isEmpty);
    });

    test('one missing from the card is never asked for again', () async {
      final engine = SyncEngine(_client({}, []), card);
      final missing = await engine.findMissing(ChangeSet(
          toDownload: const [], toDelete: const [],
          downloaded: [_track(5, 'A/1.flac'), _track(6, 'A/2.flac')],
          gone: [_track(5, 'A/1.flac')]));
      expect(missing.map((t) => t.trackId), [6]);
    });

    test('split by whether the card holds a copy, a 404 among those without', () async {
      await put('A/1.flac');
      final engine = SyncEngine(_client({}, []), card);
      final split = await engine.splitGone(
          ChangeSet(toDownload: const [], toDelete: const [], downloaded: const [],
              gone: [_track(5, 'A/1.flac'), _track(6, 'A/2.flac'), _track(7, '../escape.flac')]),
          [_track(6, 'A/2.flac'), _track(8, 'B/3.flac')]);
      expect(split.held.map((t) => t.trackId), [5]);
      expect(split.noCopy.map((t) => t.trackId), [6, 8]); // one list only; a crafted path in neither
    });

    test('Delete removes the copies and their empty folders, and names what went', () async {
      await put('A/B/1.flac');
      final engine = SyncEngine(_client({}, []), card);
      final done = await engine.deleteGoneCopies([_track(5, 'A/B/1.flac'), _track(6, 'A/B/2.flac')]);
      expect(done.map((t) => t.trackId), [5, 6]); // deleted, or already not there
      expect(Directory(p.join(card.path, 'A')).existsSync(), isFalse);
    });

    test('a copy kept on the card is never a stray file', () async {
      await put('A/1.flac');
      await put('A/2.flac');
      await addKept(card, ['A/1.flac']);
      final engine = SyncEngine(_client({}, []), card);
      expect(await engine.findOrphans(_empty), ['A/2.flac']);
    });

    test('the kept list adds up, and an unreadable one is empty', () async {
      await addKept(card, ['B/2.flac']);
      await addKept(card, ['A/1.flac', 'B/2.flac']);
      expect(await readKept(card), {'A/1.flac', 'B/2.flac'});
      await keptFileFor(card).writeAsString('not json');
      expect(await readKept(card), isNull); // unknown, not "nothing kept"
      await addKept(card, ['C/3.flac']);
      expect(await readKept(card), {'C/3.flac'});
      expect(File('${keptFileFor(card).path}.unreadable').readAsStringSync(), 'not json');
    });

    test('an unreadable kept list asks about no stray at all', () async {
      await put('A/1.flac');
      final engine = SyncEngine(_client({}, []), card);
      expect(await engine.findOrphans(_empty), ['A/1.flac']); // the control
      await keptFileFor(card).parent.create(recursive: true);
      await keptFileFor(card).writeAsString('not json');
      expect(await engine.findOrphans(_empty), isEmpty);
    });

    test('what was on the card at pairing is never a stray file, but still goes in the manifest',
        () async {
      await put('Mine/1.flac');
      await put('Mine/cover.jpg');
      final engine = SyncEngine(_client({}, []), card);
      expect(await engine.findOrphans(_empty), ['Mine/1.flac', 'Mine/cover.jpg']); // the control
      await engine.recordAtPairing();
      await put('Later/2.flac'); // arrived after pairing: a stray like any other
      expect(await readAtPairing(card), {'Mine/1.flac', 'Mine/cover.jpg'});
      expect(await engine.findOrphans(_empty), ['Later/2.flac']);
      expect(await engine.collectManifestPaths(), ['Later/2.flac', 'Mine/1.flac']);
    });

    test('an unreadable at-pairing list asks about no stray at all', () async {
      await put('A/1.flac');
      await atPairingFileFor(card).parent.create(recursive: true);
      await atPairingFileFor(card).writeAsString('not json');
      final engine = SyncEngine(_client({}, []), card);
      expect(await readAtPairing(card), isNull);
      expect(await engine.findOrphans(_empty), isEmpty);
      expect(await engine.collectManifestPaths(), ['A/1.flac']); // the manifest still sees it
    });

    test('sizeOf adds up the files that are there', () async {
      await put('A/1.flac');
      await File(p.join(card.path, 'A/1.flac')).writeAsBytes(List.filled(300, 0));
      await File(p.join(card.path, 'A/2.txt')).writeAsBytes(List.filled(45, 0));
      final engine = SyncEngine(_client({}, []), card);
      expect(await engine.sizeOf(['A/1.flac', 'A/2.txt', 'A/missing.flac']), 345);
    });

    test('a card that is not there deletes nothing and reports nothing gone', () async {
      final unplugged = Directory(p.join(card.path, 'unplugged-card'));
      expect(unplugged.existsSync(), isFalse); // control
      final engine = SyncEngine(_client({}, []), unplugged);
      expect(await engine.cardPresent(), isFalse);
      expect(await SyncEngine(_client({}, []), card).cardPresent(), isTrue);
      final done = await engine.deleteGoneCopies([_track(5, 'A/1.flac')]);
      expect(done.map((t) => t.trackId), isEmpty);
    });

    test('a card whose folder cannot be listed is not there', () async {
      final locked = Directory(p.join(card.path, 'locked'))..createSync();
      Process.runSync('chmod', ['000', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));
      expect(locked.existsSync(), isTrue); // control: it exists
      expect(await SyncEngine(_client({}, []), locked).cardPresent(), isFalse);
    },
        // chmod 000 locks nothing for root (CI runs as root), and Windows has
        // no chmod: there the test would claim cover it can't give.
        skip: Platform.isWindows
            ? 'no chmod on Windows'
            : Process.runSync('id', ['-u']).stdout.toString().trim() == '0'
                ? 'root can list a mode-000 folder'
                : false);

    test('a card that is not there holds every copy, never "no copy"', () async {
      final engine = SyncEngine(_client({}, []), Directory(p.join(card.path, 'unplugged-card')));
      final split = await engine.splitGone(
          ChangeSet(toDownload: const [], toDelete: const [], downloaded: const [], gone: [_track(5, 'A/1.flac')]),
          [_track(8, 'B/3.flac')]);
      expect(split.held.map((t) => t.trackId), [5]);
      expect(split.noCopy.map((t) => t.trackId), [8]); // a 404 is the server's word, card or not
    });
  });
}
