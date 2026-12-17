// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// The sync loop — same shape as the Android SyncEngine: server-computed
// diff in, per-track ack out, files written atomically (.part + rename) so
// an interrupted sync never leaves a half-written track under its real name.

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'api_client.dart';
import 'audio_tags.dart';
import 'card_store.dart';
import 'models.dart';
import 'sync_log.dart';

/// #85: kept aligned with trobar-android's AUDIO_FILE_EXTENSIONS
/// (FolderScan.kt) — both clients talk to the same server-side matcher, so
/// the two lists drifting apart would silently change what "an audio file"
/// means per-client. Update both together if this ever changes. The server
/// scans the same formats; ALAC lives in .m4a (there is no .alac extension).
const audioExtensions = {
  'flac', 'wav', 'aiff', 'aif', 'mp3', 'm4a', 'ogg', 'opus', 'aac',
};

class SyncProgress {
  /// Tracks written to the card so far, of [total].
  final int done;
  final int total;

  /// Which of the [total] is being written now, from 1.
  final int current;
  final String currentPath;

  /// Bytes of the current track on the card, of [fileSize] when known.
  final int fileWritten;
  final int? fileSize;

  /// Bytes of this sync's downloads on the card, of [bytesTotal]: null
  /// when a track's size isn't known.
  final int bytesWritten;
  final int? bytesTotal;

  /// The card's space as measured after the last written track, or null
  /// when not measured during this sync yet.
  final ({int free, int total})? space;

  const SyncProgress(this.done, this.total, this.currentPath,
      {int? current,
      this.fileWritten = 0,
      this.fileSize,
      this.bytesWritten = 0,
      this.bytesTotal,
      this.space})
      : current = current ?? done;
}

class SyncResult {
  final int downloadedCount;
  final int deletedCount;

  /// The server's playlists rewritten on the card because they changed.
  final int playlistCount;

  /// Playlists the server sent for this device, written or not.
  final int serverPlaylistCount;

  /// Playlists made on the device and sent to the server this sync.
  final int devicePlaylistCount;

  /// Entries of those playlists the server matched to no track in the
  /// library; they wait in the web app's unknown-tracks review.
  final int deviceUnknownEntries;
  final String? firstError;

  /// The error behind [firstError], and what it was about: a track's path
  /// on the card, `playlists` or `device playlists`. Kept so the card screen
  /// can word it, and mask its details, rather than show it as thrown.
  final Object? firstErrorCause;
  final String? firstErrorWhere;

  /// Set when the card couldn't hold every download: at least `needed`
  /// bytes against `free`. What fitted was downloaded; `leftOut` tracks of
  /// `leftOutBytes` were not tried. The caller words it.
  final ({int needed, int free, int leftOut, int leftOutBytes})?
      notEnoughSpace;

  /// Set when the card filled up during a download; the remaining
  /// downloads were not tried.
  final bool diskFull;

  /// Set when the caller stopped the sync: what was downloaded stays, the
  /// track in progress was dropped, and nothing after the downloads ran.
  final bool cancelled;

  /// Downloads the server answered with 404: their files left it. Said as
  /// such, never as an error.
  final List<TrackChange> notFound;

  /// Set when the card stopped answering during the downloads (pulled out,
  /// say): [downloadedCount] of [queued] are on it, and nothing after the
  /// downloads ran.
  final bool cardLost;

  /// How many downloads this sync set out to make.
  final int queued;

  const SyncResult({
    this.downloadedCount = 0,
    this.deletedCount = 0,
    this.playlistCount = 0,
    this.serverPlaylistCount = 0,
    this.devicePlaylistCount = 0,
    this.deviceUnknownEntries = 0,
    this.firstError,
    this.firstErrorCause,
    this.firstErrorWhere,
    this.notEnoughSpace,
    this.diskFull = false,
    this.cancelled = false,
    this.notFound = const [],
    this.cardLost = false,
    this.queued = 0,
  });
}

/// Makes [f] reach the card itself, not only the system's write cache: a
/// card pulled out after a plain write loses what was cached, though the
/// write said it succeeded.
Future<void> flushFileToCard(File f) async {
  final raf = await f.open(mode: FileMode.append);
  try {
    await raf.flush();
  } finally {
    await raf.close();
  }
}

/// Folders on a card that the system or Trobar keeps for itself: Trobar's
/// own `.trobar/`, a desktop's trash (`.Trash`, `.Trash-1000`), and what
/// macOS indexes there.
const _systemFolders = {'.trobar', '.Spotlight-V100', '.fseventsd', '.TemporaryItems'};

/// Whether a card path, split into its parts, is something the system put
/// there rather than music or a playlist: inside one of those folders, or a
/// file macOS writes beside each copy (`._name`) or in each folder
/// (`.DS_Store`). No walk of the card counts it. Any other name with a
/// leading dot is a real one: Trobar itself writes an artist such as
/// ".38 Special" to a folder that starts with a dot.
bool isSystemFileOnCard(List<String> parts) {
  for (final d in parts.take(parts.length - 1)) {
    if (_systemFolders.contains(d) || d.startsWith('.Trash')) return true;
  }
  final name = parts.last;
  return name.startsWith('._') || name == '.DS_Store';
}

/// "No space left on device": ENOSPC on Linux and macOS (28), and
/// ERROR_HANDLE_DISK_FULL (39) or ERROR_DISK_FULL (112) on Windows.
bool isDiskFull(Object e) {
  final code = e is FileSystemException ? e.osError?.errorCode : null;
  if (code == null) return false;
  return Platform.isWindows ? (code == 39 || code == 112) : code == 28;
}

