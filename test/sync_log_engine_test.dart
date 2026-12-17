// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A sync's log names each track by its id and its path on the card, says how
// each download ended, and keeps the server's address and the token out,
// even when an error message carries them.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trobar_desktop/api_client.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_engine.dart';
import 'package:trobar_desktop/sync_log.dart';

import 'paired_card.dart';

const _config = DeviceConfig(serverUrl: 'http://music.example.test:5000', token: 't0k-secret');

void main() {
  late Directory card;
  late Directory logs;
  setUp(() async {
    card = await pairedCard('trobar-synclog-');
    logs = await Directory.systemTemp.createTemp('trobar-synclog-logs-');
  });
  tearDown(() async {
    for (final d in [card, logs]) {
      if (await d.exists()) await d.delete(recursive: true);
    }
  });

  test('each track by id and path, how it ended, and no address or token', () async {
    final client = MockClient.streaming((req, _) async {
      if (req.url.path == '/api/device/file/2') {
        throw http.ClientException('Connection closed while receiving data', req.url);
      }
      if (req.url.path.startsWith('/api/device/file/')) {
        return http.StreamedResponse(Stream.value([1, 2, 3]), 200);
      }
      return http.StreamedResponse(Stream.value('{"status":"ok"}'.codeUnits), 200);
    });
    final log = (await SyncLog.start(logs, hide: [_config.token, _config.serverUrl, card.path]))!;
    final engine = SyncEngine(ApiClient(_config, httpClient: client), card,
        wait: (_) async {}, space: (_) async => null, log: log);
    await engine.run(const ChangeSet(
      toDownload: [
        TrackChange(trackId: 1, relativePath: 'Alice Ray/Lanternes/01 - Aube.flac', size: 3),
        TrackChange(trackId: 2, relativePath: 'Alice Ray/Lanternes/02 - Midi.flac', size: 3),
      ],
      toDelete: [],
      downloaded: [],
    ));
    await log.close('done');
    final lines = [for (final l in await log.file.readAsLines()) l.substring(20)];
    expect(lines, containsAllInOrder([
      'download started #1 Alice Ray/Lanternes/01 - Aube.flac',
      'download written #1 Alice Ray/Lanternes/01 - Aube.flac 3 bytes',
      'download started #2 Alice Ray/Lanternes/02 - Midi.flac',
      'download failed #2 Alice Ray/Lanternes/02 - Midi.flac',
    ]));
    printOnFailure(lines.join("\n"));
    expect(lines.where((l) => l.startsWith('error download: ClientException: Connection closed')), hasLength(1));
    final text = await log.file.readAsString();
    for (final secret in ['t0k-secret', 'music.example.test', '5000', card.path]) {
      expect(text, isNot(contains(secret)), reason: secret);
    }
  });
  test('the playlists line names what each of the server\'s playlists came to', () async {
    const marker = SyncEngine.m3uMarker;
    const same = '#EXTM3U\n$marker\n#PLAYLIST:Same\nAlice Ray/Lanternes/01 - Aube.flac\n';
    // Already on the card as the server sends it: left alone.
    await File('${card.path}/Same.m3u8').writeAsString(same);
    // A playlist the person made under the server's name: theirs stays.
    await File('${card.path}/Bob Mix.m3u8').writeAsString('#EXTM3U\nBob/x.mp3\n');
    final client = MockClient.streaming((req, _) async =>
        http.StreamedResponse(Stream.value('{"status":"ok"}'.codeUnits), 200));
    final log = (await SyncLog.start(logs, hide: [_config.token, _config.serverUrl, card.path]))!;
    final engine = SyncEngine(ApiClient(_config, httpClient: client), card,
        wait: (_) async {}, space: (_) async => null, log: log);
    final result = await engine.run(const ChangeSet(
      toDownload: [],
      toDelete: [],
      downloaded: [],
      playlists: [
        PlaylistFile(name: 'Same', filename: 'Same.m3u8', content: same),
        PlaylistFile(name: 'New', filename: 'New.m3u8',
            content: '#EXTM3U\n$marker\n#PLAYLIST:New\nAlice Ray/Lanternes/02 - Midi.flac\n'),
        PlaylistFile(name: 'Bob Mix', filename: 'Bob Mix.m3u8',
            content: '#EXTM3U\n$marker\n#PLAYLIST:Bob Mix\nAlice Ray/Lanternes/03 - Soir.flac\n'),
      ],
    ));
    await log.close('done');
    final lines = [for (final l in await log.file.readAsLines()) l.substring(20)];
    printOnFailure(lines.join('\n'));
    expect(lines, contains(
        'playlists 3 from the server: 1 rewritten, 1 unchanged, 1 left as yours (same name on the card)'));
    expect(result.serverPlaylistCount, 3);
    expect(result.playlistCount, 1);
  });
}
