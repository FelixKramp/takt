import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/now.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/takt/today/intake_card.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void _assertAllDigitsDodged(WidgetTester t) {
  final digit = RegExp(r'\d');
  for (final e in find.byType(Text).evaluate()) {
    final text = (e.widget as Text).data ?? '';
    if (!digit.hasMatch(text)) continue;
    var hasDodge = false;
    e.visitAncestorElements((a) {
      if (a.widget is StripeDodge) {
        hasDodge = true;
        return false;
      }
      return true;
    });
    expect(hasDodge, isTrue, reason: 'Ziffern ohne StripeDodge: "$text"');
  }
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await LocalDb.close();
    LocalDb.dbName = 'takt_intake_test.db';
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
    await LocalDb.instance;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    final db = await LocalDb.instance;
    await db.delete('journal_metric');
  });

  test('formatWaterAmount formatiert ml unter 1 l und Liter ab 1 l', () {
    expect(formatWaterAmount(0, true), '0 ml');
    expect(formatWaterAmount(250, true), '250 ml');
    expect(formatWaterAmount(750, true), '750 ml');
    expect(formatWaterAmount(1000, true), '1,0 l');
    expect(formatWaterAmount(1250, true), '1,25 l');
    expect(formatWaterAmount(1500, true), '1,5 l');
    expect(formatWaterAmount(2500, false), '2.5 L');
  });

  testWidgets('Wasser +250/+500/+750, Rückgängig, Ziel & Persistenz in SQLite', (t) async {
    await t.pumpWidget(_wrap(const TaktWaterCard(day: '2026-11-25')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();

    expect(find.text('0 ml'), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-water-undo')), findsNothing);

    await t.tap(find.byKey(const ValueKey('takt-water-add-500')));
    await t.pumpAndSettle();
    expect(find.text('500 ml'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('takt-water-add-750')));
    await t.pumpAndSettle();
    expect(find.text('1,25 l'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('takt-water-add-250')));
    await t.pumpAndSettle();
    expect(find.text('1,5 l'), findsOneWidget);

    // Rückgängig nimmt den letzten Schritt (+250) zurück.
    await t.tap(find.byKey(const ValueKey('takt-water-undo')));
    await t.pumpAndSettle();
    expect(find.text('1,25 l'), findsOneWidget);

    // Ziel-Chip durchschalten (2,5 l -> 3,0 l)
    expect(find.text('Ziel 2,5 l'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('takt-water-goal')));
    await t.pumpAndSettle();
    expect(find.text('Ziel 3,0 l'), findsOneWidget);

    // Warten bis der koaleszierte SQLite-Write durchgelaufen ist
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump();
    }

    // In SQLite unter `water_ml` gespeichert
    final saved = await t.runAsync(() => LocalDb.journalMetricsForDay('2026-11-25'));
    expect(saved!['water_ml']?.value, 1250.0);

    _assertAllDigitsDodged(t);
  });

  testWidgets('Koffein Kaffee/Cola/Red Bull addiert mg, speichert Uhrzeit & dodged alle Ziffern',
      (t) async {
    taktNow = () => DateTime(2026, 11, 25, 14, 20);
    addTearDown(() => taktNow = DateTime.now);

    await t.pumpWidget(_wrap(const TaktCaffeineCard(day: '2026-11-25')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();

    expect(find.text('0 mg'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('takt-caffeine-add-coffee')));
    await t.pumpAndSettle();
    expect(find.text('95 mg'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('takt-caffeine-add-cola')));
    await t.pumpAndSettle();
    expect(find.text('130 mg'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('takt-caffeine-add-redbull')));
    await t.pumpAndSettle();
    expect(find.text('210 mg'), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-caffeine-last')), findsOneWidget);

    // Rückgängig nimmt Red Bull (-80) zurück
    await t.tap(find.byKey(const ValueKey('takt-caffeine-undo')));
    await t.pumpAndSettle();
    expect(find.text('130 mg'), findsOneWidget);

    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump();
    }

    final saved = await t.runAsync(() => LocalDb.journalMetricsForDay('2026-11-25'));
    expect(saved!['caffeine_mg']?.value, 130.0);
    expect(saved['caffeine_mg']?.atMinuteOfDay, 14 * 60 + 20);

    _assertAllDigitsDodged(t);
  });
}
