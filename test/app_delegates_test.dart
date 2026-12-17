// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The app's own MaterialApp must use the shared delegate list. With the
// generated AppLocalizations.localizationsDelegates, a French screen finds no
// MaterialLocalizations and its text fields and dropdowns fail to build. The
// other widget tests build their own MaterialApp, so only this one covers the
// list TrobarApp ships with.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trobar_desktop/l10n/delegates.dart';
import 'package:trobar_desktop/locale_notifier.dart';
import 'package:trobar_desktop/main.dart';

void main() {
  tearDown(() => localeNotifier.value = null);

  testWidgets('in French, the app builds a text field and a dropdown', (tester) async {
    localeNotifier.value = const Locale('fr');
    await tester.pumpWidget(TrobarApp(
      home: Scaffold(
        body: Column(children: [
          const TextField(decoration: InputDecoration(labelText: 'x')),
          DropdownButton<String>(
            value: 'a',
            items: const [DropdownMenuItem(value: 'a', child: Text('a'))],
            onChanged: (_) {},
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsOneWidget);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.localizationsDelegates, same(appLocalizationsDelegates));
  });
}
