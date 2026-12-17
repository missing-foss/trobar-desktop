// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// Wire models for the Trobar device API — deliberately mirrors the Android
// client's field names so the server contract stays visibly identical.

class DeviceConfig {
  final String serverUrl;
  final String token;

  const DeviceConfig({required this.serverUrl, required this.token});

  factory DeviceConfig.fromJson(Map<String, dynamic> json) => DeviceConfig(
        serverUrl: (json['server_url'] as String).trim(),
        token: (json['token'] as String).trim(),
      );

  Map<String, dynamic> toJson() => {'server_url': serverUrl, 'token': token};
}

/// The outcome of the last sync, persisted on the card
/// (`.trobar/last_sync.json`) so it survives reopening the card — on any
/// machine, even offline. The desktop app itself keeps no per-device state, so
/// this rides with the card like the pairing config does (#20).
class SyncOutcome {
  final DateTime syncedAt;
  final int downloaded;
  final int deleted;

  /// The server's playlists the sync rewrote because they changed, how
  /// many the server sent, playlists made on the card that the server read,
  /// and those playlists' entries it matched to no track. 0 in an outcome
  /// written before these were kept.
  final int playlists;
  final int serverPlaylists;
  final int devicePlaylists;
  final int unknownEntries;

  /// The first error of the last sync, kept so it's copyable for a bug report
  /// and survives a reopen; null once cleared or on a clean sync.
  final String? error;

  /// What Copy error copies: [error]'s full message, masked as in the sync
  /// log. Null when [error] is all there is (a full card, say), and in an
  /// outcome written before it was kept.
  final String? errorDetail;

  /// The sync was stopped, or the card stopped answering: the counts are
  /// what it did before that, and the status line says "Interrupted".
  final bool interrupted;

  const SyncOutcome({
    required this.syncedAt,
    this.downloaded = 0,
    this.deleted = 0,
    this.playlists = 0,
    this.serverPlaylists = 0,
    this.devicePlaylists = 0,
    this.unknownEntries = 0,
    this.error,
    this.errorDetail,
    this.interrupted = false,
  });

  /// Same outcome with the error dropped (the "Clear" action) — keeps the
  /// timestamp and counts.
  SyncOutcome withoutError() => SyncOutcome(
        syncedAt: syncedAt,
        downloaded: downloaded,
        deleted: deleted,
        playlists: playlists,
        serverPlaylists: serverPlaylists,
        devicePlaylists: devicePlaylists,
        unknownEntries: unknownEntries,
        interrupted: interrupted,
      );

  factory SyncOutcome.fromJson(Map<String, dynamic> json) => SyncOutcome(
        syncedAt: DateTime.parse(json['synced_at'] as String),
        downloaded: json['downloaded'] as int? ?? 0,
        deleted: json['deleted'] as int? ?? 0,
        playlists: json['playlists'] as int? ?? 0,
        serverPlaylists: json['server_playlists'] as int? ?? 0,
        devicePlaylists: json['device_playlists'] as int? ?? 0,
        unknownEntries: json['unknown_entries'] as int? ?? 0,
        error: json['error'] as String?,
        errorDetail: json['error_detail'] as String?,
        interrupted: json['interrupted'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        // #39: store UTC (ISO-8601 with 'Z') — the card is read on other
        // machines in other timezones, so a local, offset-less wall-clock would
        // be misread. _fmtSyncTime converts back to local for display.
        'synced_at': syncedAt.toUtc().toIso8601String(),
        'downloaded': downloaded,
        'deleted': deleted,
        'playlists': playlists,
        'server_playlists': serverPlaylists,
        'device_playlists': devicePlaylists,
        'unknown_entries': unknownEntries,
        if (error != null) 'error': error,
        if (errorDetail != null) 'error_detail': errorDetail,
        if (interrupted) 'interrupted': true,
      };
}

class DeviceInfo {
  final String name;
  final String deviceType;
  final int? maxSizeBytes;

  /// null = no artist pictures; 'small' (~512px) or 'full'.
  final String? artistImages;

  /// The folders to look for at the top of the card, so the server can
  /// suggest a player profile; empty from a server that doesn't know them.
  final List<String> profileMarkers;

  const DeviceInfo({
    required this.name,
    required this.deviceType,
    this.maxSizeBytes,
    this.artistImages,
    this.profileMarkers = const [],
  });

