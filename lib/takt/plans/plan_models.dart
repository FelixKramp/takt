// TAKT (Feature 18): Datenmodell für gespeicherte Gym-Trainingspläne und
// Übungs-Mapping gegen den Takt-Kraftkatalog (inkl. Feature-17-Rep-Profile).

import 'dart:convert';

import '../../ui2/activity/catalogue.dart' show ExerciseDef, coreExerciseCount, exerciseByKey, exerciseLibrary;

enum PlanGoal {
  hypertrophy('Muskelaufbau'),
  strength('Maximalkraft'),
  handballAthletics('Handball-Athletik'),
  allround('Allround & Fitness');

  const PlanGoal(this.label);
  final String label;
}

enum PlanEquipment {
  gym('Komplettes Gym'),
  dumbbells('Kurzhanteln & Bank'),
  bodyweight('Eigengewicht / Zuhause');

  const PlanEquipment(this.label);
  final String label;
}

/// Eine geplante Übung innerhalb eines [TaktWorkoutPlan].
class PlanExercise {
  const PlanExercise({
    required this.exerciseKey,
    required this.label,
    this.targetSets = 3,
    this.repMin = 8,
    this.repMax = 10,
    this.restSec = 90,
    this.targetKg,
    this.note,
  });

  /// Bekannter Katalog-Key (z. B. `bench_press`) oder sauberer Freitext-Name,
  /// falls die Übung nicht im Katalog steht.
  final String exerciseKey;

  /// Anzeigename (z. B. `Schrägbank KH` oder lokalisierter Katalogname).
  final String label;

  final int targetSets;
  final int repMin;
  final int repMax;
  final int restSec;
  final double? targetKg;
  final String? note;

  bool get isCatalogExercise => exerciseByKey(exerciseKey) != null;

  String get repRangeLabel => repMin == repMax ? '$repMin' : '$repMin–$repMax';

  String get targetSummary => '$targetSets×$repRangeLabel';

  PlanExercise copyWith({
    String? exerciseKey,
    String? label,
    int? targetSets,
    int? repMin,
    int? repMax,
    int? restSec,
    double? targetKg,
    bool clearTargetKg = false,
    String? note,
    bool clearNote = false,
  }) =>
      PlanExercise(
        exerciseKey: exerciseKey ?? this.exerciseKey,
        label: label ?? this.label,
        targetSets: targetSets ?? this.targetSets,
        repMin: repMin ?? this.repMin,
        repMax: repMax ?? this.repMax,
        restSec: restSec ?? this.restSec,
        targetKg: clearTargetKg ? null : (targetKg ?? this.targetKg),
        note: clearNote ? null : (note ?? this.note),
      );

  Map<String, Object?> toJson() => {
        'exercise_key': exerciseKey,
        'label': label,
        'sets': targetSets,
        'rep_min': repMin,
        'rep_max': repMax,
        'rest_sec': restSec,
        if (targetKg != null) 'target_kg': targetKg,
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };

  static PlanExercise fromJson(Map<String, dynamic> map) {
    final rawLabel = (map['label'] ?? map['name'] ?? map['exercise_key'] ?? '')
        .toString()
        .trim();
    final rawKey = (map['exercise_key'] ?? map['key'])?.toString().trim();
    final resolvedKey = resolveExerciseKey(rawKey, rawLabel);
    final def = exerciseByKey(resolvedKey);
    final label = rawLabel.isNotEmpty
        ? rawLabel
        : (def?.labelFor('de') ?? resolvedKey);

    final sets = _clampInt(map['sets'] ?? map['target_sets'], 3, 1, 20);
    final repRange = parseRepRange(
      map['reps'] ?? map['rep_range'],
      minFallback: map['rep_min'],
      maxFallback: map['rep_max'],
    );
    final rest = _clampInt(map['rest_sec'] ?? map['rest'], 90, 15, 600);
    final rawKg = map['target_kg'] ?? map['weight_kg'] ?? map['kg'];
    final kg = _parsePositiveDouble(rawKg);
    final rawNote = (map['note'] ?? map['notes'])?.toString().trim();

    return PlanExercise(
      exerciseKey: resolvedKey,
      label: label,
      targetSets: sets,
      repMin: repRange.min,
      repMax: repRange.max,
      restSec: rest,
      targetKg: kg,
      note: rawNote != null && rawNote.isNotEmpty ? rawNote : null,
    );
  }
}