/// The card isn't there to sync: its folder is gone, or its `.trobar`
/// pairing can't be read. Nothing is compared, asked or changed.
class CardNotConnected implements Exception {
  @override
  String toString() => 'CardNotConnected';
}

/// Thrown when a server-supplied path would resolve outside the sync root — a
/// '..' component, an absolute path, a Windows drive/UNC prefix, etc. A
/// hostile or compromised Trobar server (pairing is just a URL + token) could
/// otherwise return crafted `relative_path` / playlist `filename` values and
/// write arbitrary files anywhere the desktop user can — shell rc files,
/// desktop autostart entries, SSH authorized_keys — escalating an ordinary
/// sync to code execution. The Android client is immune (SAF treats '..' as a
/// literal child within the granted tree); this closes the desktop-only gap
/// and mirrors the server's own relative_to(root) confinement.
class UnsafePathException implements Exception {
  final String path;
  UnsafePathException(this.path);
  @override
  String toString() => 'unsafe server path rejected: $path';
}

class SyncEngine {
  final ApiClient api;
  final Directory root;

  /// device-level artist pictures: null = off, 'small'/'full'.
  final String? artistImages;

  /// The folders the server asks about at the top of the card
  /// ([DeviceInfo.profileMarkers]); none from a server that doesn't know them.
  final List<String> profileMarkers;

  /// How a playlist file on the card is read: [File.readAsBytes], unless a
  /// test needs a read that fails whoever the process runs as.
  final Future<List<int>> Function(File) readFile;

  /// How a playlist file is written to and deleted from the card, unless a
  /// test needs a write or a delete that fails whoever the process runs as.
  final Future<void> Function(File, List<int>) writePlaylistFile;
  final Future<void> Function(File) deletePlaylistFile;

  /// The card's free space, [volumeSpace] unless a test supplies its own.
  final Future<({int free, int total})?> Function(Directory) space;

  /// How a download waits before trying again; tests don't wait.
  final Future<void> Function(Duration) wait;

  /// Writes a downloaded file through to the card before the server is told
  /// it's there: [flushFileToCard], unless a test records the order.
  final Future<void> Function(File) flushFile;

  /// Tries per track, the first included, before it counts as failed.
  static const downloadAttempts = 3;

  /// This sync's log, when there is one: each track's steps, by id and path.
  final SyncLog? log;

  SyncEngine(this.api, this.root,
      {this.artistImages,
      this.profileMarkers = const [],
      Future<List<int>> Function(File)? readFile,
      Future<void> Function(File, List<int>)? writePlaylistFile,
      Future<void> Function(File)? deletePlaylistFile,
      Future<({int free, int total})?> Function(Directory)? space,
      Future<void> Function(Duration)? wait,
      Future<void> Function(File)? flushFile,
      this.log})
      : readFile = readFile ?? ((f) => f.readAsBytes()),
        writePlaylistFile = writePlaylistFile ?? ((f, b) => f.writeAsBytes(b, flush: true)),
        deletePlaylistFile = deletePlaylistFile ?? ((f) => f.delete()),
        space = space ?? volumeSpace,
        wait = wait ?? ((d) => Future<void>.delayed(d)),
        flushFile = flushFile ?? flushFileToCard;

  /// Whether the card has stopped answering: its folder is gone or can't
  /// be listed. Asked after a write fails, to tell a card pulled out from a
  /// file that couldn't be written.
  /// A card that takes longer than [cardCheckTimeout] to answer counts
  /// as gone: a pulled card can leave the question unanswered for good.
  Future<bool> cardGone() async {
    try {
      if (!await root.exists().timeout(cardCheckTimeout)) return true;
      await root.list(followLinks: false).take(1).toList().timeout(cardCheckTimeout);
      return false;
    } catch (_) {
      return true;
    }
  }

  static const cardCheckTimeout = Duration(seconds: 5);

  /// Worth another try: the server failing (5xx, its "busy transcoding" 503
  /// included), or the connection dropping or stalling. A refusal (4xx) or
  /// a full card is not.
  static bool _retryable(Object e) => e is ApiException
      ? e.statusCode == null || e.statusCode! >= 500
      : e is http.ClientException || e is SocketException || e is HttpException;

  /// One track into [part], tried up to [downloadAttempts] times. An
  /// original resumes from what an earlier try in this same run wrote; a
  /// transcoded track, encoded afresh for each request, starts over. The
  /// wait between tries is what the server asked for, or a few seconds,
  /// never over a minute.
  ///
  /// A [part] already there before the first try is left by a run that
  /// didn't finish (a crash, an unplugged card) and is deleted, not
  /// resumed: the file may have changed on the server since, and a bare
  /// Range would join the old file's head to the new one's tail, at the
  /// right length, with nothing to show for it.
  Future<int> _download(TrackChange t, File part, bool Function()? isCancelled,
      [void Function(int written, int? size)? onWritten]) async {
    if (await part.exists()) await part.delete();
    for (var attempt = 1;; attempt++) {
      final have = attempt > 1 && !t.transcode && await part.exists()
          ? await part.length()
          : 0;
      try {
        return await api.downloadTrack(t.trackId, part,
            resumeFrom: have, cancelled: isCancelled, onWritten: onWritten, cardGone: cardGone);
      } catch (e) {
        if (e is ApiException && e.statusCode == 416) {
          // The part no longer fits the file (it changed on the server):
          // drop it and fetch the whole file.
          await part.delete();
          if (attempt < downloadAttempts) continue;
        }
        if (attempt >= downloadAttempts || !_retryable(e)) rethrow;
        final asked = e is ApiException ? e.retryAfter : null;
        final delay = asked ?? Duration(seconds: 2 * attempt);
        await wait(delay > const Duration(minutes: 1)
            ? const Duration(minutes: 1)
            : delay);
        // A stop asked for during the wait is honoured before the next try.
        if (isCancelled?.call() ?? false) throw SyncCancelled();
      }
    }
  }

