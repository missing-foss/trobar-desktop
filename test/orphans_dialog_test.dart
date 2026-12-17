// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// What an unattended sync leaves undecided is said on the card screen until
// a manual sync decides it; the files no track claims are offered one by
// one, nothing ticked, with a standing "keep them" that stops the question.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'paired_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trobar_desktop/app_prefs.dart';
import 'package:trobar_desktop/card_store.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/main.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/orphans_dialog.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');

void main() {
  late Directory root;
  late List<String> paths;
  String? manifestBody;
  setUp(() async {
    manifestBody = null;
    root = pairedCardSync('trobar_orphans');
    paths = [];
    await loadPrefsOffCard();
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// A server that believes [missing] tracks are on the card (they aren't).
  ///
  /// With [pullCard], the server has two tracks to download, and the card
  /// is pulled out when the first is asked for. With [heldMatches], the
  /// server wants one track (7) until the card reports the files it holds,
  /// and then matches it to one of them.
  MockClient server({int missing = 0, int manifestStatus = 200, Future<void>? holdChanges, bool pullCard = false,
          bool heldMatches = false, List<String> toDelete = const []}) =>
      MockClient((req) async {
        paths.add(req.url.path);
        if (req.url.path == '/api/device/held') {
          return http.Response('{"matched": 1, "paths": ["Mine/phare.flac"]}', 200);
        }
        if (req.url.path.startsWith('/api/device/file/')) {
          if (pullCard && root.existsSync()) {
            // Gone, and nothing can be written there again: a file where
            // its folder was, so nothing recreates it.
            root.deleteSync(recursive: true);
            File(root.path).writeAsStringSync('');
          }
          return http.Response('abc', 200);
        }
        if (req.url.path == '/api/device/manifest') manifestBody = req.body;
        if (req.url.path == '/api/device/changes' && holdChanges != null) await holdChanges;
        if (req.url.path == '/api/device/manifest' && manifestStatus != 200) {
          return http.Response('', manifestStatus);
        }
        if (req.url.path == '/api/device/info') {
          return http.Response('{"name": "Card"}', 200);
        }
        if (req.url.path == '/api/device/changes') {
          return http.Response(
              jsonEncode({
                'to_download': [
                  if (pullCard)
                    for (var i = 8; i <= 9; i++)
                      {'track_id': i, 'relative_path': 'Alice Ray/Lanternes/0$i - Phare.flac', 'size': 3},
                  if (heldMatches && !paths.contains('/api/device/held'))
                    {'track_id': 7, 'relative_path': 'Alice Ray/Lanternes/01 - Phare.flac', 'size': 10},
                ],
                'to_delete': [
                  for (final (i, path) in toDelete.indexed) {'track_id': 50 + i, 'relative_path': path}
                ],
                'downloaded': [
                  for (var i = 1; i <= missing; i++)
                    {'track_id': i, 'relative_path': 'A/B/0$i - Gone.flac', 'size': 1}
                ],
              }),
              200);
        }
        return http.Response('{"status": "ok"}', 200);
      });

  /// No sync is running: the button shows its sync icon again.
  bool idle() => find.byIcon(Icons.sync).evaluate().isNotEmpty;

  bool asking() => find.byType(OrphansDialog).evaluate().isNotEmpty;

  /// The second question, before a deletion of music or of many files.
  bool confirming() => find.byKey(orphansConfirmKey).evaluate().isNotEmpty;

  int changesAsked() => paths.where((p) => p == '/api/device/changes').length;

  /// Pumps until [done] holds, letting the real work (file I/O, the mock
  /// client) run between pumps, and fails naming [what] if it never does.
  /// A fixed wait here was too short when the machine was busy. The limit
  /// counts real 20 ms waits, because the test's clock is fake.
  Future<void> pumpUntil(WidgetTester tester, bool Function() done, String what) async {
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (done()) return;
    }
    fail('still waiting after about 10 s for $what '
        '(requests: $paths, idle: ${idle()}, asking: ${asking()})');
  }

  Future<AppLocalizations> open(WidgetTester tester,
      {required bool autoSync, int missing = 0, int manifestStatus = 200, Future<void>? holdChanges,
      bool pullCard = false, bool heldMatches = false, List<String> toDelete = const []}) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(
            root: root, config: _config, autoSync: autoSync,
            client: server(missing: missing, manifestStatus: manifestStatus, holdChanges: holdChanges,
                pullCard: pullCard, heldMatches: heldMatches, toDelete: toDelete)),
      ));
    });
    await pumpUntil(
        tester,
        () => paths.contains('/api/device/info') && (!autoSync || (changesAsked() > 0 && idle())),
        autoSync ? 'the unattended sync to finish' : 'the card to load');
    return AppLocalizations.of(tester.element(find.byType(CardScreen)));
  }

  /// Starts a sync by hand, then pumps until [until] holds. The tap is made
  /// inside runAsync so the sync's real work runs outside the fake clock.
  Future<void> manualSync(WidgetTester tester, bool Function() until, String what) async {
    await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
    await pumpUntil(tester, until, what);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  Future<void> orphans(List<String> names) => Future.wait([
        for (final n in names) File('${root.path}/Mine/$n').create(recursive: true)
      ]);

  testWidgets('what an unattended sync leaves undecided is said, and Decide asks',
      (tester) async {
    final l = await open(tester, autoSync: true, missing: 3);
    expect(find.text(l.missingUndecided(3)), findsOneWidget);
    expect(paths, isNot(contains('/api/device/missing-tracks')));

    await tester.runAsync(() async => tester.tap(find.text(l.decide)));
    await pumpUntil(tester, () => find.text(l.missingTitle(3)).evaluate().isNotEmpty,
        'the missing-tracks question');
    expect(find.text(l.missingTitle(3)), findsOneWidget);
    // It names them.
    expect(tester.widget<SelectableText>(find.byKey(missingListKey)).data,
        'A/B/01 - Gone.flac\nA/B/02 - Gone.flac\nA/B/03 - Gone.flac');
    await finish(tester);
  });

  testWidgets('one missing track is asked about as one, and named', (tester) async {
    final l = await open(tester, autoSync: true, missing: 1);
    await tester.runAsync(() async => tester.tap(find.text(l.decide)));
    await pumpUntil(tester, () => find.text(l.missingTitle(1)).evaluate().isNotEmpty,
        'the missing-tracks question');
    expect(find.text(l.missingBody(1)), findsOneWidget);
    expect(find.text(l.leaveDeleted(1)), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byKey(missingListKey)).data, 'A/B/01 - Gone.flac');
    await finish(tester);
  });

  testWidgets('a manual sync that decides takes the banner away', (tester) async {
    final l = await open(tester, autoSync: true, missing: 2);
    expect(find.text(l.missingUndecided(2)), findsOneWidget); // the control

    // "keep" as well: the prefs file is on the card, and otherwise the sync
    // stops to ask about it, still running, with the banner hidden anyway.
    AppPrefs.instance
      ..missingPolicy = 'exclude'
      ..orphanPolicy = 'keep';
    await manualSync(tester, () => paths.contains('/api/device/missing-tracks') && idle(),
        'the deciding sync to finish');
    expect(paths, contains('/api/device/missing-tracks')); // it decided
    expect(find.text(l.missingUndecided(2)), findsNothing);
    await finish(tester);
  });

  testWidgets('only the ticked files are deleted', (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    await tester.runAsync(() => orphans(['keep.mp3', 'old.flac']));
    final l = await open(tester, autoSync: false);
    await manualSync(tester, asking, 'the orphans question');
    expect(find.text(l.orphansTitle(2)), findsOneWidget);

    await tester.tap(find.widgetWithText(CheckboxListTile, 'Mine/old.flac'));
    await tester.pump();
    await tester.tap(find.text(l.orphansDeleteSelected(1)));
    // Music: asked a second time, with the count and the size.
    await pumpUntil(tester, confirming, 'the second question');
    expect(find.text(l.orphansConfirmTitle(1)), findsOneWidget);
    expect(find.text(l.orphansConfirmBody(l.sizeMegabytes('1'), 1)), findsOneWidget);
    await tester.tap(find.text(l.orphansConfirmDelete(1)));
    await pumpUntil(tester, () => !File('${root.path}/Mine/old.flac').existsSync() && idle(),
        'the ticked file to be deleted');
    expect(File('${root.path}/Mine/old.flac').existsSync(), isFalse);
    expect(File('${root.path}/Mine/keep.mp3').existsSync(), isTrue);
    // The space is reported twice: by the sync itself, before the
    // question, and again once the file was deleted.
    expect(paths.where((p) => p == '/api/device/storage'), hasLength(2));
    // The deletion is in the sync's summary.
    await tester.pump();
    expect(find.text(l.syncSummary(0, 1)), findsOneWidget);
    await finish(tester);
  });

  testWidgets('what was on the card when it was paired is never offered for deletion',
      (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    // A newly paired card that already holds the person's own music.
    await tester.runAsync(() async {
      await orphans(['own.flac']);
      await markManifestPending(root);
    });
    final l = await open(tester, autoSync: false);
    await pumpUntil(tester, () => paths.contains('/api/device/manifest'), 'the pairing manifest');
    await tester.runAsync(() => orphans(['later.flac'])); // arrived after pairing
    await manualSync(tester, asking, 'the orphans question');
    expect(find.widgetWithText(CheckboxListTile, 'Mine/later.flac'), findsOneWidget); // the control
    expect(find.widgetWithText(CheckboxListTile, 'Mine/own.flac'), findsNothing);
    await tester.tap(find.text(l.keep));
    await pumpUntil(tester, idle, 'the sync to finish');
    await finish(tester);
  });

  testWidgets('a newly paired card sends the tags of the music it holds with its manifest', (tester) async {
    await tester.runAsync(() async {
      final f = File('${root.path}/Hand copied/Alice Ray/phare.flac');
      await f.parent.create(recursive: true);
      await File('test/fixtures/tags/tone.flac').copy(f.path);
      await markManifestPending(root);
    });
    await open(tester, autoSync: false);
    await pumpUntil(tester, () => manifestBody != null, 'the pairing manifest');
    final body = jsonDecode(manifestBody!) as Map<String, dynamic>;
    expect(body['paths'], ['Hand copied/Alice Ray/phare.flac']);
    expect(body['tagged'], [
      {'path': 'Hand copied/Alice Ray/phare.flac', 'artist': 'Alice Ray', 'album': 'Lanternes d’été',
        'title': 'Phare', 'duration': 3.5}
    ]);
    await finish(tester);
  });

  testWidgets('a card pulled out during the sync says so, and the message stays', (tester) async {
    final l = await open(tester, autoSync: false, pullCard: true);
    await manualSync(tester, () => paths.any((p) => p.startsWith('/api/device/file/')), 'a download');
    await pumpUntil(tester, idle, 'the sync to finish');
    await tester.pump();
    expect(find.textContaining('Tracks copied: 0 of 2'), findsOneWidget);
    // Interrupted, not "Synced", above the message.
    expect(find.text(l.syncInterrupted(0, 0)), findsOneWidget);
    expect(find.text(l.syncSummary(0, 0)), findsNothing);
    expect(paths.where((p) => p.startsWith('/api/device/file/')), hasLength(1));
    expect(paths, isNot(contains('/api/device/ack')));
    await finish(tester);
    await tester.runAsync(() async {
      await File(root.path).delete();
      await root.create();
    });
  });

  testWidgets("a track the person's own file matches is not downloaded beside it", (tester) async {
    AppPrefs.instance.orphanPolicy = 'keep';
    await tester.runAsync(() async {
      final f = File('${root.path}/Mine/phare.flac');
      await f.parent.create(recursive: true);
      await File('test/fixtures/tags/tone.flac').copy(f.path);
    });
    await open(tester, autoSync: false, heldMatches: true);
    await manualSync(tester, () => paths.contains('/api/device/held'), 'the held report');
    await pumpUntil(tester, idle, 'the sync to finish');
    // Asked for its changes again after the match, and downloaded nothing.
    expect(paths.where((p) => p == '/api/device/changes').length, greaterThanOrEqualTo(2));
    expect(paths.where((p) => p.startsWith('/api/device/file/')), isEmpty);
    await finish(tester);
  });

  testWidgets('an unreadable at-pairing list holds deletions and says so until it can be read', (tester) async {
    const removed = 'Alice Ray/Lanternes/01 - Phare.flac';
    // No question about strays once the list reads: only the deletion is watched.
    AppPrefs.instance.orphanPolicy = 'keep';
    await tester.runAsync(() async {
      await File('${root.path}/$removed').create(recursive: true);
      final list = atPairingFileFor(root);
      await list.parent.create(recursive: true);
      await list.writeAsString('{"paths": ["Mine/ow'); // a write cut short
    });
    final l = await open(tester, autoSync: false, toDelete: [removed]);
    expect(find.byKey(atPairingUnreadableKey), findsOneWidget);
    expect(find.text(l.atPairingUnreadable), findsOneWidget);
    await manualSync(tester, () => changesAsked() > 0, 'the sync to start');
    await pumpUntil(tester, idle, 'the sync to finish');
    // Held: the file stays, nothing is acknowledged, and the note is still there.
    expect(await tester.runAsync(() => File('${root.path}/$removed').exists()), isTrue);
    expect(paths, isNot(contains('/api/device/ack')));
    expect(find.byKey(atPairingUnreadableKey), findsOneWidget);
    // The list can be read again: the next sync deletes, and the note goes.
    await tester.runAsync(() => atPairingFileFor(root).writeAsString('{"paths": []}\n'));
    await manualSync(tester, () => paths.contains('/api/device/ack'), 'the deletion');
    await pumpUntil(tester, () => idle() && find.byKey(atPairingUnreadableKey).evaluate().isEmpty, 'the note to go');
    expect(await tester.runAsync(() => File('${root.path}/$removed').exists()), isFalse);
    await finish(tester);
  });

  testWidgets('a card whose at-pairing list reads, or has none, says nothing about deletions', (tester) async {
    await open(tester, autoSync: false);
    expect(find.byKey(atPairingUnreadableKey), findsNothing);
    await finish(tester);
    await tester.runAsync(() => addAtPairing(root, ['Mine/own.flac']));
    await open(tester, autoSync: false);
    expect(find.byKey(atPairingUnreadableKey), findsNothing);
    await finish(tester);
  });

  testWidgets('a newly paired card that held files says how many Trobar keeps', (tester) async {
    await tester.runAsync(() async {
      await orphans(['one.flac', 'two.flac', 'notes.txt']);
      await markManifestPending(root);
    });
    final l = await open(tester, autoSync: false);
    await pumpUntil(tester, () => find.byKey(keptAtPairingKey).evaluate().isNotEmpty, 'the kept-files note');
    expect(find.text(l.keptAtPairing(3)), findsOneWidget);
    await finish(tester);
  });

  testWidgets('the kept-files note stays on screen during the first sync', (tester) async {
    await tester.runAsync(() async {
      await orphans(['one.flac']);
      await markManifestPending(root);
    });
    final release = Completer<void>();
    await open(tester, autoSync: false, holdChanges: release.future);
    await pumpUntil(tester, () => find.byKey(keptAtPairingKey).evaluate().isNotEmpty, 'the kept-files note');
    // The sync is under way: it has asked for its changes, which the server holds.
    await manualSync(tester, () => changesAsked() > 0 && !idle(), 'the first sync to start');
    expect(find.byKey(keptAtPairingKey), findsOneWidget);
    release.complete();
    await pumpUntil(tester, idle, 'the sync to finish');
    expect(find.byKey(keptAtPairingKey), findsOneWidget);
    await finish(tester);
  });

  testWidgets('an empty card, or one opened again later, says nothing about kept files', (tester) async {
    // Paired empty: nothing to keep.
    await tester.runAsync(() => markManifestPending(root));
    await open(tester, autoSync: false);
    // Recovery has run once the pending marker is gone (an empty card sends no manifest).
    for (var i = 0; i < 500 && await tester.runAsync(() => manifestPending(root)) == true; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(await tester.runAsync(() => manifestPending(root)), isFalse);
    await tester.pump();
    expect(find.byKey(keptAtPairingKey), findsNothing);
    await finish(tester);

    // Files there, but the list was recorded at an earlier open: not said again.
    await tester.runAsync(() async {
      await orphans(['own.flac']);
      await addAtPairing(root, ['Mine/own.flac']);
      await markManifestPending(root);
    });
    paths.clear();
    await open(tester, autoSync: false);
    await pumpUntil(tester, () => paths.contains('/api/device/manifest'), 'the retried manifest');
    await tester.pump();
    expect(find.byKey(keptAtPairingKey), findsNothing);
    await finish(tester);
  });

  testWidgets('the at-pairing list is recorded once, not again when the manifest is retried',
      (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    await tester.runAsync(() async {
      await orphans(['own.flac']);
      await markManifestPending(root);
    });
    // The manifest upload fails, so the card stays pending and the next open retries.
    await open(tester, autoSync: false, manifestStatus: 500);
    await pumpUntil(tester, () => paths.contains('/api/device/manifest'), 'the first manifest');
    final first = await tester.runAsync(() => readAtPairing(root));
    expect(first, contains('Mine/own.flac'));
    expect(await tester.runAsync(() => manifestPending(root)), isTrue); // the control: still pending
    await finish(tester);

    await tester.runAsync(() => orphans(['later.flac'])); // as if a sync had downloaded it
    paths.clear();
    await open(tester, autoSync: false, manifestStatus: 500);
    await pumpUntil(tester, () => paths.contains('/api/device/manifest'), 'the retried manifest');
    expect(await tester.runAsync(() => readAtPairing(root)), first);
    await finish(tester);
  });

  testWidgets('closing the second question without a button deletes nothing', (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    await tester.runAsync(() => orphans(['a.flac']));
    final l = await open(tester, autoSync: false);
    await manualSync(tester, asking, 'the orphans question');
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Mine/a.flac'));
    await tester.pump();
    await tester.tap(find.text(l.orphansDeleteSelected(1)));
    await pumpUntil(tester, confirming, 'the second question');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpUntil(tester, () => !confirming() && idle(), 'the sync to finish');
    expect(File('${root.path}/Mine/a.flac').existsSync(), isTrue);
    await finish(tester);
  });

  group('when deleting asks twice', () {
    List<String> files(int n, String ext) => [for (var i = 0; i < n; i++) 'Mine/f$i.$ext'];
    test('any music, whatever the case of its extension', () {
      expect(needsSecondQuestion(['Mine/notes.txt']), isFalse); // the control
      for (final f in ['Mine/A.MP3', 'Mine/B.FLAC', 'Mine/c.Mp3', 'Mine/d.flac']) {
        expect(needsSecondQuestion([f]), isTrue, reason: f);
      }
      expect(audioCount(['Mine/A.MP3', 'Mine/B.FLAC', 'Mine/x.txt']), 2);
    });
    test('more than 20 files: 20 are asked once, 21 twice', () {
      expect(needsSecondQuestion(files(20, 'txt')), isFalse);
      expect(needsSecondQuestion(files(21, 'txt')), isTrue);
    });
  });

  testWidgets('a size never reads less than it is', (tester) async {
    await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SizedBox()));
    final l = AppLocalizations.of(tester.element(find.byType(SizedBox)));
    expect(sizeText(l, 1000001), l.sizeMegabytes('2'));
    expect(sizeText(l, 1), l.sizeMegabytes('1'));
    expect(sizeText(l, 1040000000), l.sizeGigabytes('1.1'));
  });

  testWidgets('Select all then Delete, cancelled at the second question, deletes nothing',
      (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    await tester.runAsync(() => orphans(['a.flac', 'b.mp3', 'notes.txt']));
    final l = await open(tester, autoSync: false);
    await manualSync(tester, asking, 'the orphans question');
    await tester.tap(find.text(l.orphansSelectAll));
    await tester.pump();
    const n = 3;
    await tester.tap(find.text(l.orphansDeleteSelected(n)));
    await pumpUntil(tester, confirming, 'the second question');
    expect(find.text(l.orphansConfirmTitle(n)), findsOneWidget);
    expect(find.text(l.orphansConfirmBody(l.sizeMegabytes('1'), 2)), findsOneWidget);
    await tester.tap(find.text(l.cancel));
    await pumpUntil(tester, idle, 'the sync to finish');
    for (final f in ['a.flac', 'b.mp3', 'notes.txt']) {
      expect(File('${root.path}/Mine/$f').existsSync(), isTrue, reason: f);
    }
    await finish(tester);
  });

  testWidgets('a few files and no music go without a second question', (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    await tester.runAsync(() => orphans(['old.part', 'notes.txt']));
    final l = await open(tester, autoSync: false);
    await manualSync(tester, asking, 'the orphans question');
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Mine/old.part'));
    await tester.pump();
    await tester.tap(find.text(l.orphansDeleteSelected(1)));
    await pumpUntil(tester, () => !File('${root.path}/Mine/old.part').existsSync() && idle(),
        'the ticked file to be deleted');
    expect(find.text(l.orphansConfirmTitle(1)), findsNothing);
    expect(File('${root.path}/Mine/notes.txt').existsSync(), isTrue);
    await tester.pump();
    expect(find.text(l.syncSummary(0, 1)), findsOneWidget);
    await finish(tester);
  });

  testWidgets('more than 20 files ask a second time even with no music', (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    await tester.runAsync(() => orphans([for (var i = 0; i < 21; i++) 'n$i.txt']));
    final l = await open(tester, autoSync: false);
    await manualSync(tester, asking, 'the orphans question');
    await tester.tap(find.text(l.orphansSelectAll));
    await tester.pump();
    const n = 21;
    await tester.tap(find.text(l.orphansDeleteSelected(n)));
    await pumpUntil(tester, confirming, 'the second question');
    expect(find.text(l.orphansConfirmBody(l.sizeMegabytes('1'), 0)), findsOneWidget);
    await tester.tap(find.text(l.orphansConfirmDelete(n)));
    await pumpUntil(tester, () => !File('${root.path}/Mine/n0.txt').existsSync() && idle(),
        'the files to be deleted');
    await finish(tester);
  });

  testWidgets('"always keep" is remembered, and the next sync asks nothing',
      (tester) async {
    AppPrefs.instance.missingPolicy = 'exclude';
    await tester.runAsync(() => orphans(['mine.mp3']));
    final l = await open(tester, autoSync: false);
    await manualSync(tester, asking, 'the orphans question');
    await tester.tap(find.text(l.orphansAlwaysKeep));
    await tester.pump();
    await tester.tap(find.text(l.keep));
    await pumpUntil(tester, () => AppPrefs.instance.orphanPolicy == 'keep' && idle(),
        '"always keep" to be saved and the sync to finish');
    // Let the dialog's exit run out on the fake clock: until it has, its
    // barrier takes the next tap and no second sync starts.
    await tester.pump(const Duration(seconds: 1));
    expect(AppPrefs.instance.orphanPolicy, 'keep');
    expect(File('${root.path}/Mine/mine.mp3').existsSync(), isTrue);

    // Any dialog at all, not one with a given count: the prefs file this
    // test saves is on the card too, so a second ask would say "2 files".
    // Wait until the second sync has run and either finished or asked, so
    // "asks nothing" below can't pass before it has even started.
    final before = changesAsked();
    await manualSync(tester, () => changesAsked() > before && (idle() || asking()),
        'the second sync to finish');
    expect(changesAsked(), greaterThan(before)); // the control: the second sync ran
    expect(find.byType(OrphansDialog), findsNothing);
    await finish(tester);
  });

  testWidgets('with "keep" set, a manual sync asks nothing and still syncs',
      (tester) async {
    AppPrefs.instance
      ..missingPolicy = 'exclude'
      ..orphanPolicy = 'keep';
    await tester.runAsync(() => orphans(['mine.mp3']));
    await open(tester, autoSync: false);
    await manualSync(
        tester, () => changesAsked() > 0 && (idle() || asking()), 'the sync to finish');
    expect(paths, contains('/api/device/changes'));
    expect(find.byType(OrphansDialog), findsNothing);
    expect(File('${root.path}/Mine/mine.mp3').existsSync(), isTrue);
    await finish(tester);
  });
}
