// Erkannte Workouts ohne Klick. Gespeichert wird erst, wenn das Training sicher
// vorbei ist: Eine gespeicherte Erkennung wächst nicht mehr mit, und eine
// spätere, längere Erkennung desselben Trainings würde verworfen. Bis dahin
// steht es als offene Erkennung in der Liste.
import 'dart:math' as math;

import '../../models/activity_suggestion.dart';

const kSettleSeconds = 30 * 60;

/// Wie weit zurück automatisch gespeichert wird. Ein Training vor Mitternacht
/// soll nicht liegen bleiben, alte Vorschläge aus einem Import aber schon.
const kAutoConfirmWindow = Duration(hours: 36);

/// Sicher vorbei heißt: Die Daten reichen 30 Minuten über das Ende hinaus, und
/// die Berechnung hat diese Daten schon gesehen. Ohne die zweite Bedingung
/// würde ein Sync nach einer Datenlücke das Training bei einer alten, kurzen
/// Erkennung einfrieren.
///
/// [sameDay] sagt, ob [derivedAt] zum laufenden Tag gehört. Der wird immer neu
/// gerechnet und muss bis zum Datenstand reichen. Ein vergangener Tag bleibt
/// stehen, seine Rechnung muss nur klar nach dem Trainingsende liegen.
///
/// TAKT 15.11.: Für den laufenden Tag darf die Rechnung bis zu
/// [kDeriveLagSeconds] hinter dem Datenstand liegen. Mit verbundenem Band
/// kommt jede Sekunde ein neuer Wert, der Datenstand lag also fast immer ein
/// paar Sekunden vor der letzten Rechnung, und ein Handballtraining blieb fast
/// zwei Stunden offen (ohne Belastung, Antippen öffnete nur die Sportart-Wahl).
/// Eine Datenlücke ist weiter abgedeckt: Nach einem Sync ist [busy] gesetzt,
/// bis gerechnet wurde.
bool isSettled(
  ActivitySuggestion s, {
  required DateTime? dataThrough,
  required DateTime? derivedAt,
  required bool sameDay,
  required bool busy,
}) {
  if (busy || dataThrough == null || derivedAt == null) return false;
  final settledAt = s.endTs + kSettleSeconds;
  final through = dataThrough.millisecondsSinceEpoch ~/ 1000;
  final derived = derivedAt.millisecondsSinceEpoch ~/ 1000;
  if (through < settledAt) return false;
  return sameDay
      ? derived >= settledAt && derived >= through - kDeriveLagSeconds
      : derived >= settledAt;
}

/// So weit darf die Rechnung des laufenden Tages hinter dem Datenstand liegen.
const kDeriveLagSeconds = 10 * 60;

/// Speichert abgeschlossene Workouts und gibt zurück, was offen bleibt.
/// Nickerchen laufen weiter über den bisherigen Ablauf.
Future<List<ActivitySuggestion>> autoConfirmWorkouts({
  required Future<List<ActivitySuggestion>> Function() pending,
  required Future<void> Function(ActivitySuggestion) confirm,
  required DateTime? dataThrough,
  required Future<DateTime?> Function(ActivitySuggestion) derivedAt,
  required bool busy,
  required DateTime now,
}) async {
  final oldest = now.subtract(kAutoConfirmWindow).millisecondsSinceEpoch ~/ 1000;
  final left = <ActivitySuggestion>[];
  for (final s in await pending()) {
    if (s.kind != ActivityKind.workout || s.startTs < oldest) continue;
    final end = DateTime.fromMillisecondsSinceEpoch(s.endTs * 1000);
    final sameDay =
        end.year == now.year && end.month == now.month && end.day == now.day;
    if (!isSettled(s,
        dataThrough: dataThrough,
        derivedAt: await derivedAt(s),
        sameDay: sameDay,
        busy: busy)) {
      left.add(s);
      continue;
    }
    try {
      await confirm(s);
    } catch (_) {
      left.add(s);
    }
  }
  return left;
}

/// Phase, in der eine erkannte Aktivität noch auf ihre Belastung wartet.
enum ActivityStrainWaitPhase {
  /// Die 30-Minuten-Nachlaufzeit nach Trainingsende läuft noch.
  waitingSettle,

  /// Die 30 Minuten sind um, aber die Band-Daten reichen noch nicht so weit.
  waitingSync,

  /// Daten sind vollständig; es fehlt nur noch der nächste Rechenlauf.
  calculating,
}

/// Fortschritt und Restzeit, bis eine offene Erkennung automatisch gespeichert
/// und ihre Belastung (Strain) berechnet wird.
class ActivityStrainWaitStatus {
  const ActivityStrainWaitStatus({
    required this.phase,
    this.progress,
    this.remainingMin,
    this.syncing = false,
    this.deriving = false,
  });

  final ActivityStrainWaitPhase phase;

  /// 0.06…0.95 während des Wartens, null für unbestimmten Ladebalken (Sync/Rechnung).
  final double? progress;

  /// Geschätzte Restminuten bis Ablauf der 30-Minuten-Frist (1…30), oder 0.
  final int? remainingMin;
  final bool syncing;
  final bool deriving;
}

/// Liefert Fortschritt und Restzeit bis zur Belastungs-Berechnung einer
/// offenen (noch nicht bestätigten) Aktivitätserkennung.
ActivityStrainWaitStatus activityStrainWaitStatus({
  required int endTs,
  required DateTime now,
  DateTime? dataThrough,
  bool syncing = false,
  bool deriving = false,
}) {
  final settledAt = endTs + kSettleSeconds;
  final nowSec = now.millisecondsSinceEpoch ~/ 1000;
  if (nowSec < settledAt) {
    final remainingSec = (settledAt - nowSec).clamp(0, kSettleSeconds);
    final elapsed = (kSettleSeconds - remainingSec).clamp(0, kSettleSeconds);
    final remainingMin = math.max(1, (remainingSec / 60.0).ceil());
    final frac = (elapsed / kSettleSeconds).clamp(0.06, 0.95);
    return ActivityStrainWaitStatus(
      phase: ActivityStrainWaitPhase.waitingSettle,
      progress: frac,
      remainingMin: remainingMin,
      syncing: syncing,
      deriving: deriving,
    );
  }

  final through =
      dataThrough != null ? dataThrough.millisecondsSinceEpoch ~/ 1000 : null;
  if (through == null || through < settledAt) {
    return ActivityStrainWaitStatus(
      phase: ActivityStrainWaitPhase.waitingSync,
      progress: syncing ? null : 0.95,
      remainingMin: 0,
      syncing: syncing,
      deriving: deriving,
    );
  }

  return ActivityStrainWaitStatus(
    phase: ActivityStrainWaitPhase.calculating,
    progress: (syncing || deriving) ? null : 0.95,
    remainingMin: 0,
    syncing: syncing,
    deriving: deriving,
  );
}
