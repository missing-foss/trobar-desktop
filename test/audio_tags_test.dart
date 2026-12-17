// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// Tags read from real files: test/fixtures/tags holds a 3.5 s tone encoded
// by ffmpeg in each format, tagged artist "Alice Ray", album artist
// "Various Artists", album "Lanternes d’été", title "Phare".

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trobar_desktop/audio_tags.dart';

File fixture(String name) => File('test/fixtures/tags/$name');

void main() {
  // Durations as ffprobe gives them; Opus less its pre-skip, which
  // ffprobe leaves in (3.5065).
  for (final (name, seconds) in [
    ('tone.flac', 3.5),
    ('tone-vbr.mp3', 3.55265), // the Xing frame count, encoder padding included
    ('tone-cbr-noxing.mp3', 3.55275), // estimated from the size
    ('tone-moov-end.m4a', 3.5),
    ('tone-alac-faststart.m4a', 3.5),
    ('tone.ogg', 3.5),
    ('tone.opus', 3.5),
  ]) {
    test('$name: artist, album, title and duration', () async {
      final t = await readAudioTags(fixture(name));
      expect(t, isNotNull);
      expect(t!.artist, 'Alice Ray');
      expect(t.album, 'Lanternes d’été');
      expect(t.title, 'Phare');
      expect(t.duration, closeTo(seconds, 0.001));
    });
  }

  test("a stray sync word and an ID3v1 tag don't change a constant-bitrate file's length", () async {
    final dir = Directory.systemTemp.createTempSync('cbr');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = fixture('tone-cbr-noxing.mp3').readAsBytesSync();
    final start = 10 + ((bytes[6] << 21) | (bytes[7] << 14) | (bytes[8] << 7) | bytes[9]);
    // A 128 kbit/s frame header that no frame follows, then the real audio;
    // and a 128-byte ID3v1 tag after it, which isn't audio either.
    final f = File('${dir.path}/odd.mp3')
      ..writeAsBytesSync([
        ...bytes.sublist(0, start), 0xff, 0xfb, 0x90, 0x00, ...bytes.sublist(start),
        ...ascii.encode('TAG'), ...List.filled(125, 0),
      ]);
    final t = await readAudioTags(f);
    expect(t!.duration, closeTo(3.55275, 0.001));
  });

  test("another stream's page at the end of an Ogg file doesn't set its length", () async {
    final dir = Directory.systemTemp.createTempSync('ogg');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/mux.ogg')
      ..writeAsBytesSync([
        ...fixture('tone.ogg').readAsBytesSync(),
        // A page of stream 0x7777 at granule 0x100000 (about 47 s at 22 kHz).
        ...ascii.encode('OggS'), 0, 4, 0, 0, 0x10, 0, 0, 0, 0, 0, 0x77, 0x77, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      ]);
    final t = await readAudioTags(f);
    expect(t!.duration, closeTo(3.5, 0.001));
  });

  test('a file without tags, or not audio at all, gives null', () async {
    expect(await readAudioTags(fixture('untagged.flac')), isNull);
    final dir = Directory.systemTemp.createTempSync('tags');
    addTearDown(() => dir.deleteSync(recursive: true));
    final junk = File('${dir.path}/junk.mp3')..writeAsBytesSync(List.filled(4000, 0x41));
    expect(await readAudioTags(junk), isNull);
    final truncated = File('${dir.path}/cut.flac')
      ..writeAsBytesSync(fixture('tone.flac').readAsBytesSync().sublist(0, 30));
    expect(await readAudioTags(truncated), isNull);
    expect(await readAudioTags(File('${dir.path}/missing.ogg')), isNull);
    final wav = File('${dir.path}/x.wav')..writeAsBytesSync([1, 2, 3]);
    expect(await readAudioTags(wav), isNull);
  });

  test('Vorbis comments: ALBUM_ARTIST and ALBUM ARTIST stand in for a missing ARTIST', () async {
    final dir = Directory.systemTemp.createTempSync('vc');
    addTearDown(() => dir.deleteSync(recursive: true));
    List<int> le4(int n) => [n & 0xff, (n >> 8) & 0xff, (n >> 16) & 0xff, (n >> 24) & 0xff];
    for (final key in ['ALBUM_ARTIST', 'Album Artist']) {
      final comments = ['$key=Bob Fenn', 'ALBUM=Lune', 'TITLE=Phare'].map(utf8.encode);
      final block = [...le4(0), ...le4(comments.length), for (final c in comments) ...[...le4(c.length), ...c]];
      final f = File('${dir.path}/vc.flac')
        ..writeAsBytesSync([
          ...ascii.encode('fLaC'),
          0x84, (block.length >> 16) & 0xff, (block.length >> 8) & 0xff, block.length & 0xff, ...block,
        ]);
      final t = await readAudioTags(f);
      expect([t!.artist, t.album, t.title, t.duration], ['Bob Fenn', 'Lune', 'Phare', null], reason: key);
    }
  });

  test('a repeated field keeps its first value, and a zero length is no length', () async {
    final dir = Directory.systemTemp.createTempSync('vc0');
    addTearDown(() => dir.deleteSync(recursive: true));
    List<int> le4(int n) => [n & 0xff, (n >> 8) & 0xff, (n >> 16) & 0xff, (n >> 24) & 0xff];
    final comments = ['ARTIST=Alice Ray', 'ARTIST=Bob Fenn', 'ALBUM=Lune', 'TITLE=Phare', 'TITLE=Other']
        .map(utf8.encode);
    final block = [...le4(0), ...le4(comments.length), for (final c in comments) ...[...le4(c.length), ...c]];
    // STREAMINFO: 44.1 kHz, mono, 16 bits, 0 samples (unknown).
    final streamInfo = [0, 16, 0, 16, 0, 0, 0, 0, 0, 0, 0x0a, 0xc4, 0x40, 0xf0, 0, 0, 0, 0, ...List.filled(16, 0)];
    final f = File('${dir.path}/rep.flac')
      ..writeAsBytesSync([
        ...ascii.encode('fLaC'),
        0x00, 0, 0, streamInfo.length, ...streamInfo,
        0x84, (block.length >> 16) & 0xff, (block.length >> 8) & 0xff, block.length & 0xff, ...block,
      ]);
    final t = await readAudioTags(f);
    expect([t!.artist, t.album, t.title, t.duration], ['Alice Ray', 'Lune', 'Phare', null]);
  });

  group('ID3v2 by hand', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('id3'));
    tearDown(() => dir.deleteSync(recursive: true));

    List<int> syncsafe(int n) => [(n >> 21) & 0x7f, (n >> 14) & 0x7f, (n >> 7) & 0x7f, n & 0x7f];
    List<int> be4(int n) => [(n >> 24) & 0xff, (n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff];

    List<int> frame(int major, String id, List<int> data, {int flags = 0}) => [
          ...ascii.encode(id),
          ...(major == 4 ? syncsafe(data.length) : be4(data.length)),
          0, flags, ...data,
        ];

    Future<AudioTags?> mp3(int major, List<int> frames, {int tagFlags = 0}) async {
      final f = File('${dir.path}/t.mp3')
        ..writeAsBytesSync([...ascii.encode('ID3'), major, 0, tagFlags, ...syncsafe(frames.length), ...frames]);
      return readAudioTags(f);
    }

    test('v2.3 UTF-16 with a BOM and v2.4 UTF-8; the album artist stands in for a missing artist', () async {
      List<int> utf16(String s) => [1, 0xff, 0xfe, for (final u in s.codeUnits) ...[u & 0xff, u >> 8], 0, 0];
      final t3 = await mp3(3, [
        ...frame(3, 'TPE2', utf16('Bob Fenn')),
        ...frame(3, 'TALB', utf16('Lune de papier')),
        ...frame(3, 'TIT2', utf16('Été')),
      ]);
      expect([t3!.artist, t3.album, t3.title], ['Bob Fenn', 'Lune de papier', 'Été']);
      final t4 = await mp3(4, [
        ...frame(4, 'TPE1', [3, ...utf8.encode('Alice Ray'), 0, ...utf8.encode('Bob Fenn')]),
        ...frame(4, 'TALB', [3, ...utf8.encode('Lanternes')]),
        ...frame(4, 'TIT2', [0, ...latin1.encode('Phare  ')]),
      ]);
      expect([t4!.artist, t4.album, t4.title], ['Alice Ray', 'Lanternes', 'Phare']);
      expect(t4.duration, isNull);
    });

    test('an unsynchronised v2.3 tag is undone before its frames are read', () async {
      // Title "Phÿ": its 0xFF is stored as 0xFF 0x00, and the frame's size
      // counts it once. Read as stored, the album frame after it is lost.
      final t = await mp3(3, [
        ...frame(3, 'TPE1', [0, ...ascii.encode('Alice Ray')]),
        ...ascii.encode('TIT2'), 0, 0, 0, 4, 0, 0, 0, ...ascii.encode('Ph'), 0xff, 0x00,
        ...frame(3, 'TALB', [0, ...ascii.encode('Lanterns')]),
      ], tagFlags: 0x80);
      expect([t!.artist, t.album, t.title], ['Alice Ray', 'Lanterns', 'Phÿ']);
    });

    test('a compressed frame is skipped, not read as text', () async {
      final t = await mp3(3, [
        ...frame(3, 'TPE1', [0, ...ascii.encode('Garbled')], flags: 0x80),
        ...frame(3, 'TPE2', [0, ...ascii.encode('Alice Ray')]),
        ...frame(3, 'TALB', [0, ...ascii.encode('Lanterns')]),
        ...frame(3, 'TIT2', [0, ...ascii.encode('Phare')]),
      ]);
      expect(t!.artist, 'Alice Ray');
    });
  });

  test('ID3v1 at the end serves when there is no ID3v2', () async {
    final dir = Directory.systemTemp.createTempSync('id3v1');
    addTearDown(() => dir.deleteSync(recursive: true));
    List<int> field(String s) => [...latin1.encode(s), ...List.filled(30 - s.length, 0)];
    final f = File('${dir.path}/v1.mp3')
      ..writeAsBytesSync(Uint8List.fromList(
          [...List.filled(500, 0), ...ascii.encode('TAG'), ...field('Phare'), ...field('Alice Ray'),
            ...field('Lanterns'), ...List.filled(35, 0)]));
    final t = await readAudioTags(f);
    expect([t!.artist, t.album, t.title], ['Alice Ray', 'Lanterns', 'Phare']);
  });
}
