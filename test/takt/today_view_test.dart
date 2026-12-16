import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/activity_suggestion.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/clock_format.dart' show formatClockMinute;
import 'package:openstrap_edge/takt/battery/battery.dart';
import 'package:openstrap_edge/takt/pult_tokens.dart' show Pult;
import 'package:openstrap_edge/takt/sleep/sleep_score.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/takt/takt_text.dart';
import 'package:openstrap_edge/takt/today/activity_items.dart';
import 'package:openstrap_edge/takt/today/activity_list.dart';
import 'package:openstrap_edge/takt/today/dial_ring.dart';
import 'package:openstrap_edge/takt/today/pulse_display.dart';
import 'package:openstrap_edge/takt/today/pulse_state.dart';
import 'package:openstrap_edge/takt/today/takt_today_screen.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';

Metric m(num v, [String? note]) => Metric.parse({'value': v, 'unit': ''});

const data0 = HomeData();
final full = HomeData(
  readiness: m(62),
  strain: m(13.8),
  sleepMin: m(432),
  sleepNeedMin: m(480),
  rhr: m(54),
  steps: m(8412),
);

ActivityItem item(String id, int h, {bool detected = false}) => ActivityItem(
      id: id,
      startTs: DateTime(2026, 11, 6, h).millisecondsSinceEpoch ~/ 1000,
      type: 'running',
      detected: detected,
      durationMin: 84,
      avgHr: 148,
      strain: 11.2,
    );

Widget host(Widget child, {double scale = 1}) => MaterialApp(
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: MediaQuery(
        data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: child),
      ),
    );

const livePulse = PulseView(state: PulseState(PulseKind.live, bpm: 72), trace: [70, 72, 74, 72]);

