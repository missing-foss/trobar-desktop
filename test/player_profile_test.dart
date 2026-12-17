// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A player profile: playlists written in the player's own format, which
// carries no marker line. Trobar keeps a record on the card of what it wrote,
// and replaces or deletes such a file only while it still matches.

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

/// Records every request's URL, the storage reports and the playlist uploads.
class _Server {
  final urls = <Uri>[];
  final storage = <Map<String, dynamic>>[];
  final uploads = <Map<String, dynamic>>[];

  ApiClient get client => ApiClient(_config, httpClient: MockClient((req) async {
        urls.add(req.url);
        if (req.url.path == '/api/device/storage') {
          storage.add(jsonDecode(req.body) as Map<String, dynamic>);
        }
        if (req.url.path == '/api/device/playlists') {
          uploads.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response('{"playlists":1,"tracks":1,"matched":1,"unknown":0}', 200);
        }
        if (req.url.path == '/api/device/changes') {
          return http.Response('{"to_download": [], "to_delete": [], "downloaded": []}', 200);
        }
        return http.Response('{"status":"ok"}', 200);
      }));
}

const _road = 'playlist_data/Road Trip.m3u';
const _roadV1 = 'a:\\Alice Ray\\Lanterns\\01 - Harbour.flac\n';
const _roadV2 = 'a:\\Alice Ray\\Lanterns\\01 - Harbour.flac\na:\\Bob Fenn\\Paper Moons\\01 - Paper Moons.flac\n';

ChangeSet _with(List<PlaylistFile> playlists) =>
    ChangeSet(toDownload: const [], toDelete: const [], downloaded: const [], playlists: playlists);

PlaylistFile _pl(String filename, String content) =>
    PlaylistFile(name: p.basenameWithoutExtension(filename), filename: filename, content: content);

