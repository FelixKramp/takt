// Feature 25, B2 – Zeitleiste: was sie zeigt und was ein Tipp auslöst.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/edit/day_notes.dart';
import 'package:openstrap_edge/takt/ski/edit/timeline.dart';
import 'package:openstrap_edge/takt/ski/edit/timeline_screen.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';

import 'support/booklet_digits.dart';
import 'support/shot.dart';
import 'support/ski_day.dart';

/// Lift, Abfahrt, falscher Lift, Abfahrt, acht Minuten Hütte, Lift, Abfahrt,
/// fünf Minuten Stehen, Heimfahrt.
Day _skiDay() => Day()
  ..lift(240)
  ..stand(30)
  ..run(120)
  ..lift(40)
  ..run(120)
  ..stand(480)
  ..lift(300)
  ..run(150)
  ..stand(300)
  ..ride(List.filled(900, 90.0), grade: .03);

SkiTimeline _line([List<SkiEdit> edits = const []]) =>
    SkiTimeline(_skiDay().pts, null, edits);

List<SpanKind> _kinds(SkiTimeline l) =>
    [for (final s in l.spans(l.analyze()!)) s.kind];

class _Backend extends TimelineBackend {
  _Backend(this.day);
  SkiTimeline? day;
  final saved = <List<SkiEdit>>[];
  bool fail = false;

  @override
  Future<SkiTimeline?> load(BuildContext c, String sessionId) async => day;
  @override
  Future<void> save(String sessionId, List<SkiEdit> edits) async {
    if (fail) throw StateError('voll');
    saved.add(edits);
  }
}

