// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// Card discovery + pairing config. The pairing token lives ON the card
// (.trobar/device.json at its root, decided on): plug the card into
// any machine running this app and it syncs as the right device. The app
// itself keeps no per-device state.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import 'models.dart';
import 'windows_volume.dart';

const configDirName = '.trobar';
const configFileName = 'device.json';
const syncStateFileName = 'last_sync.json';
// #239/#77: same reasoning as the pairing file above — this is per-device
// identity (the server's own record of what this card's tracks are),
// which the app itself keeps none of, so it rides with the card too.
// sync_engine.dart's orphan scan already excludes the whole configDirName,
// so this needs no exclusion of its own.
const provenanceFileName = 'provenance.json';
// #84: existence-only marker — set right after pairing, cleared only once
// the manifest handshake (source_of_truth + POST /api/device/manifest)
// completes. Persisted on the card rather than an in-memory app flag for
// the same two reasons provenance lives here (#81): it survives a network
// failure at pairing time (checked on every card open, not just the fresh
// one, so a failed attempt just retries next time instead of permanently
// forfeiting the re-download-avoidance win), and it survives the card
// being paired on one machine and later opened on another. Already
// excluded from the orphan scan along with the rest of configDirName.
const manifestPendingFileName = 'manifest_pending';
// Files on this card that were kept after they left the server's library:
// Trobar no longer syncs them, and its stray-file check must not offer
// them for deletion either. Rides with the card, like the files.
const keptFileName = 'kept.json';
// Every file that was on this card when it was paired: the person's own,
// put there before Trobar, which the stray-file check must never offer for
// deletion. Rides with the card, like kept.json.
const atPairingFileName = 'at_pairing.json';

/// The playlist files Trobar wrote on this card in a player's own format,
/// which carries no marker line: each path, relative to the card root, with
/// the [contentStamp] of what was written. Trobar replaces or deletes such
/// a file only while it still matches; one edited on the player is the
/// person's from then on. While a file is being rewritten its entry holds
/// both the old stamp and the new one, so a sync cut short between the two
/// writes never leaves a file of Trobar's that the record doesn't vouch for.
const writtenPlaylistsFileName = 'written_playlists.json';

File configFileFor(Directory root) =>
    File(p.join(root.path, configDirName, configFileName));

File syncStateFileFor(Directory root) =>
    File(p.join(root.path, configDirName, syncStateFileName));

File provenanceFileFor(Directory root) =>
    File(p.join(root.path, configDirName, provenanceFileName));

File manifestPendingFileFor(Directory root) =>
    File(p.join(root.path, configDirName, manifestPendingFileName));

File keptFileFor(Directory root) => File(p.join(root.path, configDirName, keptFileName));

File atPairingFileFor(Directory root) => File(p.join(root.path, configDirName, atPairingFileName));
File writtenPlaylistsFileFor(Directory root) =>
    File(p.join(root.path, configDirName, writtenPlaylistsFileName));

