// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// The artist, album, title and duration of an audio file on the card, read
// from its own tags: FLAC (Vorbis comments), MP3 (ID3v2, ID3v1), M4A
// (iTunes atoms) and Ogg Vorbis or Opus. A card paired with a library the
// person copied there by hand sends them with its manifest, so the server
// can recognise those files by what they are rather than by where they sit.
//
// Reads only the parts of a file that hold tags and length, seeking past
// audio and pictures: a card on a player's USB link can be slow. A file
// that isn't one of these formats, or can't be read, gives null; nothing
// here throws.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

class AudioTags {
  final String artist;
  final String album;
  final String title;

  /// In seconds; null when the file doesn't say.
  final double? duration;

  const AudioTags({required this.artist, required this.album, required this.title, this.duration});
}

/// The most this reads of one tag block or packet; anything past it is
/// treated as cut off. Tags are small; this bounds a damaged length field.
const _maxBlock = 16 * 1024 * 1024;

Future<AudioTags?> readAudioTags(File file) async {
  RandomAccessFile? raf;
  try {
    raf = await file.open();
    final r = _Reader(raf, await raf.length());
    final _Found? found = switch (p.extension(file.path).toLowerCase()) {
      '.flac' => await _flac(r),
      '.mp3' => await _mp3(r),
      '.m4a' || '.mp4' || '.aac' => await _m4a(r),
      '.ogg' || '.oga' || '.opus' => await _ogg(r),
      _ => null,
    };
    return found?.toTags();
  } catch (_) {
    return null;
  } finally {
    await raf?.close();
  }
}

class _Reader {
  final RandomAccessFile raf;
  final int length;
  _Reader(this.raf, this.length);

  /// [n] bytes at [offset], fewer at the end of the file.
  Future<Uint8List> at(int offset, int n) async {
    if (offset < 0 || offset >= length || n <= 0) return Uint8List(0);
    await raf.setPosition(offset);
    return raf.read(math.min(n, length - offset));
  }
}

class _Found {
  String? artist, albumArtist, album, title;
  double? duration;

  /// Keeps the first value seen for each field, as players show it.
  void put(String key, String value) {
    final v = value.trim();
    if (v.isEmpty) return;
    switch (key) {
      case 'artist':
        artist ??= v;
      case 'albumartist':
        albumArtist ??= v;
      case 'album':
        album ??= v;
      case 'title':
        title ??= v;
    }
  }

  AudioTags? toTags() {
    final a = artist ?? albumArtist;
    if (a == null || album == null || title == null) return null;
    final d = duration;
    return AudioTags(artist: a, album: album!, title: title!,
        duration: d != null && d.isFinite && d > 0 ? d : null);
  }
}

int _be(Uint8List b, int o, int n) {
  var v = 0;
  for (var i = 0; i < n; i++) {
    v = (v << 8) | b[o + i];
  }
  return v;
}

int _le(Uint8List b, int o, int n) {
  var v = 0;
  for (var i = n - 1; i >= 0; i--) {
    v = (v << 8) | b[o + i];
  }
  return v;
}

int _syncsafe(Uint8List b, int o) =>
    (b[o] & 0x7f) << 21 | (b[o + 1] & 0x7f) << 14 | (b[o + 2] & 0x7f) << 7 | (b[o + 3] & 0x7f);

bool _isAscii(Uint8List b, int o, String s) {
  if (o + s.length > b.length) return false;
  for (var i = 0; i < s.length; i++) {
    if (b[o + i] != s.codeUnitAt(i)) return false;
  }
  return true;
}

String _utf8(List<int> b) => utf8.decode(b, allowMalformed: true);

