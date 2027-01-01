// Feature 25, A5 – Hinweis vor dem Start.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/route_hints.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/setup.dart';

Widget _app(Widget child) => MaterialApp(
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: 1.3,
        maxScaleFactor: 1.3,
        child: TaktLook(
            child: Scaffold(body: SingleChildScrollView(child: child))),
      ),
    );

void main() {
  const ok = LocationAccuracyStatus.precise;
  const inUse = LocationPermission.whileInUse;

  test('A5: nur was wirklich fehlt, steht da; Unbekanntes nicht', () {
    expect(
        routeHints(
            serviceOn: true, permission: inUse, accuracy: ok, batteryFree: true),
        isEmpty);
    expect(routeHints(), isEmpty);
    expect(
        routeHints(
            serviceOn: true,
            permission: inUse,
            accuracy: LocationAccuracyStatus.reduced,
            batteryFree: false),
        [RouteHint.coarse, RouteHint.battery]);
    expect(
        routeHints(serviceOn: false, permission: LocationPermission.denied),
        [RouteHint.locationOff, RouteHint.noPermission]);
  });

  testWidgets('A5: Knopf führt zur Einstellung, behoben verschwindet der '
      'Hinweis', (t) async {
    t.view.physicalSize = const Size(360, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final missing = [RouteHint.coarse, RouteHint.battery];
    final fixed = <RouteHint>[];
    await t.pumpWidget(_app(TaktRouteHints(
      read: () async => [...missing],
      fix: (h) async => fixed.add(h),
    )));
    await t.pumpAndSettle();
    expect(find.text('Nur ungefährer Standort'), findsOneWidget);
    expect(find.text('Android darf Takt ausbremsen'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('takt-route-fix-battery')));
    await t.pumpAndSettle();
    expect(fixed, [RouteHint.battery]);

    // In den Einstellungen behoben und zurück in die App.
    missing.clear();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.textContaining('Standort'), findsNothing);
    expect(find.textContaining('Android'), findsNothing);
  });

  testWidgets('A5: steht beim Skifahren vor dem Start, sonst nirgends, und '
      'der Startknopf bleibt', (t) async {
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final (name, n) in [('Skiing', 1), ('Snowboarding', 1), ('Running', 0)]) {
      await t.pumpWidget(_app(SizedBox(
          height: 2200, child: ActivitySetup(activityByName(name)!))));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(TaktRouteHints), findsNWidgets(n), reason: name);
    }
  });
}
