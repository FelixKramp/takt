// Feature 17: Trageort (Handgelenk vs. Oberarm/Bizeps) und 2D-Bewegungsprofil
// `(exercise_key, wearLocation) -> MotionProfile` (R7, W4, W10).

import '../../data/step_calibration.dart' show Wearing;

/// Wo das WHOOP-Band während des Krafttrainings getragen wird.
enum RepWearLocation {
  wrist,
  bicep;

  /// Wandelt Takts bestehendes `device.wearing` (`Wearing.wrist` / `Wearing.bicep`)
  /// in den Rep-Counter-Trageort um. Unbekannte/leere Werte fallen auf Handgelenk.
  static RepWearLocation fromWearingCode(int? code) =>
      code == Wearing.bicep ? RepWearLocation.bicep : RepWearLocation.wrist;

  String get storageKey => name;

  static RepWearLocation? tryParse(String? raw) => switch (raw) {
        'bicep' => RepWearLocation.bicep,
        'wrist' => RepWearLocation.wrist,
        _ => null,
      };
}

/// Vier biomechanische Signalklassen für die Zähl-Pipeline.
enum MotionProfileKind {
  /// Starke Schwenk-/Bewegungsamplitude am gewählten Trageort (z. B. Liegestütze
  /// & Bankdrücken am Oberarm; Bankdrücken & Curls am Handgelenk).
  strongMove,

  /// Ein Segment bleibt fixiert, das andere kippt moderat (z. B. Liegestütze &
  /// Dips am Handgelenk: Hand ruht am Boden, Unterarm kippt ~15–30°).
  tiltOnly,

  /// Vertikale Rumpfbewegung dominiert (Kniebeugen, Ausfallschritte, Kreuzheben).
  bodyVertical,

  /// Gewählter Trageort bewegt sich bei sauberer Ausführung kaum (z. B. strikte
  /// Bizepscurls am Oberarm oder sitzende Beinmaschinen an beiden Trageorten).
  lowSignal,
}

/// Kanalgewichte und Schwellenwerte für eine konkrete Kombination aus Übung und
/// Trageort.
class MotionProfile {
  const MotionProfile({
    required this.kind,
    required this.wearLocation,
    required this.wDyn,
    required this.wTilt,
    required this.wVert,
    required this.wGyro,
    required this.minProminence,
    required this.minEnergy,
    this.minRepMs = 700,
    this.maxRepMs = 7000,
    this.restTimeoutMs = 3500,
    this.lowSignalHintDe,
    this.lowSignalHintEn,
  });

  final MotionProfileKind kind;
  final RepWearLocation wearLocation;

  /// Gewichte der normierten Signalkanäle (Summe muss nicht 1 sein; das
  /// kombinierte Signal wird gegen [minProminence] geprüft).
  final double wDyn;
  final double wTilt;
  final double wVert;
  final double wGyro;

  /// Mindest-Peak-to-Valley-Amplitude für einen gültigen Zyklus.
  final double minProminence;

  /// Mindest-RMS-Energie im Fenster, damit Ruhe nicht triggert.
  final double minEnergy;

  final int minRepMs;
  final int maxRepMs;
  final int restTimeoutMs;

  final String? lowSignalHintDe;
  final String? lowSignalHintEn;

  bool get isLowSignal => kind == MotionProfileKind.lowSignal;

  String? lowSignalHint({required bool de}) =>
      de ? lowSignalHintDe : lowSignalHintEn;
}

const _kPushupDipTokens = <String>[
  'push_up',
  'pushup',
  'push-up',
  'liegestuetz',
  'liegestütz',
  'dip',
  'handstand',
  'plank_to',
  'burpee',
];

const _kArmIsolationTokens = <String>[
  'curl',
  'bicep',
  'bizeps',
  'hammer',
  'preacher',
  'scott',
  'pushdown',
  'push_down',
  'trizepsdrueck',
  'trizepsdrück',
  'tricep_extension',
  'triceps_extension',
  'kickback',
  'wrist_',
  'forearm',
  'unterarm',
];

const _kLegMachineTokens = <String>[
  'leg_press',
  'beinpresse',
  'leg_extension',
  'beinstrecker',
  'leg_curl',
  'beinbeuger',
  'seated_calf',
  'wadenheben_sitzend',
  'adduct',
  'abduct',
  'hack_squat',
  'hip_abduction',
  'hip_adduction',
  'glute_machine',
  'pendulum',
];

const _kBodyVerticalTokens = <String>[
  'squat',
  'kniebeug',
  'lunge',
  'ausfallschritt',
  'split_squat',
  'bulgarian',
  'deadlift',
  'kreuzheben',
  'rdl',
  'romanian',
  'hip_thrust',
  'good_morning',
  'step_up',
  'calf_raise',
  'wadenheben',
  'kettlebell_swing',
];

bool _matchesAny(String haystack, List<String> tokens) {
  for (final t in tokens) {
    if (haystack.contains(t)) return true;
  }
  return false;
}