/// A short stamp of [bytes]: their length and a 64-bit FNV-1a hash, in
/// unsigned hex. It only tells whether a file is still exactly what Trobar
/// wrote, not a secret, so no cryptographic hash is needed.
String contentStamp(List<int> bytes) {
  var hash = 0xcbf29ce484222325;
  for (final b in bytes) {
    hash ^= b;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  // A Dart int is signed 64-bit: read it as unsigned before printing.
  return '${bytes.length}:${BigInt.from(hash).toUnsigned(64).toRadixString(16).padLeft(16, '0')}';
}

/// The card's written-playlists record ([writtenPlaylistsFileName]): empty
/// when there is none, null when it can't be read, which the caller treats
/// as empty: then no file is taken for Trobar's, so none is replaced or
/// deleted on a guess.
Future<Map<String, Set<String>>?> readWrittenPlaylists(Directory root) async {
  final f = writtenPlaylistsFileFor(root);
  try {
    if (!await f.exists()) return {};
    final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    return {
      for (final e in (json['files'] as Map<String, dynamic>? ?? {}).entries)
        e.key: {for (final s in e.value as List) s as String}
    };
  } catch (_) {
    return null;
  }
}

/// Replaces the record with [files]. One that couldn't be read is kept aside
/// as written_playlists.json.unreadable first, never silently overwritten.
Future<void> writeWrittenPlaylists(Directory root, Map<String, Set<String>> files) async {
  final f = writtenPlaylistsFileFor(root);
  if (await readWrittenPlaylists(root) == null) await f.rename('${f.path}.unreadable');
  if (files.isEmpty) {
    if (await f.exists()) await f.delete();
    return;
  }
  await f.parent.create(recursive: true);
  final sorted = {
    for (final e in files.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
      e.key: e.value.toList()
  };
  // Written beside it and renamed over it, as the tag cache is: a save cut
  // short leaves the previous record whole. A torn record would read as
  // unreadable, and take none of Trobar's files for its own.
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString('${jsonEncode({'files': sorted})}\n', flush: true);
  await tmp.rename(f.path);
}

/// The paths kept on this card after their files left the server, relative
/// to the card root: empty when there are none, null when the list is there
/// but can't be read (a caller then assumes nothing). Never throws.
Future<Set<String>?> readKept(Directory root) async {
  final f = keptFileFor(root);
  try {
    if (!await f.exists()) return {};
    final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    return {for (final e in json['paths'] as List? ?? []) e as String};
  } catch (_) {
    return null;
  }
}

/// Adds [paths] to the card's kept list. One that can't be read is kept
/// aside as kept.json.unreadable, never silently overwritten.
Future<void> addKept(Directory root, Iterable<String> paths) async {
  final f = keptFileFor(root);
  final had = await readKept(root);
  if (had == null) await f.rename('${f.path}.unreadable');
  final all = {...?had, ...paths}.toList()..sort();
  await f.parent.create(recursive: true);
  await f.writeAsString('${jsonEncode({'paths': all})}\n', flush: true);
}

/// The paths that were on this card when it was paired, relative to the
/// card root: empty when there were none, null when the list is there but
/// can't be read (a caller then assumes nothing). Never throws.
Future<Set<String>?> readAtPairing(Directory root) async {
  final f = atPairingFileFor(root);
  try {
    if (!await f.exists()) return {};
    final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    return {for (final e in json['paths'] as List? ?? []) e as String};
  } catch (_) {
    return null;
  }
}

/// Adds [paths] to the card's at-pairing list. One that can't be read is
/// kept aside as at_pairing.json.unreadable, never silently overwritten.
Future<void> addAtPairing(Directory root, Iterable<String> paths) async {
  final f = atPairingFileFor(root);
  final had = await readAtPairing(root);
  if (had == null) await f.rename('${f.path}.unreadable');
  final all = {...?had, ...paths}.toList()..sort();
  await f.parent.create(recursive: true);
  await f.writeAsString('${jsonEncode({'paths': all})}\n', flush: true);
}

/// #84: set at pairing — see [manifestPendingFileName] for why this lives
/// on the card. A no-op body; presence alone is the signal.
Future<void> markManifestPending(Directory root) async {
  final f = manifestPendingFileFor(root);
  await f.parent.create(recursive: true);
  await f.writeAsBytes(const [], flush: true);
}

Future<bool> manifestPending(Directory root) =>
    manifestPendingFileFor(root).exists();

Future<void> clearManifestPending(Directory root) async {
  final f = manifestPendingFileFor(root);
  if (await f.exists()) await f.delete();
}

/// The last sync's outcome, persisted alongside the pairing config so it
/// travels with the card and shows on reopen (#20). Missing/corrupt → null.
Future<SyncOutcome?> readSyncOutcome(Directory root) async {
  final f = syncStateFileFor(root);
  try {
    if (!await f.exists()) return null;
    return SyncOutcome.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>);
  } catch (_) {
    // #40: never throws. Beyond a missing/corrupt file (FormatException /
    // FileSystemException), valid-JSON-but-wrong-shape (a non-object, or a
    // field of the wrong type) throws a TypeError from the casts in fromJson —
    // all of it means "no usable outcome", so fall back to null.
    return null;
  }
}

Future<void> writeSyncOutcome(Directory root, SyncOutcome outcome) async {
  final f = syncStateFileFor(root);
  await f.parent.create(recursive: true);
  await f.writeAsString('${jsonEncode(outcome.toJson())}\n', flush: true);
}

Future<DeviceConfig?> readConfig(Directory root) async {
  final f = configFileFor(root);
  if (!await f.exists()) return null;
  try {
    return DeviceConfig.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>);
  } on FormatException {
    return null;
  }
}

