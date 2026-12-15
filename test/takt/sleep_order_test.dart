import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/sleep/sleep_head.dart';
import 'package:openstrap_edge/takt/sleep/sleep_order.dart';
import 'package:openstrap_edge/ui2/screens/sleep_detail.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sleep_head_test.dart' show view;
import 'support/night_fixture.dart';

Widget _host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: child),
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    SleepOrder.reset();
  });

  test('gespeicherte Reihenfolge, Unbekanntes raus, Fehlendes ans Ende', () {
    Prefs.setString(SleepOrder.key, 'signals,quatsch,theNight,signals,links');
    expect(SleepOrder.read(), [
      SleepSection.signals,
      SleepSection.theNight,
      SleepSection.links,
      SleepSection.nights,
      SleepSection.need,
      SleepSection.regularity,
      SleepSection.efficiency,
      SleepSection.phases,
      SleepSection.versus,
      SleepSection.unusual,
    ]);
  });

  test('speichern und neu lesen', () {
    final o = [...kDefaultSleepOrder.reversed];
    SleepOrder.save(o);
    expect(SleepOrder.read(), o);
    expect(SleepOrder.current.value, o);
    SleepOrder.reset();
    expect(SleepOrder.read(), kDefaultSleepOrder);
  });

  testWidgets('Schlaf-Tab ordnet alle Abschnitte unter dem Score frei an', (t) async {
    t.view.physicalSize = const Size(390, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    double yOf(String key) => t.getTopLeft(find.byKey(ValueKey(key))).dy;

    await t.pumpWidget(_host(TaktLook(
      child: SleepDetail(
        embedded: true,
        data: sleepData(),
        head: (_) => TaktSleepHead(view: view),
      ),
    )));
    await t.pumpAndSettle();

    expect(yOf('takt-sleep-section-nights'), lessThan(yOf('takt-sleep-section-need')));
    expect(yOf('takt-sleep-section-efficiency'), lessThan(yOf('takt-sleep-section-theNight')));
    expect(yOf('takt-sleep-section-theNight'), lessThan(yOf('takt-sleep-section-signals')));
    expect(yOf('takt-sleep-section-signals'), lessThan(yOf('takt-sleep-section-links')));
    expect(yOf('takt-sleep-section-links'), lessThan(yOf('takt-sleep-arrange')),
        reason: 'Anordnen-Knopf steht ganz unten');

    SleepOrder.save(const [
      SleepSection.links,
      SleepSection.signals,
      SleepSection.theNight,
      SleepSection.efficiency,
      SleepSection.regularity,
      SleepSection.need,
      SleepSection.nights,
      SleepSection.phases,
      SleepSection.versus,
      SleepSection.unusual,
    ]);
    await t.pumpAndSettle();

    expect(yOf('takt-sleep-section-links'), lessThan(yOf('takt-sleep-section-signals')));
    expect(yOf('takt-sleep-section-signals'), lessThan(yOf('takt-sleep-section-theNight')));
    expect(yOf('takt-sleep-section-theNight'), lessThan(yOf('takt-sleep-section-nights')));
    expect(yOf('takt-sleep-section-unusual'), lessThan(yOf('takt-sleep-arrange')),
        reason: 'Anordnen-Knopf bleibt ganz unten');
  });

  testWidgets('Anordnen-Screen: Ziehen speichert die neue Schlaf-Reihenfolge', (t) async {
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host(const SleepArrangeScreen()));
    await t.pumpAndSettle();

    final links = find.byKey(const ValueKey('takt-sleep-arrange-links'));
    final first = find.byKey(const ValueKey('takt-sleep-arrange-nights'));
    await t.ensureVisible(links);
    await t.pumpAndSettle();

    final g = await t.startGesture(t.getCenter(links));
    await t.pump(kLongPressTimeout + kPressTimeout);
    await g.moveTo(t.getTopLeft(first));
    await t.pump();
    await g.moveTo(t.getTopLeft(first) - const Offset(0, 10));
    await t.pump(const Duration(milliseconds: 300));
    await g.up();
    await t.pumpAndSettle();

    expect(SleepOrder.read().indexOf(SleepSection.links), lessThan(2),
        reason: '${SleepOrder.read()}');
    expect(SleepOrder.current.value, SleepOrder.read());

    await t.tap(find.byKey(const ValueKey('takt-sleep-arrange-reset')));
    await t.pumpAndSettle();
    expect(SleepOrder.read(), kDefaultSleepOrder);
  });
}
