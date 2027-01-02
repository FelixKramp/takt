// Feature 21 – Live-Ski-/Snowboard-Cockpit im Takt-Pult-Design.
//
// Handschuh-lesbare, klare Struktur:
//   - Phasen-Pille (Abfahrt / Lift / Pause / GPS sucht)
//   - Großes Tempo-Display in Doto-Punktziffern (km/h oder mph)
//   - 2×2-Scorecard (Top-Speed, Höhenmeter ↓, Abfahrten, Pisten-km)
//   - Kompakte Bewegungssensor-Zeile (Schwünge, Max. G, Radius) wenn aktiv
//   - Letzte Abfahrt + Band-Puls + Live-Route
//   - Jede Zahl in StripeDodge (Feature 02).

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../gps/gps_source.dart' show GpsPermissionStatus;
import '../../l10n/decimal_text.dart' show displayFixed;
import '../../state/units_controller.dart';
import '../../ui2/activity/catalogue.dart';
import '../../ui2/activity/live.dart' show LiveFeed, LiveHeart;
import '../../ui2/activity/summary.dart' show clock;
import '../../ui2/grammar.dart' show ChartFrame, Pill, StatusCard, Surface;
import '../../ui2/paint_activity.dart' show RouteMap;
import '../../ui2/screens/home_screen.dart' show unitsOf;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'ski_controller.dart';
import 'ski_models.dart';
import 'ski_painters.dart';

String formatSkiSpeed(double mps, UnitsController? u) {
  final v = (u?.isImperial == true) ? mps * 2.236936 : mps * 3.6;
  return v.round().toString();
}

String skiSpeedUnit(UnitsController? u) =>
    (u?.isImperial == true) ? 'mph' : 'km/h';

String formatSkiVert(double meters, UnitsController? u) {
  final v = u == null ? meters : u.elevationValue(meters);
  return v.round().toString();
}

String skiVertUnit(UnitsController? u) =>
    (u?.isImperial == true) ? 'ft' : 'hm';

String formatSkiDist(double meters, UnitsController? u) {
  final v = u == null ? meters / 1000.0 : u.distanceValue(meters);
  return displayFixed(v, 1);
}

class TaktSkiLiveBody extends StatelessWidget {
  final Activity activity;
  final LiveFeed feed;
  final LiveSkiBridge? bridge;
  final int elapsed;
  final bool private;

  const TaktSkiLiveBody({
    super.key,
    required this.activity,
    required this.feed,
    required this.elapsed,
    this.bridge,
    this.private = false,
  });

  @override
  Widget build(BuildContext c) {
    final listenable = bridge?.listenable;
    if (listenable == null) {
      return _content(c, LiveSkiSnapshot.empty);
    }
    return ValueListenableBuilder<LiveSkiSnapshot>(
      valueListenable: listenable,
      builder: (bc, snap, _) => _content(bc, snap),
    );
  }