Widget _app(Widget child,
        {double scale = 1, Brightness mode = Brightness.light}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          brightness: mode, fontFamily: shotsOn ? 'Manrope' : null),
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: MediaQuery.withClampedTextScaling(
          minScaleFactor: scale, maxScaleFactor: scale, child: child),
    );

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(() async {
    bookletIsolates = false;
    if (shotsOn) await loadRealFonts();
  });
  tearDown(() => TaktStripe.fraction.value = null);

  test('B2: die Zeitleiste zeigt Abschnitte und lange Pausen', () {
    final l = _line(), spans = l.spans(l.analyze()!);
    expect([for (final s in spans) s.kind], [
      SpanKind.lift,
      SpanKind.downhill,
      SpanKind.lift,
      SpanKind.downhill,
      SpanKind.pause,
      SpanKind.lift,
      SpanKind.downhill,
    ]);
    final rest = spans[4];
    expect(rest.durationMs, closeTo(480000, 30000));
    expect(spans.every((s) => s.kind == SpanKind.pause || s.editable), isTrue);
  });

  test('B2: Gelöschtes steht als solches da und lässt sich einzeln holen', () {
    final raw = _line(), lift = raw.spans(raw.analyze()!)[2];
    final run = raw.spans(raw.analyze()!).last;
    final l = _line([
      SkiEdit.delete(lift.fromMs, lift.toMs),
      SkiEdit(run.fromMs, run.toMs, SkiSegmentKind.pause),
    ]);
    final gone = l.spans(l.analyze()!).firstWhere((s) => s.kind == SpanKind.deleted);
    expect((gone.fromMs, gone.toMs), (lift.fromMs, lift.toMs));
    expect(gone.editable, isFalse);
    final back = l.undeleted(gone.fromMs, gone.toMs);
    expect(back.single.kind, SkiSegmentKind.pause);
    expect(_kinds(l.withEdits(const [])), _kinds(raw));
  });

  test('B2: wo das GPS fehlte, steht das da und nicht „Pause"', () {
    final day = Day()
      ..lift(240)
      ..run(120)
      ..blind(200, 900, up: -200)
      ..run(60)
      ..lift(200);
    final l = SkiTimeline(day.pts, null, const []);
    final a = l.analyze()!;
    final spans = l.spans(a);
    expect(spans.where((s) => s.kind == SpanKind.pause), isEmpty);
  });

  Future<_Backend> open(WidgetTester t,
      {SkiTimeline? day,
      double scale = 1,
      Brightness mode = Brightness.light,
      VoidCallback? onChanged}) async {
    final b = _Backend(day ?? _line());
    await t.pumpWidget(_app(
        TaktSkiTimelineScreen(
            sessionId: 's', backend: b, onChanged: onChanged),
        scale: scale,
        mode: mode));
    await t.pumpAndSettle();
    return b;
  }

  Future<void> tapSpan(WidgetTester t, int fromMs) async {
    final f = find.byKey(ValueKey('ski-span-$fromMs'));
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('B2: falschen Lift umstellen, rückgängig, Original', (t) async {
    _size(t, const Size(390, 1100));
    var changed = 0;
    final b = await open(t, onChanged: () => changed++);
    expect(find.textContaining('3 Abfahrten · 3 Lifte'), findsOneWidget);
    final wrong = b.day!.spans(b.day!.analyze()!)[2];

    await tapSpan(t, wrong.fromMs);
    await tapKey(t, 'ski-span-as-downhill');
    expect(find.textContaining('2 Abfahrten · 2 Lifte'), findsOneWidget);
    expect(b.saved.single.single.kind, SkiSegmentKind.downhill);
    expect((b.saved.single.single.fromMs, b.saved.single.single.toMs),
        (wrong.fromMs, wrong.toMs));
    expect(find.text('Von dir korrigiert'), findsOneWidget);
    expect(changed, 1);

    await t.tap(find.text('Rückgängig'));
    await t.pumpAndSettle();
    expect(find.textContaining('3 Abfahrten · 3 Lifte'), findsOneWidget);
    expect(b.saved.last, isEmpty);

    await tapSpan(t, wrong.fromMs);
    await tapKey(t, 'ski-span-as-pause');
    await tapKey(t, 'ski-edit-restore');
    await t.tap(find.text('Wiederherstellen'));
    await t.pumpAndSettle();
    expect(b.saved.last, isEmpty);
    expect(find.byKey(const ValueKey('ski-edit-restore')), findsNothing);
  });

  testWidgets('B2: Rückgängig-Meldung bleibt nicht über Screen-Wechsel kleben',
      (t) async {
    // K3: SnackBar mit Aktion verschwindet nach Ablauf von selbst (persist: false).
    _size(t, const Size(390, 1100));
    final b = await open(t);
    final wrong = b.day!.spans(b.day!.analyze()!)[2];
    await tapSpan(t, wrong.fromMs);
    await tapKey(t, 'ski-span-as-downhill');
    expect(find.byType(SnackBar), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('B2: die Heimfahrt am Ende der letzten Abfahrt kürzen', (t) async {
    _size(t, const Size(390, 1100));
    final b = await open(t);
    final last = b.day!.spans(b.day!.analyze()!).last;
    expect(b.day!.analyze()!.maxSpeedMps! * 3.6, greaterThan(85));
    await tapSpan(t, last.fromMs);
    expect(find.byKey(const ValueKey('ski-span-trim')), findsNothing);

    final bar = find.byKey(const ValueKey('ski-span-range'));
    final box = t.getRect(bar);
    // Skifahren endet nach 150 s, die Fahrt beginnt nach 450 s.
    final x = box.left + box.width * 300 / (last.durationMs / 1000);
    await t.dragFrom(box.centerRight - const Offset(2, 0),
        Offset(x - box.right + 2, 0));
    await t.pumpAndSettle();
    await tapKey(t, 'ski-span-trim');
    final e = b.saved.single.single;
    expect((e.deletes, e.toMs), (true, last.toMs));
    expect(e.fromMs - last.fromMs, closeTo(300000, 40000));
    final after = b.day!.withEdits(b.saved.single).analyze()!;
    expect(after.maxSpeedMps! * 3.6, lessThan(60));
    expect(find.text('Gelöscht'), findsOneWidget);
    expect(find.textContaining('Belastung und Kalorien'), findsOneWidget);

    await t.tap(find.text('Zurückholen'));
    await t.pumpAndSettle();
    expect(b.saved.last, isEmpty);
  });

  testWidgets('B2: ab einer Stelle alles löschen', (t) async {
    _size(t, const Size(390, 1100));
    final b = await open(t);
    final spans = b.day!.spans(b.day!.analyze()!);
    await tapSpan(t, spans[5].fromMs);
    await tapKey(t, 'ski-span-rest');
    final e = b.saved.single.single;
    expect((e.fromMs, e.toMs), (spans[5].fromMs, b.day!.points.last.tsMs));
    expect(find.textContaining('2 Abfahrten · 2 Lifte'), findsOneWidget);
  });

  testWidgets('B2: alles löschen geht hier nicht', (t) async {
    _size(t, const Size(390, 1100));
    final b = await open(t);
    await tapSpan(t, b.day!.points.first.tsMs);
    await tapKey(t, 'ski-span-rest');
    expect(b.saved, isEmpty);
    expect(find.textContaining('nichts übrig'), findsOneWidget);
    expect(find.textContaining('3 Abfahrten'), findsOneWidget);
  });

  testWidgets('B2: scheitert das Speichern, bleibt alles beim Alten', (t) async {
    _size(t, const Size(390, 1100));
    final b = await open(t);
    b.fail = true;
    await tapSpan(t, b.day!.spans(b.day!.analyze()!)[2].fromMs);
    await tapKey(t, 'ski-span-delete');
    expect(find.textContaining('nicht geklappt'), findsOneWidget);
    expect(find.textContaining('3 Abfahrten · 3 Lifte'), findsOneWidget);
  });

  testWidgets('A6/B2: Herkunft und Weg zur Zeitleiste im Skitag', (t) async {
    _size(t, const Size(390, 600));
    var edited = 0;
    var origin = (source: 'gpx:Slopes', edited: false);
    Widget notes(SkiAnalysis a) => _app(TaktLook(
          child: Scaffold(
            body: SkiDayNotes(
              sessionId: 's',
              ski: a,
              load: (_) async => origin,
              open: (_, _) async => true,
              onEdited: () => edited++,
            ),
          ),
        ));
    await t.pumpWidget(notes(_line().analyze()!));
    await t.pumpAndSettle();
    expect(find.text('Importiert aus Slopes'), findsOneWidget);
    expect(find.text('Von dir korrigiert'), findsNothing);
    await t.tap(find.byKey(const ValueKey('ski-day-edit')));
    await t.pumpAndSettle();
    expect(edited, 1);
    origin = (source: 'manual', edited: true);
    await t.pumpWidget(notes(_line().analyze()!));
    await t.pumpAndSettle();
    expect(find.text('Von dir korrigiert'), findsOneWidget);
    expect(find.byKey(const ValueKey('ski-day-source')), findsNothing);
  });

  for (final (mode, stripe) in [
    (Brightness.light, null),
    (Brightness.dark, .25),
    (Brightness.light, .52),
    (Brightness.dark, .8),
  ]) {
    testWidgets('B2: Zahlen weichen aus, nichts läuft über ($stripe)',
        (t) async {
      for (final (size, scale) in [
        (const Size(320, 1800), 2.0),
        (const Size(412, 1100), 1.0),
      ]) {
        _size(t, size);
        TaktStripe.fraction.value = stripe;
        await t.pumpWidget(const SizedBox());
        final raw = _line(), wrong = raw.spans(raw.analyze()!)[2];
        await open(t,
            day: _line([SkiEdit.delete(wrong.fromMs, wrong.toMs)]),
            scale: scale,
            mode: mode);
        await expectDigitsDodge(t);
        await tapSpan(t, raw.points.first.tsMs);
        await expectDigitsDodge(t);
      }
    });
  }

  for (final mode in Brightness.values) {
    testWidgets('Bildschirmfotos Zeitleiste ${mode.name}', (t) async {
      _size(t, const Size(412, 915));
      final raw = _line(), wrong = raw.spans(raw.analyze()!)[2];
      await open(t,
          day: _line(
              [SkiEdit(wrong.fromMs, wrong.toMs, SkiSegmentKind.downhill)]),
          mode: mode);
      await shot(t, find.byType(Scaffold).first, 'ski_zeitleiste_${mode.name}');
      await tapSpan(t, raw.points.first.tsMs);
      await shot(t, find.byType(SpanSheet), 'ski_abschnitt_${mode.name}');
    });
  }
}
