// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The localization delegates the app runs with, in one place, so the widget
// tests build with exactly the same list as MaterialApp in main.dart.
//
// Don't use AppLocalizations.localizationsDelegates from the generated code:
// Flutter 3.50's gen-l10n template still lists the SDK's deprecated Material
// and Cupertino delegates. The material_ui and cupertino_ui widgets look up
// their own localization types, so with that list a French screen finds no
// MaterialLocalizations and its text fields and dropdowns fail to build.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'gen/app_localizations.dart';

const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];