  /// Join a server-supplied relative path under [root], REJECTING anything
  /// that would escape it (#11). Throws [UnsafePathException] on an absolute
  /// path, a drive/UNC prefix, or any empty / '.' / '..' component; then
  /// confirms containment against the canonicalised root — the belt-and-braces
  /// catch for whatever the component checks miss (e.g. backslash separators
  /// on Windows). The two write paths (tracks, playlists) share this guard.
  File _fileFor(String relativePath) {
    if (p.isAbsolute(relativePath) || p.rootPrefix(relativePath).isNotEmpty) {
      throw UnsafePathException(relativePath);
    }
    final segments = relativePath.split('/');
    for (final seg in segments) {
      if (seg.isEmpty ||
          seg == '.' ||
          seg == '..' ||
          p.isAbsolute(seg) ||
          p.rootPrefix(seg).isNotEmpty) {
        throw UnsafePathException(relativePath);
      }
    }
    final dest = File(p.joinAll([root.path, ...segments]));
    final rootCanon = p.canonicalize(root.path);
    final destCanon = p.canonicalize(dest.path);
    if (destCanon != rootCanon && !p.isWithin(rootCanon, destCanon)) {
      throw UnsafePathException(relativePath);
    }
    return dest;
  }

  // spot check: tracks the server believes are on the card but
  /// aren't. The caller (UI) asks the user what to do and calls
  /// [ApiClient.resolveMissing] — this only detects.
  Future<List<TrackChange>> findMissing(ChangeSet changes) async {
    // An absent card would find no file at all, and every track would read
    // as missing: one answer would then exclude them all.
    await requireCard();
    final missing = <TrackChange>[];
    // A track no longer on the server is never asked for again: it is the
    // gone question's, whether or not a copy is here.
    final gone = {for (final t in changes.gone) t.trackId};
    for (final t in changes.downloaded) {
      if (gone.contains(t.trackId)) continue;
      try {
        if (!await _fileFor(t.relativePath).exists()) missing.add(t);
      } on UnsafePathException {
        // A crafted server path — never report it as "missing" (that would
        // prompt a re-download of it); ignore it entirely.
      }
    }
    return missing;
  }