void main() {
  sleepScoreRingTests();
  Future<void> pump(WidgetTester t, Widget w, {double scale = 1}) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(w, scale: scale));
    await t.pump();
  }

  testWidgets('A1: Reihenfolge Ringe, Puls, Karten, Aktivitäten, Puls ohne Scrollen', (t) async {
    await pump(t, TaktTodayView(data: full, pulse: livePulse));
    double y(String k) => t.getTopLeft(find.byKey(ValueKey(k))).dy;
    expect(y('takt-rings'), lessThan(y('takt-pulse')));
    expect(y('takt-pulse'), lessThan(y('takt-cards')));
    expect(y('takt-cards'), lessThan(y('takt-activities')));
    expect(t.getBottomLeft(find.byKey(const ValueKey('takt-pulse'))).dy, lessThan(844));
  });

  testWidgets('A2: Drei Ringe zeigen ihre Werte', (t) async {
    await pump(t, TaktTodayView(data: full, pulse: livePulse));
    expect(find.byType(DialRing), findsNWidgets(3));
    // Feature 04, D3: Der erste Ring ist die Batterie, 62 % am Morgen (ohne „von X %“-Zeile).
    expect(find.text('${batteryLeft(62, 13.8)}'), findsOneWidget);
    expect(find.text('von 62 %'), findsNothing);
    expect(find.text(ringViewOf(HomeRingKind.sleep, full, null).value), findsOneWidget);
  });

  testWidgets('A3: Ring antippen meldet die Art', (t) async {
    HomeRingKind? hit;
    await pump(t, TaktTodayView(data: full, pulse: livePulse, onRing: (k) => hit = k));
    await t.tap(find.text(ringViewOf(HomeRingKind.sleep, full, null).value));
    expect(hit, HomeRingKind.sleep);
  });

  testWidgets('A4: Drei Karten führen zu ihren Details', (t) async {
    final hits = <String>[];
    await pump(t, TaktTodayView(data: full, hrv: m(58), pulse: livePulse, onCard: hits.add));
    await t.tap(find.text('54'));
    await t.tap(find.text('58 ms'));
    await t.tap(find.text('Schritte'));
    expect(hits, ['resting_hr', 'hrv', 'steps']);
  });

  testWidgets('A4: Die drei Karten sind gleich breit', (t) async {
    await pump(t, TaktTodayView(data: full, hrv: m(58), pulse: livePulse));
    double w(String label) => t.getSize(find.ancestor(of: find.text(label), matching: find.byType(Container)).first).width;
    expect(w('HRV'), w('Schritte'));
    expect(w('HRV'), w('Ruhepuls'));
  });

  testWidgets('A13: Status zeigt Frische oder den laufenden Sync', (t) async {
    final now = DateTime(2026, 11, 6, 12);
    await pump(t, TaktTodayView(data: full, pulse: livePulse, now: now, lastData: now.subtract(const Duration(minutes: 2))));
    expect(find.text('vor 2 Min'), findsOneWidget);
    await pump(t, TaktTodayView(data: full, pulse: livePulse, now: now, syncing: true));
    expect(find.text('Synchronisiert …'), findsOneWidget);
  });

  testWidgets('A13: Die Anzeige bleibt nicht stehen', (t) async {
    await pump(t, TaktTodayView(data: full, pulse: livePulse, lastData: DateTime.now()));
    expect(find.text('gerade eben'), findsOneWidget);
    var ticks = 0;
    await pump(t, TaktTodayView(data: full, pulse: livePulse, lastData: DateTime.now(), onTick: () => ticks++));
    await t.pump(const Duration(seconds: 31));
    expect(ticks, 1);
  });

  testWidgets('A18: Letzter Wert steht mit Uhrzeit und Grund, Höhe bleibt gleich', (t) async {
    await pump(t, livePulse);
    final liveHeight = t.getSize(find.byType(PulseView)).height;
    await pump(
      t,
      PulseView(
        state: PulseState(PulseKind.stale,
            bpm: 70, at: DateTime(2026, 11, 6, 14, 32), reason: PulseReason.notConnected),
      ),
    );
    expect(find.text('70'), findsOneWidget);
    expect(find.textContaining(':32'), findsOneWidget);
    expect(find.text('Band nicht verbunden'), findsOneWidget);
    expect(t.getSize(find.byType(PulseView)).height, liveHeight);

    await pump(
      t,
      PulseView(
        state: PulseState(PulseKind.stale,
            bpm: 70, at: DateTime(2026, 11, 6, 14, 32), reason: PulseReason.charging),
      ),
    );
    expect(find.text('Lädt · kein Live-Puls'), findsOneWidget);
    expect(t.getSize(find.byType(PulseView)).height, liveHeight);

    await pump(
      t,
      PulseView(
        state: PulseState(PulseKind.stale,
            bpm: 70, at: DateTime(2026, 11, 6, 14, 32), reason: PulseReason.notWorn),
      ),
    );
    expect(find.text('Band nicht angelegt'), findsOneWidget);
    expect(t.getSize(find.byType(PulseView)).height, liveHeight);

    await pump(
      t,
      PulseView(
        state: PulseState(PulseKind.stale,
            bpm: 70, at: DateTime(2026, 11, 6, 14, 32), reason: PulseReason.noLiveHr),
      ),
    );
    expect(find.text('Kein Live-Puls'), findsOneWidget);
    expect(t.getSize(find.byType(PulseView)).height, liveHeight);

    await pump(
      t,
      PulseView(
        state: PulseState(PulseKind.stale,
            bpm: 70, at: DateTime(2026, 11, 6, 14, 32), reason: PulseReason.firmwareLocked),
      ),
    );
    expect(find.text('Firmware 50.43 sperrt Daten'), findsOneWidget);
    expect(t.getSize(find.byType(PulseView)).height, liveHeight);

    // 320px / 200% Schriftgröße: kein Overflow beim langen 50.43-Hinweistext.
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(MaterialApp(
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 640),
          textScaler: TextScaler.linear(2.0),
        ),
        child: Scaffold(
          body: PulseView(
            state: PulseState(PulseKind.stale,
                bpm: 70, at: DateTime(2026, 11, 6, 14, 32), reason: PulseReason.firmwareLocked),
          ),
        ),
      ),
    ));
    await t.pump();
    expect(find.text('Firmware 50.43 sperrt Daten'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('A19: Ohne Messung keine Zahl, aber ein Weg zum Koppeln', (t) async {
    var paired = false;
    await pump(
      t,
      PulseView(
        state: const PulseState(PulseKind.never, reason: PulseReason.notPaired),
        onPair: () => paired = true,
      ),
    );
    expect(find.text('--'), findsOneWidget);
    await t.tap(find.text('Band koppeln'));
    expect(paired, isTrue);
  });

  testWidgets('A19: Gekoppelt ohne Messung zeigt Warten, Laden oder Nicht angelegt', (t) async {
    await pump(t, PulseView(state: const PulseState(PulseKind.never, reason: PulseReason.noLiveHr), onPair: () {}));
    expect(find.text('Band koppeln'), findsNothing);
    expect(find.text('Warte auf den Puls …'), findsOneWidget);

    await pump(t, PulseView(state: const PulseState(PulseKind.never, reason: PulseReason.notWorn), onPair: () {}));
    expect(find.text('Band nicht angelegt'), findsOneWidget);

    await pump(t, PulseView(state: const PulseState(PulseKind.never, reason: PulseReason.charging), onPair: () {}));
    expect(find.text('Lädt · kein Live-Puls'), findsOneWidget);

    // EN-Texte für alle Zustände.
    for (final (reason, expected) in const [
      (PulseReason.firmwareLocked, 'Firmware 50.43 locks data'),
      (PulseReason.charging, 'Charging · no live HR'),
      (PulseReason.notWorn, 'Band not on your wrist'),
      (PulseReason.noLiveHr, 'No live pulse'),
    ]) {
      await t.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: PulseView(
            state: PulseState(PulseKind.stale,
                bpm: 70, at: DateTime(2026, 11, 6, 14, 32), reason: reason),
          ),
        ),
      ));
      await t.pump();
      expect(find.text(expected), findsOneWidget);
    }
  });

  testWidgets('A20: Kalibrierung zeigt Fortschritt statt Wert', (t) async {
    final d = HomeData(
      readiness: Metric.parse({'value': '—', 'note': 'need_baseline:have=6,need=14'}),
      sleepMin: m(432),
    );
    await pump(t, TaktTodayView(data: d, pulse: livePulse));
    expect(find.text('6/14'), findsOneWidget);
    expect(find.text(ringViewOf(HomeRingKind.sleep, d, null).value), findsOneWidget);
    final sleep = t.widget<DialRing>(find.byType(DialRing).at(2));
    expect(dialLitTicks(sleep.view.frac), 0);
  });

  testWidgets('A8: Ohne Sportart heißt es Training', (t) async {
    final it = ActivityItem(id: 'suggestion:a', startTs: DateTime(2026, 11, 6, 18).millisecondsSinceEpoch ~/ 1000, type: 'other', detected: true);
    await pump(t, TaktTodayView(data: full, pulse: livePulse, items: [it]));
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pump();
    expect(find.text('Training'), findsOneWidget);
  });

  testWidgets('A9: Erkanntes lässt sich mit einem Tipp verwerfen', (t) async {
    ActivityItem? gone;
    await pump(t, TaktTodayView(data: full, pulse: livePulse, items: [item('suggestion:a', 18, detected: true)], onDiscard: (i) => gone = i));
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pump();
    await t.tap(find.byIcon(LucideIcons.x));
    expect(gone?.id, 'suggestion:a');
  });

  testWidgets('A11 und A21: Leere Liste zeigt Hinweis und Nachtragen', (t) async {
    var logged = false;
    await pump(t, TaktTodayView(data: data0, pulse: livePulse, onLog: () => logged = true));
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pump();
    expect(find.text(const TaktText(true).noActivities), findsOneWidget);
    await t.tap(find.text(const TaktText(true).logWorkout));
    expect(logged, isTrue);
  });

  testWidgets('Workout starten und Nachtragen: zwei gleich große flache Tasten nebeneinander (14.11.)', (t) async {
    var started = 0;
    var logged = 0;
    await pump(
        t,
        TaktTodayView(
            data: data0,
            pulse: livePulse,
            onStart: () => started++,
            onLog: () => logged++));
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pump();
    final text = const TaktText(true);
    expect(find.text(text.startWorkout), findsOneWidget);
    final startBox = find.byKey(const ValueKey('takt-start-workout'));
    final logBox = find.byKey(const ValueKey('takt-log-workout'));
    final start = t.getSize(startBox);
    final log = t.getSize(logBox);
    // Gerätetest 14.11.: der alte 64-pt-Knopf war zu groß.
    expect(start.height, lessThanOrEqualTo(48));
    expect(start.height, log.height);
    expect(start.width, closeTo(log.width, 1));
    expect(t.getTopLeft(startBox).dy, t.getTopLeft(logBox).dy, reason: 'in einer Reihe');
    // Komplett transparent, keine Farbe: nur Rahmen und normale Schrift
    // (Gerätetest 0.5.1).
    final box = t.widget<Container>(find.byKey(const ValueKey('takt-start-workout')));
    final deco = box.decoration! as BoxDecoration;
    expect(deco.color == null || deco.color!.a == 0, isTrue, reason: 'keine Fläche');
    final border = (deco.border! as Border).top.color;
    expect(border, isNot(Pult.orange));
    expect(border, isNot(Pult.orangeFor(true)));
    final label = t.widget<Text>(find.text(text.startWorkout));
    expect(label.style!.color, isNot(Pult.orange));
    expect(label.style!.color, isNot(Pult.orangeFor(true)));
    await t.tap(find.text(text.startWorkout));
    await t.tap(find.text(text.logWorkout));
    expect((started, logged), (1, 1));
  });

  testWidgets('Workout starten fehlt auf einem vergangenen Tag und ohne onStart (läuft schon eins)', (t) async {
    await pump(
        t,
        TaktTodayView(
            data: data0, pulse: livePulse, isToday: false, onStart: () {}, onLog: () {}));
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pump();
    expect(find.text(const TaktText(true).startWorkout), findsNothing);
    expect(find.text(const TaktText(true).logWorkout), findsOneWidget);
    await pump(t, TaktTodayView(data: data0, pulse: livePulse, onLog: () {}));
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pump();
    expect(find.text(const TaktText(true).startWorkout), findsNothing);
  });

  testWidgets('Gerätetest 0.5.1: Schlafring ist ohne Score nicht blau (blau hieße „gut“)', (t) async {
    await pump(t, TaktTodayView(data: full, pulse: livePulse));
    final sleep = t
        .widgetList<DialRing>(find.byType(DialRing))
        .firstWhere((r) => r.view.kind == HomeRingKind.sleep);
    expect(sleep.color, isNot(ScoreBand.gut.fill));
    expect(sleep.color, isNot(Pult.blue));
    expect(sleep.color, isNot(Pult.blueOnDark));
  });

  testWidgets('A22: Mehr als fünf lassen sich aufklappen', (t) async {
    await pump(t, TaktTodayView(data: full, pulse: livePulse, items: [for (var i = 0; i < 7; i++) item('w$i', 8 + i)]));
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pump();
    await t.tap(find.text('2 weitere anzeigen'));
    await t.pump();
    expect(find.text('2 weitere anzeigen'), findsNothing);
  });

  testWidgets('A24: Bei 200 % Schrift läuft nichts über', (t) async {
    await pump(t, TaktTodayView(data: full, hrv: m(58), pulse: livePulse, items: [item('suggestion:a', 18, detected: true)]), scale: 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('Batterie-Wartebalken zeigt Restzeit & Fortschritt bei night_in_progress',
      (t) async {
    final now = DateTime(2026, 11, 26, 8, 42);
    final wakeSec = DateTime(2026, 11, 26, 8, 30).millisecondsSinceEpoch ~/ 1000;
    final sleeping = HomeData(
      readiness: m(42),
      recoveryState: 'night_in_progress',
      strain: m(0.1),
      rhr: m(58),
      steps: m(54),
    );
    HomeRingKind? tapped;
    await pump(
      t,
      TaktTodayView(
        data: sleeping,
        pulse: livePulse,
        now: now,
        wakeSec: wakeSec,
        onRing: (k) => tapped = k,
      ),
    );
    expect(find.byKey(const ValueKey('takt-battery-wait')), findsOneWidget);
    expect(find.text('noch ~18 Min'), findsOneWidget);
    final bar = t.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('takt-battery-wait-bar')),
    );
    expect(bar.value, closeTo(0.4, 0.05));
    await t.tap(find.byKey(const ValueKey('takt-battery-wait')));
    expect(tapped, HomeRingKind.sleep);
  });

  // TAKT 27.11.: Der Tipp auf den Balken soll die Batterie rechnen, nicht den
  // Schlaf-Screen öffnen (dort gab es bei normal erkannten Nächten nur
  // „Zeiten selbst setzen“).
  group('Batterie-Balken bestätigt direkt', () {
    final now = DateTime(2026, 11, 26, 8, 42);
    final wakeSec = DateTime(2026, 11, 26, 8, 30).millisecondsSinceEpoch ~/ 1000;
    final sleeping = HomeData(
      readiness: m(42),
      recoveryState: 'night_in_progress',
      strain: m(0.1),
      rhr: m(58),
      steps: m(54),
    );

    testWidgets('mit Aufwachzeit: Tipp bestätigt, öffnet keinen Schlaf-Screen', (t) async {
      HomeRingKind? ring;
      var confirmed = 0;
      await pump(t, TaktTodayView(
        data: sleeping,
        pulse: livePulse,
        now: now,
        wakeSec: wakeSec,
        onRing: (k) => ring = k,
        onConfirmWake: () => confirmed++,
      ));
      expect(find.textContaining('Tippen, wenn du wach bist'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('takt-battery-wait')));
      expect(confirmed, 1);
      expect(ring, isNull);
    });

    testWidgets('ohne Aufwachzeit: Tipp führt zum Schlaf-Screen', (t) async {
      HomeRingKind? ring;
      var confirmed = 0;
      await pump(t, TaktTodayView(
        data: sleeping,
        pulse: livePulse,
        now: now,
        onRing: (k) => ring = k,
        onConfirmWake: () => confirmed++,
      ));
      expect(find.textContaining('Schlafzeiten zu setzen'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('takt-battery-wait')));
      expect(confirmed, 0);
      expect(ring, HomeRingKind.sleep);
    });

    // 16.12.: Ohne erkannte Nacht tat der Balken beim Tippen nichts und
    // verschwand, sobald kein Sync lief.
    final noNight = HomeData(strain: m(0.1), steps: m(54));
    testWidgets('ohne Nacht am Morgen: Balken bleibt und führt zum Schlaf-Screen', (t) async {
      for (final syncing in [false, true]) {
        HomeRingKind? ring;
        await pump(t, TaktTodayView(
          data: noNight,
          pulse: livePulse,
          now: now,
          syncing: syncing,
          onRing: (k) => ring = k,
          onConfirmWake: () {},
        ));
        expect(find.text('Noch keine Nacht erkannt'), syncing ? findsNothing : findsOneWidget);
        expect(find.byKey(const ValueKey('takt-battery-wait-bar')), syncing ? findsOneWidget : findsNothing);
        await t.tap(find.byKey(const ValueKey('takt-battery-wait')));
        expect(ring, HomeRingKind.sleep);
      }
    });

    testWidgets('als „Kein Schlaf“ markiert: kein Hinweis', (t) async {
      await pump(t, TaktTodayView(
        data: noNight, pulse: livePulse, now: now, sleepRejected: true, onRing: (_) {}));
      expect(find.byKey(const ValueKey('takt-battery-wait')), findsNothing);
    });

    testWidgets('ohne Nacht vor 5 Uhr: kein Hinweis, die Nacht kommt erst', (t) async {
      await pump(t, TaktTodayView(
        data: noNight,
        pulse: livePulse,
        now: DateTime(2026, 11, 26, 1, 10),
        onRing: (_) {},
      ));
      expect(find.byKey(const ValueKey('takt-battery-wait')), findsNothing);
    });

    testWidgets('während der Bestätigung: „Wird berechnet…“, kein zweiter Tipp', (t) async {
      HomeRingKind? ring;
      var confirmed = 0;
      await pump(t, TaktTodayView(
        data: sleeping,
        pulse: livePulse,
        now: now,
        wakeSec: wakeSec,
        onRing: (k) => ring = k,
        onConfirmWake: () => confirmed++,
        confirmingWake: true,
      ));
      expect(find.text('Wird berechnet…'), findsOneWidget);
      expect(find.text('noch ~18 Min'), findsNothing);
      await t.tap(find.byKey(const ValueKey('takt-battery-wait')));
      expect(confirmed, 0);
      expect(ring, isNull);
    });
  });
}

