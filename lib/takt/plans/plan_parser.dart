// TAKT (Feature 18): Fehlertoleranter JSON-Parser für Claude-Antworten und
// Zwischenablage-Importe. Akzeptiert Einzel-Plan, `{ "plans": [...] }` oder
// Top-Level-Arrays, auch wenn Markdown-Fences oder Begleittext drumherum stehen.

import 'dart:convert';

import 'plan_models.dart';

class ParsedPlansResult {
  const ParsedPlansResult({
    this.plans = const [],
    this.warnings = const [],
    this.error,
  });

  final List<TaktWorkoutPlan> plans;
  final List<String> warnings;
  final String? error;

  bool get ok => error == null && plans.isNotEmpty;
}

ParsedPlansResult parseWorkoutPlansFromText(
  String raw, {
  String source = 'claude',
  int? nowMs,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return const ParsedPlansResult(
      error: 'Kein Text vorhanden. Kopiere zuerst Claudes JSON-Antwort.',
    );
  }

  final rawPlanList = _extractPlanMaps(trimmed);
  if (rawPlanList == null) {
    return const ParsedPlansResult(
      error: 'Kein gültiger JSON-Block gefunden. Bitte die komplette Antwort mit den { … }-Klammern kopieren.',
    );
  }
  if (rawPlanList.isEmpty) {
    return const ParsedPlansResult(
      error: 'Im JSON wurden keine Trainingspläne mit einer Übungsliste ("exercises") gefunden.',
    );
  }

  final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final plans = <TaktWorkoutPlan>[];
  final warnings = <String>[];

  for (var i = 0; i < rawPlanList.length; i++) {
    final p = rawPlanList[i];
    final name = (p['name'] ?? p['title'] ?? 'Trainingsplan ${i + 1}')
        .toString()
        .trim();
    final rawExercises = p['exercises'];
    if (rawExercises is! List || rawExercises.isEmpty) {
      warnings.add('„$name“ hatte keine Übungen und wurde übersprungen.');
      continue;
    }
    final exercises = <PlanExercise>[];
    final seenKeys = <String>{};
    for (final item in rawExercises) {
      PlanExercise? ex;
      if (item is Map) {
        ex = PlanExercise.fromJson(item.cast<String, dynamic>());
      } else if (item is String && item.trim().isNotEmpty) {
        final label = item.trim();
        ex = PlanExercise(
          exerciseKey: resolveExerciseKey(null, label),
          label: label,
        );
      }
      if (ex == null) continue;
      if (!seenKeys.add(ex.exerciseKey)) {
        // Doppelte Keys im selben Plan sauber abfangen (verhindert Kollision
        // in der Live-Leiste und bei Satz-Zählung).
        warnings.add('„${ex.label}“ war doppelt in „$name“ und wurde einmal übernommen.');
        continue;
      }
      exercises.add(ex);
    }
    if (exercises.isEmpty) {
      warnings.add('„$name“ enthielt keine lesbaren Übungen.');
      continue;
    }
    final goal = p['goal']?.toString().trim();
    final notes = (p['notes'] ?? p['note'])?.toString().trim();
    plans.add(TaktWorkoutPlan(
      id: 'plan_${ts}_$i',
      name: name.isEmpty ? 'Trainingsplan ${i + 1}' : name,
      goal: goal != null && goal.isNotEmpty ? goal : null,
      source: source,
      notes: notes != null && notes.isNotEmpty ? notes : null,
      exercises: exercises,
      sortOrder: i,
      createdAt: ts,
      updatedAt: ts,
    ));
  }

  if (plans.isEmpty) {
    return ParsedPlansResult(
      warnings: warnings,
      error: 'Kein einziger Plan enthielt gültige Übungen.',
    );
  }

  return ParsedPlansResult(plans: plans, warnings: warnings);
}

List<Map<String, dynamic>>? _decodePlanContainer(String candidate) {
  Object? decoded;
  try {
    decoded = jsonDecode(candidate);
  } catch (_) {
    return null;
  }
  final out = <Map<String, dynamic>>[];
  if (decoded is Map) {
    final map = decoded.cast<String, dynamic>();
    if (map['plans'] is List) {
      for (final item in map['plans'] as List) {
        if (item is Map) out.add(item.cast<String, dynamic>());
      }
      return out;
    }
    if (map['workouts'] is List) {
      for (final item in map['workouts'] as List) {
        if (item is Map) out.add(item.cast<String, dynamic>());
      }
      return out;
    }
    if (map['exercises'] is List) {
      out.add(map);
      return out;
    }
    return const [];
  }
  if (decoded is List) {
    for (final item in decoded) {
      if (item is Map && item['exercises'] is List) {
        out.add(item.cast<String, dynamic>());
      }
    }
    return out;
  }
  return null;
}

/// Durchsucht Markdown-Fences und alle balancierten `{…}`/`[…]`-Blöcke und
/// liefert den ersten, der sich als gültiger Plan-Container decodieren lässt.
List<Map<String, dynamic>>? _extractPlanMaps(String text) {
  List<Map<String, dynamic>>? emptyValidJson;

  // 1. Explizite ```json ... ``` oder ``` ... ``` Codeblöcke zuerst.
  final fenceMatches =
      RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false)
          .allMatches(text);
  for (final m in fenceMatches) {
    final body = m.group(1)?.trim();
    if (body == null || body.isEmpty) continue;
    final res = _decodePlanContainer(body);
    if (res != null) {
      if (res.isNotEmpty) return res;
      emptyValidJson ??= res;
    }
  }

  // 2. Direkter Volltext-Versuch.
  final direct = _decodePlanContainer(text);
  if (direct != null) {
    if (direct.isNotEmpty) return direct;
    emptyValidJson ??= direct;
  }

  // 3. Alle Top-Level balancierten `{...}` und `[...]` Kandidaten scannen,
  // damit z. B. "[3 Tage/Woche]" im Begleittext vor dem JSON nicht stört.
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (ch != '{' && ch != '[') {
      i++;
      continue;
    }
    final closeChar = ch == '{' ? '}' : ']';
    final end = _findMatchingBracket(text, i, ch, closeChar);
    if (end == null) {
      i++;
      continue;
    }
    final candidate = text.substring(i, end + 1);
    final res = _decodePlanContainer(candidate);
    if (res != null) {
      if (res.isNotEmpty) return res;
      emptyValidJson ??= res;
      i = end + 1;
    } else {
      i++;
    }
  }
  return emptyValidJson;
}

int? _findMatchingBracket(String text, int start, String openChar, String closeChar) {
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < text.length; i++) {
    final ch = text[i];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (ch == '\\' && inString) {
      escaped = true;
      continue;
    }
    if (ch == '"') {
      inString = !inString;
      continue;
    }
    if (inString) continue;
    if (ch == openChar) {
      depth++;
    } else if (ch == closeChar) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return null;
}