/// A Vorbis comment block (FLAC, Ogg Vorbis, Opus), from its vendor length
/// on. Tolerates a block cut short: it keeps what it read.
void _vorbisComments(Uint8List b, int o, _Found out) {
  if (o + 4 > b.length) return;
  o += 4 + _le(b, o, 4);
  if (o + 4 > b.length) return;
  final count = _le(b, o, 4);
  o += 4;
  for (var i = 0; i < count && o + 4 <= b.length; i++) {
    final len = _le(b, o, 4);
    o += 4;
    if (len > b.length - o) return;
    final entry = _utf8(b.sublist(o, o + len));
    o += len;
    final eq = entry.indexOf('=');
    if (eq <= 0) continue;
    final key = entry.substring(0, eq).toLowerCase().replaceAll(' ', '');
    out.put(key == 'album_artist' ? 'albumartist' : key, entry.substring(eq + 1));
  }
}

// --- FLAC --------------------------------------------------------------

Future<_Found?> _flac(_Reader r) async {
  var pos = await _skipId3v2(r);
  if (!_isAscii(await r.at(pos, 4), 0, 'fLaC')) return null;
  pos += 4;
  final out = _Found();
  while (pos + 4 <= r.length) {
    final h = await r.at(pos, 4);
    if (h.length < 4) break;
    final last = h[0] & 0x80 != 0;
    final type = h[0] & 0x7f;
    final len = _be(h, 1, 3);
    if (type == 0 && len >= 18) {
      final s = await r.at(pos + 4, 18);
      final rate = (s[10] << 12) | (s[11] << 4) | (s[12] >> 4);
      final samples = ((s[13] & 0x0f) << 32) | _be(s, 14, 4);
      if (rate > 0) out.duration = samples / rate; // 0 samples: unknown, see toTags
    } else if (type == 4) {
      _vorbisComments(await r.at(pos + 4, math.min(len, _maxBlock)), 0, out);
    }
    pos += 4 + len;
    if (last) break;
  }
  return out;
}

// --- MP3 ---------------------------------------------------------------

/// Where the audio starts: past an ID3v2 tag at the head of the file, if
/// there is one.
Future<int> _skipId3v2(_Reader r) async {
  final h = await r.at(0, 10);
  if (h.length < 10 || !_isAscii(h, 0, 'ID3')) return 0;
  return 10 + _syncsafe(h, 6) + (h[5] & 0x10 != 0 ? 10 : 0);
}

Uint8List _unsync(Uint8List b) {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < b.length; i++) {
    out.addByte(b[i]);
    if (b[i] == 0xff && i + 1 < b.length && b[i + 1] == 0x00) i++;
  }
  return out.toBytes();
}

String _id3Text(Uint8List d) {
  if (d.isEmpty) return '';
  final enc = d[0];
  final body = d.sublist(1);
  String s;
  if (enc == 1 || enc == 2) {
    var o = 0;
    var bigEndian = enc == 2;
    if (enc == 1 && body.length >= 2) {
      if (body[0] == 0xff && body[1] == 0xfe) {
        o = 2;
      } else if (body[0] == 0xfe && body[1] == 0xff) {
        bigEndian = true;
        o = 2;
      }
    }
    final units = <int>[];
    for (; o + 1 < body.length; o += 2) {
      final u = bigEndian ? (body[o] << 8 | body[o + 1]) : (body[o + 1] << 8 | body[o]);
      if (u == 0) break;
      units.add(u);
    }
    s = String.fromCharCodes(units);
  } else {
    final end = body.indexOf(0);
    final bytes = end < 0 ? body : body.sublist(0, end);
    s = enc == 3 ? _utf8(bytes) : latin1.decode(bytes);
  }
  return s;
}

const _id3Frames = {
  'TPE1': 'artist', 'TPE2': 'albumartist', 'TALB': 'album', 'TIT2': 'title',
  'TP1': 'artist', 'TP2': 'albumartist', 'TAL': 'album', 'TT2': 'title',
};