  factory DeviceInfo.fromJson(Map<String, dynamic> json) => DeviceInfo(
        name: json['name'] as String,
        deviceType: json['device_type'] as String? ?? 'sdcard',
        maxSizeBytes: json['max_size_bytes'] as int?,
        artistImages: json['artist_images'] as String?,
        profileMarkers: [
          for (final m in json['profile_markers'] as List? ?? const [])
            if (m is String) m
        ],
      );
}

class TrackChange {
  final int trackId;

  /// Server-computed on-device path — already FAT/Windows-safe (the server's
  /// _fs_segment guarantees it) and already carrying the correct extension
  /// (incl. .mp3 when the server transcodes for a device). Never derive names
  /// locally. The server serves the already-converted bytes, so the client
  /// just downloads whatever it's given — there is no client-side transcode.
  final String relativePath;

  /// The source file's size. For a track the server transcodes for this
  /// device ([transcode]) the file that lands is smaller, by an amount
  /// nobody knows before it's made.
  final int? size;
  final bool transcode;

  /// What the file will take on the card, as the server estimates it: the
  /// transcoded estimate for a track it transcodes, else [size]. Null from
  /// a server too old to send it.
  final int? estimatedSize;

  const TrackChange({
    required this.trackId,
    required this.relativePath,
    this.size,
    this.transcode = false,
    this.estimatedSize,
  });

  factory TrackChange.fromJson(Map<String, dynamic> json) => TrackChange(
        trackId: json['track_id'] as int,
        relativePath: json['relative_path'] as String,
        size: json['size'] as int?,
        transcode: json['transcode'] == true,
        estimatedSize: json['estimated_size'] as int?,
      );
}

/// a server-generated.m3u8 for one playlist assigned to this
/// device. Written at the card root; content lines carry the marker that
/// makes the file recognisably Trobar-managed.
class PlaylistFile {
  final String name;
  final String filename;
  final String content;

  const PlaylistFile(
      {required this.name, required this.filename, required this.content});

  factory PlaylistFile.fromJson(Map<String, dynamic> json) => PlaylistFile(
        name: json['name'] as String,
        filename: json['filename'] as String,
        content: json['content'] as String,
      );
}

/// #239/#77: one row of this device's server-computed fingerprints (GET
/// /api/device/fingerprints), or one row to push back (POST
/// /api/device/provenance) — same wire shape either direction. `path` is
/// the same device_path() form [TrackChange.relativePath] already uses;
/// `fingerprint` is always the SOURCE audio's, even on a transcoding
/// device holding an MP3 — don't try to verify it against the local file,
/// it won't match, by design (see the server's provenance.py docstring).
///
/// `pushed` is NOT part of the wire format — local-only bookkeeping for
/// whether this row has been acknowledged by #80's push, persisted
/// alongside everything else in provenance.json so it survives a restart
/// without re-sending rows the server already has.
class ProvenanceRecord {
  final int trackId;
  final String fingerprint;
  final String path;
  final bool pushed;

  const ProvenanceRecord({
    required this.trackId,
    required this.fingerprint,
    required this.path,
    this.pushed = false,
  });

  ProvenanceRecord copyWith({bool? pushed}) => ProvenanceRecord(
        trackId: trackId,
        fingerprint: fingerprint,
        path: path,
        pushed: pushed ?? this.pushed,
      );

  /// A row as GET /api/device/fingerprints reports it — freshly arrived,
  /// so never yet pushed.
  factory ProvenanceRecord.fromFingerprintJson(Map<String, dynamic> json) =>
      ProvenanceRecord(
        trackId: json['track_id'] as int,
        fingerprint: json['fingerprint'] as String,
        path: json['path'] as String,
      );

  /// The on-disk shape (provenance.json) — the only place `pushed` is
  /// serialized; missing/wrong-type there defaults to false, same
  /// "corrupt means start over" leniency readProvenance already applies
  /// at the file level.
  factory ProvenanceRecord.fromStoredJson(Map<String, dynamic> json) =>
      ProvenanceRecord(
        trackId: json['track_id'] as int,
        fingerprint: json['fingerprint'] as String,
        path: json['path'] as String,
        pushed: json['pushed'] as bool? ?? false,
      );

  Map<String, dynamic> toStoredJson() => {
        'track_id': trackId,
        'fingerprint': fingerprint,
        'path': path,
        'pushed': pushed,
      };