void main() {
  late Directory card;
  late _Server server;
  File at(String rel) => File(p.join(card.path, rel));
  Future<void> sync(List<PlaylistFile> playlists,
          {List<String> markers = const [],
          Future<void> Function(File, List<int>)? write,
          Future<void> Function(File)? delete}) async =>
      SyncEngine(server.client, card, profileMarkers: markers, writePlaylistFile: write, deletePlaylistFile: delete)
          .run(_with(playlists));

  setUp(() async {
    card = await pairedCard('trobar-profile-');
    server = _Server();
  });
  tearDown(() => card.delete(recursive: true));

  test('writes into the player folder, records it, and updates it while it matches', () async {
    await sync([_pl(_road, _roadV1)]);
    expect(await at(_road).readAsString(), _roadV1);
    expect(await readWrittenPlaylists(card), {_road: {contentStamp(utf8.encode(_roadV1))}});

    await sync([_pl(_road, _roadV2)]);
    expect(await at(_road).readAsString(), _roadV2);
    expect(await readWrittenPlaylists(card), {_road: {contentStamp(utf8.encode(_roadV2))}});
  });

  test('a file edited on the player becomes the person\'s: not replaced, uploaded as theirs', () async {
    await sync([_pl(_road, _roadV1)]);
    await at(_road).writeAsString('${_roadV1}a:\\Mine\\Own\\01 - Mine.flac\n');
    await sync([_pl(_road, _roadV2)]);
    expect(await at(_road).readAsString(), contains('Mine.flac'));
    expect(await readWrittenPlaylists(card), isEmpty);
    expect([for (final u in server.uploads.last['playlists'] as List) u['path']], [_road]);
  });

  test("a person's file under the same name, never written by Trobar, stays", () async {
    await at(_road).create(recursive: true);
    await at(_road).writeAsString('a:\\Mine\\Own\\01 - Mine.flac\n');
    await sync([_pl(_road, _roadV1)]);
    expect(await at(_road).readAsString(), 'a:\\Mine\\Own\\01 - Mine.flac\n');
    expect(await readWrittenPlaylists(card), isEmpty);
  });

  test('an unassigned playlist is deleted while it matches, and kept once edited', () async {
    const walk = 'playlist_data/Walk.m3u';
    await sync([_pl(_road, _roadV1), _pl(walk, _roadV2)]);
    await at(walk).writeAsString('${_roadV2}a:\\Mine\\Own\\01 - Mine.flac\n');
    await sync([]);
    expect(at(_road).existsSync(), isFalse);
    expect(at(walk).existsSync(), isTrue);
    expect(writtenPlaylistsFileFor(card).existsSync(), isFalse); // nothing left to record
  });

  test('back to the standard format: the player file goes, the root .m3u8 comes', () async {
    await sync([_pl(_road, _roadV1)]);
    const std = '#EXTM3U\n${SyncEngine.m3uMarker}\n#PLAYLIST:Road Trip\nAlice Ray/Lanterns/01 - Harbour.flac\n';
    await sync([_pl('Road Trip.m3u8', std)]);
    expect(at(_road).existsSync(), isFalse);
    expect(await at('Road Trip.m3u8').readAsString(), std);
    expect(await readWrittenPlaylists(card), isEmpty); // a marked file isn't recorded
  });

  test("Trobar's recorded file isn't uploaded or offered as a stray; the person's own isn't offered either", () async {
    await sync([_pl(_road, _roadV1)]);
    await at('playlist_data/Mine.m3u').writeAsString('a:\\Mine\\Own\\01 - Mine.flac\n');
    final engine = SyncEngine(server.client, card);
    expect([for (final pl in await engine.collectUserPlaylists()) pl.path], ['playlist_data/Mine.m3u']);
    // Even when no longer assigned and not yet swept, the recorded file is
    // Trobar's leftover, and the person's own is never a stray.
    expect(await engine.findOrphans(_with(const [])), [_road]);
  });

  test('an unreadable record takes nothing for Trobar\'s, and is kept aside', () async {
    await sync([_pl(_road, _roadV1)]);
    await writtenPlaylistsFileFor(card).writeAsString('{not json');
    await sync([_pl(_road, _roadV2)]);
    expect(await at(_road).readAsString(), _roadV1, reason: 'not replaced on a guess');
    await sync([]);
    expect(at(_road).existsSync(), isTrue, reason: 'not deleted on a guess');
    expect(File('${writtenPlaylistsFileFor(card).path}.unreadable').existsSync(), isTrue);
  });

  test('a sync that fails part-way leaves Trobar\'s rewritten file still Trobar\'s', () async {
    const mix = 'playlist_data/Mix.m3u';
    const roadV3 = 'a:\\Alice Ray\\Lanterns\\02 - Tide Clock.flac\n';
    await sync([_pl(_road, _roadV1)]);
    // Mix can't be written (a folder sits at its name): the sync throws
    // after Road Trip was rewritten, before the record's last save.
    await Directory(p.join(card.path, mix)).create(recursive: true);
    await sync([_pl(_road, _roadV2), _pl(mix, _roadV1)]);
    expect(await at(_road).readAsString(), _roadV2, reason: 'the control: rewritten before the failure');
    expect((await readWrittenPlaylists(card))![_road], contains(contentStamp(utf8.encode(_roadV2))));
    await Directory(p.join(card.path, mix)).delete();

    await sync([_pl(_road, roadV3)]);
    expect(await at(_road).readAsString(), roadV3, reason: 'still Trobar\'s, so updated');
    expect([for (final u in server.uploads.last['playlists'] as List) u['path']], isEmpty);
    await sync([]);
    expect(at(_road).existsSync(), isFalse, reason: 'still Trobar\'s, so removed when unassigned');
  });

  test('a rewrite that fails leaves the old bytes, and the record still vouches for them', () async {
    await sync([_pl(_road, _roadV1)]);
    // The file can't be written: the record is saved first, then the write
    // fails and the old bytes stay.
    await sync([_pl(_road, _roadV2)],
        write: (f, b) async => throw FileSystemException('write refused', f.path));
    expect(await at(_road).readAsString(), _roadV1, reason: 'the control: the write failed');
    await sync([_pl(_road, _roadV2)]);
    expect(await at(_road).readAsString(), _roadV2, reason: 'still Trobar\'s, so updated');
    expect(await readWrittenPlaylists(card), {_road: {contentStamp(utf8.encode(_roadV2))}});
  });

  test('a record torn by an interrupted save is never the record', () async {
    await sync([_pl(_road, _roadV1)]);
    final f = writtenPlaylistsFileFor(card);
    final whole = await f.readAsString();
    // What a save cut short leaves: half a file beside the intact record.
    await File('${f.path}.tmp').writeAsString(whole.substring(0, whole.length ~/ 2));
    // A second name for the record's file as it is now: a save that wrote
    // into it in place (and could be torn) would change these bytes too.
    final before = '${f.path}.before';
    expect((await Process.run('ln', [f.path, before])).exitCode, 0);
    expect(await readWrittenPlaylists(card), {_road: {contentStamp(utf8.encode(_roadV1))}});
    await sync([_pl(_road, _roadV2)]);
    expect(await at(_road).readAsString(), _roadV2, reason: 'still Trobar\'s, so updated');
    expect([for (final u in server.uploads.last['playlists'] as List) u['path']], isEmpty);
    expect(await f.readAsString(), isNot(contains(contentStamp(utf8.encode(_roadV1)))));
    expect(File('${f.path}.tmp').existsSync(), isFalse, reason: 'the next save takes it over');
    expect(await File(before).readAsString(), whole, reason: 'saved beside it and renamed over it');
  });

  test('a recorded file that can\'t be deleted stays Trobar\'s, and goes next time', () async {
    await sync([_pl(_road, _roadV1)]);
    await sync([], delete: (f) async => throw FileSystemException('delete refused', f.path));
    expect(at(_road).existsSync(), isTrue, reason: 'the control: the delete failed');
    expect(await readWrittenPlaylists(card), {_road: {contentStamp(utf8.encode(_roadV1))}});
    await sync([]);
    expect(at(_road).existsSync(), isFalse);
  });

  test('the stamp is unsigned hex', () {
    for (final text in ['', 'a', 'Road Trip', _roadV2]) {
      expect(contentStamp(utf8.encode(text)), matches(RegExp(r'^\d+:[0-9a-f]{16}$')), reason: text);
    }
  });

  test('the stamp tells same-length contents apart', () {
    expect(contentStamp(utf8.encode('ab')), isNot(contentStamp(utf8.encode('ba'))));
    expect(contentStamp(utf8.encode('ab')), contentStamp(utf8.encode('ab')));
    expect(contentStamp(const []), startsWith('0:'));
  });

  group('the player folder on the card', () {
    test('is reported among the markers the server asked about, without case', () async {
      await Directory(p.join(card.path, 'PLAYLIST_DATA')).create();
      await Directory(p.join(card.path, 'Music', 'playlist_data')).create(recursive: true);
      final engine = SyncEngine(server.client, card, profileMarkers: const ['playlist_data', 'other']);
      expect(await engine.foundMarkers(), ['playlist_data']);
      // The server's spelling comes back as it was sent, whatever its case.
      expect(await SyncEngine(server.client, card, profileMarkers: const ['Playlist_Data']).foundMarkers(),
          ['Playlist_Data']);
    });

    test('a file of that name, or a deeper folder, is not the folder', () async {
      await File(p.join(card.path, 'playlist_data')).writeAsString('x');
      await Directory(p.join(card.path, 'Music', 'playlist_data')).create(recursive: true);
      final engine = SyncEngine(server.client, card, profileMarkers: const ['playlist_data']);
      expect(await engine.foundMarkers(), isEmpty);
    });

    test('the storage report says what was found, and nothing to a server that asked nothing', () async {
      await Directory(p.join(card.path, 'playlist_data')).create();
      Future<Map<String, dynamic>> report(List<String> markers) async {
        await SyncEngine(server.client, card, profileMarkers: markers,
                space: (_) async => (free: 1, total: 2))
            .run(_with(const []));
        return server.storage.last;
      }
      expect((await report(const ['playlist_data']))['found_markers'], ['playlist_data']);
      expect((await report(const []))..remove('free_bytes'), isNot(contains('found_markers')));
    });
  });

  test('changes are asked for with the profiles this app writes', () async {
    await server.client.getChanges();
    expect(server.urls.single.path, '/api/device/changes');
    expect(server.urls.single.queryParameters['playlist_profiles'], 'hidizs');
  });

  test('device info reads the markers, and none from an older server', () {
    expect(DeviceInfo.fromJson({'name': 'P', 'profile_markers': ['playlist_data', 3]}).profileMarkers,
        ['playlist_data']);
    expect(DeviceInfo.fromJson({'name': 'P'}).profileMarkers, isEmpty);
  });
}