Future<void> writeConfig(Directory root, DeviceConfig config) async {
  final f = configFileFor(root);
  await f.parent.create(recursive: true);
  await f.writeAsString('${jsonEncode(config.toJson())}\n', flush: true);
  // #12: the token is plaintext by design (it must travel with the card), but
  // tighten perms to 0600 where the filesystem supports them — cheap
  // defense-in-depth so it isn't world-readable on a shared machine. A no-op on
  // FAT/exFAT cards and on Windows; the portability model is unchanged. See
  // SECURITY.md.
  if (!Platform.isWindows) {
    try {
      await Process.run('chmod', ['600', f.path]);
    } catch (_) {
      // FAT/exFAT or a restricted environment — best-effort only.
    }
  }
}

/// #77: this device's local provenance cache, keyed by track_id —
/// missing/corrupt → empty map, never throws (same defensive handling as
/// [readConfig]/[readSyncOutcome] above).
Future<Map<int, ProvenanceRecord>> readProvenance(Directory root) async {
  final f = provenanceFileFor(root);
  if (!await f.exists()) return {};
  try {
    final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    final list = json['entries'] as List? ?? [];
    final out = <int, ProvenanceRecord>{};
    for (final e in list) {
      final record =
          ProvenanceRecord.fromStoredJson(e as Map<String, dynamic>);
      out[record.trackId] = record;
    }
    return out;
  } catch (_) {
    return {};
  }
}

Future<void> writeProvenance(
    Directory root, Map<int, ProvenanceRecord> entries) async {
  final f = provenanceFileFor(root);
  await f.parent.create(recursive: true);
  final json = {
    'entries': [for (final e in entries.values) e.toStoredJson()]
  };
  await f.writeAsString('${jsonEncode(json)}\n', flush: true);
  if (!Platform.isWindows) {
    try {
      await Process.run('chmod', ['600', f.path]);
    } catch (_) {
      // FAT/exFAT or a restricted environment — best-effort only.
    }
  }
}

/// Mount points where removable volumes show up, per platform. Purely a
/// convenience for auto-detection — any folder can be picked manually.
List<Directory> _candidateRoots() {
  if (Platform.isLinux) {
    final env = Platform.environment;
    String? passwd;
    if (env['PKEXEC_UID'] != null) {
      try {
        passwd = File('/etc/passwd').readAsStringSync();
      } on FileSystemException {
        // no passwd to read: fall back to USER
      }
    }
    final user = linuxMountUser(env, passwd: passwd);
    return [Directory('/media/$user'), Directory('/run/media/$user')];
  }
  if (Platform.isMacOS) return [Directory('/Volumes')];
  if (Platform.isWindows) {
    return [
      for (var c = 'A'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++)
        Directory('${String.fromCharCode(c)}:\\')
    ];
  }
  return [];
}

