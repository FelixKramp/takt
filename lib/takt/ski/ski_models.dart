// Feature 21 – Datenmodelle für Ski- & Snowboard-Tracking.
// Reine Werttypen ohne UI- oder DB-Abhängigkeiten.

import 'dart:convert';
import 'dart:math' as math;

/// Sportarten, die den Ski-/Snowboard-Modus aktivieren.
const Set<String> kSkiSportTypeKeys = {'skiing', 'snowboarding'};

/// Plausibles Maximal-Tempo für Ski & Snowboard (~162 km/h).
/// Weltcup-Abfahrten erreichen ~150 km/h; Freizeit-Spitzen liegen bis ~115 km/h.
const double kSkiMaxPlausibleSpeedMps = 45.0;

/// True, wenn [type] eine Ski- oder Snowboard-Sportart ist.
bool isSkiSport(String? type) =>
    type != null && kSkiSportTypeKeys.contains(type.trim().toLowerCase());

/// Herkunft einer Session aus einer GPX-Datei (Feature 25, A6), dahinter steht
/// die App, die sie geschrieben hat: `gpx:Slopes`.
const String kGpxSource = 'gpx:';

enum SkiSegmentKind { downhill, lift, pause }

enum SkiAltitudeSource { barometer, gps, none }

enum SkiTurnDirection { left, right }

/// Grobe Pisten-Einordnung nach gemessenem Gefälle (Grad).
/// Blau: < 14° (~25 %), Rot: 14–22° (~25–40 %), Schwarz: ≥ 22° (> 40 %).
enum SkiSlopeGrade { blue, red, black }

SkiSlopeGrade slopeGradeForDeg(double deg) {
  if (deg >= 22.0) return SkiSlopeGrade.black;
  if (deg >= 14.0) return SkiSlopeGrade.red;
  return SkiSlopeGrade.blue;
}

/// Ein erkannter Schwung aus Handy-Gyroskop + Gravitations-Projektion + GPS-Tempo.
class SkiTurn {
  final int tsMs;
  final SkiTurnDirection direction;
  final double durationSec;
  final double peakYawRadS;
  final double? speedMps;

  /// Geschätzter Kurvenradius `R = v / |ω_eff|` in Metern (3–80 m), sonst null.
  final double? radiusM;

  /// Geschätzte Schräglage `atan(v · |ω_eff| / g)` in Grad (5–72°), sonst null.
  final double? leanDeg;

  /// Gemessene Spitzen-Belastung in g (tiefpassgefiltert), sonst null.
  final double? peakG;

  const SkiTurn({
    required this.tsMs,
    required this.direction,
    required this.durationSec,
    required this.peakYawRadS,
    this.speedMps,
    this.radiusM,
    this.leanDeg,
    this.peakG,
  });

  Map<String, Object?> toJson() => {
        't': tsMs,
        'd': direction == SkiTurnDirection.left ? 'L' : 'R',
        'dur': _r2(durationSec),
        'yaw': _r3(peakYawRadS),
        if (speedMps != null) 'v': _r2(speedMps!),
        if (radiusM != null) 'r': _r2(radiusM!),
        if (leanDeg != null) 'lean': _r1(leanDeg!),
        if (peakG != null) 'g': _r2(peakG!),
      };

  static SkiTurn? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = (raw['t'] as num?)?.toInt();
    final d = raw['d'] as String?;
    final dur = (raw['dur'] as num?)?.toDouble();
    final yaw = (raw['yaw'] as num?)?.toDouble();
    if (t == null || d == null || dur == null || yaw == null) return null;
    return SkiTurn(
      tsMs: t,
      direction: d == 'L' ? SkiTurnDirection.left : SkiTurnDirection.right,
      durationSec: dur,
      peakYawRadS: yaw,
      speedMps: (raw['v'] as num?)?.toDouble(),
      radiusM: (raw['r'] as num?)?.toDouble(),
      leanDeg: (raw['lean'] as num?)?.toDouble(),
      peakG: (raw['g'] as num?)?.toDouble(),
    );
  }
}