Future<void> _id3v2(_Reader r, _Found out) async {
  final h = await r.at(0, 10);
  if (h.length < 10 || !_isAscii(h, 0, 'ID3')) return;
  final major = h[3];
  final flags = h[5];
  final size = _syncsafe(h, 6);
  if (major < 2 || major > 4) return;
  // An unsynchronised v2.2/v2.3 tag is undone as a whole before its frames
  // are read; v2.4 marks it frame by frame instead.
  final whole = flags & 0x80 != 0 && major < 4;
  final _Reader src;
  var pos = 10;
  var end = 10 + size;
  if (whole) {
    final bytes = _unsync(await r.at(10, math.min(size, _maxBlock)));
    src = _MemReader(bytes);
    pos = 0;
    end = bytes.length;
  } else {
    src = r;
  }
  if (flags & 0x40 != 0 && major >= 3) {
    final e = await src.at(pos, 4);
    if (e.length < 4) return;
    pos += major == 4 ? _syncsafe(e, 0) : 4 + _be(e, 0, 4);
  }
  final idLen = major == 2 ? 3 : 4;
  final headLen = major == 2 ? 6 : 10;
  while (pos + headLen <= end) {
    final fh = await src.at(pos, headLen);
    if (fh.length < headLen || fh[0] == 0) break;
    final id = latin1.decode(fh.sublist(0, idLen));
    final len = major == 2 ? _be(fh, 3, 3) : major == 4 ? _syncsafe(fh, 4) : _be(fh, 4, 4);
    if (len <= 0 || pos + headLen + len > end) break;
    final key = _id3Frames[id];
    if (key != null) {
      var d = await src.at(pos + headLen, math.min(len, _maxBlock));
      final ff = major == 2 ? 0 : fh[9];
      final compressedOrEncrypted = major == 3 ? ff & 0xc0 != 0 : major == 4 && ff & 0x0c != 0;
      if (!compressedOrEncrypted) {
        if (major == 4 && ff & 0x01 != 0 && d.length >= 4) d = d.sublist(4);
        if (major == 4 && (ff & 0x02 != 0 || flags & 0x80 != 0)) d = _unsync(d);
        out.put(key, _id3Text(d));
      }
    }
    pos += headLen + len;
  }
}

class _MemReader extends _Reader {
  final Uint8List bytes;
  _MemReader(this.bytes) : super(_NoFile(), bytes.length);

  @override
  Future<Uint8List> at(int offset, int n) async {
    if (offset < 0 || offset >= bytes.length || n <= 0) return Uint8List(0);
    return bytes.sublist(offset, math.min(bytes.length, offset + n));
  }
}

class _NoFile implements RandomAccessFile {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('in memory');
}

Future<void> _id3v1(_Reader r, _Found out) async {
  if (r.length < 128) return;
  final t = await r.at(r.length - 128, 128);
  if (!_isAscii(t, 0, 'TAG')) return;
  String field(int o) {
    final f = t.sublist(o, o + 30);
    final end = f.indexOf(0);
    return latin1.decode(end < 0 ? f : f.sublist(0, end));
  }

  out.put('title', field(3));
  out.put('artist', field(33));
  out.put('album', field(63));
}

const _mpegRates = {
  3: [44100, 48000, 32000], // MPEG-1
  2: [22050, 24000, 16000], // MPEG-2
  0: [11025, 12000, 8000], // MPEG-2.5
};
const _l3BitratesV1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
const _l3BitratesV2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];

/// A Layer III frame header at [o] of [b]: (frame length, sample rate,
/// samples per frame, kbit/s, side-info length), or null.
(int, int, int, int, int)? _l3Frame(Uint8List b, int o) {
  if (o + 4 > b.length || b[o] != 0xff || b[o + 1] & 0xe0 != 0xe0) return null;
  final version = (b[o + 1] >> 3) & 0x03;
  final layer = (b[o + 1] >> 1) & 0x03;
  if (version == 1 || layer != 1) return null; // reserved version; Layer III only
  final bri = b[o + 2] >> 4;
  final sri = (b[o + 2] >> 2) & 0x03;
  if (bri == 0 || bri == 15 || sri == 3) return null;
  final v1 = version == 3;
  final kbps = (v1 ? _l3BitratesV1 : _l3BitratesV2)[bri];
  final rate = _mpegRates[version]![sri];
  final pad = (b[o + 2] >> 1) & 0x01;
  final spf = v1 ? 1152 : 576;
  final len = (spf ~/ 8) * kbps * 1000 ~/ rate + pad;
  final mono = b[o + 3] >> 6 == 3;
  final side = v1 ? (mono ? 17 : 32) : (mono ? 9 : 17);
  return (len, rate, spf, kbps, side);
}