/// Whose removable volumes to look for on Linux: they mount under
/// `/media/NAME` for the desktop user. Under sudo or pkexec USER is root, so
/// the invoking user is taken from SUDO_USER, or PKEXEC_UID looked up in
/// [passwd] (the text of /etc/passwd).
@visibleForTesting
String linuxMountUser(Map<String, String> env, {String? passwd}) {
  final sudoUser = env['SUDO_USER'];
  if (sudoUser != null && sudoUser.isNotEmpty) return sudoUser;
  final uid = env['PKEXEC_UID'];
  if (uid != null && passwd != null) {
    for (final line in const LineSplitter().convert(passwd)) {
      final fields = line.split(':');
      if (fields.length > 2 && fields[2] == uid) return fields[0];
    }
  }
  return env['USER'] ?? '';
}

/// How long one folder may take to answer before the scan moves on without
/// it: a remembered folder on an unmounted network share can leave even
/// `exists()` waiting, and the whole scan with it.
const scanPathTimeout = Duration(seconds: 5);

Future<DeviceConfig?> _probe(Directory dir) async {
  if (!await dir.exists()) return null;
  return readConfig(dir);
}

/// [dir]'s pairing, or null when it has none, can't be read, or doesn't
/// answer within [timeout].
Future<DeviceConfig?> _probeTimed(Directory dir, Duration timeout,
    Future<DeviceConfig?> Function(Directory) probe) async {
  try {
    return await probe(dir).timeout(timeout);
  } on FileSystemException {
    return null; // unreadable (empty drive letter, permissions)
  } on TimeoutException {
    return null; // not answering (an unmounted network share)
  }
}

/// The mount roots removable volumes show up under (macOS, Linux), or the
/// drive letters themselves (Windows).
List<Directory> mountRoots() => _candidateRoots();

/// Every mounted volume carrying a Trobar pairing file. [only] limits a
/// Windows scan to those drive roots: the ones the OS just said arrived.
Future<List<(Directory, DeviceConfig)>> discoverCards(
    {List<Directory>? only}) async {
  final found = <(Directory, DeviceConfig)>[];
  for (final parent in only ?? _candidateRoots()) {
    // Windows: the drive letters themselves are the volumes; elsewhere the
    // volumes are the children of the mount root.
    final volumes = <Directory>[];
    if (Platform.isWindows) {
      volumes.add(parent);
    } else {
      if (!await parent.exists()) continue;
      await for (final e in parent.list(followLinks: false)) {
        if (e is Directory) volumes.add(e);
      }
    }
    // All at once, so one volume that doesn't answer costs one timeout,
    // not one each.
    final configs = await Future.wait(
        volumes.map((vol) => _probeTimed(vol, scanPathTimeout, readConfig)));
    for (var i = 0; i < volumes.length; i++) {
      final config = configs[i];
      if (config != null) found.add((volumes[i], config));
    }
  }
  return found;
}

/// Every paired card: the mounted volumes, then the remembered local
/// [folders], each real folder once ([oncePerRealFolder]).
Future<List<(Directory, DeviceConfig)>> discoverAllCards(
  List<String> folders, {
  Future<List<(Directory, DeviceConfig)>> Function()? volumes,
}) async {
  final removable = await (volumes ?? discoverCards)();
  final local = await discoverLocalFolders(folders);
  return oncePerRealFolder([...removable, ...local]);
}

/// [cards] with each folder once: entries whose paths resolve to the same
/// real folder are one card, as when `/media` is a link to `/run/media`. The
/// first found is kept. A path that can't be resolved, or doesn't answer
/// within [timeout], counts as itself.
Future<List<(Directory, DeviceConfig)>> oncePerRealFolder(
  List<(Directory, DeviceConfig)> cards, {
  Duration timeout = scanPathTimeout,
  Future<String> Function(Directory)? resolve,
}) async {
  final real = resolve ?? (Directory d) => d.resolveSymbolicLinks();
  final keys = await Future.wait(cards.map((c) async {
    try {
      return await real(c.$1).timeout(timeout);
    } catch (_) {
      return c.$1.path;
    }
  }));
  final seen = <String>{};
  return [
    for (var i = 0; i < cards.length; i++)
      if (seen.add(keys[i])) cards[i],
  ];
}