  Widget _content(BuildContext c, LiveSkiSnapshot s) {
    final p = P.of(c);
    final u = unitsOf(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final orange = Pult.orangeFor(p.dark);
    final blue = p.dark ? Pult.blueOnDark : Pult.blue;

    final (phaseLabel, phaseColor, phaseIcon) = !feed.gpsActive && !s.hasGpsFix
        ? (
            de ? 'GPS sucht …' : 'Waiting for GPS…',
            C.n500,
            LucideIcons.mapPin,
          )
        : switch (s.phase) {
            SkiSegmentKind.downhill => (
                de ? 'Abfahrt' : 'Downhill',
                orange,
                LucideIcons.trendingDown,
              ),
            SkiSegmentKind.lift => (
                de ? 'Im Lift' : 'On lift',
                blue,
                LucideIcons.cableCar,
              ),
            SkiSegmentKind.pause => (
                de ? 'Pause' : 'Paused',
                C.n500,
                LucideIcons.pause,
              ),
          };

    final speedVal = s.currentSpeedMps != null
        ? formatSkiSpeed(s.currentSpeedMps!, u)
        : '–';
    final spUnit = skiSpeedUnit(u);
    final vUnit = skiVertUnit(u);
    final dUnit = u?.distanceUnit ?? 'km';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: S.x4),
        // Status-Pille & Dauer
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: S.x2,
            runSpacing: S.x1,
            children: [
              Pill(phaseLabel, phaseColor, icon: phaseIcon),
              StripeDodge(
                child: Text(
                  clock(elapsed),
                  style: Pult.digits(18, p.ink2),
                ),
              ),
            ],
          ),
        ),
        if (!feed.gpsActive && feed.routeIssue != null) ...[
          const SizedBox(height: S.x3),
          _gpsIssue(c, feed.routeIssue!, feed.onFixRoute, de),
        ],
        const SizedBox(height: S.x4),
        // Großes Tempo-Display
        Surface(
          key: const ValueKey('takt-ski-live-speed'),
          child: Column(
            children: [
              Text(
                de ? 'AKTUELLES TEMPO' : 'CURRENT SPEED',
                style: F.over.copyWith(color: p.ink3),
              ),
              const SizedBox(height: S.x2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: StripeDodge(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          speedVal,
                          style: Pult.digits(
                            68,
                            s.phase == SkiSegmentKind.downhill ? orange : p.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Text(spUnit, style: F.head.copyWith(color: p.ink2)),
                ],
              ),
              if (s.currentAltM != null) ...[
                const SizedBox(height: S.x2),
                StripeDodge(
                  line: true,
                  child: Text(
                    '${formatSkiVert(s.currentAltM!, u)} ${u?.elevationUnit ?? 'm'}'
                    '${s.hasBarometer ? (de ? ' · Barometer' : ' · Barometer') : ''}',
                    style: F.cap.copyWith(color: p.ink3),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: S.x3),
        // 2×2-Kachel-Grid
        Row(
          children: [
            Expanded(
              child: _liveTile(
                p,
                label: de ? 'Top-Speed' : 'Top speed',
                value: s.maxSpeedMps == null
                    ? '–'
                    : formatSkiSpeed(s.maxSpeedMps!, u),
                unit: s.maxSpeedMps == null ? '' : spUnit,
                accent: orange,
              ),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: _liveTile(
                p,
                label: de ? 'Höhenmeter ↓' : 'Vertical drop',
                value: s.verticalDropM >= 1
                    ? formatSkiVert(s.verticalDropM, u)
                    : '–',
                unit: s.verticalDropM >= 1 ? vUnit : '',
                accent: p.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: S.x3),
        Row(
          children: [
            Expanded(
              child: _liveTile(
                p,
                label: de ? 'Abfahrten' : 'Runs',
                value: '${s.runCount}',
                unit: '',
                accent: p.ink,
              ),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: _liveTile(
                p,
                label: de ? 'Pisten-$dUnit' : 'Downhill $dUnit',
                value: s.downhillDistanceM >= 10
                    ? formatSkiDist(s.downhillDistanceM, u)
                    : '–',
                unit: s.downhillDistanceM >= 10 ? dUnit : '',
                accent: p.ink,
              ),
            ),
          ],
        ),
        // Bewegungssensor-Streifen (nur wenn echte Sensoren aktiv sind)
        if (s.sensorsActive && (s.turnCount > 0 || s.maxG != null)) ...[
          const SizedBox(height: S.x3),
          Surface(
            key: const ValueKey('takt-ski-live-motion'),
            pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
            child: Row(
              children: [
                if (s.turnCount > 0)
                  Expanded(
                    child: _miniStat(
                      p,
                      '${s.turnCount}',
                      '',
                      de ? 'Schwünge' : 'Turns',
                    ),
                  ),
                if (s.maxG != null)
                  Expanded(
                    child: _miniStat(
                      p,
                      displayFixed(s.maxG!, 1),
                      'g',
                      de ? 'Max. G' : 'Max G',
                    ),
                  ),
                if (s.lastTurnRadiusM != null)
                  Expanded(
                    child: _miniStat(
                      p,
                      '${s.lastTurnRadiusM!.round()}',
                      'm',
                      de ? 'Letzte Kurve' : 'Last turn',
                    ),
                  ),
              ],
            ),
          ),
        ],
        // Letzte abgeschlossene Abfahrt
        if (s.lastRunVertM != null) ...[
          const SizedBox(height: S.x3),
          Surface(
            pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
            child: StripeDodge(
              line: true,
              child: Text(
                [
                  de ? 'Letzte Abfahrt:' : 'Last run:',
                  '${formatSkiVert(s.lastRunVertM!, u)} $vUnit',
                  if (s.lastRunMaxSpeedMps != null)
                    '· ${formatSkiSpeed(s.lastRunMaxSpeedMps!, u)} $spUnit',
                ].join(' '),
                style: F.cap.copyWith(color: p.ink2),
              ),
            ),
          ),
        ],
        const SizedBox(height: S.x5),
        LiveHeart(feed),
        if (s.liveRoute.length > 1 || feed.route.length > 1) ...[
          const SizedBox(height: S.x4),
          ChartFrame(
            title: de ? 'Strecke bisher' : 'Route so far',
            unit: dUnit,
            height: 140,
            child: ClipRRect(
              borderRadius: R.rLg,
              child: Container(
                color: p.card2,
                child: s.liveRoute.length > 1
                    ? CustomPaint(
                        size: Size.infinite,
                        painter: SkiRoutePainter(
                          pts: [for (final rp in s.liveRoute) Offset(rp.dx, rp.dy)],
                          gaps: () {
                            var g = 0;
                            return [
                              for (final rp in s.liveRoute) g += rp.gap ? 1 : 0,
                            ];
                          }(),
                          profile: [
                            for (var i = 0; i < s.liveRoute.length; i++)
                              SkiProfilePoint(
                                tsMs: i * 1000,
                                speedMps: s.liveRoute[i].speedMps,
                                kind: s.liveRoute[i].kind,
                                gap: s.liveRoute[i].gap,
                              ),
                          ],
                          maxSpeedMps: s.maxSpeedMps ?? 20.0,
                          slowColor: blue,
                          fastColor: orange,
                          liftColor: p.ink3,
                          pauseColor: p.ink3,
                          pinStart: p.on(C.green),
                          pinEnd: orange,
                          pinInk: p.card,
                        ),
                      )
                    : CustomPaint(
                        size: Size.infinite,
                        painter: RouteMap(
                          feed.route,
                          slow: blue,
                          fast: orange,
                          pinStart: p.on(C.green),
                          pinEnd: orange,
                          pinInk: p.card,
                        ),
                      ),
              ),
            ),
          ),
        ],
        if (private) ...[
          const SizedBox(height: S.x4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(LucideIcons.lock, size: 12, color: p.ink3),
            const SizedBox(width: S.x1),
            Text(
              de ? 'Privates Training' : 'Private session',
              style: F.over.copyWith(color: p.ink3),
            ),
          ]),
        ],
      ],
    );
  }

  Widget _liveTile(
    P p, {
    required String label,
    required String value,
    required String unit,
    required Color accent,
  }) =>
      Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: F.cap.copyWith(color: p.ink2)),
            const SizedBox(height: S.x1),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: StripeDodge(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(value, style: Pult.digits(28, accent)),
                          if (unit.isNotEmpty) ...[
                            const SizedBox(width: S.x1),
                            Text(unit, style: F.cap.copyWith(color: p.ink3)),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _miniStat(P p, String value, String unit, String label) => Column(
        children: [
          StripeDodge(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(value, style: Pult.digits(20, p.ink)),
                  if (unit.isNotEmpty) ...[
                    const SizedBox(width: 3),
                    Text(unit, style: F.cap.copyWith(color: p.ink2)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: F.over.copyWith(color: p.ink3),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );

  Widget _gpsIssue(
    BuildContext c,
    GpsPermissionStatus issue,
    VoidCallback? onFix,
    bool de,
  ) =>
      StatusCard(
        de ? 'Kein GPS-Signal' : 'No GPS signal',
        switch (issue) {
          GpsPermissionStatus.serviceOff => de
              ? 'Standort ist auf dem Handy ausgeschaltet.'
              : 'Location services are off on this phone.',
          GpsPermissionStatus.deniedForever => de
              ? 'Standort ist in den Einstellungen gesperrt.'
              : 'Location is denied in Settings.',
          _ => de
              ? 'Standort-Berechtigung fehlt für Tempo und Abfahrten.'
              : 'Location permission is needed for speed and runs.',
        },
        fix: onFix == null
            ? ''
            : (de ? 'Standort aktivieren' : 'Enable location'),
        onFix: onFix,
        icon: LucideIcons.mapPin,
      );
}
