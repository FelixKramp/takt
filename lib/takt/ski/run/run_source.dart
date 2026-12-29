// Feature 23 – Woher die Abfahrts-Seite ihre Daten nimmt: die Auswertung des
// Skitags und das, was das Sammelheft über diese Abfahrt weiß. Nur lesend.

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../data/db.dart';
import '../../../state/app_state.dart';
import '../booklet/booklet_models.dart';
import '../booklet/booklet_store.dart';
import '../booklet/off_main.dart';
import '../ski_analyzer.dart';
import '../ski_models.dart';
import 'run_track.dart';

/// Eine Piste, die in dieser Abfahrt steckt.
class RunPiste {
  const RunPiste(this.piste, this.ride, this.timed);
  final ResortPiste piste;
  final BookletCheckin ride;

  /// Alle gestoppten Fahrten auf dieser Piste, ohne ausgeblendete.
  final List<BookletCheckin> timed;

  int? get sec => ride.durationSec;

  /// Bestzeit in Sekunden, erst ab zwei gestoppten Fahrten ein Vergleich.
  int? get bestSec => sec == null || timed.length < 2
      ? null
      : timed.map((r) => r.durationSec!).reduce((a, b) => a < b ? a : b);

  int get rank => 1 + timed.where((r) => r.durationSec! < sec!).length;
}

/// Wo die Abfahrt liegt: das Gebiet für die Karte und ihre Pisten.
class RunPlace {
  const RunPlace(this.resort, this.pistes);
  final SkiResort resort;
  final List<RunPiste> pistes;
}

class RunSource {
  const RunSource();

  /// In Tests ersetzt.
  static RunSource instance = const RunSource();

  /// Auswertung eines Skitags, gerechnet wie in der Zusammenfassung.
  Future<SkiAnalysis?> day(BuildContext c, String sessionId) async {
    final repo = c.read<AppState?>()?.repo;
    final route = await repo?.getWorkoutRoute(sessionId);
    if (route == null) return null;
    final raw = await LocalDb.skiTelemetry(sessionId);
    final points = route.points, hr = route.hr;
    return offMain(() => analyzeSkiSession(
          points: points,
          hr: hr,
          telemetry: SkiTelemetryData.decode(raw),
        ));
  }

  Future<RunPlace?> place(
      String sessionId, SkiAnalysis day, SkiRun run) async {
    await BookletStore.idle;
    final box = GeoBox.of([
      for (final p in day.profile.sublist(
          run.startPointIndex, run.endPointIndex + 1))
        if ((p.lat, p.lng) case (final lat?, final lng?)) (lat: lat, lng: lng),
    ]);
    if (box == null) return null;
    RunPlace? around;
    for (final d in await BookletStore.sessionDay(sessionId)) {
      final r = d.resort;
      if (!r.box.overlaps(box)) continue;
      final hits = [
        for (final e in d.entries)
          if (e.item case final ResortPiste piste)
            for (final ride in e.rides)
              if (runForRide(day, ride.tsMs, ride.durationMs)?.index ==
                  run.index)
                (piste, ride),
      ]..sort((a, b) => a.$2.tsMs.compareTo(b.$2.tsMs));
      if (hits.isEmpty) {
        around ??= RunPlace(r, const []);
        continue;
      }
      final all = BookletData(r, await BookletStore.checkins(r.id),
              await BookletStore.overrides(r.id))
          .progress(null);
      return RunPlace(r, [
        for (final (piste, ride) in hits)
          RunPiste(piste, ride, all.of(piste).timed),
      ]);
    }
    return around;
  }
}
