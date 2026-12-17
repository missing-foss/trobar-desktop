// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// A card reached by two paths is listed once: on some systems `/media` is a
// link to `/run/media`, and both mount roots are scanned. Real links in a
// temporary folder stand in for them.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:trobar_desktop/card_store.dart';
import 'package:trobar_desktop/models.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');

void main() {
  late Directory tmp;
  late Directory realCard;
  late Directory linkedCard;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('trobar_mounts');
    // run/media/alice/CARD is the volume; media -> run/media.
    realCard = Directory(p.join(tmp.path, 'run', 'media', 'alice', 'CARD'))
      ..createSync(recursive: true);
    Link(p.join(tmp.path, 'media')).createSync(p.join(tmp.path, 'run', 'media'));
    linkedCard = Directory(p.join(tmp.path, 'media', 'alice', 'CARD'));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('the same card under two mount roots is one card, the first found', () async {
    expect(linkedCard.existsSync(), isTrue);
    final cards = await oncePerRealFolder([(linkedCard, _config), (realCard, _config)]);
    expect(cards.map((c) => c.$1.path), [linkedCard.path]);
  });

  test('two cards stay two', () async {
    final other = Directory(p.join(tmp.path, 'run', 'media', 'alice', 'OTHER'))
      ..createSync();
    final cards = await oncePerRealFolder([(realCard, _config), (other, _config)]);
    expect(cards, hasLength(2));
  });

  test('a path that does not answer counts as itself', () async {
    final cards = await oncePerRealFolder(
      [(linkedCard, _config), (realCard, _config)],
      timeout: const Duration(milliseconds: 50),
      resolve: (d) => d == linkedCard ? Completer<String>().future : d.resolveSymbolicLinks(),
    );
    expect(cards, hasLength(2));
  });

  test('two folders that both fail to resolve stay two', () async {
    final other = Directory(p.join(tmp.path, 'run', 'media', 'alice', 'OTHER'))
      ..createSync();
    final hanging = await oncePerRealFolder(
      [(realCard, _config), (other, _config)],
      timeout: const Duration(milliseconds: 50),
      resolve: (_) => Completer<String>().future,
    );
    expect(hanging.map((c) => c.$1.path), [realCard.path, other.path]);
    final throwing = await oncePerRealFolder(
      [(realCard, _config), (other, _config)],
      resolve: (d) async => throw FileSystemException('no answer', d.path),
    );
    expect(throwing.map((c) => c.$1.path), [realCard.path, other.path]);
  });

  test('every scan lists a remembered folder that is also a mounted card once', () async {
    await writeConfig(realCard, _config);
    final cards = await discoverAllCards(
      [realCard.path],
      volumes: () async => [(linkedCard, _config)],
    );
    expect(cards.map((c) => c.$1.path), [linkedCard.path]);
  });
}