  /// The wire shape for POST /api/device/provenance — no `pushed` field;
  /// the server doesn't know or care about this client's local
  /// bookkeeping.
  Map<String, dynamic> toPushJson() =>
      {'track_id': trackId, 'fingerprint': fingerprint, 'path': path};
}

/// One page of [ProvenanceRecord]s, cursor-paginated on ascending
/// track_id. `nextAfter` null means the cursor walk is done; `pending`
/// can still be > 0 on that last page — those tracks just don't have a
/// server-computed fingerprint YET, not an error.
class FingerprintPage {
  final List<ProvenanceRecord> entries;
  final int? nextAfter;
  final int pending;

  const FingerprintPage(
      {required this.entries, this.nextAfter, required this.pending});

  factory FingerprintPage.fromJson(Map<String, dynamic> json) =>
      FingerprintPage(
        entries: [
          for (final e in json['entries'] as List)
            ProvenanceRecord.fromFingerprintJson(e as Map<String, dynamic>)
        ],
        nextAfter: json['next_after'] as int?,
        pending: json['pending'] as int? ?? 0,
      );
}

/// `pending` here is the server's own count of this device's still-
/// unmatched pushed rows — matching happens in a background job, so this
/// response is immediate and doesn't reflect it settling to 0.
class ProvenancePushResult {
  final int received;
  final int stored;
  final int pending;

  const ProvenancePushResult(
      {required this.received, required this.stored, required this.pending});

  factory ProvenancePushResult.fromJson(Map<String, dynamic> json) =>
      ProvenancePushResult(
        received: json['received'] as int? ?? 0,
        stored: json['stored'] as int? ?? 0,
        pending: json['pending'] as int? ?? 0,
      );
}

/// #82: response to POST /api/device/manifest — how many of the paths this
/// card already held were recognised against the library (`matched`, now
/// marked 'downloaded' server-side) versus not (`unmatched`, content the
/// server doesn't know about).
/// A playlist a person made on the device, as read off the card: its path
/// from the card root and its entries (the non-comment lines), in order.
class DevicePlaylist {
  final String path;
  final List<String> entries;

  const DevicePlaylist({required this.path, required this.entries});

  Map<String, dynamic> toJson() => {'path': path, 'entries': entries};
}

class DevicePlaylistsResult {
  final int playlists;
  final int matched;
  final int unknown;

  const DevicePlaylistsResult(
      {required this.playlists, required this.matched, required this.unknown});

  factory DevicePlaylistsResult.fromJson(Map<String, dynamic> json) =>
      DevicePlaylistsResult(
        playlists: json['playlists'] as int? ?? 0,
        matched: json['matched'] as int? ?? 0,
        unknown: json['unknown'] as int? ?? 0,
      );
}

class ManifestResult {
  final int matched;
  final int unmatched;

  const ManifestResult({required this.matched, required this.unmatched});

  factory ManifestResult.fromJson(Map<String, dynamic> json) => ManifestResult(
        matched: json['matched'] as int? ?? 0,
        unmatched: json['unmatched'] as int? ?? 0,
      );
}

class ChangeSet {
  final List<TrackChange> toDownload;
  final List<TrackChange> toDelete;

  /// What the server believes is already on this device — used only for the
  /// missing-file spot check, never acted on directly.
  final List<TrackChange> downloaded;

  /// every playlist file this device should carry.
  final List<PlaylistFile> playlists;

  /// Tracks on this card whose files left the server's library. The server
  /// never asks to delete them; the person keeps or deletes them. They are
  /// also in [downloaded]. Empty from a server too old to send it.
  final List<TrackChange> gone;

  const ChangeSet({
    required this.toDownload,
    required this.toDelete,
    required this.downloaded,
    this.playlists = const [],
    this.gone = const [],
  });

  factory ChangeSet.fromJson(Map<String, dynamic> json) => ChangeSet(
        toDownload: [
          for (final t in json['to_download'] as List)
            TrackChange.fromJson(t as Map<String, dynamic>)
        ],
        toDelete: [
          for (final t in json['to_delete'] as List)
            TrackChange.fromJson(t as Map<String, dynamic>)
        ],
        downloaded: [
          for (final t in json['downloaded'] as List)
            TrackChange.fromJson(t as Map<String, dynamic>)
        ],
        playlists: [
          for (final t in (json['playlists'] as List? ?? []))
            PlaylistFile.fromJson(t as Map<String, dynamic>)
        ],
        gone: [
          for (final t in (json['gone'] as List? ?? []))
            TrackChange.fromJson(t as Map<String, dynamic>)
        ],
      );
}
