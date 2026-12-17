// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
// Show sync logs on the start screen opens the logs folder beside the
// settings; a sync from the card screen writes its log there, questions and
// answers included, without the token, the server's address or the card's
// place on this computer.

import 'dart:convert';
import 'dart:io';

import 'paired_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trobar_desktop/app_prefs.dart';
import 'package:trobar_desktop/gone_dialog.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/l10n/gen/app_localizations.dart';
import 'package:trobar_desktop/main.dart';
import 'package:trobar_desktop/models.dart';
import 'package:trobar_desktop/sync_log.dart';

const _config = DeviceConfig(serverUrl: 'http://srv', token: 't0k');
const _held = 'A/B/01 - Kept.flac';
const _old = 'A/B/03 - Old.flac';

void main() {
  late Directory root;
  late Directory config;
  setUp(() async {
    root = pairedCardSync('trobar_synclogs');
    config = Directory.systemTemp.createTempSync('trobar_synclogs_config');
    await AppPrefs.load(file: File('${config.path}/prefs.json'));
    AppPrefs.instance.orphanPolicy = 'keep';
  });
  tearDown(() {
    root.deleteSync(recursive: true);
    config.deleteSync(recursive: true);
  });

  Future<void> pumpUntil(WidgetTester tester, bool Function() done, String what) async {
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (done()) return;
    }
    fail('still waiting after about 10 s for $what');
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  Future<void> home(WidgetTester tester, Locale locale, void Function(Uri) openUrl) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomeScreen(discover: () async => [], openUrl: openUrl),
    ));
    await tester.pump();
  }

  testWidgets('Show sync logs opens the logs folder beside the settings, made if missing', (tester) async {
    final opened = <Uri>[];
    await home(tester, const Locale('en'), opened.add);
    expect(AppPrefs.instance.logsDir.existsSync(), isFalse);
    await tester.runAsync(() async => tester.tap(find.text('Show sync logs')));
    await pumpUntil(tester, () => opened.isNotEmpty, 'the folder to open');
    expect(opened, [Uri.directory('${config.path}/logs')]);
    expect(AppPrefs.instance.logsDir.existsSync(), isTrue);
    await finish(tester);
  });

  testWidgets('and in French', (tester) async {
    await home(tester, const Locale('fr'), (_) {});
    expect(find.text('Voir les journaux de synchronisation'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a sync writes its log: the start, the question and its answer, the end', (tester) async {
    for (final f in [_held, _old]) {
      File('${root.path}/$f')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
    }
    final refs = [
      {'track_id': 1, 'relative_path': _held, 'size': 3}
    ];
    final client = MockClient((req) async {
      if (req.url.path == '/api/device/info') return http.Response('{"name": "Card"}', 200);
      if (req.url.path == '/api/device/changes') {
        return http.Response(jsonEncode({'to_download': [], 'to_delete': [
          {'track_id': 3, 'relative_path': _old}
        ], 'downloaded': refs, 'gone': refs}), 200);
      }
      return http.Response('{"status": "ok", "kept": 1}', 200);
    });
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CardScreen(root: root, config: _config, client: client),
      ));
    });
    await pumpUntil(tester, () => find.byIcon(Icons.sync).evaluate().isNotEmpty, 'the card to load');
    final l = AppLocalizations.of(tester.element(find.byType(CardScreen)));
    await tester.runAsync(() async => tester.tap(find.byIcon(Icons.sync)));
    await pumpUntil(tester, () => find.byType(GoneDialog).evaluate().isNotEmpty, 'the gone question');
    await tester.runAsync(() async => tester.tap(find.text(l.goneKeep)));
    Future<List<File>> logs() async => (await tester.runAsync(() => SyncLog.files(AppPrefs.instance.logsDir)))!;
    String text = '';
    await pumpUntil(tester, () {
      final files = AppPrefs.instance.logsDir.existsSync()
          ? AppPrefs.instance.logsDir.listSync().whereType<File>().toList()
          : <File>[];
      text = files.length == 1 ? files.single.readAsStringSync() : '';
      return text.contains(' end ');
    }, 'the log to end');
    expect(await logs(), hasLength(1));
    final steps = [for (final line in const LineSplitter().convert(text)) line.substring(20)];
    expect(steps, containsAllInOrder([
      'start asked for',
      'changes 0 to download, 1 to delete, 0 playlist(s) from the server',
      'deleted #3 $_old',
      'asked 1 track(s) no longer on the server',
      'answer keep them',
      'end 0 downloaded, 1 deleted, 0 of 0 playlist(s) rewritten',
    ]));
    for (final secret in ['t0k', 'http://srv', root.path]) {
      expect(text, isNot(contains(secret)), reason: secret);
    }
    await finish(tester);
  });
}
