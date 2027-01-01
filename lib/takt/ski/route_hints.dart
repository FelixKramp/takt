// Feature 25, A5 – Was eine Ski-Aufnahme unterwegs abbrechen lässt, steht vor
// dem Start mit einem Knopf zur passenden Einstellung. Starten geht trotzdem.
// Ist alles in Ordnung oder unbekannt, steht hier nichts.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../ble/android_background.dart';
import '../../ui2/grammar.dart' show Pressable;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';

enum RouteHint { locationOff, noPermission, coarse, battery }

/// Was fehlt. Null heißt unbekannt und ist kein Grund für einen Hinweis.
List<RouteHint> routeHints({
  bool? serviceOn,
  LocationPermission? permission,
  LocationAccuracyStatus? accuracy,
  bool? batteryFree,
}) =>
    [
      if (serviceOn == false) RouteHint.locationOff,
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever)
        RouteHint.noPermission
      else if (accuracy == LocationAccuracyStatus.reduced)
        RouteHint.coarse,
      if (batteryFree == false) RouteHint.battery,
    ];

Future<T?> _soft<T>(Future<T?> Function() f) async {
  try {
    return await f();
  } catch (_) {
    return null;
  }
}

Future<List<RouteHint>> readRouteHints() async {
  if (!Platform.isAndroid) return const [];
  final permission = await _soft(Geolocator.checkPermission);
  final granted = permission == LocationPermission.always ||
      permission == LocationPermission.whileInUse;
  return routeHints(
    serviceOn: await _soft(Geolocator.isLocationServiceEnabled),
    permission: permission,
    accuracy: granted ? await _soft(Geolocator.getLocationAccuracy) : null,
    batteryFree:
        await _soft(AndroidBackground.isIgnoringBatteryOptimizations),
  );
}

Future<void> fixRouteHint(RouteHint h) async {
  switch (h) {
    case RouteHint.locationOff:
      await Geolocator.openLocationSettings();
    case RouteHint.noPermission:
      if (await Geolocator.requestPermission() ==
          LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
      }
    case RouteHint.coarse:
      await Geolocator.openAppSettings();
    case RouteHint.battery:
      await AndroidBackground.requestIgnoreBatteryOptimizations();
  }
}

class TaktRouteHints extends StatefulWidget {
  const TaktRouteHints({
    super.key,
    this.read = readRouteHints,
    this.fix = fixRouteHint,
  });
  final Future<List<RouteHint>> Function() read;
  final Future<void> Function(RouteHint h) fix;

  @override
  State<TaktRouteHints> createState() => _TaktRouteHintsState();
}

class _TaktRouteHintsState extends State<TaktRouteHints>
    with WidgetsBindingObserver {
  List<RouteHint> _hints = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Zurück aus den Einstellungen: Was behoben ist, verschwindet.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    final h = await widget.read();
    if (mounted) setState(() => _hints = h);
  }

  Future<void> _fix(RouteHint h) async {
    await _soft<void>(() => widget.fix(h));
    await _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    (String, String, String) text(RouteHint h) => switch (h) {
          RouteHint.locationOff => de
              ? ('Standort ist aus', 'Ohne ihn gibt es keine Abfahrten und kein Tempo.', 'Einschalten')
              : ('Location is off', 'Without it there are no runs and no speed.', 'Turn on'),
          RouteHint.noPermission => de
              ? ('Takt darf den Standort nicht sehen', 'Ohne ihn gibt es keine Abfahrten und kein Tempo.', 'Erlauben')
              : ('Takt cannot see your location', 'Without it there are no runs and no speed.', 'Allow'),
          RouteHint.coarse => de
              ? ('Nur ungefährer Standort', 'Für Abfahrten braucht Takt den genauen Standort.', 'Ändern')
              : ('Approximate location only', 'Takt needs the precise location for runs.', 'Change'),
          RouteHint.battery => de
              ? ('Android darf Takt ausbremsen', 'Die Aufnahme kann abbrechen, wenn das Handy in der Tasche steckt.', 'Erlauben')
              : ('Android may slow Takt down', 'The recording can stop while the phone is in your pocket.', 'Allow'),
        };
    return Column(children: [
      for (final h in _hints) ...[
        Padding(
          key: ValueKey('takt-route-hint-${h.name}'),
          padding: const EdgeInsets.symmetric(vertical: S.x3),
          child: Row(children: [
            Icon(LucideIcons.triangleAlert, size: 17, color: Pult.orangeFor(p.dark)),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text(h).$1, style: F.body.copyWith(color: p.ink)),
                  Text(text(h).$2, style: F.over.copyWith(color: p.ink3)),
                ],
              ),
            ),
            const SizedBox(width: S.x3),
            Pressable(
              key: ValueKey('takt-route-fix-${h.name}'),
              onTap: () => unawaited(_fix(h)),
              child: Padding(
                padding: const EdgeInsets.all(S.x2),
                child: Text(text(h).$3,
                    style: F.body.copyWith(color: Pult.orangeFor(p.dark))),
              ),
            ),
          ]),
        ),
        Divider(color: p.line, height: 1),
      ],
    ]);
  }
}