String _normalize(String? key, String? label) {
  final raw = '${key ?? ''} ${label ?? ''}'.toLowerCase();
  return raw
      .replaceAll('ä', 'ae')
      .replaceAll('ö', 'oe')
      .replaceAll('ü', 'ue')
      .replaceAll('ß', 'ss')
      .replaceAll('-', '_')
      .replaceAll(RegExp(r'\s+'), '_');
}

/// Bestimmt das biomechanische Profil aus Übung und Trageort (`Handgelenk` vs.
/// `Oberarm`).
MotionProfile motionProfileFor(
  String? exerciseKey,
  RepWearLocation wear, {
  String? exerciseLabel,
}) {
  final text = _normalize(exerciseKey, exerciseLabel);

  // 1. Sitzende/geführte Beinmaschinen: an beiden Trageorten kaum Signal.
  if (_matchesAny(text, _kLegMachineTokens)) {
    return MotionProfile(
      kind: MotionProfileKind.lowSignal,
      wearLocation: wear,
      wDyn: 0.7,
      wTilt: 0.5,
      wVert: 0.8,
      wGyro: 0.5,
      minProminence: 0.14,
      minEnergy: 0.04,
      lowSignalHintDe: wear == RepWearLocation.bicep
          ? 'Am Oberarm kaum Bewegung bei dieser Beinmaschine — manuell zählen empfohlen.'
          : 'Am Handgelenk kaum Bewegung bei dieser Beinmaschine — manuell zählen empfohlen.',
      lowSignalHintEn: wear == RepWearLocation.bicep
          ? 'Upper arm barely moves on this leg machine — manual counting recommended.'
          : 'Wrist barely moves on this leg machine — manual counting recommended.',
    );
  }

  // 2. Liegestütze & Dips: am Oberarm großes Schwenksignal (strongMove), am
  // Handgelenk nur Unterarm-Kippung (tiltOnly).
  if (_matchesAny(text, _kPushupDipTokens)) {
    if (wear == RepWearLocation.bicep) {
      return const MotionProfile(
        kind: MotionProfileKind.strongMove,
        wearLocation: RepWearLocation.bicep,
        wDyn: 0.45,
        wTilt: 1.25,
        wVert: 0.35,
        wGyro: 0.85,
        minProminence: 0.24,
        minEnergy: 0.06,
      );
    }
    return const MotionProfile(
      kind: MotionProfileKind.tiltOnly,
      wearLocation: RepWearLocation.wrist,
      wDyn: 0.35,
      wTilt: 1.55,
      wVert: 0.25,
      wGyro: 0.95,
      minProminence: 0.12,
      minEnergy: 0.025,
    );
  }

  // 3. Isolierte Unterarm-/Oberarm-fixierte Übungen (Curls, Kabel-Trizeps):
  // am Handgelenk stark, am Oberarm bei sauberer Ausführung fast still.
  if (_matchesAny(text, _kArmIsolationTokens)) {
    if (wear == RepWearLocation.bicep) {
      return const MotionProfile(
        kind: MotionProfileKind.lowSignal,
        wearLocation: RepWearLocation.bicep,
        wDyn: 0.45,
        wTilt: 1.20,
        wVert: 0.20,
        wGyro: 0.80,
        minProminence: 0.15,
        minEnergy: 0.045,
        lowSignalHintDe:
            'Am Oberarm kaum Bewegung bei isolierten Armübungen — manuell zählen oder Band ans Handgelenk.',
        lowSignalHintEn:
            'Upper arm barely moves during arm isolations — count manually or wear band on wrist.',
      );
    }
    return const MotionProfile(
      kind: MotionProfileKind.strongMove,
      wearLocation: RepWearLocation.wrist,
      wDyn: 0.55,
      wTilt: 1.15,
      wVert: 0.25,
      wGyro: 0.95,
      minProminence: 0.28,
      minEnergy: 0.07,
    );
  }

  // 4. Stehende Bein-/Rumpf-Grundübungen (Kniebeugen, Kreuzheben, Ausfallschritte).
  if (_matchesAny(text, _kBodyVerticalTokens)) {
    return MotionProfile(
      kind: MotionProfileKind.bodyVertical,
      wearLocation: wear,
      wDyn: 0.55,
      wTilt: 0.40,
      wVert: wear == RepWearLocation.bicep ? 1.35 : 1.15,
      wGyro: 0.35,
      minProminence: wear == RepWearLocation.bicep ? 0.18 : 0.22,
      minEnergy: 0.05,
    );
  }

  // 5. Standard: freie Oberkörper-Übungen (Bankdrücken, Schulterdrücken, Rudern,
  // Klimmzüge, Seitheben, Butterfly).
  if (wear == RepWearLocation.bicep) {
    return const MotionProfile(
      kind: MotionProfileKind.strongMove,
      wearLocation: RepWearLocation.bicep,
      wDyn: 0.55,
      wTilt: 1.15,
      wVert: 0.35,
      wGyro: 0.90,
      minProminence: 0.22,
      minEnergy: 0.055,
    );
  }
  return const MotionProfile(
    kind: MotionProfileKind.strongMove,
    wearLocation: RepWearLocation.wrist,
    wDyn: 0.70,
    wTilt: 1.00,
    wVert: 0.35,
    wGyro: 0.90,
    minProminence: 0.26,
    minEnergy: 0.065,
  );
}
