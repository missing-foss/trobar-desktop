// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// What a sync did, line by line, in a file a person can find and attach to
// a report: one file per sync in a `logs` folder next to the app's settings,
// the last [SyncLog.keep] kept. A track is named by its id and its path on
// the card. Never in it: the token, the server's address, or anything read
// from the files themselves. Writing the log never fails a sync.

import 'dart:io';

import 'package:path/path.dart' as p;

import 'models.dart';

/// What a card's sync log must never show: its token, its server's address,
/// and where the card sits on this computer, which can name the person.
List<String> syncLogHide(DeviceConfig config, Directory root) =>
    [config.token, config.serverUrl, root.path];

/// [text] with every string in [hide] (see [syncLogHide]) replaced by
/// `<hidden>`, and any address an error message carries blanked by its
/// shape: a URL, a host lookup, a socket's address and port. The log, the
/// card screen's error line and the copied error all go through this.
String maskAddresses(String text, [List<String> hide = const []]) {
  var s = text;
  for (final h in hide) {
    if (h.isNotEmpty) s = s.replaceAll(h, '<hidden>');
  }
  return s
      .replaceAll(RegExp(r'[a-zA-Z][a-zA-Z0-9+.-]*://\S+'), '<address>')
      .replaceAll(RegExp(r"host lookup: '[^']*'"), "host lookup: '<address>'")
      .replaceAll(RegExp(r'address = [^,)\s]+'), 'address = <address>')
      .replaceAll(RegExp(r'port = \d+'), 'port = <port>');
}

/// [text] masked for the screen, stricter than [maskAddresses]: a URL goes
/// whole, path included, before [hide] is applied, so no request path is
/// left behind either. What the window shows can end up in a screenshot.
String maskForScreen(String text, [List<String> hide = const []]) =>
    maskAddresses(maskAddresses(text), hide);

class SyncLog {
  SyncLog._(this.file, this._sink, this._hide, this._clock);

  /// How many syncs' files are kept; older ones go when a sync starts.
  static const keep = 20;

  /// This sync's file.
  final File file;
  final IOSink _sink;
  final List<String> _hide;
  final DateTime Function() _clock;
  var _closed = false;

  /// Starts a sync's log in [dir], removing the oldest so that, with this
  /// one, at most [keep] are left. [hide] lists what must never appear, the
  /// token and the server's address among them. Null when the folder can't
  /// be written: the sync goes on without a log.
  static Future<SyncLog?> start(Directory dir,
      {List<String> hide = const [], DateTime Function()? clock}) async {
    final now = clock ?? DateTime.now;
    try {
      await dir.create(recursive: true);
      await _prune(dir, keep - 1);
      final stamp = _stamp(now());
      var file = File(p.join(dir.path, 'sync-$stamp.log'));
      for (var n = 2; await file.exists(); n++) {
        file = File(p.join(dir.path, 'sync-$stamp-$n.log'));
      }
      final sink = file.openWrite();
      return SyncLog._(file, sink, [for (final h in hide) if (h.isNotEmpty) h], now);
    } catch (_) {
      return null;
    }
  }

  /// The syncs' files in [dir], oldest first: by the time in their names,
  /// then by the count a later sync in the same second adds (none is the
  /// first). Sorting the names as text would put `…-03-2.log` before
  /// `…-03.log`, since `-` sorts before `.`, and `-10` before `-2`.
  static Future<List<File>> files(Directory dir) async {
    if (!await dir.exists()) return [];
    final all = [
      await for (final e in dir.list())
        if (e is File && p.basename(e.path).startsWith('sync-') && e.path.endsWith('.log')) e
    ]..sort(_byTime);
    return all;
  }

  static final _name = RegExp(r'^sync-(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2})(?:-(\d+))?\.log$');

  static int _byTime(File a, File b) {
    final na = p.basename(a.path), nb = p.basename(b.path);
    final ma = _name.firstMatch(na), mb = _name.firstMatch(nb);
    final byStamp = (ma?.group(1) ?? na).compareTo(mb?.group(1) ?? nb);
    if (byStamp != 0) return byStamp;
    int count(RegExpMatch? m) => int.tryParse(m?.group(2) ?? '') ?? 1;
    return count(ma).compareTo(count(mb));
  }

  static Future<void> _prune(Directory dir, int leave) async {
    final all = await files(dir);
    for (final f in all.take(all.length > leave ? all.length - leave : 0)) {
      try {
        await f.delete();
      } catch (_) {
        // one that can't go stays; the next sync tries again
      }
    }
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _stamp(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)}_${_two(t.hour)}-${_two(t.minute)}-${_two(t.second)}';

  static String _time(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

  /// [text] with the server's address and the token taken out, and any
  /// address an error message carries: a resolved one is not the
  /// configured URL, so it is blanked by its shape too. The bare host name
  /// is blanked only by its shape: hidden everywhere, a host named like a
  /// folder would blank that folder in every track's path.
  String clean(String text) => maskAddresses(text, _hide);

  /// One line: the time, the step, and what it's about.
  void line(String step, [String detail = '']) {
    if (_closed) return;
    try {
      final rest = detail.isEmpty ? '' : ' ${clean(detail)}';
      _sink.writeln('${_time(_clock())} $step$rest');
    } catch (_) {
      // never fails the sync
    }
  }

  /// A line about a track: its id and its path on the card.
  void track(String step, TrackChange t, [String detail = '']) =>
      line(step, '#${t.trackId} ${t.relativePath}${detail.isEmpty ? '' : ' $detail'}');

  /// An error: where, its type and its message.
  void error(String where, Object e) {
    final text = '$e';
    final type = '${e.runtimeType}';
    line('error', '$where: ${text.startsWith(type) ? text : '$type: $text'}');
  }

  /// The end, with what came of the sync.
  Future<void> close(String result) async {
    line('end', result);
    _closed = true;
    try {
      await _sink.flush();
      await _sink.close();
    } catch (_) {
      // a log cut short is still a log
    }
  }
}
