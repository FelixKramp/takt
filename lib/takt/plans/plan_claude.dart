// TAKT (Feature 18): Prompts für Claude (Diktat-Import & neuer Trainingsplan)
// sowie Teilen an die Claude-App (gleiches Muster wie Feature 16, ohne API-Key).

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../claude/claude_share.dart' show kClaudePackage;
import 'plan_models.dart';

class PlanGeneratorSpec {
  const PlanGeneratorSpec({
    required this.goal,
    required this.daysPerWeek,
    required this.durationMin,
    required this.equipment,
    this.extraNotes = '',
  });

  final PlanGoal goal;
  final int daysPerWeek;
  final int durationMin;
  final PlanEquipment equipment;
  final String extraNotes;
}

String _schemaBlock() {
  final catalog = coreExercisePromptCatalog().join(', ');
  return '''
Antworte AUSSCHLIESSLICH mit einem gültigen JSON-Block (kein Fließtext davor oder danach) in genau diesem Schema:
```json
{
  "plans": [
    {
      "name": "z. B. Oberkörper A",
      "goal": "kurzes Ziel",
      "notes": "optionaler Hinweis",
      "exercises": [
        {
          "exercise_key": "Katalog-Key oder sauberer deutscher Name",
          "label": "Deutscher Anzeigename",
          "sets": 3,
          "rep_min": 8,
          "rep_max": 10,
          "rest_sec": 90,
          "target_kg": null,
          "note": "optionaler Technik-Hinweis"
        }
      ]
    }
  ]
}
```
Bevorzuge für `exercise_key` wann immer passend genau diese Takt-Katalog-Keys (damit der automatische Wiederholungszähler das passende Bewegungsprofil nutzt):
$catalog
Wenn eine Übung nicht in der Liste steht, setze als `exercise_key` einfach den sauberen deutschen Namen.
''';
}

/// Prompt zum Umwandeln eines frei diktierten oder kopierten Trainingsplans.
String buildDictatedPlanPrompt(String rawPlanText) {
  final clean = rawPlanText.trim();
  return '''
Wandle meinen folgenden (eventuell diktierten oder stichwortartigen) Krafttrainingsplan sauber in das Takt-JSON-Format um.
Wenn der Text mehrere Trainingstage enthält (z. B. Push / Pull / Beine oder Tag A / Tag B), lege für jeden Tag einen eigenen Eintrag in `"plans"` an.
Korrigiere offensichtliche Diktierfehler bei Übungsnamen sinnvoll, erfinde aber keine zusätzlichen Übungen dazu.

Mein Text:
"""
$clean
"""

${_schemaBlock()}''';
}

/// Prompt zum Erstellen eines neuen, maßgeschneiderten Krafttrainingsplans.
String buildNewPlanPrompt(PlanGeneratorSpec spec) {
  final extra = spec.extraNotes.trim();
  return '''
Erstelle mir einen praxisnahen, ausgewogenen Krafttrainingsplan auf Deutsch mit folgenden Vorgaben:
- Ziel: ${spec.goal.label}
- Trainingstage pro Woche: ${spec.daysPerWeek}
- Dauer pro Einheit: ca. ${spec.durationMin} Minuten
- Equipment: ${spec.equipment.label}
${extra.isNotEmpty ? '- Zusätzliche Vorgaben / Fokus / Einschränkungen: $extra\n' : ''}
Lege pro Trainingstag (z. B. Oberkörper A / Unterkörper / Ganzkörper) einen eigenen Eintrag in `"plans"` an (insgesamt ${spec.daysPerWeek} Pläne, oder weniger bei klarem A/B-Split).
Wähle realistische Satzzahlen, Wiederholungsbereiche und Pausenzeiten (in Sekunden), die wirklich in ${spec.durationMin} Minuten schaffbar sind.

${_schemaBlock()}''';
}

enum PlanShareTarget { claudeApp, shareSheet }

/// Gibt den fertigen Plan-Prompt direkt an die installierte Claude-App (Android)
/// oder fällt sauber auf das System-Teilen-Sheet zurück.
Future<PlanShareTarget> sendPlanPromptToClaudeApp(
  BuildContext context,
  String prompt,
) async {
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  if (defaultTargetPlatform == TargetPlatform.android) {
    final intent = AndroidIntent(
      action: 'android.intent.action.SEND',
      type: 'text/plain',
      package: kClaudePackage,
      arguments: {'android.intent.extra.TEXT': prompt},
    );
    if (await intent.canResolveActivity() == true) {
      await intent.launch();
      return PlanShareTarget.claudeApp;
    }
  }
  await Share.share(prompt, sharePositionOrigin: origin);
  return PlanShareTarget.shareSheet;
}