/// #66: a manually-picked local folder is never under one of
/// [_candidateRoots], so discoverCards() never finds it again on the next
/// launch — the caller is expected to persist [paths] itself (AppPrefs) and
/// pass them back in here every rescan. An entry whose path no longer exists,
/// or whose pairing file is gone/corrupt, is silently dropped rather than
/// erroring — same "just fall off the list" handling AppPrefs' own
/// out-of-range values get, and it mirrors discoverCards()' own per-volume
/// try/catch. A path that doesn't answer within [timeout] is dropped too,
/// and the paths are probed together, so it holds up the scan once.
Future<List<(Directory, DeviceConfig)>> discoverLocalFolders(
    List<String> paths,
    {Duration timeout = scanPathTimeout,
    @visibleForTesting
    Future<DeviceConfig?> Function(Directory) probe = _probe}) async {
  final dirs = [for (final path in paths) Directory(path)];
  final configs =
      await Future.wait(dirs.map((dir) => _probeTimed(dir, timeout, probe)));
  return [
    for (var i = 0; i < dirs.length; i++)
      if (configs[i] != null) (dirs[i], configs[i]!)
  ];
}

/// True if [dir] sits under one of this platform's removable-volume mount
/// conventions (the same roots discoverCards() scans) — i.e. it's something
/// you'd expect to be able to unplug, as opposed to a folder picked by hand
/// anywhere else on the machine (#66). On Linux and macOS a path-prefix
/// heuristic, the same precision discoverCards() itself relies on, not a
/// guarantee. On Windows it asks the system: only a drive root that
/// GetDriveTypeW reports as removable counts (windowsTargetIsRemovable).
bool isRemovable(Directory dir) {
  final target = p.normalize(dir.absolute.path);
  if (Platform.isWindows) {
    return windowsTargetIsRemovable(target, windowsDriveType);
  }
  for (final root in _candidateRoots()) {
    final rootPath = p.normalize(root.absolute.path);
    if (p.equals(target, rootPath) || p.isWithin(rootPath, target)) {
      return true;
    }
  }
  return false;
}

/// On Windows, what is removable is a drive, not a folder on it: [target]
/// counts only when it is a drive root itself (`E:\`) and Windows reports
/// that drive as removable media. Any folder below a root, `C:\Users\…`
/// included, is local.
@visibleForTesting
bool windowsTargetIsRemovable(
    String target, int Function(String root) driveType) {
  final root = RegExp(r'^[A-Za-z]:\\$');
  return root.hasMatch(target) && driveType(target) == driveRemovable;
}

/// The icon-relevant kind of a sync target (#66). `local` is free and always
/// correct (Platform.isX at the call site); the removable split needs an
/// actual per-platform probe (see [probeRemovableKind]), which can fail or be
/// inconclusive — `removableUnknown` is that fallback, a normal outcome and
/// not a bug, never a guess presented as a fact.
enum TargetKind { local, removableSd, removableUsb, removableUnknown }

/// Best-effort SD-vs-USB probe for a removable [dir], via each platform's own
/// tooling. Never throws and never blocks discovery: any failure (missing
/// binary, permission error, an exotic mount, an unrecognised platform)
/// degrades to [TargetKind.removableUnknown] rather than propagating — the
/// owner can always correct the type later, so getting this wrong
/// occasionally is fine; crashing or hanging discovery over it is not.
/// Callers should only invoke this once [isRemovable] is already true.
Future<TargetKind> probeRemovableKind(Directory dir) async {
  try {
    if (Platform.isLinux) return await _probeLinux(dir);
    if (Platform.isMacOS) return await _probeMacOS(dir);
    if (Platform.isWindows) return await _probeWindows(dir);
  } catch (_) {
    // fall through to unknown
  }
  return TargetKind.removableUnknown;
}

