// Feature 16: Vorschau und Knopf.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/claude/claude_report.dart';
import 'package:openstrap_edge/takt/claude/claude_screen.dart';
import 'package:openstrap_edge/takt/claude/claude_share.dart';
import 'package:openstrap_edge/takt/claude/week_prompt.dart';
import 'package:openstrap_edge/takt/now.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

ReportData data(double strain) => ReportData(
      days: [ReportDay('2026-11-10', values: {'strain': strain, 'rhr': 55})],
      workouts: [
        ReportWorkout(
          startTs: DateTime(2026, 11, 10, 18).millisecondsSinceEpoch ~/ 1000,
          name: 'Handball',
          durationMin: 90,
        ),
      ],
    );

Widget host(Widget w) => MaterialApp(
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: w,
    );

Future<void> pump(WidgetTester t, Widget w, {double width = 390}) async {
  t.view.physicalSize = Size(width, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(host(w));
  await t.pumpAndSettle();
}

void main() {
  final opener = claudeOpener;
  final fallback = claudeFallback;
  tearDown(() {
    claudeOpener = opener;
    claudeFallback = fallback;
    TaktStripe.fraction.value = null;
  });

  testWidgets('CL9: die Vorschau ist genau der geteilte Text, erst der Knopf teilt', (t) async {
    final sent = <String>[];
    claudeOpener = (s) async {
      sent.add(s);
      return true;
    };
    await pump(t, TaktClaudeScreen(load: (_, _) async => data(9)));
    expect(sent, isEmpty);
    await t.enterText(find.byKey(const ValueKey('claude-question')), 'Meine Frage');
    await t.pump();
    final shown = [
      for (final w in t.widgetList<Text>(find.descendant(
          of: find.byKey(const ValueKey('claude-preview')), matching: find.byType(Text))))
        w.data!,
    ];
    await t.tap(find.byKey(const ValueKey('claude-send')));
    await t.pump();
    expect(sent, hasLength(1));
    expect(sent.single.split('\n').where((l) => l.isNotEmpty), shown);
    expect(sent.single, startsWith('Meine Frage\n'));
    expect(sent.single, contains('| 9,0 |'));
  });

  testWidgets('CL10: 28 Tage lädt neu, fertige Fragen füllen das Feld', (t) async {
    final counts = <int>[];
    await pump(
      t,
      TaktClaudeScreen(load: (n, _) async {
        counts.add(n);
        return data(n.toDouble());
      }),
    );
    await t.tap(find.byKey(const ValueKey('claude-days-28')));
    await t.pumpAndSettle();
    expect(counts, [7, 28]);
    expect(find.textContaining('| 28,0 |'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('claude-preset-2')));
    await t.pump();
    final field = t.widget<TextField>(find.byKey(const ValueKey('claude-question')));
    expect(field.controller!.text, startsWith('Wie gut schlafe ich'));
  });

  testWidgets('CL18: die Woche sind immer 7 Tage, auch bei 28 Tagen oben', (t) async {
    final shared = <(String, String)>[];
    final before = weekSharer;
    addTearDown(() => weekSharer = before);
    weekSharer = (text, name, _) async {
      shared.add((text, name));
      return true;
    };
    final counts = <int>[];
    await pump(
      t,
      TaktClaudeScreen(load: (n, _) async {
        counts.add(n);
        return data(n.toDouble());
      }),
    );
    await t.tap(find.byKey(const ValueKey('claude-days-28')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('claude-week')));
    await t.pump();
    expect(counts, [7, 28, 7]);
    expect(shared.single.$2, 'Takt-Woche 2026-11-10.txt');
    expect(shared.single.$1, contains('| 7,0 |'));
  });

  testWidgets('CL11: ohne Werte oder bei einem Fehler kein Knopf', (t) async {
    await pump(
        t, TaktClaudeScreen(load: (_, _) async => const ReportData(days: [], workouts: [])));
    expect(find.text('In diesem Zeitraum gibt es keine Werte.'), findsOneWidget);
    expect(find.byKey(const ValueKey('claude-send')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await pump(t, TaktClaudeScreen(load: (_, _) async => throw StateError('weg')));
    expect(find.text('Die Werte ließen sich nicht lesen.'), findsOneWidget);
    expect(find.byKey(const ValueKey('claude-send')), findsNothing);
  });

  testWidgets('CL12: jede Zahl steht in einer Hülle, schmal läuft nichts über', (t) async {
    TaktStripe.fraction.value = 0.72;
    await pump(t, TaktClaudeScreen(load: (_, _) async => data(9)), width: 320);
    for (final e in find.byType(RichText).evaluate()) {
      final r = e.renderObject! as RenderParagraph;
      if (!RegExp(r'\d').hasMatch(r.text.toPlainText())) continue;
      expect(e.findAncestorWidgetOfExactType<StripeDodge>(), isNotNull,
          reason: r.text.toPlainText());
    }
  });

  testWidgets('CL13: Einstellungen zeigen den Eintrag und den Schalter', (t) async {
    var opened = 0, toggled = 0;
    await pump(
      t,
      MoreSettingsView(onClaude: () => opened++, onToggleWeekPrompt: () => toggled++),
    );
    for (final k in const ['takt-claude', 'takt-week-prompt-row']) {
      final f = find.byKey(ValueKey(k));
      await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
      await t.tap(f);
    }
    expect((opened, toggled), (1, 1));
  });

  group('CL20: Blatt am Sonntag', () {
    final sunday = DateTime(2026, 11, 29);
    DateTime at(int h) => DateTime(sunday.year, sunday.month, sunday.day, h);
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Prefs.ensureLoaded();
      for (final k in [WeekPrompt.sharedKey, WeekPrompt.askedKey]) {
        Prefs.setString(k, '');
      }
      WeekPrompt.setEnabled(true);
      WeekPrompt.load();
    });
    tearDown(() {
      WeekPrompt.unload();
      taktNow = DateTime.now;
    });

    test('nur sonntags von 10 bis 18 Uhr', () {
      expect([for (final h in [9, 10, 17, 18]) WeekPrompt.due(at(h))], [false, true, true, false]);
      expect(WeekPrompt.due(DateTime(2026, 11, 28, 12)), isFalse);
    });

    test('nach „Später“ erst ab 16 Uhr wieder, dann nicht mehr', () {
      WeekPrompt.markAsked(at(11));
      expect(WeekPrompt.due(at(15)), isFalse);
      expect(WeekPrompt.due(at(16)), isTrue);
      WeekPrompt.markAsked(at(16));
      expect(WeekPrompt.due(at(17)), isFalse);
      expect(WeekPrompt.due(at(11).add(const Duration(days: 7))), isTrue);
    });

    test('geteilt, ausgeschaltet oder nicht geladen: kein Blatt', () {
      WeekPrompt.markShared(at(10));
      expect(WeekPrompt.due(at(16)), isFalse);
      Prefs.setString(WeekPrompt.sharedKey, '');
      WeekPrompt.setEnabled(false);
      expect(WeekPrompt.due(at(12)), isFalse);
      WeekPrompt.setEnabled(true);
      WeekPrompt.unload();
      expect(WeekPrompt.due(at(12)), isFalse);
    });

    testWidgets('abgebrochenes Teilen zählt nicht, geteilt zählt', (t) async {
      taktNow = () => at(11);
      final before = weekSharer;
      addTearDown(() => weekSharer = before);
      var ok = false;
      weekSharer = (_, _, _) async => ok;
      await pump(
        t,
        Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showWeekPrompt(c,
                  onShare: () => shareWeek(c, load: (_, _) async => data(9))),
              child: const Text('auf'),
            ),
          ),
        ),
        width: 320,
      );
      await t.tap(find.text('auf'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('takt-week-share')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('takt-week-prompt')), findsNothing);
      expect(WeekPrompt.due(at(16)), isTrue);
      ok = true;
      await t.tap(find.text('auf'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('takt-week-share')));
      await t.pumpAndSettle();
      expect(WeekPrompt.due(at(16)), isFalse);
      await t.tap(find.text('auf'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('takt-week-later')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('takt-week-prompt')), findsNothing);
    });
  });
}