  /// [isCancelled] is asked before each track and while one downloads
  /// (see [ApiClient.downloadTrack]): once it answers true the sync stops
  /// there, keeps what it downloaded, drops the track in progress, and
  /// skips what comes after the downloads.
  Future<SyncResult> run(ChangeSet changes,
      {void Function(SyncProgress)? onProgress,
      bool Function()? isCancelled}) async {
    await requireCard();
    var downloaded = 0;
    var deleted = 0;
    String? firstError;
    Object? firstErrorCause;
    String? firstErrorWhere;
    void failed(String where, Object e) {
      if (firstError != null) return;
      firstError = '$where: $e';
      firstErrorCause = e;
      firstErrorWhere = where;
    }

    // A file the card held when it was paired is the person's own, even
    // once the server has matched it to a library track (by its path, or
    // by its tags under the person's own folders): Trobar keeps it, as the
    // card screen said at pairing. The track still leaves the device's
    // list; only the file stays. A list that is there but can't be read (a
    // write cut short) vouches for nothing: this sync deletes nothing and
    // acknowledges nothing, so the server asks again next time.
    final ownFiles = changes.toDelete.isEmpty ? const <String>{} : await readAtPairing(root);
    for (final t in ownFiles == null ? const <TrackChange>[] : changes.toDelete) {
      try {
        final f = _fileFor(t.relativePath);
        final own = ownFiles!.contains(t.relativePath);
        if (!own) {
          if (await f.exists()) await f.delete();
          await _pruneEmptyParents(f);
        }
        await api.ack(t.trackId, 'removed');
        if (!own) deleted++;
        log?.track(own ? 'kept, the person\'s own file' : 'deleted', t);
      } catch (e) {
        log?.track('delete failed', t);
        log?.error('delete', e);
        failed(t.relativePath, e);
      }
    }

    // Before any download, and after the deletions above have freed what
    // they free: when the card can't hold everything, what fits is
    // downloaded, in the order the server sent it, and the rest is said,
    // instead of every download failing on it in turn. A track counts at
    // the server's estimate of its size on the card (a transcoded one's
    // too); one with no figure counts as 0, so this never holds back a
    // track that might fit. No free-space figure (an unsupported platform)
    // means no check.
    int sizeOnCard(TrackChange t) =>
        t.estimatedSize ?? (t.transcode ? 0 : (t.size ?? 0));
    final needed =
        changes.toDownload.fold<int>(0, (sum, t) => sum + sizeOnCard(t));
    final before = needed > 0 ? await space(root) : null;
    var queue = changes.toDownload;
    ({int needed, int free, int leftOut, int leftOutBytes})? notEnoughSpace;
    if (before != null && needed > before.free) {
      final fits = <TrackChange>[];
      var room = before.free;
      var leftOut = 0;
      var leftOutBytes = 0;
      for (final t in changes.toDownload) {
        final size = sizeOnCard(t);
        if (size <= room) {
          fits.add(t);
          room -= size;
        } else {
          leftOut++;
          leftOutBytes += size;
        }
      }
      queue = fits;
      log?.line('not enough space', '$leftOut track(s) left out, $needed bytes needed, ${before.free} free');
      notEnoughSpace = (
        needed: needed,
        free: before.free,
        leftOut: leftOut,
        leftOutBytes: leftOutBytes
      );
    }
    var diskFull = false;
    var cardLost = false;

    final notFound = <TrackChange>[];
    final total = queue.length;
    final bytesTotal = queue.any((t) => t.size == null)
        ? null
        : queue.fold<int>(0, (sum, t) => sum + t.size!);
    var index = 0;
    var bytesBefore = 0; // of the tracks already on the card
    ({int free, int total})? measured;
    var cancelled = false;
    for (final t in queue) {
      if (diskFull || cardLost) break;
      if (isCancelled?.call() ?? false) {
        cancelled = true;
        break;
      }
      index++;
      // A track counts once it's on the card, not when it starts.
      void report(int written, int? size) => onProgress?.call(SyncProgress(
          downloaded, total, t.relativePath,
          current: index,
          fileWritten: written,
          fileSize: size ?? t.size,
          bytesWritten: bytesBefore + written,
          bytesTotal: bytesTotal,
          space: measured));
      report(0, null);
      log?.track('download started', t);
      try {
        // The server serves the already-converted bytes for a transcoding
        // device (the track's relativePath already carries the .mp3
        // extension), so the client just downloads whatever it's given —
        // atomic .part + rename, same as any other track.
        final dest = _fileFor(t.relativePath);
        await dest.parent.create(recursive: true);
        final part = File('${dest.path}.part');
        try {
          final bytes = await _download(t, part, isCancelled, report);
          await part.rename(dest.path);
          // On the card before the server hears of it: a card pulled out
          // just after must not leave a track the server counts as there.
          await flushFile(dest);
          await api.ack(t.trackId, 'downloaded', bytesOnDevice: bytes);
          downloaded++;
          log?.track('download written', t, '$bytes bytes');
          // The card's free space, as it now stands.
          try {
            measured = await space(root) ?? measured;
          } catch (_) {
            // only shown: a card that can't say keeps the last measure
          }
          report(bytes, bytes);
          bytesBefore += bytes;
        } catch (e) {
          try {
            if (await part.exists()) await part.delete();
          } catch (_) {
            // A card that's gone can't have its part removed.
          }
          rethrow;
        }
      } catch (e) {
        if (e is SyncCancelled) {
          log?.track('download stopped', t);
          cancelled = true;
          break;
        }
        if (e is ApiException && e.statusCode == 404) {
          // Its file left the server: no longer on it, not a failure.
          log?.track('not on the server any more', t);
          notFound.add(t);
        } else if (isDiskFull(e)) {
          // Every later download would fail the same way.
          log?.track('download failed, the card is full', t);
          diskFull = true;
        } else if (e is FileSystemException && await cardGone()) {
          // So would every later write, and everything after the downloads.
          log?.track('download failed, the card is gone', t);
          cardLost = true;
        } else {
          log?.track('download failed', t);
          failed(t.relativePath, e);
        }
        log?.error('download', e);
      }
    }

    // Asked once more after the loop, so a stop is seen even when there was
    // nothing to download and the loop never ran.
    if (!cancelled && (isCancelled?.call() ?? false)) cancelled = true;
    if (cardLost) {
      return SyncResult(
          downloadedCount: downloaded,
          deletedCount: deleted,
          cardLost: true,
          queued: total,
          notFound: notFound);
    }
    if (cancelled) {
      return SyncResult(
          downloadedCount: downloaded,
          deletedCount: deleted,
          firstError: firstError,
          firstErrorCause: firstErrorCause,
          firstErrorWhere: firstErrorWhere,
          cancelled: true,
          notFound: notFound);
    }

    var playlistCount = 0;
    try {
      final w = await _writePlaylists(changes.playlists);
      playlistCount = w.written;
      // desktop#157: what each of the server's playlists came to, so a
      // file left alone can't read as a playlist lost.
      log?.line('playlists', '${changes.playlists.length} from the server: '
          '${w.written} rewritten, ${w.unchanged} unchanged, '
          '${w.theirs} left as yours (same name on the card)');
    } catch (e) {
      log?.error('playlists', e);
      failed('playlists', e);
    }

    // After the write, so the set read here is the card as it now stands.
    var devicePlaylistCount = 0;
    var deviceUnknownEntries = 0;
    try {
      final own = await collectUserPlaylists();
      final read = await api.postDevicePlaylists(own);
      if (read != null) {
        devicePlaylistCount = own.length;
        deviceUnknownEntries = read.unknown;
      }
    } catch (e) {
      log?.error('device playlists', e);
      failed('device playlists', e);
    }

    if (artistImages == 'small' || artistImages == 'full') {
      await _downloadArtistImages(small: artistImages == 'small');
    }

    await reportStorage(changes);

    return SyncResult(
      downloadedCount: downloaded,
      deletedCount: deleted,
      playlistCount: playlistCount,
      serverPlaylistCount: changes.playlists.length,
      devicePlaylistCount: devicePlaylistCount,
      deviceUnknownEntries: deviceUnknownEntries,
      firstError: firstError,
      firstErrorCause: firstErrorCause,
      firstErrorWhere: firstErrorWhere,
      notEnoughSpace: notEnoughSpace,
      diskFull: diskFull,
      notFound: notFound,
    );
  }

