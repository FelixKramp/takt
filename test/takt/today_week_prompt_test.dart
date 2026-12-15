// Feature 16: das Sonntagsblatt auf dem echten Heute-Screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/claude/week_prompt.dart';
import 'package:openstrap_edge/takt/journal/morning_sheet.dart';
import 'package:openstrap_edge/takt/now.dart';
import 'package:openstrap_edge/takt/today/takt_today_screen.dart';
import 'package:openstrap_edge/takt/today/visibility.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class App extends AppState {
  App() : super.forTesting();
  @override
  Future<void> syncNow() async {}
  @override
  void retainLiveHrView() {}
  @override
  void releaseLiveHrView() {}
}

Future<void> settle(WidgetTester t, [int n = 80]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

const sheetKey = ValueKey('takt-week-prompt');

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(WeekPrompt.unload);

  Future<void> open(WidgetTester t, DateTime now, {required bool morningDone}) async {
    taktTodayVisible.value = true;
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    taktNow = () => now;
    addTearDown(() => taktNow = DateTime.now);
    final day = '${now.year}-${now.month}-${now.day}';
    SharedPreferences.setMockInitialValues({if (morningDone) 'takt.journal.sheet.last': day});
    late LocalRepositoryImpl repo;
    await t.runAsync(() async {
      await Prefs.ensureLoaded();
      Prefs.setString(WeekPrompt.sharedKey, '');
      Prefs.setString(WeekPrompt.askedKey, '');
      WeekPrompt.setEnabled(true);
      await LocalDb.close();
      LocalDb.dbName = 'takt_week_prompt.db';
      await databaseFactory.deleteDatabase(
          p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
      final db = await LocalDb.instance;
      await db.insert('day_result', {
        'day_id': day,
        'algo_version': 1,
        'payload_json': '{}',
        'computed_at': now.millisecondsSinceEpoch,
      });
      repo = LocalRepositoryImpl(getProfileMap: () => {});
    });
    WeekPrompt.load();
    final app = App()..repo = repo;
    addTearDown(app.dispose);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: app),
        ChangeNotifierProvider<ThemeController>(
            create: (_) => ThemeController.seed(AppThemeChoice.light, Brightness.light)),
      ],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: TaktTodayScreen()),
      ),
    ));
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    taktTodayVisible.value = false;
    await t.pump(const Duration(seconds: 11));
    await settle(t, 20);
    await t.pumpWidget(const SizedBox());
    await settle(t, 20);
    await t.runAsync(() => LocalDb.close());
  }

  testWidgets('CL21: sonntags kommt das Blatt einmal, nach „Später“ nicht wieder', (t) async {
    await open(t, DateTime(2026, 11, 29, 11), morningDone: true);
    expect(find.byKey(sheetKey), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('takt-week-later')));
    await settle(t, 10);
    expect(find.byKey(sheetKey), findsNothing);
    taktTodayVisible.value = false;
    await t.pump();
    taktTodayVisible.value = true;
    await settle(t);
    expect(find.byKey(sheetKey), findsNothing);
    await close(t);
  });

  testWidgets('CL21: samstags kommt kein Blatt', (t) async {
    await open(t, DateTime(2026, 11, 28, 11), morningDone: true);
    expect(find.byKey(sheetKey), findsNothing);
    await close(t);
  });

  testWidgets('CL21: nie zugleich mit dem Morgenblatt, danach beim nächsten Öffnen', (t) async {
    await open(t, DateTime(2026, 11, 29, 11), morningDone: false);
    expect(find.byType(MorningSheet), findsOneWidget);
    expect(find.byKey(sheetKey), findsNothing);
    await t.tapAt(const Offset(195, 5));
    await settle(t, 20);
    expect(find.byType(MorningSheet), findsNothing);
    taktTodayVisible.value = false;
    await t.pump();
    taktTodayVisible.value = true;
    await settle(t);
    expect(find.byKey(sheetKey), findsOneWidget);
    await close(t);
  });
}