/// Ein erkannter Sprung (Freifall < 0,35 g für ≥ 0,25 s + Landung ≥ 1,8 g).
class SkiJump {
  final int tsMs;
  final double airtimeSec;
  final double landingG;

  const SkiJump({
    required this.tsMs,
    required this.airtimeSec,
    required this.landingG,
  });

  Map<String, Object?> toJson() => {
        't': tsMs,
        'air': _r2(airtimeSec),
        'g': _r2(landingG),
      };

  static SkiJump? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = (raw['t'] as num?)?.toInt();
    final air = (raw['air'] as num?)?.toDouble();
    final g = (raw['g'] as num?)?.toDouble();
    if (t == null || air == null || g == null) return null;
    return SkiJump(tsMs: t, airtimeSec: air, landingG: g);
  }
}

/// Kompaktes 1-Hz-Sensor-Sample (Barometer-Höhendelta + gefilterte G-Kraft).
class SkiSecondSample {
  final int tsMs;
  final double? baroDeltaM;
  final double? peakG;

  const SkiSecondSample({
    required this.tsMs,
    this.baroDeltaM,
    this.peakG,
  });

  Map<String, Object?> toJson() => {
        't': tsMs,
        if (baroDeltaM != null) 'b': _r2(baroDeltaM!),
        if (peakG != null) 'g': _r2(peakG!),
      };

  static SkiSecondSample? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = (raw['t'] as num?)?.toInt();
    if (t == null) return null;
    return SkiSecondSample(
      tsMs: t,
      baroDeltaM: (raw['b'] as num?)?.toDouble(),
      peakG: (raw['g'] as num?)?.toDouble(),
    );
  }
}

/// Eine Korrektur an der Zeitleiste (Feature 25, B2): Von [fromMs] bis [toMs]
/// war es [kind], oder es zählt gar nicht (`null`). Die Aufnahme bleibt, wie sie
/// ist. Gilt für dieselbe Zeit mehr als eine, zählt die letzte.
class SkiEdit {
  const SkiEdit(this.fromMs, this.toMs, this.kind);
  const SkiEdit.delete(this.fromMs, this.toMs) : kind = null;

  final int fromMs, toMs;
  final SkiSegmentKind? kind;

  bool get deletes => kind == null;
  bool covers(int tsMs) => tsMs >= fromMs && tsMs <= toMs;

  static String encode(List<SkiEdit> edits) => jsonEncode([
        for (final e in edits) [e.fromMs, e.toMs, e.kind?.name ?? 'deleted'],
      ]);