/// `findmnt` maps the mountpoint to its backing device, then `lsblk`'s
/// `TRAN` column says how that device is attached: `mmc` is unambiguously an
/// SD/MMC card (built-in reader); `usb` covers both a USB stick and a card in
/// a USB reader, so `udevadm`'s `ID_DRIVE_FLASH_SD` narrows that case further
/// where the reader advertises it (many don't, hence the still-generic `usb`
/// fallback for those).
Future<TargetKind> _probeLinux(Directory dir) async {
  final mount = await Process.run('findmnt', ['-no', 'SOURCE', dir.path]);
  if (mount.exitCode != 0) return TargetKind.removableUnknown;
  final device = (mount.stdout as String).trim();
  if (device.isEmpty) return TargetKind.removableUnknown;

  final lsblk = await Process.run(
      'lsblk', ['-no', 'TRAN', '-d', parentDiskDevice(device)]);
  if (lsblk.exitCode != 0) return TargetKind.removableUnknown;
  final tran = (lsblk.stdout as String).trim();
  if (tran == 'mmc') return TargetKind.removableSd;
  if (tran != 'usb') return TargetKind.removableUnknown;

  final udev = await Process.run(
      'udevadm', ['info', '--query=property', '--name=$device']);
  if (udev.exitCode == 0 &&
      (udev.stdout as String).contains('ID_DRIVE_FLASH_SD=1')) {
    return TargetKind.removableSd;
  }
  return TargetKind.removableUsb;
}

/// lsblk -d wants the whole-disk device (e.g. /dev/sda), not a partition
/// (/dev/sda1) — strips a trailing partition-number suffix. Good enough for
/// the common /dev/sdX[N] and /dev/{mmcblk,nvme}X[pN] shapes; an
/// unrecognised pattern is passed through as-is and simply won't match a
/// real device, which lsblk then reports as an error -> removableUnknown
/// upstream. Two separate patterns, not one: sdX's partition suffix has no
/// 'p' separator (sda1) while mmcblk/nvme's does (mmcblk0p1, nvme0n1p1) — a
/// single regex with an optional 'p' *inside* the captured group greedily
/// swallows that 'p' even for the whole-disk case, corrupting the result
/// (caught by a direct test of this function: nvme1n1p2 came back as
/// nvme1n1p, not nvme1n1). Not underscore-prefixed despite being an
/// internal-only helper — the regex logic is exactly the kind of thing that
/// silently regresses without a direct test, and Dart's privacy is
/// per-library, so testing it means exposing it.
String parentDiskDevice(String device) {
  final sd = RegExp(r'^(/dev/sd[a-z]+)\d*$').firstMatch(device);
  if (sd != null) return sd.group(1)!;
  final mmcOrNvme =
      RegExp(r'^(/dev/(?:mmcblk\d+|nvme\d+n\d+))p?\d*$').firstMatch(device);
  return mmcOrNvme?.group(1) ?? device;
}

/// `diskutil info -plist` on the volume gives BusProtocol directly — no
/// device-node indirection needed, unlike Linux.
Future<TargetKind> _probeMacOS(Directory dir) async {
  final result =
      await Process.run('diskutil', ['info', '-plist', dir.path]);
  if (result.exitCode != 0) return TargetKind.removableUnknown;
  final out = result.stdout as String;
  // Extract BusProtocol's own <string> value specifically, not a substring
  // search over the whole plist — a whole-output search could in theory
  // false-match a volume/media *name* containing "USB" or "Secure Digital"
  // rather than the actual bus, even though BusProtocol's real vocabulary
  // ("USB", "Secure Digital", "PCI-Express", "SATA", ...) makes that
  // collision unlikely in practice.
  final match =
      RegExp(r'<key>BusProtocol</key>\s*<string>([^<]*)</string>')
          .firstMatch(out);
  switch (match?.group(1)) {
    case 'Secure Digital':
      return TargetKind.removableSd;
    case 'USB':
      return TargetKind.removableUsb;
    default:
      return TargetKind.removableUnknown;
  }
}