  /// Tells the server the card's free and total space as they are now, and
  /// what else is in its music folder. [run] does it once its downloads and
  /// deletions are done; the sync does it again after the questions that
  /// follow have deleted files, so the device's card on the server never
  /// shows the space from before them. A failed report never fails the
  /// sync: the numbers are only shown.
  Future<void> reportStorage(ChangeSet changes) async {
    final now = await space(root);
    if (now == null) return;
    try {
      await api.reportStorage(
          freeBytes: now.free,
          totalBytes: now.total,
          foreignBytes: await foreignAudioBytes(changes),
          foundMarkers: profileMarkers.isEmpty ? null : await foundMarkers());
    } catch (_) {
      // shown only, never worth failing a sync over
    }
  }

  /// The tracks no longer on the server, split by whether this card still
  /// holds a copy, with the downloads that answered 404 among those without.
  /// A track is in one list only; a crafted path is in neither.
  Future<({List<TrackChange> held, List<TrackChange> noCopy})> splitGone(
      ChangeSet changes, List<TrackChange> notFound) async {
    final held = <TrackChange>[];
    final noCopy = <TrackChange>[];
    // A card that isn't there finds no file: that must not read as "no
    // copy here", so every one counts as held.
    final present = await cardPresent();
    for (final t in changes.gone) {
      if (!present) {
        held.add(t);
        continue;
      }
      try {
        (await _fileFor(t.relativePath).exists() ? held : noCopy).add(t);
      } on UnsafePathException {
        // never acted on
      }
    }
    final seen = {for (final t in [...held, ...noCopy]) t.trackId};
    for (final t in notFound) {
      if (seen.add(t.trackId)) noCopy.add(t);
    }
    return (held: held, noCopy: noCopy);
  }

  /// Whether this is the paired card, there to be synced: its folder
  /// answers ([cardPresent]) and its `.trobar` pairing reads back. A
  /// mount point left behind empty after the card is pulled out passes the
  /// first and fails the second.
  Future<bool> cardReady() async {
    if (!await cardPresent()) return false;
    try {
      return await readConfig(root) != null;
    } on FileSystemException {
      return false;
    }
  }

  /// Throws [CardNotConnected] unless [cardReady].
  Future<void> requireCard() async {
    if (!await cardReady()) throw CardNotConnected();
  }

