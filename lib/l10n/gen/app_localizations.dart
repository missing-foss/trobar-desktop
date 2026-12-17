import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fr'),
  ];

  /// No description provided for @noCardDetected.
  ///
  /// In en, this message translates to:
  /// **'No paired card detected.'**
  String get noCardDetected;

  /// No description provided for @rescan.
  ///
  /// In en, this message translates to:
  /// **'Rescan'**
  String get rescan;

  /// No description provided for @openFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder…'**
  String get openFolder;

  /// No description provided for @showSyncLogs.
  ///
  /// In en, this message translates to:
  /// **'Show sync logs'**
  String get showSyncLogs;

  /// No description provided for @pairTitle.
  ///
  /// In en, this message translates to:
  /// **'Pair this folder'**
  String get pairTitle;

  /// No description provided for @pairInstructions.
  ///
  /// In en, this message translates to:
  /// **'In the web app, get a pairing code for this device (for one that already exists: Devices → Re-pair in app), then enter the server URL and the 8-character code below. The pairing is stored on the card itself, so any computer running Trobar can sync it.'**
  String get pairInstructions;

  /// No description provided for @pairInvalidConfig.
  ///
  /// In en, this message translates to:
  /// **'Not a valid device config (expected server_url with token or enroll_code).'**
  String get pairInvalidConfig;

  /// No description provided for @pairWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not write to {path}: {reason}'**
  String pairWriteFailed(String path, String reason);

  /// No description provided for @loadConfigFile.
  ///
  /// In en, this message translates to:
  /// **'Load trobar-device.json…'**
  String get loadConfigFile;

  /// No description provided for @pairButton.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get pairButton;

  /// No description provided for @pairServerUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Server URL'**
  String get pairServerUrlLabel;

  /// No description provided for @pairCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Pairing code'**
  String get pairCodeLabel;

  /// No description provided for @pairNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Device name'**
  String get pairNameLabel;

  /// No description provided for @pairNameHelp.
  ///
  /// In en, this message translates to:
  /// **'Used for a new device. Re-pairing keeps the name the device already has.'**
  String get pairNameHelp;

  /// No description provided for @pairConfigHeading.
  ///
  /// In en, this message translates to:
  /// **'Or paste a device config, or load its file'**
  String get pairConfigHeading;

  /// No description provided for @pairConfigButton.
  ///
  /// In en, this message translates to:
  /// **'Pair with config'**
  String get pairConfigButton;

  /// No description provided for @pairMissingServer.
  ///
  /// In en, this message translates to:
  /// **'Enter the server URL.'**
  String get pairMissingServer;

  /// No description provided for @pairBadServerUrl.
  ///
  /// In en, this message translates to:
  /// **'The server URL must start with https:// or http://.'**
  String get pairBadServerUrl;

  /// No description provided for @pairMissingName.
  ///
  /// In en, this message translates to:
  /// **'Enter a device name.'**
  String get pairMissingName;

  /// No description provided for @pairInvalidCode.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t a pairing code: it\'s 8 letters and digits.'**
  String get pairInvalidCode;

  /// No description provided for @pairCodeRejected.
  ///
  /// In en, this message translates to:
  /// **'Invalid or expired code. Get a fresh one in the web app.'**
  String get pairCodeRejected;

  /// No description provided for @pairRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Wait a few minutes and try again.'**
  String get pairRateLimited;

  /// No description provided for @pairNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the server: {reason}'**
  String pairNetworkError(String reason);

  /// No description provided for @pairFailed.
  ///
  /// In en, this message translates to:
  /// **'Pairing failed: {reason}'**
  String pairFailed(String reason);

  /// No description provided for @pairedAs.
  ///
  /// In en, this message translates to:
  /// **'Paired as {name}'**
  String pairedAs(String name);

  /// No description provided for @freeOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{free} GB free of {total} GB'**
  String freeOfTotal(String free, String total);

  /// No description provided for @missingTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} track missing on this card} other{{count} tracks missing on this card}}'**
  String missingTitle(int count);

  /// No description provided for @missingBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{The server expected this file to be here. Re-download it, or leave it deleted (it will not be re-queued)?} other{The server expected these files to be here. Re-download them, or leave them deleted (they will not be re-queued)?}}'**
  String missingBody(int count);

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @leaveDeleted.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Leave it deleted} other{Leave them deleted}}'**
  String leaveDeleted(int count);

  /// No description provided for @redownload.
  ///
  /// In en, this message translates to:
  /// **'Re-download'**
  String get redownload;

  /// No description provided for @orphansTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} file on this card is not managed by Trobar} other{{count} files on this card are not managed by Trobar}}'**
  String orphansTitle(int count);

  /// No description provided for @keep.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get keep;

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// No description provided for @syncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncing;

  /// No description provided for @aboutTooltip.
  ///
  /// In en, this message translates to:
  /// **'About Trobar'**
  String get aboutTooltip;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTitle;

  /// No description provided for @aboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String aboutVersion(String version);

  /// No description provided for @checkUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get checkUpdates;

  /// No description provided for @updateChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get updateChecking;

  /// No description provided for @updateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Update available: {tag} — see Releases.'**
  String updateAvailable(String tag);

  /// No description provided for @updateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You are running the latest release ({version}).'**
  String updateUpToDate(String version);

  /// No description provided for @updateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not reach GitHub ({error}) — try again later.'**
  String updateCheckFailed(String error);

  /// No description provided for @supportOnKofi.
  ///
  /// In en, this message translates to:
  /// **'Support on Ko-fi'**
  String get supportOnKofi;

  /// No description provided for @supportNote.
  ///
  /// In en, this message translates to:
  /// **'Support pays for test devices, infrastructure and Claude. Mostly, it buys a good coffee and keeps the motivation going for the next projects.'**
  String get supportNote;

  /// No description provided for @thanksCardThank.
  ///
  /// In en, this message translates to:
  /// **'Thank'**
  String get thanksCardThank;

  /// No description provided for @thanksCardYou.
  ///
  /// In en, this message translates to:
  /// **'you'**
  String get thanksCardYou;

  /// No description provided for @thanksCardSynced.
  ///
  /// In en, this message translates to:
  /// **'Trobar has synced {count} times for you.'**
  String thanksCardSynced(int count);

  /// No description provided for @thanksCardCoffee.
  ///
  /// In en, this message translates to:
  /// **'If it\'s useful, a coffee helps.'**
  String get thanksCardCoffee;

  /// No description provided for @dismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismiss;

  /// No description provided for @aboutLinks.
  ///
  /// In en, this message translates to:
  /// **'Links'**
  String get aboutLinks;

  /// No description provided for @aboutDocumentation.
  ///
  /// In en, this message translates to:
  /// **'Documentation'**
  String get aboutDocumentation;

  /// No description provided for @aboutSourceCode.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get aboutSourceCode;

  /// No description provided for @aboutReportIssue.
  ///
  /// In en, this message translates to:
  /// **'Report an issue or request a feature'**
  String get aboutReportIssue;

  /// No description provided for @aboutReleases.
  ///
  /// In en, this message translates to:
  /// **'Releases'**
  String get aboutReleases;

  /// No description provided for @aboutLicenses.
  ///
  /// In en, this message translates to:
  /// **'Licenses'**
  String get aboutLicenses;

  /// No description provided for @aboutLicenseSummary.
  ///
  /// In en, this message translates to:
  /// **'Trobar desktop is free software under the GNU GPL, version 3 or later. Every bundled library keeps its own license.'**
  String get aboutLicenseSummary;

  /// No description provided for @showThirdParty.
  ///
  /// In en, this message translates to:
  /// **'Show licenses'**
  String get showThirdParty;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @syncInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Interrupted: {downloaded} downloaded, {removed} removed'**
  String syncInterrupted(int downloaded, int removed);

  /// No description provided for @syncSummary.
  ///
  /// In en, this message translates to:
  /// **'Synced: {downloaded} downloaded, {removed} removed'**
  String syncSummary(int downloaded, int removed);

  /// No description provided for @settingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTooltip;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsServerUrl.
  ///
  /// In en, this message translates to:
  /// **'Server URL'**
  String get settingsServerUrl;

  /// No description provided for @settingsServerUrlHelp.
  ///
  /// In en, this message translates to:
  /// **'The Trobar server this card syncs with. The pairing token is kept.'**
  String get settingsServerUrlHelp;

  /// No description provided for @settingsInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid http(s) server URL.'**
  String get settingsInvalidUrl;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @brandThemeTroubadour.
  ///
  /// In en, this message translates to:
  /// **'Default · cream'**
  String get brandThemeTroubadour;

  /// No description provided for @brandThemeNuech.
  ///
  /// In en, this message translates to:
  /// **'Night · dark only'**
  String get brandThemeNuech;

  /// No description provided for @brandThemeGarriga.
  ///
  /// In en, this message translates to:
  /// **'Sage · olive'**
  String get brandThemeGarriga;

  /// No description provided for @brandThemePeira.
  ///
  /// In en, this message translates to:
  /// **'Stone · terracotta'**
  String get brandThemePeira;

  /// No description provided for @brandThemeContraste.
  ///
  /// In en, this message translates to:
  /// **'High contrast · dark only'**
  String get brandThemeContraste;

  /// No description provided for @settingsMissingPolicy.
  ///
  /// In en, this message translates to:
  /// **'When files are missing on the card'**
  String get settingsMissingPolicy;

  /// No description provided for @settingsMissingAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask each time'**
  String get settingsMissingAsk;

  /// No description provided for @settingsMissingRedownload.
  ///
  /// In en, this message translates to:
  /// **'Always re-download'**
  String get settingsMissingRedownload;

  /// No description provided for @settingsMissingExclude.
  ///
  /// In en, this message translates to:
  /// **'Always leave deleted'**
  String get settingsMissingExclude;

  /// No description provided for @settingsStorageLimit.
  ///
  /// In en, this message translates to:
  /// **'Storage limit (GB)'**
  String get settingsStorageLimit;

  /// No description provided for @settingsStorageLimitHelp.
  ///
  /// In en, this message translates to:
  /// **'Leave empty for no limit.'**
  String get settingsStorageLimitHelp;

  /// No description provided for @settingsInvalidLimit.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number of GB, or leave empty.'**
  String get settingsInvalidLimit;

  /// No description provided for @storageAllocated.
  ///
  /// In en, this message translates to:
  /// **'Allocated: {limit} GB'**
  String storageAllocated(String limit);

  /// No description provided for @storageLimitExceedsFree.
  ///
  /// In en, this message translates to:
  /// **'This limit exceeds the actual free space!'**
  String get storageLimitExceedsFree;

  /// No description provided for @lastSync.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {when}'**
  String lastSync(String when);

  /// No description provided for @copyError.
  ///
  /// In en, this message translates to:
  /// **'Copy error'**
  String get copyError;

  /// No description provided for @clearError.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clearError;

  /// No description provided for @errorCopied.
  ///
  /// In en, this message translates to:
  /// **'Error copied to clipboard'**
  String get errorCopied;

  /// No description provided for @settingsAutoSyncOnDetect.
  ///
  /// In en, this message translates to:
  /// **'Sync automatically when a card is inserted'**
  String get settingsAutoSyncOnDetect;

  /// No description provided for @settingsAutoSyncOnDetectHelp.
  ///
  /// In en, this message translates to:
  /// **'While this app is open and a paired card appears, sync it without asking.'**
  String get settingsAutoSyncOnDetectHelp;

  /// No description provided for @settingsAutoSyncInterval.
  ///
  /// In en, this message translates to:
  /// **'Auto-sync while a card is open'**
  String get settingsAutoSyncInterval;

  /// No description provided for @autoSyncOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get autoSyncOff;

  /// No description provided for @autoSyncEveryMinutes.
  ///
  /// In en, this message translates to:
  /// **'Every {minutes} min'**
  String autoSyncEveryMinutes(int minutes);

  /// No description provided for @autoSyncEveryHours.
  ///
  /// In en, this message translates to:
  /// **'Every {hours} h'**
  String autoSyncEveryHours(int hours);

  /// No description provided for @notifySyncComplete.
  ///
  /// In en, this message translates to:
  /// **'Sync complete'**
  String get notifySyncComplete;

  /// No description provided for @notifySyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync failed'**
  String get notifySyncFailed;

  /// No description provided for @syncTrackOf.
  ///
  /// In en, this message translates to:
  /// **'Track {current} of {total}'**
  String syncTrackOf(int current, int total);

  /// No description provided for @syncMBOf.
  ///
  /// In en, this message translates to:
  /// **'{written} of {size} MB'**
  String syncMBOf(String written, String size);

  /// No description provided for @syncMBWritten.
  ///
  /// In en, this message translates to:
  /// **'{written} MB written'**
  String syncMBWritten(String written);

  /// No description provided for @syncAllMBOf.
  ///
  /// In en, this message translates to:
  /// **'this sync: {written} of {size} MB'**
  String syncAllMBOf(String written, String size);

  /// No description provided for @syncAllMBWritten.
  ///
  /// In en, this message translates to:
  /// **'this sync: {written} MB'**
  String syncAllMBWritten(String written);

  /// No description provided for @syncStop.
  ///
  /// In en, this message translates to:
  /// **'Stop sync'**
  String get syncStop;

  /// No description provided for @syncStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping…'**
  String get syncStopping;

  /// No description provided for @syncStopped.
  ///
  /// In en, this message translates to:
  /// **'Sync stopped: {downloaded} downloaded before it stopped. The rest comes with the next sync.'**
  String syncStopped(int downloaded);

  /// No description provided for @leaveDuringSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'A sync is running'**
  String get leaveDuringSyncTitle;

  /// No description provided for @leaveDuringSyncBody.
  ///
  /// In en, this message translates to:
  /// **'Stop it and leave? What\'s already downloaded stays on the card; the rest comes with the next sync.'**
  String get leaveDuringSyncBody;

  /// No description provided for @keepSyncing.
  ///
  /// In en, this message translates to:
  /// **'Keep syncing'**
  String get keepSyncing;

  /// No description provided for @stopAndLeave.
  ///
  /// In en, this message translates to:
  /// **'Stop and leave'**
  String get stopAndLeave;

  /// No description provided for @pairingRevoked.
  ///
  /// In en, this message translates to:
  /// **'The server no longer accepts this card\'s pairing: the device was removed or paired again elsewhere. Pair this card again to keep syncing it.'**
  String get pairingRevoked;

  /// No description provided for @pairAgain.
  ///
  /// In en, this message translates to:
  /// **'Pair this card again'**
  String get pairAgain;

  /// No description provided for @recoveryFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t tell the server what this card already holds; this is tried again the next time the card is opened. ({reason})'**
  String recoveryFailed(String reason);

  /// No description provided for @syncNotEnoughSpace.
  ///
  /// In en, this message translates to:
  /// **'Not enough space on the card for everything: these downloads need at least {needed} GB, and {free} GB was free. What fitted was downloaded; {count, plural, =1{1 track ({size} GB) was left out} other{{count} tracks ({size} GB) were left out}}. Free some space, or lower what is selected for this device.'**
  String syncNotEnoughSpace(String needed, String free, int count, String size);

  /// No description provided for @syncNothingFits.
  ///
  /// In en, this message translates to:
  /// **'Not enough space on the card: these downloads need at least {needed} GB, and {free} GB was free. Nothing was downloaded; free some space, or lower what is selected for this device.'**
  String syncNothingFits(String needed, String free);

  /// No description provided for @syncServerUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the server: check the connection, then sync again.'**
  String get syncServerUnreachable;

  /// No description provided for @syncServerFailed.
  ///
  /// In en, this message translates to:
  /// **'The server failed (HTTP {status}): try again later.'**
  String syncServerFailed(int status);

  /// No description provided for @syncCardFull.
  ///
  /// In en, this message translates to:
  /// **'The card filled up during the sync. What fit is on it; free some space, or lower what is selected for this device, and sync again.'**
  String get syncCardFull;

  /// No description provided for @syncCardNotConnected.
  ///
  /// In en, this message translates to:
  /// **'The card isn\'t connected, or its Trobar pairing can\'t be read. Nothing was compared or changed. Plug it in and sync again.'**
  String get syncCardNotConnected;

  /// No description provided for @syncCardLost.
  ///
  /// In en, this message translates to:
  /// **'The card stopped answering during the sync, unplugged perhaps. Tracks copied: {done} of {total}. Plug it back in and sync again; the rest will be copied.'**
  String syncCardLost(int done, int total);

  /// No description provided for @duelTitle.
  ///
  /// In en, this message translates to:
  /// **'Duel the bard'**
  String get duelTitle;

  /// No description provided for @duelYourTurn.
  ///
  /// In en, this message translates to:
  /// **'Your turn'**
  String get duelYourTurn;

  /// No description provided for @duelBardThinking.
  ///
  /// In en, this message translates to:
  /// **'The bard is thinking…'**
  String get duelBardThinking;

  /// No description provided for @duelYouWin.
  ///
  /// In en, this message translates to:
  /// **'You beat the bard!'**
  String get duelYouWin;

  /// No description provided for @duelBardWins.
  ///
  /// In en, this message translates to:
  /// **'The bard wins!'**
  String get duelBardWins;

  /// No description provided for @duelDraw.
  ///
  /// In en, this message translates to:
  /// **'A draw!'**
  String get duelDraw;

  /// No description provided for @duelPlayAgain.
  ///
  /// In en, this message translates to:
  /// **'Play again'**
  String get duelPlayAgain;

  /// No description provided for @duelHint.
  ///
  /// In en, this message translates to:
  /// **'Click a column or press 1–7 to drop'**
  String get duelHint;

  /// No description provided for @syncServerPlaylists.
  ///
  /// In en, this message translates to:
  /// **'{sent, plural, one{{sent} playlist from the server} other{{sent} playlists from the server}}, {written, plural, =0{none rewritten} other{{written} rewritten}}'**
  String syncServerPlaylists(int sent, int written);

  /// No description provided for @syncPlaylistsRewritten.
  ///
  /// In en, this message translates to:
  /// **'{written, plural, one{{written} playlist rewritten} other{{written} playlists rewritten}}'**
  String syncPlaylistsRewritten(int written);

  /// No description provided for @syncOwnPlaylistsRead.
  ///
  /// In en, this message translates to:
  /// **'{read, plural, one{{read} of yours read} other{{read} of yours read}}'**
  String syncOwnPlaylistsRead(int read);

  /// No description provided for @syncUnknownEntries.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{({count} entry unknown)} other{({count} entries unknown)}}'**
  String syncUnknownEntries(int count);

  /// Opens the web app's Devices tab, where the entries of the card's own playlists that matched no track wait for review.
  ///
  /// In en, this message translates to:
  /// **'Review them in the web app'**
  String get reviewUnknownEntries;

  /// No description provided for @missingUndecided.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} track the server expects is missing on this card. An automatic sync leaves that for you to decide.} other{{count} tracks the server expects are missing on this card. An automatic sync leaves that for you to decide.}}'**
  String missingUndecided(int count);

  /// No description provided for @keptAtPairing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{This card already held {count} file when it was paired: Trobar keeps it, and never offers it for deletion.} other{This card already held {count} files when it was paired: Trobar keeps them, and never offers them for deletion.}}'**
  String keptAtPairing(int count);

  /// No description provided for @atPairingUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Deletions are paused on this card: its list of the files it held when it was paired can\'t be read. Trobar deletes nothing from the card until that list can be read again.'**
  String get atPairingUnreadable;

  /// No description provided for @decide.
  ///
  /// In en, this message translates to:
  /// **'Decide'**
  String get decide;

  /// No description provided for @orphansIntro.
  ///
  /// In en, this message translates to:
  /// **'Usually leftovers from a format change, but files you copied here yourself show up too. Tick the ones to delete; the rest stay.'**
  String get orphansIntro;

  /// No description provided for @orphansSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get orphansSelectAll;

  /// No description provided for @orphansDeleteSelected.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Delete {count} file} other{Delete {count} files}}'**
  String orphansDeleteSelected(int count);

  /// No description provided for @orphansAlwaysKeep.
  ///
  /// In en, this message translates to:
  /// **'Always keep files Trobar didn\'t put here, and stop asking'**
  String get orphansAlwaysKeep;

  /// No description provided for @orphansConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Delete {count} file for good?} other{Delete {count} files for good?}}'**
  String orphansConfirmTitle(int count);

  /// No description provided for @orphansConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{size} in all{audio, plural, =0{.} one{, including {audio} music file.} other{, including {audio} music files.}} Trobar has no copy of what it didn\'t put here: a deleted file can\'t be brought back.'**
  String orphansConfirmBody(String size, int audio);

  /// No description provided for @orphansConfirmDelete.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Delete {count} file} other{Delete {count} files}}'**
  String orphansConfirmDelete(int count);

  /// No description provided for @sizeMegabytes.
  ///
  /// In en, this message translates to:
  /// **'{n} MB'**
  String sizeMegabytes(String n);

  /// No description provided for @sizeGigabytes.
  ///
  /// In en, this message translates to:
  /// **'{n} GB'**
  String sizeGigabytes(String n);

  /// No description provided for @settingsOrphanPolicy.
  ///
  /// In en, this message translates to:
  /// **'When the card has files Trobar didn\'t put there'**
  String get settingsOrphanPolicy;

  /// No description provided for @settingsOrphanAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask each time'**
  String get settingsOrphanAsk;

  /// No description provided for @settingsOrphanKeep.
  ///
  /// In en, this message translates to:
  /// **'Always keep them'**
  String get settingsOrphanKeep;

  /// No description provided for @goneTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} track is no longer on the server} other{{count} tracks are no longer on the server}}'**
  String goneTitle(int count);

  /// No description provided for @goneBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Its file left the server\'s library. The copy on this card stays, and still plays, until you choose.} other{Their files left the server\'s library. The copies on this card stay, and still play, until you choose.}}'**
  String goneBody(int count);

  /// No description provided for @goneBodyNoCopy.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Trobar tried to download it, but its file left the server. This card has no copy of it.} other{Trobar tried to download them, but their files left the server. This card has no copy of them.}}'**
  String goneBodyNoCopy(int count);

  /// No description provided for @goneShowWhich.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Show which} other{Show which}}'**
  String goneShowWhich(int count);

  /// No description provided for @goneHideList.
  ///
  /// In en, this message translates to:
  /// **'Hide the list'**
  String get goneHideList;

  /// No description provided for @goneDecideLater.
  ///
  /// In en, this message translates to:
  /// **'Decide later'**
  String get goneDecideLater;

  /// No description provided for @goneKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep on this card'**
  String get goneKeep;

  /// No description provided for @goneDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete from this card'**
  String get goneDelete;

  /// No description provided for @goneForget.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Forget it} other{Forget them}}'**
  String goneForget(int count);

  /// No description provided for @goneDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Delete {count} track from this card?} other{Delete {count} tracks from this card?}}'**
  String goneDeleteTitle(int count);

  /// No description provided for @goneDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{It\'s no longer on the server, so Trobar can\'t download it again.} other{They\'re no longer on the server, so Trobar can\'t download them again.}}'**
  String goneDeleteBody(int count);

  /// No description provided for @goneDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get goneDeleteConfirm;

  /// No description provided for @goneUndecided.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} track on this card is no longer on the server. An automatic sync leaves that for you to decide.} other{{count} tracks on this card are no longer on the server. An automatic sync leaves that for you to decide.}}'**
  String goneUndecided(int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
