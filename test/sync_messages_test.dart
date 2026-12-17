// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// desktop#27: what a finished sync says, and the /changes field the space
// check depends on.

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:trobar_desktop/api_client.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_engine.dart';
import 'package:trobar_desktop/sync_messages.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  group('syncErrorText', () {
    test('a card too small names what is needed and what is free', () {
      final text = syncErrorText(
          const SyncResult(
              downloadedCount: 1,
              notEnoughSpace: (
                needed: 1500000000,
                free: 1000000000,
                leftOut: 3,
                leftOutBytes: 510000000
              ),
              firstError: 'x'),
          en);
      expect(text, en.syncNotEnoughSpace('1.5', '1.0', 3, '0.6'));
      expect(text, contains('3 tracks (0.6 GB) were left out'));
    });

    test('when nothing was downloaded, it says so instead of "what fitted"', () {
      final text = syncErrorText(
          const SyncResult(
              notEnoughSpace: (
                needed: 1500000000,
                free: 100000000,
                leftOut: 2,
                leftOutBytes: 1500000000
              )),
          en);
      expect(text, en.syncNothingFits('1.5', '0.1'));
      // The control: with one downloaded, the partial wording.
      expect(
          syncErrorText(
              const SyncResult(
                  downloadedCount: 1,
                  notEnoughSpace: (
                    needed: 1500000000,
                    free: 1000000000,
                    leftOut: 1,
                    leftOutBytes: 700000000
                  )),
              en),
          en.syncNotEnoughSpace('1.5', '1.0', 1, '0.7'));
    });

    test('one track left out reads in the singular, in French too', () {
      const one = SyncResult(
          downloadedCount: 1,
          notEnoughSpace: (
            needed: 1500000000,
            free: 1000000000,
            leftOut: 1,
            leftOutBytes: 500000000
          ));
      expect(syncErrorText(one, en), contains('1 track (0.5 GB) was left out'));
      final fr = lookupAppLocalizations(const Locale('fr'));
      expect(syncErrorText(one, fr),
          contains('1 morceau (0.5 Go) a été laissé de côté'));
    });

    test('a stopped sync says how far it got', () {
      expect(
          syncErrorText(
              const SyncResult(cancelled: true, downloadedCount: 3), en),
          en.syncStopped(3));
    });

    test('a card that stopped answering says how much was copied', () {
      final r = const SyncResult(cardLost: true, downloadedCount: 2, queued: 11, cancelled: true);
      expect(syncErrorText(r, en), en.syncCardLost(2, 11));
      expect(syncErrorText(r, en), contains('2 of 11'));
      expect(syncErrorText(r, lookupAppLocalizations(const Locale('fr'))), contains('2 sur 11'));
    });

    test('a card that filled up says so', () {
      expect(syncErrorText(const SyncResult(diskFull: true, firstError: 'x'), en),
          en.syncCardFull);
    });

    test('otherwise the first error, or nothing', () {
      expect(syncErrorText(const SyncResult(firstError: 'A/B: boom'), en),
          'A/B: boom');
      expect(syncErrorText(const SyncResult(), en), isNull);
    });

    test('a near miss never reads as if it fit', () {
      // 1.04 GB needed, 0.96 GB free: plain rounding gives "1.0" for both.
      final text = syncErrorText(
          const SyncResult(
              downloadedCount: 1,
              notEnoughSpace: (
                needed: 1040000000,
                free: 960000000,
                leftOut: 1,
                leftOutBytes: 80000000
              )),
          en);
      expect(text, en.syncNotEnoughSpace('1.1', '0.9', 1, '0.1'));
    });
  });

  test('the sync screen words its error through syncErrorText', () {
    // A source check, not a behaviour test: nothing short of driving a
    // whole sync through the widget sees which string the screen keeps, so
    // this pins the one call that decides it.
    final src = File('lib/main.dart').readAsStringSync();
    expect(RegExp(r'syncError = syncErrorText\(result, l, hide\);').allMatches(src),
        hasLength(1));
    expect(src.contains('syncError = result.firstError'), isFalse);
  });

  group('errorText', () {
    test('401 and 403 read as a revoked pairing', () {
      for (final code in [401, 403]) {
        final e = ApiException('GET /x — HTTP $code', statusCode: code);
        expect(isRevoked(e), isTrue);
        expect(errorText(e, en), en.pairingRevoked);
      }
    });

    // desktop#156: what the window shows can be in a screenshot.
    final uri = Uri.parse('https://music.example.test:8443/api/device/changes?since=7');
    final unreachable = <String, Object>{
      'no network': http.ClientException(
          "Failed host lookup: 'music.example.test' (OS Error: No address associated with hostname, errno = 7)",
          uri),
      'host not found': const SocketException("Failed host lookup: 'music.example.test'"),
      'connection refused': SocketException('Connection refused',
          osError: const OSError('Connection refused', 111),
          address: InternetAddress('192.0.2.7'),
          port: 8443),
      'connection cut': const HttpException('Connection closed before full header was received'),
      'no answer in time': ApiException('No answer from the server in 30 s'),
      'a stalled download': ApiException('file/7 — no data from the server in 60 s'),
      'a timed-out future': TimeoutException('after 30 s'),
    };

    for (final MapEntry(key: name, value: e) in unreachable.entries) {
      test('$name reads as a server that can\'t be reached', () {
        expect(isRevoked(e), isFalse);
        expect(errorText(e, en), en.syncServerUnreachable);
      });
    }

    test('a 5xx reads as the server failing, with its status', () {
      for (final code in [500, 502, 503]) {
        final e = ApiException('GET /api/device/changes — HTTP $code', statusCode: code);
        expect(isRevoked(e), isFalse);
        expect(errorText(e, en), en.syncServerFailed(code));
        expect(en.syncServerFailed(code), contains('HTTP $code'));
      }
    });

    test('a 4xx other than a refused token reads as reported', () {
      final e = ApiException('GET /api/device/changes — HTTP 404', statusCode: 404);
      expect(errorText(e, en), '$e');
    });

    test('anything else reads as reported, with its addresses masked', () {
      final e = StateError('bad answer from https://music.example.test:8443/api/x?t=s3cr3t');
      final text = errorText(e, en, ['s3cr3t']);
      expect(text, startsWith('Bad state: bad answer from '));
      expect(text, isNot(contains('music.example.test')));
      expect(text, isNot(contains('://')));
      expect(text, isNot(contains('s3cr3t')));
    });

    test('errorDetail keeps the message whole, its type first, masked as in the log', () {
      final e = unreachable['no network']!;
      final detail = errorDetail(e);
      expect(detail, startsWith('ClientException'));
      expect(detail, contains('Failed host lookup'));
      expect(detail, isNot(contains('music.example.test')));
      expect(detail, isNot(contains('://')));
      expect(detail, isNot(contains('/api/device/changes')));
      final refused = errorDetail(unreachable['connection refused']!);
      expect(refused, contains('Connection refused'));
      expect(refused, isNot(contains('192.0.2.7')));
      expect(refused, isNot(contains('8443')));
      // The card's place on this computer goes too, as in the log.
      expect(errorDetail(StateError('/media/alice/CARD/x.mp3'), ['/media/alice/CARD']),
          'StateError: Bad state: <hidden>/x.mp3');
    });
  });

  group('a track\'s first error', () {
    final cause = http.ClientException(
        "Failed host lookup: 'music.example.test'", Uri.parse('https://music.example.test/api/file/7'));
    final result = SyncResult(
        downloadedCount: 1,
        firstError: 'Artist/01.mp3: $cause',
        firstErrorCause: cause,
        firstErrorWhere: 'Artist/01.mp3');

    test('is worded, after the track it was about', () {
      expect(syncErrorText(result, en), 'Artist/01.mp3: ${en.syncServerUnreachable}');
    });

    test('copies in full, masked', () {
      final detail = syncErrorDetail(result)!;
      expect(detail, startsWith('Artist/01.mp3: ClientException'));
      expect(detail, contains('Failed host lookup'));
      expect(detail, isNot(contains('music.example.test')));
    });

    test('a sentence of its own (a card too full, say) has nothing more to copy', () {
      expect(syncErrorDetail(const SyncResult(diskFull: true)), isNull);
      expect(syncErrorDetail(const SyncResult(cancelled: true)), isNull);
    });
  });

  group('TrackChange.fromJson', () {
    test('reads the transcode flag the server sends', () {
      final t = TrackChange.fromJson(
          {'track_id': 1, 'relative_path': 'A/B/01.mp3', 'size': 9, 'transcode': true});
      expect(t.transcode, isTrue);
    });

    test('reads the estimated size on the card the server sends', () {
      final t = TrackChange.fromJson({
        'track_id': 1,
        'relative_path': 'A/B/01.mp3',
        'size': 9000,
        'transcode': true,
        'estimated_size': 300
      });
      expect(t.estimatedSize, 300);
      final old = TrackChange.fromJson(
          {'track_id': 2, 'relative_path': 'A/B/02.flac', 'size': 9});
      expect(old.estimatedSize, isNull);
    });

    test('an older server, with no flag, means not transcoded', () {
      final t = TrackChange.fromJson(
          {'track_id': 1, 'relative_path': 'A/B/01.flac', 'size': 9});
      expect(t.transcode, isFalse);
    });

    test('a /changes answer carries it through to the space check', () {
      final changes = ChangeSet.fromJson({
        'to_download': [
          {'track_id': 1, 'relative_path': 'A/B/01.mp3', 'size': 9, 'transcode': true},
          {'track_id': 2, 'relative_path': 'A/B/02.flac', 'size': 9, 'transcode': false},
        ],
        'to_delete': [],
        'downloaded': [],
      });
      expect([for (final t in changes.toDownload) t.transcode], [true, false]);
    });
  });

  group('after a sync (desktop#25)', () {
    SyncOutcome o({int down = 0, int del = 0, int sent = 0, int written = 0, int read = 0, int unknown = 0}) =>
        SyncOutcome(syncedAt: DateTime(2026), downloaded: down, deleted: del,
            serverPlaylists: sent, playlists: written, devicePlaylists: read, unknownEntries: unknown);

    test('the playlists line, with unknown entries only when there are some', () {
      expect(syncPlaylistsLine(o(sent: 3, written: 3, read: 2), en),
          '3 playlists from the server, 3 rewritten · 2 of yours read');
      expect(syncPlaylistsLine(o(sent: 3, written: 3, read: 2, unknown: 4), en),
          '3 playlists from the server, 3 rewritten · 2 of yours read ${en.syncUnknownEntries(4)}');
      expect(syncPlaylistsLine(o(down: 5), en), isNull);
    });

    // desktop#157: one sync's playlists, counted so that a file left as it
    // was can't read as a playlist lost.
    test('a playlist unchanged, one changed, and the person\'s own read', () {
      final fr = lookupAppLocalizations(const Locale('fr'));
      expect(syncPlaylistsLine(o(sent: 1), en), '1 playlist from the server, none rewritten');
      expect(syncPlaylistsLine(o(sent: 1), fr), '1 playlist du serveur, aucune réécrite');
      expect(syncPlaylistsLine(o(sent: 2, written: 1), en), '2 playlists from the server, 1 rewritten');
      expect(syncPlaylistsLine(o(sent: 2, written: 1), fr), '2 playlists du serveur, 1 réécrite');
      expect(syncPlaylistsLine(o(read: 2), en), '2 of yours read');
      expect(syncPlaylistsLine(o(read: 2), fr), '2 des vôtres lues');
      expect(syncPlaylistsLine(o(sent: 1, read: 2), fr), '1 playlist du serveur, aucune réécrite · 2 des vôtres lues');
    });

    test('an outcome saved before the server\'s count was kept says only what was rewritten', () {
      final fr = lookupAppLocalizations(const Locale('fr'));
      expect(syncPlaylistsLine(o(written: 2, read: 1), en), '2 playlists rewritten · 1 of yours read');
      expect(syncPlaylistsLine(o(written: 1), fr), '1 playlist réécrite');
      final old = SyncOutcome.fromJson({'synced_at': '2026-12-01T10:00:00Z', 'playlists': 2});
      expect(old.serverPlaylists, 0);
      expect(SyncOutcome.fromJson(o(sent: 3, written: 1).toJson()).serverPlaylists, 3);
    });

    test('the notification carries the playlists line', () {
      expect(syncCompleteBody(o(down: 1, written: 3, read: 2, unknown: 4), en),
          '${en.syncSummary(1, 0)}\n${syncPlaylistsLine(o(written: 3, read: 2, unknown: 4), en)}');
      expect(syncCompleteBody(o(down: 1), en), en.syncSummary(1, 0));
    });

    test('unknown entries are worth a notification on their own; rewritten playlists are not', () {
      expect(syncCompleteBody(o(written: 3, read: 1, unknown: 2), en), isNotNull);
      expect(syncCompleteBody(o(written: 3, read: 1), en), isNull);
      expect(syncCompleteBody(o(), en), isNull);
    });
  });
}