  /// Whether the card is there and its folder can be listed.
  Future<bool> cardPresent() async {
    try {
      if (!await root.exists()) return false;
      await root.list(followLinks: false).isEmpty;
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Deletes these copies of tracks no longer on the server; returns the
  /// ones that are gone from the card now (deleted, or already not there),
  /// for the server to be told. One that can't be deleted is left out, for
  /// another try.
  Future<List<TrackChange>> deleteGoneCopies(List<TrackChange> held) async {
    final done = <TrackChange>[];
    // Checked once, up front: on a card that was unplugged, or whose mount
    // went away, every file "doesn't exist", which would read as already
    // gone and tell the server so while the files are all still on it.
    if (!await cardPresent()) return done;
    for (final t in held) {
      File f;
      try {
        f = _fileFor(t.relativePath);
      } on UnsafePathException {
        continue; // never delete through an escaping path
      }
      try {
        if (await f.exists()) {
          await f.delete();
          await _pruneEmptyParents(f);
        }
        done.add(t);
      } on FileSystemException {
        // stays for another try
      }
    }
    return done;
  }

  /// one artist.jpg per artist folder on the card. Walks every
  /// top-level directory (so pictures backfill for artists synced before the
  /// setting was turned on), never overwrites an existing file (a hand-
  /// placed picture always wins), and stays silent on failure — decorative,
  /// never worth failing a sync over.
  Future<void> _downloadArtistImages({required bool small}) async {
    await for (final e in root.list(followLinks: false)) {
      if (e is! Directory) continue;
      final artist = p.basename(e.path);
      if (artist.startsWith('.')) continue;
      final dest = File(p.join(e.path, 'artist.jpg'));
      if (await dest.exists()) continue;
      try {
        final bytes = await api.getArtistImage(artist, small: small);
        if (bytes != null) await dest.writeAsBytes(bytes, flush: true);
      } catch (_) {
        // decorative — ignore
      }
    }
  }

  /// the marker the server writes into every generated playlist;
  /// only files carrying it are ever deleted here.
  static const m3uMarker = '# Generated by Trobar';

  /// Write the device's playlist files and remove Trobar's own that no
  /// longer correspond to an assigned playlist. Trobar's own are those with
  /// [m3uMarker], and those in a player's format (no marker) that still
  /// match what [writtenPlaylistsFileName] recorded Trobar wrote. The user's
  /// own playlist files are never touched. Returns how many files it wrote:
  /// one whose bytes are already on the card isn't written or counted.
  /// Writes the server's playlists to the card. Of those it could place:
  /// [written] were rewritten because their bytes changed, [unchanged]
  /// already matched, and [theirs] were left alone because a playlist the
  /// person made has the same name.
  Future<({int written, int unchanged, int theirs})> _writePlaylists(
      List<PlaylistFile> playlists) async {
    final expected = <String>{};
    final recorded = await readWrittenPlaylists(root) ?? const <String, Set<String>>{};
    // What the card's record says while this runs. It is saved before each
    // rewrite of an unmarked file, accepting both its old and its new bytes,
    // so a sync that fails at any point (a full card, a card pulled out, a
    // stop) leaves every file Trobar wrote vouched for: the write that failed
    // left the old bytes or the new ones, and the record accepts both.
    final working = {for (final e in recorded.entries) e.key: {...e.value}};
    final record = <String, Set<String>>{};
    var written = 0;
    var unchanged = 0;
    var theirs = 0;
    for (final pl in playlists) {
      File f;
      try {
        f = _fileFor(pl.filename); // #11: same path-traversal guard as tracks
      } on UnsafePathException {
        continue; // skip a crafted playlist filename, keep writing the rest
      }
      expected.add(pl.filename);
      final current = await f.exists() ? await f.readAsBytes() : null;
      // A playlist the person made, under the same name: theirs stays, and
      // the Trobar one isn't written this sync.
      if (current != null && !_ownsPlaylist(pl.filename, current, recorded)) {
        theirs++;
        continue;
      }
      final bytes = utf8.encode(pl.content);
      final stamp = contentStamp(bytes);
      // Recorded only when the format carries no marker: a marked file
      // speaks for itself.
      final unmarked = !_isTrobarManaged(pl.content);
      if (current == null || contentStamp(current) != stamp) {
        if (unmarked) {
          working[pl.filename] = {...?working[pl.filename], stamp};
          await writeWrittenPlaylists(root, working);
        }
        await f.parent.create(recursive: true);
        await writePlaylistFile(f, bytes);
        // Counted only when written: an unchanged file isn't touched.
        written++;
      } else {
        unchanged++;
      }
      if (unmarked) record[pl.filename] = {stamp};
    }
    await for (final e in root.list(followLinks: false)) {
      if (e is! File || !e.path.toLowerCase().endsWith('.m3u8')) continue;
      final name = p.basename(e.path);
      if (expected.contains(name)) continue;
      try {
        final head = await e
            .openRead(0, 256)
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        if (head.contains(m3uMarker)) await e.delete();
      } on FileSystemException {
        // unreadable — leave it alone
      }
    }
    // Recorded files no longer assigned: deleted while they still match
    // what Trobar wrote. One edited since is the person's, and stays. If the
    // sync stops after a delete and before the record below is saved, the
    // record still names a file that is gone, which matches nothing: harmless.
    // A file that can't be read or deleted keeps its entry, so it is still
    // Trobar's to delete next time.
    for (final entry in recorded.entries) {
      if (expected.contains(entry.key)) continue;
      try {
        final f = _fileFor(entry.key);
        if (await f.exists() && entry.value.contains(contentStamp(await f.readAsBytes()))) {
          await deletePlaylistFile(f);
        }
      } on UnsafePathException {
        // never delete through an escaping path
      } on FileSystemException {
        record[entry.key] = entry.value;
      }
    }
    // Narrowed to what is on the card now. Until this is saved, the wider
    // working record stands, which accepts every file written above.
    await writeWrittenPlaylists(root, record);
    return (written: written, unchanged: unchanged, theirs: theirs);
  }

  /// Whether the playlist file at [rel], holding [bytes], is Trobar's: it
  /// carries [m3uMarker], or it is exactly what [recorded] says Trobar wrote.
  static bool _ownsPlaylist(String rel, List<int> bytes, Map<String, Set<String>> recorded) =>
      _isTrobarManaged(_decode(bytes)) || (recorded[rel]?.contains(contentStamp(bytes)) ?? false);

  /// Which of [profileMarkers] are folders at the top of the card, compared
  /// without case (FAT and exFAT cards don't keep it), in the server's own
  /// spelling.
  Future<List<String>> foundMarkers() async {
    final folders = <String>{};
    await for (final e in root.list(followLinks: false)) {
      if (e is Directory) folders.add(p.basename(e.path).toLowerCase());
    }
    return [for (final m in profileMarkers) if (folders.contains(m.toLowerCase())) m];
  }

  static bool _isTrobarManaged(String text) {
    final lines = const LineSplitter().convert(text); // a BOM only touches line 1
    return lines.length > 1 && lines[1].trim() == m3uMarker;
  }

  static const _playlistExtensions = {'.m3u', '.m3u8'};

  /// Whether [file] is one of Trobar's own playlists. One that can't be read
  /// counts as the user's: never offered for deletion on a guess.
  Future<bool> _isTrobarPlaylist(File file) async {
    try {
      return _ownsPlaylist(p.split(p.relative(file.path, from: root.path)).join('/'),
          await readFile(file), await readWrittenPlaylists(root) ?? const {});
    } on FileSystemException {
      return false;
    }
  }

  /// Every playlist on the card a person made: .m3u and .m3u8 files,
  /// except those whose second line is [m3uMarker] (Trobar's own, the same
  /// line the server's .m3u reader checks), and except anything under a
  /// name starting with a dot: `.trobar/`, hidden folders, and the `._`
  /// files macOS writes beside every file on a FAT or exFAT card. Entries
  /// are the non-blank, non-comment lines, as written; the server resolves
  /// them. A file that isn't valid UTF-8 is read as Latin-1, the usual
  /// encoding of an older .m3u.
  ///
  /// All or nothing: the server removes any playlist missing from an
  /// upload, so a file that can't be read throws, rather than being left
  /// out and its playlist deleted with its settings and mirrors.
  Future<List<DevicePlaylist>> collectUserPlaylists() async {
    final found = <DevicePlaylist>[];
    final recorded = await readWrittenPlaylists(root) ?? const <String, Set<String>>{};
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      if (!_playlistExtensions.contains(p.extension(e.path).toLowerCase())) continue;
      final parts = p.split(p.relative(e.path, from: root.path));
      if (isSystemFileOnCard(parts)) continue;
      final List<int> bytes;
      try {
        bytes = await readFile(e);
      } on FileSystemException catch (err) {
        throw FileSystemException(
            "can't read ${parts.join('/')}, so no playlists were sent this sync", err.path, err.osError);
      }
      if (_ownsPlaylist(parts.join('/'), bytes, recorded)) continue;
      final text = _decode(bytes);
      found.add(DevicePlaylist(path: parts.join('/'), entries: [
        // trim() also drops a BOM on the first line.
        for (final line in const LineSplitter().convert(text))
          if (line.trim().isNotEmpty && !line.trim().startsWith('#')) line.trim()
      ]));
    }
    found.sort((a, b) => a.path.compareTo(b.path));
    return found;
  }

  static String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// Files on the card no current track claims: old-extension leftovers
  /// after a transcode-format change, stray.part files, or
  /// anything else. `.trobar/` is never considered, and neither is a
  /// playlist the user made on the card ([collectUserPlaylists] uploads it
  /// as theirs; offering to delete it straight after would undo that).
  /// Only Trobar's own playlist files can be leftovers. Detection only — the
  /// UI confirms with the user before [deleteOrphans]; a DAP card may
  /// legitimately hold music the user put there by hand. Nor is anything
  /// that was already on the card when it was paired ([recordAtPairing]):
  /// that was the person's before Trobar wrote a byte.
  Future<List<String>> findOrphans(ChangeSet changes) =>
      _unclaimedFiles(changes, honourAtPairing: true);

  /// Every file on the card nothing claims yet, the at-pairing list
  /// ignored: what [collectManifestPaths] and [recordAtPairing] read, so a
  /// manifest retried after a failed upload still sends what's there.
  /// What the system keeps on the card ([isSystemFileOnCard]) is never
  /// among them.
  Future<List<String>> _unclaimedFiles(ChangeSet changes, {required bool honourAtPairing}) async {
    // Kept here after their files left the server: the person's own now. A
    // kept list that can't be read asks about no stray at all this time,
    // rather than offer every kept file for deletion. The same goes for the
    // list of what was on the card at pairing.
    final kept = await readKept(root);
    if (kept == null) return const [];
    final atPairing = honourAtPairing ? await readAtPairing(root) : const <String>{};
    if (atPairing == null) return const [];
    final expected = <String>{
      ...kept,
      ...atPairing,
      for (final t in changes.downloaded) t.relativePath,
      for (final t in changes.toDownload) t.relativePath,
      for (final pl in changes.playlists) pl.filename,
    };
    final orphans = <String>[];
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final parts = p.split(p.relative(e.path, from: root.path));
      if (isSystemFileOnCard(parts)) continue;
      // artist.jpg is written by the artist-images feature —
      // and a hand-placed one is deliberate either way.
      if (parts.last == 'artist.jpg') continue;
      final rel = parts.join('/');
      if (expected.contains(rel)) continue;
      if (_playlistExtensions.contains(p.extension(e.path).toLowerCase()) &&
          !await _isTrobarPlaylist(e)) {
        continue;
      }
      orphans.add(rel);
    }
    orphans.sort();
    return orphans;
  }

