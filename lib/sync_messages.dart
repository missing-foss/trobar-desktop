// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// The sentence a finished sync shows, from its SyncResult: kept out of the
// widget so the choice is testable without driving a whole sync.

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'l10n/gen/app_localizations.dart';
import 'models.dart';
import 'sync_engine.dart';
import 'sync_log.dart';

/// Gigabytes to one decimal, rounded the way that keeps "needs at least X,
/// Y free" true: what's needed up, what's free down. A plain rounding could
/// read "needs at least 1.0 GB, and 1.0 GB is free".
String gbUp(int bytes) => ((bytes / 1e8).ceil() / 10).toStringAsFixed(1);
String gbDown(int bytes) => ((bytes / 1e8).floor() / 10).toStringAsFixed(1);

/// The error a sync reports, or null when it went through: the card being
/// too small or filling up, worded here, before any other first error.
String? syncErrorText(SyncResult result, AppLocalizations l, [List<String> hide = const []]) {
  if (result.cardLost) return l.syncCardLost(result.downloadedCount, result.queued);
  if (result.cancelled) return l.syncStopped(result.downloadedCount);
  final short = result.notEnoughSpace;
  if (short != null) {
    // Nothing downloaded: "what fitted was downloaded" would read oddly.
    if (result.downloadedCount == 0) {
      return l.syncNothingFits(gbUp(short.needed), gbDown(short.free));
    }
    return l.syncNotEnoughSpace(
        gbUp(short.needed), gbDown(short.free), short.leftOut, gbUp(short.leftOutBytes));
  }
  if (result.diskFull) return l.syncCardFull;
  if (result.firstErrorCause case final cause?) {
    return '${result.firstErrorWhere}: ${errorText(cause, l, hide)}';
  }
  return result.firstError;
}

/// What Copy error copies for the error [syncErrorText] words: the first
/// error in full, masked ([errorDetail]); null when the sentence is all
/// there is.
String? syncErrorDetail(SyncResult result, [List<String> hide = const []]) {
  if (result.cardLost || result.cancelled || result.notEnoughSpace != null || result.diskFull) {
    return null;
  }
  if (result.firstErrorCause case final cause?) {
    return '${result.firstErrorWhere}: ${errorDetail(cause, hide)}';
  }
  return null;
}

/// desktop#25: what became of the playlists, or null when the server sent
/// none, the sync rewrote none and read none of the card's own.
///
/// desktop#157: the server's count goes first, so "none rewritten" reads as
/// a playlist left as it was, never as one lost. An outcome saved before the
/// server's count was kept has only the rewritten count.
String? syncPlaylistsLine(SyncOutcome o, AppLocalizations l) {
  if (o.serverPlaylists == 0 && o.playlists == 0 && o.devicePlaylists == 0) return null;
  final counts = [
    if (o.serverPlaylists > 0)
      l.syncServerPlaylists(o.serverPlaylists, o.playlists)
    else if (o.playlists > 0)
      l.syncPlaylistsRewritten(o.playlists),
    if (o.devicePlaylists > 0) l.syncOwnPlaylistsRead(o.devicePlaylists),
  ].join(' · ');
  return [
    counts,
    if (o.unknownEntries > 0) l.syncUnknownEntries(o.unknownEntries),
  ].join(' ');
}

/// The body of the notification a finished sync sends, or null when nothing
/// worth one happened. Entries of the card's playlists that matched nothing
/// count: they wait for the person. Playlists rewritten don't on their own:
/// the server changes them, not the person.
String? syncCompleteBody(SyncOutcome o, AppLocalizations l) {
  if (o.downloaded == 0 && o.deleted == 0 && o.unknownEntries == 0) return null;
  final playlists = syncPlaylistsLine(o, l);
  return [l.syncSummary(o.downloaded, o.deleted), ?playlists].join('\n');
}

/// How a failed request reads on screen: a revoked pairing as what it is and
/// what to do about it, anything else as it was reported.
///
/// A server that can't be reached (no network, a host not found, a
/// connection refused or cut, no answer in time) or that failed (5xx) reads
/// as a plain sentence. Anything else reads as reported, with [hide] and any
/// address masked as in the sync log: what the window shows can be in a
/// screenshot. The full message is [errorDetail]'s, behind Copy error.
String errorText(Object e, AppLocalizations l, [List<String> hide = const []]) =>
    switch (e) {
      ApiException(isRevoked: true) => l.pairingRevoked,
      CardNotConnected() => l.syncCardNotConnected,
      _ when isUnreachable(e) => l.syncServerUnreachable,
      ApiException(statusCode: final int code) when code >= 500 => l.syncServerFailed(code),
      _ => maskForScreen('$e', hide),
    };

/// The server didn't answer: no network, no such host, a refused or cut
/// connection, or no answer in time. A request that timed out is the one
/// [ApiException] with no status.
bool isUnreachable(Object e) =>
    e is SocketException ||
    e is HttpException ||
    e is TimeoutException ||
    e is http.ClientException ||
    (e is ApiException && e.statusCode == null);

/// [e] in full for a bug report, its type first as in the sync log, masked
/// the same way: no token, no server address, no card path.
String errorDetail(Object e, [List<String> hide = const []]) {
  final text = '$e';
  final type = '${e.runtimeType}';
  return maskAddresses(text.startsWith(type) ? text : '$type: $text', hide);
}

/// Whether [e] means the card has to be paired again.
bool isRevoked(Object e) => e is ApiException && e.isRevoked;
