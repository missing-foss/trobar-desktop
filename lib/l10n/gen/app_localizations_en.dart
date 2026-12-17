// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get noCardDetected => 'No paired card detected.';

  @override
  String get rescan => 'Rescan';

  @override
  String get openFolder => 'Open folder…';

  @override
  String get showSyncLogs => 'Show sync logs';

  @override
  String get pairTitle => 'Pair this folder';

  @override
  String get pairInstructions =>
      'In the web app, get a pairing code for this device (for one that already exists: Devices → Re-pair in app), then enter the server URL and the 8-character code below. The pairing is stored on the card itself, so any computer running Trobar can sync it.';

  @override
  String get pairInvalidConfig =>
      'Not a valid device config (expected server_url with token or enroll_code).';

  @override
  String pairWriteFailed(String path, String reason) {
    return 'Could not write to $path: $reason';
  }

  @override
  String get loadConfigFile => 'Load trobar-device.json…';

  @override
  String get pairButton => 'Pair';

  @override
  String get pairServerUrlLabel => 'Server URL';

  @override
  String get pairCodeLabel => 'Pairing code';

  @override
  String get pairNameLabel => 'Device name';

  @override
  String get pairNameHelp =>
      'Used for a new device. Re-pairing keeps the name the device already has.';

  @override
  String get pairConfigHeading => 'Or paste a device config, or load its file';

  @override
  String get pairConfigButton => 'Pair with config';

  @override
  String get pairMissingServer => 'Enter the server URL.';

  @override
  String get pairBadServerUrl =>
      'The server URL must start with https:// or http://.';

  @override
  String get pairMissingName => 'Enter a device name.';

  @override
  String get pairInvalidCode =>
      'That isn\'t a pairing code: it\'s 8 letters and digits.';

  @override
  String get pairCodeRejected =>
      'Invalid or expired code. Get a fresh one in the web app.';

  @override
  String get pairRateLimited =>
      'Too many attempts. Wait a few minutes and try again.';

  @override
  String pairNetworkError(String reason) {
    return 'Couldn\'t reach the server: $reason';
  }

  @override
  String pairFailed(String reason) {
    return 'Pairing failed: $reason';
  }

  @override
  String pairedAs(String name) {
    return 'Paired as $name';
  }

  @override
  String freeOfTotal(String free, String total) {
    return '$free GB free of $total GB';
  }

  @override
  String missingTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks missing on this card',
      one: '$count track missing on this card',
    );
    return '$_temp0';
  }

  @override
  String missingBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The server expected these files to be here. Re-download them, or leave them deleted (they will not be re-queued)?',
      one: 'The server expected this file to be here. Re-download it, or leave it deleted (it will not be re-queued)?',
    );
    return '$_temp0';
  }

  @override
  String get cancel => 'Cancel';

  @override
  String leaveDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Leave them deleted',
      one: 'Leave it deleted',
    );
    return '$_temp0';
  }

  @override
  String get redownload => 'Re-download';

  @override
  String orphansTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files on this card are not managed by Trobar',
      one: '$count file on this card is not managed by Trobar',
    );
    return '$_temp0';
  }

  @override
  String get keep => 'Keep';

  @override
  String get syncNow => 'Sync now';

  @override
  String get syncing => 'Syncing…';

  @override
  String get aboutTooltip => 'About Trobar';

  @override
  String get aboutTitle => 'About';

  @override
  String aboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String get checkUpdates => 'Check for updates';

  @override
  String get updateChecking => 'Checking…';

  @override
  String updateAvailable(String tag) {
    return 'Update available: $tag — see Releases.';
  }

  @override
  String updateUpToDate(String version) {
    return 'You are running the latest release ($version).';
  }

  @override
  String updateCheckFailed(String error) {
    return 'Could not reach GitHub ($error) — try again later.';
  }

  @override
  String get supportOnKofi => 'Support on Ko-fi';

  @override
  String get supportNote =>
      'Support pays for test devices, infrastructure and Claude. Mostly, it buys a good coffee and keeps the motivation going for the next projects.';

  @override
  String get thanksCardThank => 'Thank';

  @override
  String get thanksCardYou => 'you';

  @override
  String thanksCardSynced(int count) {
    return 'Trobar has synced $count times for you.';
  }

  @override
  String get thanksCardCoffee => 'If it\'s useful, a coffee helps.';

  @override
  String get dismiss => 'Dismiss';

  @override
  String get aboutLinks => 'Links';

  @override
  String get aboutDocumentation => 'Documentation';

  @override
  String get aboutSourceCode => 'Source code';

  @override
  String get aboutReportIssue => 'Report an issue or request a feature';

  @override
  String get aboutReleases => 'Releases';

  @override
  String get aboutLicenses => 'Licenses';

  @override
  String get aboutLicenseSummary =>
      'Trobar desktop is free software under the GNU GPL, version 3 or later. Every bundled library keeps its own license.';

  @override
  String get showThirdParty => 'Show licenses';

  @override
  String get close => 'Close';

  @override
  String get save => 'Save';

  @override
  String syncInterrupted(int downloaded, int removed) {
    return 'Interrupted: $downloaded downloaded, $removed removed';
  }

  @override
  String syncSummary(int downloaded, int removed) {
    return 'Synced: $downloaded downloaded, $removed removed';
  }

  @override
  String get settingsTooltip => 'Settings';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsServerUrl => 'Server URL';

  @override
  String get settingsServerUrlHelp =>
      'The Trobar server this card syncs with. The pairing token is kept.';

  @override
  String get settingsInvalidUrl => 'Enter a valid http(s) server URL.';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get brandThemeTroubadour => 'Default · cream';

  @override
  String get brandThemeNuech => 'Night · dark only';

  @override
  String get brandThemeGarriga => 'Sage · olive';

  @override
  String get brandThemePeira => 'Stone · terracotta';

  @override
  String get brandThemeContraste => 'High contrast · dark only';

  @override
  String get settingsMissingPolicy => 'When files are missing on the card';

  @override
  String get settingsMissingAsk => 'Ask each time';

  @override
  String get settingsMissingRedownload => 'Always re-download';

  @override
  String get settingsMissingExclude => 'Always leave deleted';

  @override
  String get settingsStorageLimit => 'Storage limit (GB)';

  @override
  String get settingsStorageLimitHelp => 'Leave empty for no limit.';

  @override
  String get settingsInvalidLimit =>
      'Enter a whole number of GB, or leave empty.';

  @override
  String storageAllocated(String limit) {
    return 'Allocated: $limit GB';
  }

  @override
  String get storageLimitExceedsFree =>
      'This limit exceeds the actual free space!';

  @override
  String lastSync(String when) {
    return 'Last sync: $when';
  }

  @override
  String get copyError => 'Copy error';

  @override
  String get clearError => 'Clear';

  @override
  String get errorCopied => 'Error copied to clipboard';

  @override
  String get settingsAutoSyncOnDetect =>
      'Sync automatically when a card is inserted';

  @override
  String get settingsAutoSyncOnDetectHelp =>
      'While this app is open and a paired card appears, sync it without asking.';

  @override
  String get settingsAutoSyncInterval => 'Auto-sync while a card is open';

  @override
  String get autoSyncOff => 'Off';

  @override
  String autoSyncEveryMinutes(int minutes) {
    return 'Every $minutes min';
  }

  @override
  String autoSyncEveryHours(int hours) {
    return 'Every $hours h';
  }

  @override
  String get notifySyncComplete => 'Sync complete';

  @override
  String get notifySyncFailed => 'Sync failed';

  @override
  String syncTrackOf(int current, int total) {
    return 'Track $current of $total';
  }

  @override
  String syncMBOf(String written, String size) {
    return '$written of $size MB';
  }

  @override
  String syncMBWritten(String written) {
    return '$written MB written';
  }

  @override
  String syncAllMBOf(String written, String size) {
    return 'this sync: $written of $size MB';
  }

  @override
  String syncAllMBWritten(String written) {
    return 'this sync: $written MB';
  }

  @override
  String get syncStop => 'Stop sync';

  @override
  String get syncStopping => 'Stopping…';

  @override
  String syncStopped(int downloaded) {
    return 'Sync stopped: $downloaded downloaded before it stopped. The rest comes with the next sync.';
  }

  @override
  String get leaveDuringSyncTitle => 'A sync is running';

  @override
  String get leaveDuringSyncBody =>
      'Stop it and leave? What\'s already downloaded stays on the card; the rest comes with the next sync.';

  @override
  String get keepSyncing => 'Keep syncing';

  @override
  String get stopAndLeave => 'Stop and leave';

  @override
  String get pairingRevoked =>
      'The server no longer accepts this card\'s pairing: the device was removed or paired again elsewhere. Pair this card again to keep syncing it.';

  @override
  String get pairAgain => 'Pair this card again';

  @override
  String recoveryFailed(String reason) {
    return 'Couldn\'t tell the server what this card already holds; this is tried again the next time the card is opened. ($reason)';
  }

  @override
  String syncNotEnoughSpace(
    String needed,
    String free,
    int count,
    String size,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks ($size GB) were left out',
      one: '1 track ($size GB) was left out',
    );
    return 'Not enough space on the card for everything: these downloads need at least $needed GB, and $free GB was free. What fitted was downloaded; $_temp0. Free some space, or lower what is selected for this device.';
  }

  @override
  String syncNothingFits(String needed, String free) {
    return 'Not enough space on the card: these downloads need at least $needed GB, and $free GB was free. Nothing was downloaded; free some space, or lower what is selected for this device.';
  }

  @override
  String get syncServerUnreachable =>
      'Couldn\'t reach the server: check the connection, then sync again.';

  @override
  String syncServerFailed(int status) {
    return 'The server failed (HTTP $status): try again later.';
  }

  @override
  String get syncCardFull =>
      'The card filled up during the sync. What fit is on it; free some space, or lower what is selected for this device, and sync again.';

  @override
  String get syncCardNotConnected =>
      'The card isn\'t connected, or its Trobar pairing can\'t be read. Nothing was compared or changed. Plug it in and sync again.';

  @override
  String syncCardLost(int done, int total) {
    return 'The card stopped answering during the sync, unplugged perhaps. Tracks copied: $done of $total. Plug it back in and sync again; the rest will be copied.';
  }

  @override
  String get duelTitle => 'Duel the bard';

  @override
  String get duelYourTurn => 'Your turn';

  @override
  String get duelBardThinking => 'The bard is thinking…';

  @override
  String get duelYouWin => 'You beat the bard!';

  @override
  String get duelBardWins => 'The bard wins!';

  @override
  String get duelDraw => 'A draw!';

  @override
  String get duelPlayAgain => 'Play again';

  @override
  String get duelHint => 'Click a column or press 1–7 to drop';

  @override
  String syncServerPlaylists(int sent, int written) {
    String _temp0 = intl.Intl.pluralLogic(
      sent,
      locale: localeName,
      other: '$sent playlists from the server',
      one: '$sent playlist from the server',
    );
    String _temp1 = intl.Intl.pluralLogic(
      written,
      locale: localeName,
      other: '$written rewritten',
      zero: 'none rewritten',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String syncPlaylistsRewritten(int written) {
    String _temp0 = intl.Intl.pluralLogic(
      written,
      locale: localeName,
      other: '$written playlists rewritten',
      one: '$written playlist rewritten',
    );
    return '$_temp0';
  }

  @override
  String syncOwnPlaylistsRead(int read) {
    String _temp0 = intl.Intl.pluralLogic(
      read,
      locale: localeName,
      other: '$read of yours read',
      one: '$read of yours read',
    );
    return '$_temp0';
  }

  @override
  String syncUnknownEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '($count entries unknown)',
      one: '($count entry unknown)',
    );
    return '$_temp0';
  }

  @override
  String get reviewUnknownEntries => 'Review them in the web app';

  @override
  String missingUndecided(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count tracks the server expects are missing on this card. An automatic sync leaves that for you to decide.',
      one:
          '$count track the server expects is missing on this card. An automatic sync leaves that for you to decide.',
    );
    return '$_temp0';
  }

  @override
  String keptAtPairing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'This card already held $count files when it was paired: Trobar keeps them, and never offers them for deletion.',
      one:
          'This card already held $count file when it was paired: Trobar keeps it, and never offers it for deletion.',
    );
    return '$_temp0';
  }

  @override
  String get atPairingUnreadable =>
      'Deletions are paused on this card: its list of the files it held when it was paired can\'t be read. Trobar deletes nothing from the card until that list can be read again.';

  @override
  String get decide => 'Decide';

  @override
  String get orphansIntro =>
      'Usually leftovers from a format change, but files you copied here yourself show up too. Tick the ones to delete; the rest stay.';

  @override
  String get orphansSelectAll => 'Select all';

  @override
  String orphansDeleteSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count files',
      one: 'Delete $count file',
    );
    return '$_temp0';
  }

  @override
  String get orphansAlwaysKeep =>
      'Always keep files Trobar didn\'t put here, and stop asking';

  @override
  String orphansConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count files for good?',
      one: 'Delete $count file for good?',
    );
    return '$_temp0';
  }

  @override
  String orphansConfirmBody(String size, int audio) {
    String _temp0 = intl.Intl.pluralLogic(
      audio,
      locale: localeName,
      other: ', including $audio music files.',
      one: ', including $audio music file.',
      zero: '.',
    );
    return '$size in all$_temp0 Trobar has no copy of what it didn\'t put here: a deleted file can\'t be brought back.';
  }

  @override
  String orphansConfirmDelete(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count files',
      one: 'Delete $count file',
    );
    return '$_temp0';
  }

  @override
  String sizeMegabytes(String n) {
    return '$n MB';
  }

  @override
  String sizeGigabytes(String n) {
    return '$n GB';
  }

  @override
  String get settingsOrphanPolicy =>
      'When the card has files Trobar didn\'t put there';

  @override
  String get settingsOrphanAsk => 'Ask each time';

  @override
  String get settingsOrphanKeep => 'Always keep them';

  @override
  String goneTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks are no longer on the server',
      one: '$count track is no longer on the server',
    );
    return '$_temp0';
  }

  @override
  String goneBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Their files left the server\'s library. The copies on this card stay, and still play, until you choose.',
      one: 'Its file left the server\'s library. The copy on this card stays, and still plays, until you choose.',
    );
    return '$_temp0';
  }

  @override
  String goneBodyNoCopy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Trobar tried to download them, but their files left the server. This card has no copy of them.',
      one: 'Trobar tried to download it, but its file left the server. This card has no copy of it.',
    );
    return '$_temp0';
  }

  @override
  String goneShowWhich(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show which',
      one: 'Show which',
    );
    return '$_temp0';
  }

  @override
  String get goneHideList => 'Hide the list';

  @override
  String get goneDecideLater => 'Decide later';

  @override
  String get goneKeep => 'Keep on this card';

  @override
  String get goneDelete => 'Delete from this card';

  @override
  String goneForget(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Forget them',
      one: 'Forget it',
    );
    return '$_temp0';
  }

  @override
  String goneDeleteTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count tracks from this card?',
      one: 'Delete $count track from this card?',
    );
    return '$_temp0';
  }

  @override
  String goneDeleteBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'They\'re no longer on the server, so Trobar can\'t download them again.',
      one: 'It\'s no longer on the server, so Trobar can\'t download it again.',
    );
    return '$_temp0';
  }

  @override
  String get goneDeleteConfirm => 'Delete';

  @override
  String goneUndecided(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count tracks on this card are no longer on the server. An automatic sync leaves that for you to decide.',
      one:
          '$count track on this card is no longer on the server. An automatic sync leaves that for you to decide.',
    );
    return '$_temp0';
  }
}