// Feature 03, C11/C12: Der Schlafring zeigt den Schlafscore in der Farbe der
// Stufe, darunter die Schlafdauer. Ohne Score bleibt er wie in A2.
void sleepScoreRingTests() {
  testWidgets('C11: Schlafring zeigt den Score und die Dauer', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(TaktTodayView(
      data: full,
      pulse: livePulse,
      sleepScore: scoreNight(durationMin: 432, needMin: 480, efficiencyPct: 84.5, regularity: 76),
    )));
    await t.pump();
    final rings = t.widgetList<DialRing>(find.byType(DialRing)).toList();
    final sleep = rings.firstWhere((r) => r.view.kind == HomeRingKind.sleep);
    expect(sleep.view.value, '65');
    expect(sleep.view.frac, closeTo(0.65, 0.001));
    expect(sleep.view.sub, contains('7:12'));
    expect(sleep.color, ScoreBand.knapp.fill);
  });

  testWidgets('C11: ohne Score bleibt der Schlafring wie bisher', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(TaktTodayView(
      data: full,
      pulse: livePulse,
      sleepScore: scoreNight(durationMin: 432, needMin: null),
    )));
    await t.pump();
    final sleep = t.widgetList<DialRing>(find.byType(DialRing))
        .firstWhere((r) => r.view.kind == HomeRingKind.sleep);
    expect(sleep.view.value, ringViewOf(HomeRingKind.sleep, full, null).value);
  });

  testWidgets('14.11.: Heute zeigt, wann ins Bett und wann aufstehen', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    HomeRingKind? opened;
    await t.pumpWidget(host(TaktTodayView(
      data: full,
      pulse: livePulse,
      tonight: (bed: 22 * 60 + 46, wake: 7 * 60 + 55),
      onRing: (k) => opened = k,
    )));
    await t.pump();
    final card = find.byKey(const ValueKey('takt-tonight'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text(formatClockMinute(22 * 60 + 46))), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text(formatClockMinute(7 * 60 + 55))), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('ins Bett')), findsOneWidget);
    await t.tap(card);
    expect(opened, HomeRingKind.sleep, reason: 'Antippen öffnet den Schlaf');
  });

  testWidgets('14.11.: ohne Empfehlung keine Bettzeit-Karte', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(TaktTodayView(data: full, pulse: livePulse)));
    await t.pump();
    expect(find.byKey(const ValueKey('takt-tonight')), findsNothing);
  });

  testWidgets('TAKT: offene Erkennung ohne Belastung zeigt Ladebalken + Jetzt-fertig, fertige nicht', (t) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final startDt = DateTime(2026, 12, 8, 20, 0);
    final endDt = DateTime(2026, 12, 8, 21, 0);
    final now = endDt.add(const Duration(minutes: 12));
    final startSec = startDt.millisecondsSinceEpoch ~/ 1000;
    final endSec = endDt.millisecondsSinceEpoch ~/ 1000;
    final sug = ActivitySuggestion(
      id: '2026-12-08:$startSec',
      kind: ActivityKind.workout,
      startTs: startSec,
      endTs: endSec,
      revision: 1,
      details: const {'avg_bpm': 148, 'peak_bpm': 176},
    );
    final pendingItem = ActivityItem(
      id: 'suggestion:${sug.id}',
      startTs: startSec,
      endTs: endSec,
      type: 'handball',
      detected: true,
      durationMin: 60,
      avgHr: 148,
      maxHr: 176,
      suggestion: sug,
    );
    final settledItem = ActivityItem(
      id: 'suggestion:done',
      startTs: startSec - 7200,
      endTs: endSec - 7200,
      type: 'running',
      detected: true,
      durationMin: 40,
      avgHr: 152,
      maxHr: 180,
      strain: 11.4,
    );

    ActivityItem? confirmed;
    ActivityItem? opened;
    await t.pumpWidget(host(
      ActivityList(
        items: [pendingItem, settledItem],
        now: now,
        onOpen: (i) => opened = i,
        onConfirmNow: (i) => confirmed = i,
      ),
    ));
    await t.pump();

    expect(find.byKey(const ValueKey('takt-activity-strain-wait')), findsOneWidget);
    expect(find.text('noch ~18 Min'), findsOneWidget);
    final boxRect = t.getRect(find.byKey(const ValueKey('takt-activity-strain-wait')));
    final etaRect = t.getRect(find.byKey(const ValueKey('takt-activity-strain-eta')));
    expect(
      boxRect.right - etaRect.right,
      lessThanOrEqualTo(16),
      reason: 'ETA muss rechtsbündig am Rand liegen, nicht in der Mitte schweben',
    );
    final bar = t.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('takt-activity-strain-bar')),
    );
    expect(bar.value, closeTo(12 / 30, 0.01));

    await t.tap(find.byKey(const ValueKey('takt-activity-confirm-now')));
    expect(confirmed?.id, pendingItem.id);
    expect(opened, isNull, reason: 'Jetzt-fertig darf nicht zusätzlich onOpen auslösen');
    expect(t.takeException(), isNull);

    // Während Bestätigung läuft: unbestimmter Balken, kein Jetzt-fertig & kein Verwerfen.
    await t.pumpWidget(host(
      ActivityList(
        items: [pendingItem],
        busyId: pendingItem.id,
        now: now,
        onConfirmNow: (_) {},
        onDiscard: (_) {},
      ),
    ));
    await t.pump();
    expect(find.text('Wird berechnet…'), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-activity-confirm-now')), findsNothing);
    expect(
      t.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('takt-activity-strain-bar')),
      ).value,
      isNull,
    );

    // Während Band-Sync läuft: kein Jetzt-fertig, um halbe Daten nicht einzufrieren.
    await t.pumpWidget(host(
      ActivityList(
        items: [pendingItem],
        syncing: true,
        now: endDt.add(const Duration(minutes: 31)),
        lastData: endDt.add(const Duration(minutes: 20)),
        onConfirmNow: (_) {},
      ),
    ));
    await t.pump();
    expect(find.text('Band synct…'), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-activity-confirm-now')), findsNothing);

    // Nach 30 Min mit vollständigen Daten, im Leerlauf: Bereit (kein ewiges „Wird berechnet…“).
    await t.pumpWidget(host(
      ActivityList(
        items: [pendingItem],
        now: endDt.add(const Duration(minutes: 31)),
        lastData: endDt.add(const Duration(minutes: 30)),
        onConfirmNow: (_) {},
      ),
    ));
    await t.pump();
    expect(find.text('Bereit'), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-activity-confirm-now')), findsOneWidget);
  });

  testWidgets('TAKT: Belastungs-Ladebalken überläuft nicht bei 3.1x, 320px & aktivem Streifen (DE & EN, Hell & Dunkel)', (t) async {
    t.view.physicalSize = Size(320 * 3, 2000 * 3 * 3.1);
    t.view.devicePixelRatio = 3;
    final prevStripe = TaktStripe.fraction.value;
    TaktStripe.fraction.value = 0.72;
    addTearDown(() {
      TaktStripe.fraction.value = prevStripe;
      t.view.reset();
    });

    final startSec = DateTime(2026, 12, 8, 20, 0).millisecondsSinceEpoch ~/ 1000;
    final endDt = DateTime(2026, 12, 8, 21, 0);
    final endSec = endDt.millisecondsSinceEpoch ~/ 1000;
    final pendingItem = ActivityItem(
      id: 'suggestion:scale',
      startTs: startSec,
      endTs: endSec,
      type: 'handball',
      detected: true,
      durationMin: 60,
      avgHr: 148,
      maxHr: 176,
      suggestion: ActivitySuggestion(
        id: 'scale',
        kind: ActivityKind.workout,
        startTs: startSec,
        endTs: endSec,
        revision: 1,
      ),
    );

    for (final locale in const [Locale('de'), Locale('en')]) {
      for (final brightness in Brightness.values) {
        await t.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: ThemeData(brightness: brightness),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: const TextScaler.linear(3.1),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ActivityList(
                  items: [pendingItem],
                  now: endDt.add(const Duration(minutes: 10)),
                  onConfirmNow: (_) {},
                ),
              ),
            ),
          ),
        );
        await t.pump();
        expect(t.takeException(), isNull, reason: '$locale $brightness');
        expect(
          find.text(locale.languageCode == 'de' ? 'noch ~20 Min' : '~20 min left'),
          findsOneWidget,
        );
      }
    }
  });
}
