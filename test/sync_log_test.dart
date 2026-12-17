// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A sync's log: one file per sync, the last 20 kept, and never the token,
// the server's address or where the card sits on this computer.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_log.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('trobar-logs-'));
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  DateTime Function() at(DateTime t) => () => t;

  test('one file per sync, named by its start, with each step on a line', () async {
    final log = (await SyncLog.start(dir, clock: at(DateTime(2026, 12, 6, 9, 5, 3))))!;
    log.line('start', 'asked for');
    log.track('download written', const TrackChange(trackId: 7, relativePath: 'Alice Ray/Lanternes/03 - Song.flac'), '10 bytes');
    await log.close('1 downloaded');
    expect(p.basename(log.file.path), 'sync-2026-12-06_09-05-03.log');
    expect(await log.file.readAsLines(), [
      '2026-12-06 09:05:03 start asked for',
      '2026-12-06 09:05:03 download written #7 Alice Ray/Lanternes/03 - Song.flac 10 bytes',
      '2026-12-06 09:05:03 end 1 downloaded',
    ]);
  });

  test('two syncs in the same second get two files', () async {
    final t = at(DateTime(2026, 12, 6, 9, 5, 3));
    final a = (await SyncLog.start(dir, clock: t))!;
    final b = (await SyncLog.start(dir, clock: t))!;
    await a.close('a');
    await b.close('b');
    expect(a.file.path, isNot(b.file.path));
    expect(await SyncLog.files(dir), hasLength(2));
  });

  test('a new sync leaves the last 20, its own among them, and only log files go', () async {
    for (var i = 0; i < 25; i++) {
      await File(p.join(dir.path, 'sync-2026-11-${(i + 1).toString().padLeft(2, '0')}_10-00-00.log')).writeAsString('old $i');
    }
    final other = File(p.join(dir.path, 'notes.txt'));
    await other.writeAsString('mine');
    final log = (await SyncLog.start(dir, clock: at(DateTime(2026, 12, 6, 9))))!;
    await log.close('done');
    final left = [for (final f in await SyncLog.files(dir)) p.basename(f.path)];
    expect(left, hasLength(SyncLog.keep));
    expect(left.first, 'sync-2026-11-07_10-00-00.log', reason: 'the six oldest went');
    expect(left.last, p.basename(log.file.path));
    expect(await other.exists(), isTrue);
  });

  test('syncs in the same second stay in the order they started, from the first to the tenth', () async {
    final t = at(DateTime(2026, 12, 6, 9, 5, 3));
    final logs = [for (var i = 0; i < 10; i++) (await SyncLog.start(dir, clock: t))!];
    for (final l in logs) {
      await l.close('done');
    }
    expect([for (final f in await SyncLog.files(dir)) f.path], [for (final l in logs) l.file.path]);
  });

  test('at the limit, the older of two same-second syncs is the one that goes', () async {
    await File(p.join(dir.path, 'sync-2026-11-01_10-00-00.log')).writeAsString('older');
    await File(p.join(dir.path, 'sync-2026-11-01_10-00-00-2.log')).writeAsString('newer');
    for (var i = 2; i <= SyncLog.keep - 1; i++) {
      await File(p.join(dir.path, 'sync-2026-11-${i.toString().padLeft(2, '0')}_10-00-00.log')).writeAsString('old $i');
    }
    final log = (await SyncLog.start(dir, clock: at(DateTime(2026, 12, 6, 9))))!;
    await log.close('done');
    final left = [for (final f in await SyncLog.files(dir)) p.basename(f.path)];
    expect(left, hasLength(SyncLog.keep));
    expect(left.first, 'sync-2026-11-01_10-00-00-2.log');
  });

  test('never the token, the server address, the card path or an address an error carries', () async {
    final log = (await SyncLog.start(dir,
        hide: ['t0k-secret', 'http://music.example.test:5000', '/media/alice/CARD']))!;
    log.line('error', "SocketException: Failed host lookup: 'music.example.test' (OS Error: Name or service not known)");
    log.line('error', 'ClientException: Connection refused, uri=http://music.example.test:5000/api/device/file/3?x=t0k-secret');
    log.line('error', 'SocketException: No route to host (OS Error), address = 192.0.2.7, port = 5000');
    log.line('error', "FileSystemException: Cannot open file, path = '/media/alice/CARD/Alice Ray/x.flac.part'");
    log.line('error', 'redirected to https://elsewhere.test/login');
    await log.close('failed');
    final text = await log.file.readAsString();
    for (final secret in ['t0k-secret', 'music.example.test', '192.0.2.7', '5000', '/media/alice', 'elsewhere.test']) {
      expect(text, isNot(contains(secret)), reason: secret);
    }
    expect(text, contains('Alice Ray/x.flac.part'), reason: 'the path on the card stays');
  });

  test('a host named like a folder leaves that folder in the paths', () async {
    final log = (await SyncLog.start(dir, hide: ['http://music:5000']))!;
    log.track('download written', const TrackChange(trackId: 1, relativePath: 'music/Alice Ray/01.flac'));
    await log.close('done');
    expect(await log.file.readAsString(), contains('#1 music/Alice Ray/01.flac'));
  });

  test("a card's log hides its token, its server's address and the card's place here", () {
    expect(syncLogHide(const DeviceConfig(serverUrl: 'http://music.example.test:5000', token: 't0k-secret'), Directory('/media/alice/CARD')),
        unorderedEquals(['t0k-secret', 'http://music.example.test:5000', '/media/alice/CARD']));
  });

  test('a folder that cannot be made gives no log, and no error', () async {
    final file = File(p.join(dir.path, 'a-file'));
    await file.writeAsString('x');
    expect(await SyncLog.start(Directory(p.join(file.path, 'logs'))), isNull);
  });

  test('nothing is written after the end', () async {
    final log = (await SyncLog.start(dir))!;
    await log.close('done');
    log.line('late');
    expect((await log.file.readAsLines()).where((l) => l.contains('late')), isEmpty);
  });
}
