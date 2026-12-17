// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// Tracks no longer on the server: a manual sync asks (Keep, Delete, Decide
// later; Forget them when the card has no copy); an automatic one only says
// so on the card screen, and its Decide asks.

import 'dart:convert';
import 'dart:io';

import 'paired_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trobar_desktop/app_prefs.dart';
import 'package:trobar_desktop/card_store.dart';
import 'package:trobar_desktop/gone_dialog.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/main.dart';
import 'package:trobar_desktop/models.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');
const _held = 'A/B/01 - Kept.flac';
const _noCopy = 'A/B/02 - Lost.flac';

void main() {
  late Directory root;
  late List<String> paths;
  late Map<String, List<Object?>> bodies;
  setUp(() async {
    root = pairedCardSync('trobar_gone');
    paths = [];
    bodies = {};
    await AppPrefs.load(file: File('${root.path}/prefs.json'));
    // The prefs file sits on this test card: keep the stray-file question out.
    AppPrefs.instance.orphanPolicy = 'keep';
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// A server that lists [gone] as no longer on it (also as downloaded).
  MockClient server(List<(int, String)> gone) => MockClient((req) async {
        paths.add(req.url.path);
        if (req.method == 'POST') {
          bodies.putIfAbsent(req.url.path, () => []).add(jsonDecode(req.body));
        }
        if (req.url.path == '/api/device/info') {
          return http.Response('{"name": "Card"}', 200);
        }
        if (req.url.path == '/api/device/changes') {
          final refs = [for (final (id, p) in gone) {'track_id': id, 'relative_path': p, 'size': 1}];
          return http.Response(
              jsonEncode({'to_download': [], 'to_delete': [], 'downloaded': refs, 'gone': refs}), 200);
        }
        return http.Response('{"status": "ok", "kept": 1}', 200);
      });

  bool idle() => find.byIcon(Icons.sync).evaluate().isNotEmpty;

  Future<void> pumpUntil(WidgetTester tester, bool Function() done, String what) async {
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (done()) return;
    }
    fail('still waiting after about 10 s for $what (requests: $paths)');
  }

  Future<AppLocalizations> open(WidgetTester tester, List<(int, String)> gone,
      {bool autoSync = false, Locale? locale}) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(root: root, config: _config, autoSync: autoSync, client: server(gone)),
      ));
    });
    await pumpUntil(
        tester,
        () => paths.contains('/api/device/info') &&
            (!autoSync || (paths.contains('/api/device/changes') && idle())),
        'the card to load');
    return AppLocalizations.of(tester.element(find.byType(CardScreen)));
  }

  Future<void> syncUntilAsked(WidgetTester tester) async {
    await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
    await pumpUntil(tester, () => find.byType(GoneDialog).evaluate().isNotEmpty, 'the gone question');
  }

  Future<void> tap(WidgetTester tester, String text, bool Function() until, String what) async {
    await tester.runAsync(() async => tester.tap(find.text(text)));
    await pumpUntil(tester, until, what);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  File onCard(String rel) => File('${root.path}/$rel');

  void putHeld() => onCard(_held)
    ..createSync(recursive: true)
    ..writeAsBytesSync([1, 2, 3]);

  testWidgets('Keep: the server forgets the copy, the card remembers it, the one without a copy is forgotten',
      (tester) async {
    putHeld();
    final l = await open(tester, [(1, _held), (2, _noCopy)]);
    await syncUntilAsked(tester);
    expect(find.text(l.goneTitle(2)), findsOneWidget);
    expect(find.text(l.goneBody(2)), findsOneWidget);
    await tester.runAsync(() async => tester.tap(find.byKey(const ValueKey('gone_show_which'))));
    await tester.pump();
    expect(find.text('$_held\n$_noCopy'), findsOneWidget);

    await tap(tester, l.goneKeep, () => bodies.containsKey('/api/device/missing-tracks') && idle(), 'Keep to finish');
    expect(bodies['/api/device/gone'], [
      {'keep': [1]}
    ]);
    expect(bodies['/api/device/missing-tracks'], [
      {'redownload': [], 'exclude': [2]}
    ]);
    expect(await tester.runAsync(() => readKept(root)), {_held});
    expect(onCard(_held).existsSync(), isTrue);
    await finish(tester);
  });

  testWidgets('Delete asks first; Cancel changes nothing, Delete removes the file and tells the server',
      (tester) async {
    putHeld();
    final l = await open(tester, [(1, _held)]);
    await syncUntilAsked(tester);
    await tap(tester, l.goneDelete, () => find.text(l.goneDeleteTitle(1)).evaluate().isNotEmpty, 'the confirmation');
    expect(find.text(l.goneDeleteBody(1)), findsOneWidget);
    await tap(tester, l.cancel, idle, 'the sync to end');
    expect(onCard(_held).existsSync(), isTrue);
    expect(bodies['/api/device/ack'], isNull);
    await tester.pump();
    expect(find.text(l.syncSummary(0, 0)), findsOneWidget);

    await syncUntilAsked(tester);
    await tap(tester, l.goneDelete, () => find.text(l.goneDeleteTitle(1)).evaluate().isNotEmpty, 'the confirmation');
    await tap(tester, l.goneDeleteConfirm, () => bodies.containsKey('/api/device/ack') && idle(), 'Delete to finish');
    expect(onCard(_held).existsSync(), isFalse);
    expect(bodies['/api/device/ack'], [
      {'track_id': 1, 'status': 'removed'}
    ]);
    // The deleted copy is in the sync's summary.
    await tester.pump();
    expect(find.text(l.syncSummary(0, 1)), findsOneWidget);
    expect(bodies['/api/device/gone'], isNull);
    await finish(tester);
  });

  testWidgets('the space is reported again after Delete, and only once when nothing was deleted',
      (tester) async {
    putHeld();
    final l = await open(tester, [(1, _held)]);
    await syncUntilAsked(tester);
    await tap(tester, l.goneKeep, () => bodies.containsKey('/api/device/gone') && idle(), 'Keep to finish');
    expect(bodies['/api/device/storage'], hasLength(1));

    bodies.clear();
    putHeld();
    await syncUntilAsked(tester);
    await tap(tester, l.goneDelete, () => find.text(l.goneDeleteTitle(1)).evaluate().isNotEmpty, 'the confirmation');
    await tap(tester, l.goneDeleteConfirm, () => bodies.containsKey('/api/device/ack') && idle(), 'Delete to finish');
    expect(onCard(_held).existsSync(), isFalse);
    // The first report is the sync's own, before the question; the second
    // comes after the copy was deleted.
    expect(bodies['/api/device/storage'], hasLength(2));
    await finish(tester);
  });

  testWidgets('a card gone while the question sat open: Keep records and tells nothing', (tester) async {
    putHeld();
    final l = await open(tester, [(1, _held)]);
    await syncUntilAsked(tester);
    final away = Directory('${root.path}-away');
    root.renameSync(away.path); // unplugged
    addTearDown(() => away.existsSync() ? away.renameSync(root.path) : null);
    await tap(tester, l.goneKeep, idle, 'the sync to end');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(bodies['/api/device/gone'], isNull);
    expect(keptFileFor(root).existsSync(), isFalse); // nothing recorded at the old place
    root.deleteSync(recursive: true); // the sync's own last_sync.json landed there
    away.renameSync(root.path);
    await finish(tester);
  });

  testWidgets('one held track is spoken of as one, in French', (tester) async {
    putHeld();
    final l = await open(tester, [(1, _held)], locale: const Locale('fr'));
    await syncUntilAsked(tester);
    expect(find.text(l.goneTitle(1)), findsOneWidget);
    expect(find.text(l.goneBody(1)), findsOneWidget);
    expect(l.goneBody(1), startsWith('Son fichier'));
    expect(find.text('Voir lequel'), findsOneWidget);
    await tap(tester, l.goneDecideLater, idle, 'the sync to end');
    await finish(tester);
  });

  testWidgets('with no copy on the card the choice is Forget them', (tester) async {
    final l = await open(tester, [(2, _noCopy)]);
    await syncUntilAsked(tester);
    expect(find.text(l.goneBodyNoCopy(1)), findsOneWidget);
    expect(find.text(l.goneKeep), findsNothing);
    await tap(tester, l.goneForget(1), () => bodies.containsKey('/api/device/missing-tracks') && idle(), 'Forget to finish');
    expect(bodies['/api/device/missing-tracks'], [
      {'redownload': [], 'exclude': [2]}
    ]);
    await finish(tester);
  });

  testWidgets('Decide later changes nothing', (tester) async {
    putHeld();
    final l = await open(tester, [(1, _held)]);
    await syncUntilAsked(tester);
    await tap(tester, l.goneDecideLater, idle, 'the sync to end');
    expect(bodies.keys, isNot(anyOf(contains('/api/device/gone'), contains('/api/device/ack'),
        contains('/api/device/missing-tracks'))));
    expect(onCard(_held).existsSync(), isTrue);
    await finish(tester);
  });

  testWidgets('an automatic sync only says so, and Decide asks', (tester) async {
    putHeld();
    final l = await open(tester, [(1, _held)], autoSync: true);
    expect(find.text(l.goneUndecided(1)), findsOneWidget);
    expect(find.byType(GoneDialog), findsNothing);
    expect(bodies.keys, isNot(contains('/api/device/gone')));
    await tap(tester, l.decide, () => find.byType(GoneDialog).evaluate().isNotEmpty, 'the gone question');
    await finish(tester);
  });
}
