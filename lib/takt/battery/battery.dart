// Feature 04: Batterie statt Erholung. Morgens steht sie auf der Erholung,
// über den Tag zieht die Belastung ab. Wenig Belastung zieht wenig ab, viel
// überproportional: Stand = Ladung × (1 − (Strain / 21)^1,5) (D2, sanftere
// Kurve nach Felix' Wahl am 9.11.2026). Nichts davon wird gespeichert.

import 'dart:math' as math;

import '../../compute/derivation_engine.dart' show kWakeConfirmMarginSec;
import '../../l10n/app_localizations.dart';
import '../../ui2/screens/home_screen.dart'
    show ChartPoint, HomeData, HomeRingKind, RingView, ringViewOf;
import '../takt_text.dart';
import '../today/wake_day.dart' show kWakeDayCutoffHour;

/// Unter diesem Rest am Abend gilt ein Tag als „mehr belastet als erholt“ (D7).
const kBatteryLow = 20;

/// Rest in Prozent, gerundet. Ohne Strain bleibt die Ladung stehen.
int batteryLeft(double morning, double? strain) {
  final s = ((strain ?? 0) / 21).clamp(0.0, 1.0);
  return (morning.clamp(0.0, 100.0) * (1 - math.pow(s, 1.5))).round();
}

/// Der höchste Strain eines Tages aus Tageswert und Kurve. Die Batterie
/// rechnet überall damit: Ein ruhiger Abend senkt den Strain wieder, aufladen
/// während des Tages ist aber ein Nicht-Ziel (Prüfung 04, B2 und B2′).
double? peakStrain(double? day, Iterable<double?> curve) {
  double? m = day;
  for (final v in curve) {
    if (v != null && (m == null || v > m)) m = v;
  }
  return m;
}

/// D4: der Stand pro Minute aus der Strain-Kurve des Tages. Die Kurve ist
/// nicht monoton, ein ruhiger Abend zieht Strain wieder ab. Aufladen während
/// des Tages ist ein Nicht-Ziel, deshalb zählt der höchste Strain bis dahin
/// (Prüfung 04, B2).
List<double?> batteryCurve(double morning, List<double?> strainCurve) {
  double? peak;
  return [
    for (final s in strainCurve)
      if (s == null)
        null
      else
        batteryLeft(morning, peak = peak == null || s > peak ? s : peak).toDouble(),
  ];
}

class BatteryDay {
  const BatteryDay({required this.day, this.morning, this.strain});
  final DateTime day;
  final double? morning, strain;

  /// Rest am Abend, null ohne Erholung.
  int? get left => morning == null ? null : batteryLeft(morning!, strain);
  bool get over => left != null && left! < kBatteryLow;
}

DateTime _dayOf(int sec) {
  final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
  return DateTime(d.year, d.month, d.day);
}

/// D6: die letzten sieben Tage bis [today]. Heute nimmt nur die frischen Werte
/// von Heute, nie den Verlauf: Teilnacht-Rechnungen schreiben dort schon eine
/// Erholung, die der Ring noch nicht zeigt (Prüfung 04, B1).
List<BatteryDay> batteryWeek({
  required List<ChartPoint> recovery,
  required List<ChartPoint> strain,
  required DateTime today,
  double? todayMorning,
  double? todayStrain,
  Map<DateTime, double> peaks = const {},
}) {
  final t0 = DateTime(today.year, today.month, today.day);
  double? on(List<ChartPoint> pts, DateTime d) {
    double? v;
    for (final p in pts) {
      if (_dayOf(p.t) == d) v = p.v;
    }
    return v;
  }

  return [
    for (var i = 6; i >= 0; i--)
      () {
        final d = DateTime(t0.year, t0.month, t0.day - i);
        return i == 0
            ? BatteryDay(
                day: d,
                morning: todayMorning,
                strain: peakStrain(todayStrain, [peaks[d]]))
            : BatteryDay(day: d, morning: on(recovery, d), strain: peakStrain(on(strain, d), [peaks[d]]));
      }(),
  ];
}