Future<_Found?> _mp3(_Reader r) async {
  final out = _Found();
  await _id3v2(r, out);
  await _id3v1(r, out);
  final start = await _skipId3v2(r);
  final b = await r.at(start, 64 * 1024);
  for (var o = 0; o + 4 <= b.length; o++) {
    final f = _l3Frame(b, o);
    if (f == null) continue;
    final (len, rate, spf, kbps, side) = f;
    // A real frame is followed by another: a stray 0xFFE in a tag isn't.
    if (o + len + 4 <= b.length && _l3Frame(b, o + len) == null) continue;
    final x = o + 4 + side;
    if (_isAscii(b, x, 'Xing') || _isAscii(b, x, 'Info')) {
      if (x + 12 <= b.length && b[x + 7] & 0x01 != 0) {
        out.duration = _be(b, x + 8, 4) * spf / rate;
        return out;
      }
    } else if (_isAscii(b, o + 36, 'VBRI') && o + 36 + 18 <= b.length) {
      out.duration = _be(b, o + 36 + 14, 4) * spf / rate;
      return out;
    }
    // No frame count: a constant bitrate, so the audio's size says it.
    final tail = r.length >= 128 && _isAscii(await r.at(r.length - 128, 3), 0, 'TAG') ? 128 : 0;
    out.duration = (r.length - tail - start - o) * 8 / (kbps * 1000);
    return out;
  }
  return out;
}

// --- M4A ---------------------------------------------------------------

/// The boxes in [b] from [o] to [end]: (type, content start, content end).
Iterable<(String, int, int)> _boxes(Uint8List b, int o, int end) sync* {
  while (o + 8 <= end) {
    var size = _be(b, o, 4);
    var head = 8;
    if (size == 1 && o + 16 <= end) {
      size = _be(b, o + 8, 8);
      head = 16;
    } else if (size == 0) {
      size = end - o;
    }
    if (size < head || o + size > end) return;
    yield (latin1.decode(b.sublist(o + 4, o + 8)), o + head, o + size);
    o += size;
  }
}

const _ilstKeys = {
  '\u00a9ART': 'artist', 'aART': 'albumartist', '\u00a9alb': 'album', '\u00a9nam': 'title',
};

Future<_Found?> _m4a(_Reader r) async {
  // The top-level boxes, read by their headers alone: `moov` can sit after
  // the audio.
  var pos = 0;
  Uint8List? moov;
  while (pos + 8 <= r.length) {
    final h = await r.at(pos, 16);
    if (h.length < 8) break;
    var size = _be(h, 0, 4);
    var head = 8;
    if (size == 1 && h.length >= 16) {
      size = _be(h, 8, 8);
      head = 16;
    } else if (size == 0) {
      size = r.length - pos;
    }
    if (size < head) break;
    final type = latin1.decode(h.sublist(4, 8));
    if (pos == 0 && type != 'ftyp') return null;
    if (type == 'moov') {
      moov = await r.at(pos + head, math.min(size - head, _maxBlock));
      break;
    }
    pos += size;
  }
  if (moov == null) return null;
  final out = _Found();
  for (final (type, s, e) in _boxes(moov, 0, moov.length)) {
    if (type == 'mvhd' && e - s >= 20) {
      final v1 = moov[s] == 1;
      final scale = _be(moov, s + (v1 ? 20 : 12), 4);
      final dur = v1 ? _be(moov, s + 24, 8) : _be(moov, s + 16, 4);
      if (scale > 0) out.duration = dur / scale;
    } else if (type == 'udta') {
      for (final (t2, s2, e2) in _boxes(moov, s, e)) {
        if (t2 != 'meta') continue;
        // An ISO `meta` box starts with version and flags; QuickTime's has
        // none, and its first child (hdlr) follows at once.
        final first = _isAscii(moov, s2 + 4, 'hdlr') ? s2 : s2 + 4;
        for (final (t3, s3, e3) in _boxes(moov, first, e2)) {
          if (t3 != 'ilst') continue;
          for (final (item, s4, e4) in _boxes(moov, s3, e3)) {
            final key = _ilstKeys[item];
            if (key == null) continue;
            for (final (t5, s5, e5) in _boxes(moov, s4, e4)) {
              if (t5 == 'data' && e5 - s5 > 8) out.put(key, _utf8(moov.sublist(s5 + 8, e5)));
            }
          }
        }
      }
    }
  }
  return out;
}