  /// The bytes of audio on the card that Trobar doesn't manage: every audio
  /// file except the tracks the server counts itself ([ChangeSet.downloaded]
  /// and this sync's [ChangeSet.toDownload]). A library copied by hand and
  /// the files kept after leaving the server count; what the system keeps
  /// on the card ([isSystemFileOnCard]) doesn't. The server shows it on
  /// the device's storage bar, counts it in the folder's use against the
  /// music size limit, and auto-fit fills only what it leaves. Null when the
  /// card can't be read: not measured is not 0.
  Future<int?> foreignAudioBytes(ChangeSet changes) async {
    final managed = <String>{
      for (final t in changes.downloaded) t.relativePath,
      for (final t in changes.toDownload) t.relativePath,
    };
    var total = 0;
    try {
      await for (final e in root.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final parts = p.split(p.relative(e.path, from: root.path));
        if (isSystemFileOnCard(parts)) continue;
        if (!audioExtensions.contains(p.extension(e.path).replaceFirst('.', '').toLowerCase())) continue;
        if (managed.contains(parts.join('/'))) continue;
        total += await e.length();
      }
    } on FileSystemException {
      return null;
    }
    return total;
  }

  /// #82: every audio file already on the card, as manifest-upload
  /// candidates for a freshly (re-)paired device the server has no record
  /// of yet — most commonly a card whose `.trobar/` was lost (metadata
  /// corruption, a cleared hidden folder) while the music itself survived,
  /// forcing re-enrollment under a brand-new device id. Reuses
  /// [findOrphans]' own walk with an empty [ChangeSet]: nothing is
  /// "expected" yet, so everything it would otherwise flag as a leftover is
  /// a candidate — but findOrphans is deliberately unfiltered (right for
  /// orphan *detection*, where a hand-placed file matters too), so #85
  /// narrows the result here rather than changing that walk: only
  /// [audioExtensions] go to the server, not playlists Trobar itself wrote
  /// or unrelated files the user put on the card by hand. Both because the
  /// server doesn't need those paths, and because record_device_manifest's
  /// `unmatched` count is a diagnostic someone reads after a recovery
  /// didn't go as expected — inflated by non-audio files, it stops meaning
  /// "Trobar files the server couldn't place".
  Future<List<String>> collectManifestPaths() async {
    final all = await _unclaimedFiles(
        const ChangeSet(toDownload: [], toDelete: [], downloaded: []), honourAtPairing: false);
    return [
      for (final path in all)
        if (audioExtensions.contains(p.extension(path).replaceFirst('.', '').toLowerCase()))
          path
    ];
  }