/// D3, D5: der erste Ring. Ohne Erholung oder während der Nacht ist es
/// OpenStraps Erholungsring mit neuem Namen, sonst der Stand der Batterie.
RingView batteryRing(HomeData d, AppLocalizations? l, TaktText t, {double? strainPeak}) {
  final base = ringViewOf(HomeRingKind.recovery, d, l);
  final v = d.readiness.value?.toDouble();
  if (v == null || d.recoveryState == 'night_in_progress') {
    return RingView(
      kind: HomeRingKind.recovery,
      label: t.battery,
      value: base.value,
      sub: base.sub,
      frac: base.frac,
      calibrating: base.calibrating,
      provisional: base.provisional,
      measured: base.measured,
      have: base.have,
      need: base.need,
      why: base.why,
    );
  }
  final strain = peakStrain(d.strain.value?.toDouble(), [strainPeak]);
  final left = batteryLeft(v, strain);
  return RingView(
    kind: HomeRingKind.recovery,
    label: t.battery,
    value: '$left',
    sub: '',
    frac: left / 100,
    provisional: base.provisional,
    why: strain == null ? t.strainPending : null,
  );
}

/// Anteil 0…1 der Morgenladung für die Flüssigkeits- und Markenanzeige im
/// Batterie-Ring. Null, wenn noch keine Erholung vorliegt oder die Nacht läuft.
double? batteryMorningFrac(HomeData d) {
  final v = d.readiness.value?.toDouble();
  if (v == null || d.recoveryState == 'night_in_progress') return null;
  return (v / 100).clamp(0.0, 1.0);
}

/// Fortschritt bis die morgendliche Batterie fertig berechnet ist.
class BatteryWaitStatus {
  const BatteryWaitStatus({
    this.progress,
    this.remainingMin,
    this.syncing = false,
    this.deriving = false,
    this.canConfirmSleep = false,
    this.noNight = false,
  });

  /// 0.0…1.0 bei bekannter Aufwachzeit, sonst null (unbestimmter Balken).
  final double? progress;

  /// Geschätzte Restminuten bis zur 30-Minuten-Wachbestätigung, oder null.
  final int? remainingMin;
  final bool syncing;
  final bool deriving;
  final bool canConfirmSleep;

  /// Es ist Morgen und für heute gibt es noch gar keine Nacht (16.12.). Der
  /// Balken bleibt dann stehen und führt zur Eingabe der Schlafzeiten.
  final bool noNight;
}

/// Liefert einen Wartestatus samt Fortschritt (0…1) und Restminuten, solange
/// heute noch keine fertige Batterie vorliegt (z. B. während der 30-Minuten-
/// Wachbestätigung oder beim Morgen-Sync). Null, sobald die Batterie steht.
BatteryWaitStatus? batteryWaitStatus({
  required HomeData data,
  required bool isToday,
  required DateTime now,
  int? wakeSec,
  bool syncing = false,
  bool deriving = false,
  bool sleepRejected = false,
}) {
  if (!isToday) return null;
  final ready = data.readiness.value != null &&
      data.recoveryState != 'night_in_progress' &&
      data.recoveryState != 'provisional';
  if (ready) return null;

  final inProgress = data.recoveryState == 'night_in_progress' ||
      data.recoveryState == 'provisional';
  // „Kein Schlaf“ ist eine Antwort, dann wird nicht weiter gefragt.
  final noNight = !inProgress &&
      !sleepRejected &&
      wakeSec == null &&
      data.sleepMin.value == null &&
      now.hour >= kWakeDayCutoffHour;
  if (!inProgress && !noNight && !syncing && !deriving) return null;

  if (wakeSec != null) {
    final nowSec = now.millisecondsSinceEpoch ~/ 1000;
    final elapsed = (nowSec - wakeSec).clamp(0, kWakeConfirmMarginSec);
    final remainingSec = math.max(0, wakeSec + kWakeConfirmMarginSec - nowSec);
    final remainingMin = (remainingSec / 60.0).ceil();
    final frac = remainingMin > 0
        ? (elapsed / kWakeConfirmMarginSec).clamp(0.06, 0.95)
        : (syncing || deriving ? null : 0.95);
    return BatteryWaitStatus(
      progress: frac,
      remainingMin: remainingMin,
      syncing: syncing,
      deriving: deriving,
      canConfirmSleep: true,
    );
  }

  return BatteryWaitStatus(
    progress: null,
    remainingMin: null,
    syncing: syncing,
    deriving: deriving,
    canConfirmSleep: inProgress || noNight,
    noNight: noNight,
  );
}