/// `GetDriveType()` is deliberately not used here — confirmed unreliable
/// (many USB drives report DRIVE_FIXED). `Get-PhysicalDisk`'s BusType is the
/// correct signal; matching the drive letter to its physical disk needs
/// `Get-Partition` as the join in between.
Future<TargetKind> _probeWindows(Directory dir) async {
  final driveLetter = p.rootPrefix(dir.absolute.path).replaceAll(r'\', '');
  if (driveLetter.isEmpty) return TargetKind.removableUnknown;
  final script = '(Get-Partition -DriveLetter "${driveLetter.replaceAll(':', '')}" '
      '| Get-Disk | Get-PhysicalDisk).BusType';
  final result =
      await Process.run('powershell', ['-NoProfile', '-Command', script]);
  if (result.exitCode != 0) return TargetKind.removableUnknown;
  final busType = (result.stdout as String).trim();
  if (busType == 'SD') return TargetKind.removableSd;
  if (busType == 'USB') return TargetKind.removableUsb;
  return TargetKind.removableUnknown;
}

/// Free/total bytes of the filesystem holding [root] — reported to the
/// server so the web UI can sanity-check the device's storage limit.
/// Uses `df` on Linux/macOS and `GetDiskFreeSpaceExW` on Windows; null
/// elsewhere, or when the volume can't say.
Future<({int free, int total})?> volumeSpace(Directory root) async {
  if (Platform.isWindows) {
    try {
      return windowsVolumeSpace(root.path);
    } catch (_) {
      return null;
    }
  }
  if (!Platform.isLinux && !Platform.isMacOS) return null;
  try {
    final result = await Process.run('df', ['-kP', root.path]);
    if (result.exitCode != 0) return null;
    return parseDfOutput(result.stdout as String);
  } catch (_) {
    return null;
  }
}

/// Free and total bytes from `df -kP` output, or null when it isn't that
/// shape. POSIX columns: Filesystem 1024-blocks Used Available Capacity
/// Mounted-on. The last line is the one for the path asked about; a mount
/// point with spaces only lengthens the last column, which isn't read.
({int free, int total})? parseDfOutput(String stdout) {
  final lines = stdout.trim().split('\n');
  if (lines.length < 2) return null;
  final cols = lines.last.trim().split(RegExp(r'\s+'));
  if (cols.length < 6) return null;
  final total = int.tryParse(cols[1]);
  final free = int.tryParse(cols[3]);
  if (total == null || free == null) return null;
  return (free: free * 1024, total: total * 1024);
}

const tagCacheFileName = 'tags.json';

File tagCacheFileFor(Directory root) => File(p.join(root.path, configDirName, tagCacheFileName));

/// The tags read from the card's own files, keyed by path, each with the
/// size and modification time it was read at, so a file is read again only
/// once it changes. An entry with no `artist` is a file whose tags couldn't
/// be read. Empty when there is no cache or it can't be read: a cache only
/// saves reading, it never decides anything.
Future<Map<String, Map<String, Object?>>> readTagCache(Directory root) async {
  try {
    final json = jsonDecode(await tagCacheFileFor(root).readAsString()) as Map<String, dynamic>;
    return {
      for (final e in (json['files'] as Map<String, dynamic>).entries) e.key: (e.value as Map).cast<String, Object?>()
    };
  } catch (_) {
    return {};
  }
}

/// Replaces the tag cache, written beside it first and renamed over it, so
/// a write cut short leaves the old cache, not half a new one.
Future<void> writeTagCache(Directory root, Map<String, Map<String, Object?>> files) async {
  final f = tagCacheFileFor(root);
  await f.parent.create(recursive: true);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString('${jsonEncode({'files': files})}\n', flush: true);
  await tmp.rename(f.path);
}