  /// The tags of these files, for the manifest: the server matches a file
  /// whose path it doesn't know by them, so a library copied onto the card
  /// by hand isn't downloaded a second time. A file whose tags can't be
  /// read is left out; its path still goes in the manifest.
  /// Tags already read are taken from the card's tag cache when the file's
  /// size and modification time haven't changed, and the cache is rewritten
  /// with this call's files only.
  Future<List<Map<String, Object?>>> readManifestTags(List<String> relativePaths) async {
    final cache = await readTagCache(root);
    final fresh = <String, Map<String, Object?>>{};
    final out = <Map<String, Object?>>[];
    for (final rel in relativePaths) {
      final f = _fileFor(rel);
      final FileStat stat;
      try {
        stat = await f.stat();
      } catch (_) {
        continue;
      }
      if (stat.type != FileSystemEntityType.file) continue;
      final mtime = stat.modified.millisecondsSinceEpoch;
      var entry = cache[rel];
      if (entry == null || entry['size'] != stat.size || entry['mtime'] != mtime) {
        final t = await readAudioTags(f);
        entry = {
          'size': stat.size, 'mtime': mtime,
          if (t != null) ...{'artist': t.artist, 'album': t.album, 'title': t.title, 'duration': t.duration},
        };
      }
      fresh[rel] = entry;
      if (entry['artist'] == null) continue;
      out.add({'path': rel, 'artist': entry['artist'], 'album': entry['album'], 'title': entry['title'],
        'duration': entry['duration']});
    }
    try {
      await writeTagCache(root, fresh);
    } catch (_) {
      // A cache that can't be written only means reading again next time.
    }
    return out;
  }

  /// The audio files on the card Trobar doesn't manage: those
  /// [foreignAudioBytes] counts, by path.
  Future<List<String>> foreignAudioPaths(ChangeSet changes) async {
    final managed = <String>{
      for (final t in changes.downloaded) t.relativePath,
      for (final t in changes.toDownload) t.relativePath,
    };
    final out = <String>[];
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final parts = p.split(p.relative(e.path, from: root.path));
      if (isSystemFileOnCard(parts)) continue;
      if (!audioExtensions.contains(p.extension(e.path).replaceFirst('.', '').toLowerCase())) continue;
      final rel = parts.join('/');
      if (!managed.contains(rel)) out.add(rel);
    }
    out.sort();
    return out;
  }

  /// Before downloading [changes]: tells the server what audio on the card
  /// Trobar didn't put there, with its tags, so a track the person already
  /// has isn't downloaded beside it ([ApiClient.postHeld]). Whether the
  /// server matched any, so the caller asks for its changes again. Says
  /// nothing, and asks nothing, when there's nothing to download or no such
  /// file; a server too old for it, or one that fails, changes nothing.
  Future<bool> reportHeld(ChangeSet changes) async {
    if (changes.toDownload.isEmpty) return false;
    try {
      final paths = await foreignAudioPaths(changes);
      if (paths.isEmpty) return false;
      final matched = await api.postHeld(paths, await readManifestTags(paths));
      return (matched ?? 0) > 0;
    } catch (_) {
      return false;
    }
  }

  /// Every file on the card at pairing, recorded as the person's own so
  /// the stray-file question never offers it for deletion. Run once, when
  /// a newly paired card is first opened.
  Future<void> recordAtPairing() async {
    await addAtPairing(root, await _unclaimedFiles(
        const ChangeSet(toDownload: [], toDelete: [], downloaded: []), honourAtPairing: false));
  }

  /// The total size, in bytes, of these files on the card; one that can't
  /// be read counts as 0.
  Future<int> sizeOf(List<String> relativePaths) async {
    var total = 0;
    for (final rel in relativePaths) {
      try {
        total += await _fileFor(rel).length();
      } catch (_) {}
    }
    return total;
  }

  /// How many of them it deleted (a file already gone isn't counted).
  Future<int> deleteOrphans(List<String> relativePaths) async {
    var deleted = 0;
    for (final rel in relativePaths) {
      File f;
      try {
        f = _fileFor(rel);
      } on UnsafePathException {
        continue; // never delete through an escaping path
      }
      if (await f.exists()) {
        await f.delete();
        deleted++;
      }
      await _pruneEmptyParents(f);
    }
    return deleted;
  }

  /// After deleting a track, drop now-empty Album/Artist folders so removed
  /// selections don't leave a skeleton tree the DAP still browses into.
  Future<void> _pruneEmptyParents(File f) async {
    var dir = f.parent;
    while (dir.path != root.path &&
        p.isWithin(root.path, dir.path) &&
        await dir.exists() &&
        await dir.list().isEmpty) {
      await dir.delete();
      dir = dir.parent;
    }
  }
}