// --- Ogg ---------------------------------------------------------------

/// The first [count] packets of the stream whose first page starts the
/// file, each cut at [_maxBlock].
Future<List<Uint8List>> _oggPackets(_Reader r, int count, int serial) async {
  final packets = <Uint8List>[];
  var current = BytesBuilder(copy: false);
  var pos = 0;
  while (packets.length < count && pos + 27 <= r.length) {
    final h = await r.at(pos, 27);
    if (!_isAscii(h, 0, 'OggS')) break;
    final segs = await r.at(pos + 27, h[26]);
    var data = pos + 27 + h[26];
    final pageSerial = _le(h, 14, 4);
    var bodyLen = 0;
    for (final s in segs) {
      bodyLen += s;
    }
    if (pageSerial == serial) {
      final body = await r.at(data, math.min(bodyLen, _maxBlock));
      var o = 0;
      for (final s in segs) {
        if (current.length < _maxBlock && o < body.length) {
          current.add(body.sublist(o, math.min(o + s, body.length)));
        }
        o += s;
        if (s < 255) {
          packets.add(current.toBytes());
          current = BytesBuilder(copy: false);
          if (packets.length == count) break;
        }
      }
    }
    data += bodyLen;
    pos = data;
  }
  return packets;
}

/// The granule position of the stream's last page, read from the file's
/// tail.
Future<int?> _oggLastGranule(_Reader r, int serial) async {
  for (var window = 64 * 1024; ; window *= 4) {
    final from = math.max(0, r.length - window);
    final b = await r.at(from, window);
    for (var o = b.length - 27; o >= 0; o--) {
      if (_isAscii(b, o, 'OggS') && _le(b, o + 14, 4) == serial) {
        final g = _le(b, o + 6, 8);
        if (g >= 0) return g;
      }
    }
    if (from == 0 || window >= _maxBlock) return null;
  }
}

Future<_Found?> _ogg(_Reader r) async {
  final h = await r.at(0, 27);
  if (!_isAscii(h, 0, 'OggS')) return null;
  final serial = _le(h, 14, 4);
  final packets = await _oggPackets(r, 2, serial);
  if (packets.length < 2) return null;
  final id = packets[0];
  final comments = packets[1];
  final out = _Found();
  int rate;
  var preSkip = 0;
  if (_isAscii(id, 1, 'vorbis') && id[0] == 1 && id.length >= 16) {
    rate = _le(id, 12, 4);
    if (_isAscii(comments, 1, 'vorbis') && comments[0] == 3) _vorbisComments(comments, 7, out);
  } else if (_isAscii(id, 0, 'OpusHead') && id.length >= 12) {
    rate = 48000; // Opus granules always count at 48 kHz
    preSkip = _le(id, 10, 2);
    if (_isAscii(comments, 0, 'OpusTags')) _vorbisComments(comments, 8, out);
  } else {
    return null;
  }
  final granule = await _oggLastGranule(r, serial);
  if (granule != null && rate > 0) out.duration = (granule - preSkip) / rate;
  return out;
}