/// Ein gespeicherter Gym-/Krafttrainingsplan (z. B. `Oberkörper A`, `Push`).
class TaktWorkoutPlan {
  const TaktWorkoutPlan({
    required this.id,
    required this.name,
    required this.exercises,
    this.goal,
    this.source = 'manual',
    this.notes,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? goal;
  final String source; // 'manual' | 'claude'
  final String? notes;
  final List<PlanExercise> exercises;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;

  int get totalSets => exercises.fold(0, (s, e) => s + e.targetSets);

  /// Sucht die Plan-Vorgabe zu einem `exerciseKey`.
  PlanExercise? exerciseForKey(String key) {
    for (final e in exercises) {
      if (e.exerciseKey == key) return e;
    }
    return null;
  }

  TaktWorkoutPlan copyWith({
    String? id,
    String? name,
    String? goal,
    bool clearGoal = false,
    String? source,
    String? notes,
    bool clearNotes = false,
    List<PlanExercise>? exercises,
    int? sortOrder,
    int? createdAt,
    int? updatedAt,
  }) =>
      TaktWorkoutPlan(
        id: id ?? this.id,
        name: name ?? this.name,
        goal: clearGoal ? null : (goal ?? this.goal),
        source: source ?? this.source,
        notes: clearNotes ? null : (notes ?? this.notes),
        exercises: exercises ?? this.exercises,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toDbRow() => {
        'id': id,
        'name': name,
        'goal': goal,
        'source': source,
        'notes': notes,
        'exercises_json': jsonEncode([for (final e in exercises) e.toJson()]),
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  static TaktWorkoutPlan? fromDbRow(Map<String, Object?> row) {
    final id = row['id']?.toString();
    final name = row['name']?.toString().trim();
    final rawEx = row['exercises_json']?.toString();
    if (id == null || id.isEmpty || name == null || name.isEmpty || rawEx == null) {
      return null;
    }
    try {
      final decoded = jsonDecode(rawEx);
      if (decoded is! List) return null;
      final exercises = <PlanExercise>[
        for (final item in decoded)
          if (item is Map)
            PlanExercise.fromJson(item.cast<String, dynamic>()),
      ];
      final now = DateTime.now().millisecondsSinceEpoch;
      return TaktWorkoutPlan(
        id: id,
        name: name,
        goal: row['goal']?.toString(),
        source: row['source']?.toString() ?? 'manual',
        notes: row['notes']?.toString(),
        exercises: exercises,
        sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
        createdAt: (row['created_at'] as num?)?.toInt() ?? now,
        updatedAt: (row['updated_at'] as num?)?.toInt() ?? now,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Normalisierte Synonyme häufiger deutscher/englischer Gym-Übungen auf
/// garantiert existierende Kern-Keys aus `exerciseLibrary`.
const Map<String, String> kPlanExerciseSynonyms = {
  'bankdruecken': 'bench_press',
  'bankdrucken': 'bench_press',
  'flachbank': 'bench_press',
  'flachbankdruecken': 'bench_press',
  'bench': 'bench_press',
  'benchpress': 'bench_press',
  'schraegbank': 'incline_db_press',
  'schraegbankdruecken': 'incline_db_press',
  'schraegbankkh': 'incline_db_press',
  'inclinebench': 'incline_db_press',
  'inclinedbpress': 'incline_db_press',
  'kabelziehen': 'cable_fly',
  'cablefly': 'cable_fly',
  'liegestuetz': 'push_up',
  'liegestuetze': 'push_up',
  'liegestuetzen': 'push_up',
  'pushup': 'push_up',
  'pushups': 'push_up',
  'klimmzug': 'pull_up',
  'klimmzuege': 'pull_up',
  'pullup': 'pull_up',
  'pullups': 'pull_up',
  'latzug': 'lat_pulldown',
  'latziehen': 'lat_pulldown',
  'latpulldown': 'lat_pulldown',
  'langhantelrudern': 'barbell_row',
  'barbellrow': 'barbell_row',
  'schulterdruecken': 'overhead_press',
  'ueberkopfdruecken': 'overhead_press',
  'militarypress': 'overhead_press',
  'ohp': 'overhead_press',
  'langhantelcurls': 'barbell_curl',
  'langhantelcurl': 'barbell_curl',
  'bizepscurl': 'barbell_curl',
  'bizepscurls': 'barbell_curl',
  'trizepsdruecken': 'triceps_pushdown',
  'trizepspushdown': 'triceps_pushdown',
  'tricepspushdown': 'triceps_pushdown',
  'ueberkopftrizeps': 'overhead_extension',
  'kniebeuge': 'back_squat',
  'kniebeugen': 'back_squat',
  'squat': 'back_squat',
  'squats': 'back_squat',
  'backsquat': 'back_squat',
  'frontkniebeuge': 'front_squat',
  'frontkniebeugen': 'front_squat',
  'frontsquat': 'front_squat',
  'kreuzheben': 'deadlift',
  'deadlifts': 'deadlift',
  'rumaenischeskreuzheben': 'romanian_deadlift',
  'rdl': 'romanian_deadlift',
  'hipthrust': 'hip_thrust',
  'hipthrusts': 'hip_thrust',
  'beinpresse': 'leg_press',
  'legpress': 'leg_press',
  'plank': 'plank',
  'unterarmstuetz': 'plank',
  'beinheben': 'hanging_leg_raise',
  'haengendesbeinheben': 'hanging_leg_raise',
};

Map<String, String>? _normalizedLibraryIndex;

Map<String, String> _libraryIndex() {
  return _normalizedLibraryIndex ??= () {
    final map = <String, String>{};
    // Rückwärts einfügen, damit die 19 handgepflegten Kern-Übungen Vorrang
    // vor wger-Einträgen gleichen Namens behalten.
    for (var i = exerciseLibrary.length - 1; i >= 0; i--) {
      final ExerciseDef e = exerciseLibrary[i];
      map[_norm(e.key)] = e.key;
      map[_norm(e.label)] = e.key;
      for (final loc in e.localizedLabels.values) {
        map[_norm(loc)] = e.key;
      }
      for (final alias in e.aliases) {
        map[_norm(alias)] = e.key;
      }
    }
    return map;
  }();
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Löst einen rohen Key oder Übungsnamen auf einen gültigen Katalog-Key auf.
/// Prüft zuerst direkte Katalog-Treffer (inkl. lokalisierter Namen & Aliases),
/// danach Synonyme. Unbekannte Übungen behalten ihren lesbaren Namen als Key.
String resolveExerciseKey(String? rawKey, String label) {
  final idx = _libraryIndex();
  if (rawKey != null && rawKey.trim().isNotEmpty) {
    final direct = rawKey.trim();
    if (exerciseByKey(direct) != null) return direct;
    final normKey = _norm(direct);
    final fromLib = idx[normKey];
    if (fromLib != null) return fromLib;
    final fromSyn = kPlanExerciseSynonyms[normKey];
    if (fromSyn != null && exerciseByKey(fromSyn) != null) return fromSyn;
  }
  final cleanLabel = label.trim();
  if (cleanLabel.isNotEmpty) {
    final normLabel = _norm(cleanLabel);
    final fromLib = idx[normLabel];
    if (fromLib != null) return fromLib;
    final fromSyn = kPlanExerciseSynonyms[normLabel];
    if (fromSyn != null && exerciseByKey(fromSyn) != null) return fromSyn;
    return cleanLabel;
  }
  return (rawKey != null && rawKey.trim().isNotEmpty) ? rawKey.trim() : 'Übung';
}

double? _parsePositiveDouble(Object? raw) {
  if (raw is num) return raw > 0 ? raw.toDouble() : null;
  if (raw is String) {
    final v = double.tryParse(raw.trim().replaceAll(',', '.'));
    return (v != null && v > 0) ? v : null;
  }
  return null;
}

/// Kompakter Katalog-Auszug (Kern-Übungen) für den Claude-Prompt.
List<String> coreExercisePromptCatalog() {
  final core = exerciseLibrary.take(coreExerciseCount);
  return [
    for (final e in core) '${e.key} (${e.labelFor('de')})',
  ];
}

({int min, int max}) parseRepRange(
  Object? raw, {
  Object? minFallback,
  Object? maxFallback,
}) {
  if (raw is int) {
    final v = raw.clamp(1, 200);
    return (min: v, max: v);
  }
  if (raw is num) {
    final v = raw.round().clamp(1, 200);
    return (min: v, max: v);
  }
  if (raw is String && raw.trim().isNotEmpty) {
    final matches = RegExp(r'\d+').allMatches(raw).toList();
    if (matches.length >= 2) {
      final a = int.parse(matches[0].group(0)!).clamp(1, 200);
      final b = int.parse(matches[1].group(0)!).clamp(1, 200);
      return a <= b ? (min: a, max: b) : (min: b, max: a);
    }
    if (matches.length == 1) {
      final v = int.parse(matches[0].group(0)!).clamp(1, 200);
      return (min: v, max: v);
    }
  }
  final lo = _clampInt(minFallback, 8, 1, 200);
  final hi = _clampInt(maxFallback, lo, lo, 200);
  return (min: lo, max: hi);
}

int _clampInt(Object? raw, int fallback, int min, int max) {
  if (raw is int) return raw.clamp(min, max);
  if (raw is num) return raw.round().clamp(min, max);
  if (raw is String) {
    final parsed = int.tryParse(raw.trim());
    if (parsed != null) return parsed.clamp(min, max);
  }
  return fallback;
}