  static List<SkiEdit> decode(String? raw) {
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          if (e case [final int from, final int to, final String kind]
              when to >= from)
            if (kind == 'deleted')
              SkiEdit.delete(from, to)
            else if (SkiSegmentKind.values.asNameMap()[kind] case final k?)
              SkiEdit(from, to, k),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// Persistierbares Telemetrie-Paket der Handy-Sensoren für eine Ski-Session.
class SkiTelemetryData {
  final bool hasAccel;
  final bool hasGyro;
  final bool hasBarometer;
  final List<SkiTurn> turns;
  final List<SkiJump> jumps;
  final List<SkiSecondSample> samples;

  /// Vom Nutzer pausierte Zeiträume (Beginn, Ende) in Epoch-Millisekunden.
  /// Das GPS läuft in der Pause weiter; für Pistenzeiten zählt sie nicht.
  final List<(int, int)> pausesMs;

  /// Korrekturen von Hand. Sie liegen in einer eigenen Tabelle und stehen nie
  /// in [encode]; gelöschte Zeiten fehlen hier auch bei den Sensorwerten.
  final List<SkiEdit> edits;

  const SkiTelemetryData({
    this.hasAccel = false,
    this.hasGyro = false,
    this.hasBarometer = false,
    this.turns = const [],
    this.jumps = const [],
    this.samples = const [],
    this.pausesMs = const [],
    this.edits = const [],
  });

  bool deleted(int tsMs) => edits.any((e) => e.deletes && e.covers(tsMs));

  bool get isEmpty =>
      turns.isEmpty && jumps.isEmpty && samples.isEmpty && pausesMs.isEmpty;

  SkiTelemetryData withPauses(List<(int, int)> pauses) => SkiTelemetryData(
        hasAccel: hasAccel,
        hasGyro: hasGyro,
        hasBarometer: hasBarometer,
        turns: turns,
        jumps: jumps,
        samples: samples,
        pausesMs: pauses,
        edits: edits,
      );

  SkiTelemetryData withEdits(List<SkiEdit> edits) {
    bool keep(int ts) => !edits.any((e) => e.deletes && e.covers(ts));
    return SkiTelemetryData(
      hasAccel: hasAccel,
      hasGyro: hasGyro,
      hasBarometer: hasBarometer,
      turns: [for (final t in turns) if (keep(t.tsMs)) t],
      jumps: [for (final j in jumps) if (keep(j.tsMs)) j],
      samples: [for (final x in samples) if (keep(x.tsMs)) x],
      pausesMs: pausesMs,
      edits: edits,
    );
  }

  String encode() => jsonEncode({
        'v': 1,
        'acc': hasAccel,
        'gyro': hasGyro,
        'baro': hasBarometer,
        'turns': [for (final t in turns) t.toJson()],
        'jumps': [for (final j in jumps) j.toJson()],
        'sec': [for (final s in samples) s.toJson()],
        if (pausesMs.isNotEmpty)
          'pause': [
            for (final (from, to) in pausesMs) [from, to],
          ],
      });

  static SkiTelemetryData? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final turns = <SkiTurn>[
        for (final e in (m['turns'] as List? ?? const []))
          ?SkiTurn.fromJson(e),
      ];
      final jumps = <SkiJump>[
        for (final e in (m['jumps'] as List? ?? const []))
          ?SkiJump.fromJson(e),
      ];
      final samples = <SkiSecondSample>[
        for (final e in (m['sec'] as List? ?? const []))
          ?SkiSecondSample.fromJson(e),
      ];
      return SkiTelemetryData(
        hasAccel: m['acc'] == true,
        hasGyro: m['gyro'] == true,
        hasBarometer: m['baro'] == true,
        turns: turns,
        jumps: jumps,
        samples: samples,
        pausesMs: [
          for (final e in (m['pause'] as List? ?? const []))
            if (e case [final int from, final int to] when to >= from)
              (from, to),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}

/// Ein chronologischer Abschnitt (Abfahrt, Lift oder Pause) für Karte & Profil.
class SkiSegment {
  final SkiSegmentKind kind;
  final int startPointIndex;
  final int endPointIndex;
  final int startTsMs;
  final int endTsMs;
  final double distanceM;
  final double elevationDeltaM;
  final int? runIndex; // 1-basiert bei kind == downhill und gültiger Abfahrt

  const SkiSegment({
    required this.kind,
    required this.startPointIndex,
    required this.endPointIndex,
    required this.startTsMs,
    required this.endTsMs,
    required this.distanceM,
    required this.elevationDeltaM,
    this.runIndex,
  });

  int get durationSec =>
      math.max(0, ((endTsMs - startTsMs) / 1000.0).round());
}

/// Eine erkannte Ski-/Snowboard-Abfahrt.
class SkiRun {
  final int index; // 1-basiert
  final int startPointIndex;
  final int endPointIndex;
  final int startTsMs;
  final int endTsMs;

  /// Fahrzeit mit kurzen Stopps. Stopps ab einer Minute stehen in [pauseSec].
  final int durationSec;
  final int pauseSec;

  /// Länge am Hang, nicht auf der Karte.
  final double distanceM;
  final double verticalDropM;
  final double startAltM;
  final double endAltM;
  final double? maxSpeedMps;
  final double? avgSpeedMps;
  final double? avgSlopeDeg;
  final double? maxSlopeDeg;
  final int? avgHr;
  final int? maxHr;

  // Optionale Bewegungssensor-Werte (nur wenn echte IMU-Daten vorliegen)
  final int? turnCount;
  final int? leftTurns;
  final int? rightTurns;
  final double? avgTurnRadiusM;
  final double? minTurnRadiusM;
  final double? maxG;
  final double? avgLeanDeg;
  final double? maxLeanDeg;
  final int? jumpCount;
  final double? maxAirtimeSec;

  const SkiRun({
    required this.index,
    required this.startPointIndex,
    required this.endPointIndex,
    required this.startTsMs,
    required this.endTsMs,
    required this.durationSec,
    this.pauseSec = 0,
    required this.distanceM,
    required this.verticalDropM,
    required this.startAltM,
    required this.endAltM,
    this.maxSpeedMps,
    this.avgSpeedMps,
    this.avgSlopeDeg,
    this.maxSlopeDeg,
    this.avgHr,
    this.maxHr,
    this.turnCount,
    this.leftTurns,
    this.rightTurns,
    this.avgTurnRadiusM,
    this.minTurnRadiusM,
    this.maxG,
    this.avgLeanDeg,
    this.maxLeanDeg,
    this.jumpCount,
    this.maxAirtimeSec,
  });

  DateTime get startAt => DateTime.fromMillisecondsSinceEpoch(startTsMs);

  SkiSlopeGrade? get slopeGrade =>
      avgSlopeDeg == null ? null : slopeGradeForDeg(avgSlopeDeg!);

  /// Gefälle in Prozent (`tan(deg) * 100`).
  double? get maxSlopePct => maxSlopeDeg == null
      ? null
      : math.tan(maxSlopeDeg! * math.pi / 180.0) * 100.0;

  double? get avgSlopePct => avgSlopeDeg == null
      ? null
      : math.tan(avgSlopeDeg! * math.pi / 180.0) * 100.0;
}

/// Ein Punkt des Höhen-/Geschwindigkeitsprofils für die Auswertung.
class SkiProfilePoint {
  final int tsMs;
  final double? altM;
  final double? speedMps;
  final SkiSegmentKind kind;
  final int? runIndex;

  /// Ort und Weg seit dem Punkt davor (0 bei unglaubwürdigen Sprüngen).
  final double? lat, lng;

  /// [stepM] auf der Karte, [lengthM] am Hang.
  final double stepM, lengthM;

  /// Vor diesem Punkt fehlt das GPS. Wer steht, bekommt keine neuen Punkte: Eine
  /// Lücke ist es erst, wenn er inzwischen woanders ist.
  final bool gap;

  /// Band-Puls, höchstens fünf Sekunden daneben gemessen.
  final int? hr;

  const SkiProfilePoint({
    required this.tsMs,
    this.altM,
    this.speedMps,
    required this.kind,
    this.runIndex,
    this.lat,
    this.lng,
    this.stepM = 0,
    double? lengthM,
    this.gap = false,
    this.hr,
  }) : lengthM = lengthM ?? stepM;
}

/// Zusammenfassung aller Bewegungssensor-Metriken über den gesamten Skitag.
class SkiMotionSummary {
  final int totalTurns;
  final int leftTurns;
  final int rightTurns;

  /// 0–100 %, wobei 100 % perfekt ausgeglichene Links-/Rechtsschwünge bedeutet.
  final double? symmetryPct;
  final double? avgTurnRadiusM;
  final double? tightestTurnRadiusM;
  final double? maxG;
  final double? avgTurnG;
  final double? avgLeanDeg;
  final double? maxLeanDeg;
  final int jumpCount;
  final double? maxAirtimeSec;
  final List<double?> gSeries;

  const SkiMotionSummary({
    required this.totalTurns,
    required this.leftTurns,
    required this.rightTurns,
    this.symmetryPct,
    this.avgTurnRadiusM,
    this.tightestTurnRadiusM,
    this.maxG,
    this.avgTurnG,
    this.avgLeanDeg,
    this.maxLeanDeg,
    this.jumpCount = 0,
    this.maxAirtimeSec,
    this.gSeries = const [],
  });

  bool get hasAnyMetric =>
      totalTurns > 0 || jumpCount > 0 || (maxG != null && maxG! >= 1.15);
}

/// Gesamtauswertung eines Ski-/Snowboard-Workouts.
class SkiAnalysis {
  final List<SkiRun> runs;
  final List<SkiSegment> segments;
  final List<SkiProfilePoint> profile;
  final SkiAltitudeSource altitudeSource;
  final int liftCount;
  final double? totalVerticalDropM;
  final double? totalAscentM;
  final double downhillDistanceM;
  final double liftDistanceM;
  final double totalDistanceM;
  final double? maxSpeedMps;
  final double? avgDownhillSpeedMps;
  final double? maxAltM;
  final double? minAltM;
  final double? avgSlopeDeg;
  final double? maxSlopeDeg;
  final int downhillSec;
  final int liftSec;
  final int pauseSec;
  final SkiMotionSummary? motion;

  const SkiAnalysis({
    required this.runs,
    required this.segments,
    required this.profile,
    required this.altitudeSource,
    required this.liftCount,
    this.totalVerticalDropM,
    this.totalAscentM,
    required this.downhillDistanceM,
    required this.liftDistanceM,
    required this.totalDistanceM,
    this.maxSpeedMps,
    this.avgDownhillSpeedMps,
    this.maxAltM,
    this.minAltM,
    this.avgSlopeDeg,
    this.maxSlopeDeg,
    required this.downhillSec,
    required this.liftSec,
    required this.pauseSec,
    this.motion,
  });

  int get runCount => runs.length;

  SkiRun? get fastestRun {
    SkiRun? best;
    for (final r in runs) {
      if (r.maxSpeedMps == null) continue;
      if (best == null || r.maxSpeedMps! > best.maxSpeedMps!) best = r;
    }
    return best;
  }

  SkiRun? get longestRunByVert {
    SkiRun? best;
    for (final r in runs) {
      if (best == null || r.verticalDropM > best.verticalDropM) best = r;
    }
    return best;
  }

  int get totalClassifiedSec => downhillSec + liftSec + pauseSec;
}

/// Ein normalisierter Punkt für die Live-Pistenkarte (A5).
class LiveSkiRoutePoint {
  final double dx;
  final double dy;
  final SkiSegmentKind kind;
  final double? speedMps;

  /// Feature 25 (Randfall): GPS-Lücke vor diesem Punkt — Linie hier offen lassen.
  final bool gap;

  const LiveSkiRoutePoint(this.dx, this.dy, this.kind, this.speedMps,
      {this.gap = false});
}

/// Echtzeit-Schnappschuss für das Live-Ski-Cockpit.
class LiveSkiSnapshot {
  final SkiSegmentKind phase;
  final bool hasGpsFix;
  final double? currentSpeedMps;
  final double? maxSpeedMps;
  final double? currentAltM;
  final double verticalDropM;
  final double downhillDistanceM;
  final int runCount;
  final int turnCount;
  final double? maxG;
  final double? lastTurnRadiusM;
  final int jumpCount;
  final bool sensorsActive;
  final bool hasBarometer;
  final bool paused;
  final double? lastRunVertM;
  final double? lastRunMaxSpeedMps;
  final List<LiveSkiRoutePoint> liveRoute;

  const LiveSkiSnapshot({
    this.phase = SkiSegmentKind.pause,
    this.hasGpsFix = false,
    this.currentSpeedMps,
    this.maxSpeedMps,
    this.currentAltM,
    this.verticalDropM = 0,
    this.downhillDistanceM = 0,
    this.runCount = 0,
    this.turnCount = 0,
    this.maxG,
    this.lastTurnRadiusM,
    this.jumpCount = 0,
    this.sensorsActive = false,
    this.hasBarometer = false,
    this.paused = false,
    this.lastRunVertM,
    this.lastRunMaxSpeedMps,
    this.liveRoute = const [],
  });

  static const empty = LiveSkiSnapshot();
}

double _r1(double v) => (v * 10).round() / 10;
double _r2(double v) => (v * 100).round() / 100;
double _r3(double v) => (v * 1000).round() / 1000;
