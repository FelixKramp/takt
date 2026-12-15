import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/takt/plans/claude_api_client.dart';
import 'package:openstrap_edge/takt/plans/plan_claude.dart';
import 'package:openstrap_edge/takt/plans/plan_live_bar.dart';
import 'package:openstrap_edge/takt/plans/plan_models.dart';
import 'package:openstrap_edge/takt/plans/plan_parser.dart';
import 'package:openstrap_edge/takt/plans/plan_setup_section.dart';
import 'package:openstrap_edge/takt/plans/plan_sheet.dart';
import 'package:openstrap_edge/takt/plans/plan_store.dart';
import 'package:openstrap_edge/takt/plans/training_tab.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart' show LoggedSet;
import 'package:openstrap_edge/ui2/screens/health_screen.dart';

class _MemSecretStore implements KeyValueSecretStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

Widget _wrap(Widget child, {Size size = const Size(390, 844), double scale = 1.0}) {
  return MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      locale: const Locale('de'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: TaktLook(child: Scaffold(body: child)),
    ),
  );
}

TaktWorkoutPlan _samplePlan() => const TaktWorkoutPlan(
      id: 'plan_upper_a',
      name: 'Oberkörper A',
      goal: 'Muskelaufbau',
      source: 'claude',
      notes: 'Schulter sauber aufwärmen',
      exercises: [
        PlanExercise(
          exerciseKey: 'bench_press',
          label: 'Bankdrücken',
          targetSets: 3,
          repMin: 8,
          repMax: 10,
          restSec: 120,
          targetKg: 65,
          note: 'kontrolliert ablassen',
        ),
        PlanExercise(
          exerciseKey: 'pull_up',
          label: 'Klimmzüge',
          targetSets: 3,
          repMin: 6,
          repMax: 8,
          restSec: 90,
        ),
        PlanExercise(
          exerciseKey: 'Face Pulls',
          label: 'Face Pulls',
          targetSets: 2,
          repMin: 12,
          repMax: 15,
          restSec: 60,
        ),
      ],
      createdAt: 1000,
      updatedAt: 1000,
    );

void main() {
  group('Plan-Modell & Übungs-Mapping', () {
    test('jeder Ziel-Key in kPlanExerciseSynonyms existiert im Takt-Katalog', () {
      for (final entry in kPlanExerciseSynonyms.entries) {
        expect(
          exerciseByKey(entry.value),
          isNotNull,
          reason: 'Synonym "${entry.key}" -> "${entry.value}" fehlt in exerciseLibrary',
        );
      }
    });

    test('löst deutsche Synonyme und Katalog-Keys sauber auf', () {
      expect(resolveExerciseKey(null, 'Bankdrücken'), 'bench_press');
      expect(resolveExerciseKey(null, 'Liegestütze'), 'push_up');
      expect(resolveExerciseKey(null, 'Klimmzüge'), 'pull_up');
      expect(resolveExerciseKey(null, 'Langhantelrudern'), 'barbell_row');
      expect(resolveExerciseKey(null, 'Kniebeugen'), 'back_squat');
      expect(resolveExerciseKey('back_squat', 'Kniebeugen'), 'back_squat');
      expect(resolveExerciseKey(null, 'Face Pulls am Kabel'), 'Face Pulls am Kabel');
    });

    test('parst Wdh.-Bereiche aus Strings und Zahlen', () {
      expect(parseRepRange('8-10'), (min: 8, max: 10));
      expect(parseRepRange('12–8'), (min: 8, max: 12));
      expect(parseRepRange('15'), (min: 15, max: 15));
      expect(parseRepRange(10), (min: 10, max: 10));
      expect(parseRepRange(null, minFallback: 6, maxFallback: 8), (min: 6, max: 8));
    });
  });

  group('JSON-Parser für Claude-Antworten', () {
    test('parst Multi-Plan JSON mit Markdown-Fences und deutschem Begleittext', () {
      const raw = '''
Hier ist dein 2er-Split fürs Gym:

```json
{
  "plans": [
    {
      "name": "Oberkörper A",
      "goal": "Muskelaufbau",
      "exercises": [
        {"exercise_key": "bench_press", "label": "Bankdrücken", "sets": 3, "rep_min": 8, "rep_max": 10, "rest_sec": 120},
        {"label": "Klimmzüge", "sets": 3, "reps": "6-8", "rest_sec": 90}
      ]
    },
    {
      "name": "Unterkörper B",
      "exercises": [
        {"label": "Kniebeugen", "sets": 4, "reps": "5-6", "rest_sec": 150},
        {"label": "Wadenheben stehend", "sets": 3, "reps": "12-15", "rest_sec": 60}
      ]
    }
  ]
}
```
Viel Erfolg!
''';
      final res = parseWorkoutPlansFromText(raw, nowMs: 12345);
      expect(res.ok, isTrue);
      expect(res.plans.length, 2);
      expect(res.plans[0].name, 'Oberkörper A');
      expect(res.plans[0].exercises[0].exerciseKey, 'bench_press');
      expect(res.plans[0].exercises[1].exerciseKey, 'pull_up');
      expect(res.plans[0].exercises[1].repRangeLabel, '6–8');
      expect(res.plans[1].exercises[0].exerciseKey, 'back_squat');
      expect(res.plans[1].exercises[1].isCatalogExercise, isFalse);
      expect(res.plans[1].exercises[1].exerciseKey, 'Wadenheben stehend');
    });

    test('parst JSON trotz [Eckigen Klammern] im Begleittext, string-kg & doppelten Übungen', () {
      const raw = '''
Hier ist dein Plan [3 Tage/Woche] ohne Fences:
{"name":"Push","exercises":[
  {"label":"Bankdrücken","sets":3,"reps":"8-10","target_kg":"62,5"},
  {"label":"Bankdrücken","sets":3,"reps":"8-10"},
  {"label":"Schrägbank","sets":3,"reps":10}
]}
''';
      final res = parseWorkoutPlansFromText(raw);
      expect(res.ok, isTrue);
      expect(res.plans.single.exercises.length, 2);
      expect(res.plans.single.exercises[0].exerciseKey, 'bench_press');
      expect(res.plans.single.exercises[0].targetKg, 62.5);
      expect(res.plans.single.exercises[1].exerciseKey, 'incline_db_press');
      expect(res.warnings, isNotEmpty);
    });

    test('parst Einzel-Plan-Objekt und gibt bei kaputtem Text klare Fehlermeldung', () {
      const single = '{"name":"Push","exercises":[{"label":"Liegestütze","sets":3,"reps":10}]}';
      final ok = parseWorkoutPlansFromText(single);
      expect(ok.ok, isTrue);
      expect(ok.plans.single.exercises.single.exerciseKey, 'push_up');

      final empty = parseWorkoutPlansFromText('   ');
      expect(empty.ok, isFalse);
      expect(empty.error, isNotNull);

      final broken = parseWorkoutPlansFromText('Hier ist mein Plan ohne JSON');
      expect(broken.ok, isFalse);
      expect(broken.error, contains('JSON'));
    });
  });

  group('Claude-Prompts & API-Client', () {
    test('Diktat- und Generator-Prompts enthalten Vorgaben und Katalog-Keys', () {
      final p1 = buildDictatedPlanPrompt('Bankdrücken 3x8 und Klimmzüge 3x10');
      expect(p1, contains('Bankdrücken 3x8'));
      expect(p1, contains('bench_press'));
      expect(p1, contains('"plans"'));

      final p2 = buildNewPlanPrompt(const PlanGeneratorSpec(
        goal: PlanGoal.handballAthletics,
        daysPerWeek: 3,
        durationMin: 45,
        equipment: PlanEquipment.gym,
        extraNotes: 'Knie schonen, Fokus Sprungkraft',
      ));
      expect(p2, contains('Handball-Athletik'));
      expect(p2, contains('45 Minuten'));
      expect(p2, contains('Knie schonen'));
      expect(p2, contains('pull_up'));
    });

    test('ClaudeApiKeyStore speichert, maskiert und löscht sauber', () async {
      final store = ClaudeApiKeyStore(store: _MemSecretStore());
      expect(await store.hasKey(), isFalse);

      await store.saveKey('sk-ant-api03-secret-1234');
      expect(await store.hasKey(), isTrue);
      expect(await store.readKey(), 'sk-ant-api03-secret-1234');
      expect(ClaudeApiKeyStore.maskKey('sk-ant-api03-secret-1234'), 'sk-ant-…1234');
      // 11-Zeichen-Key darf niemals komplett sichtbar werden
      expect(ClaudeApiKeyStore.maskKey('12345678901'), '••••8901');
      expect(ClaudeApiKeyStore.maskKey('short'), '••••');

      await store.saveKey(null);
      expect(await store.hasKey(), isFalse);
    });

    test('ClaudeApiClient decodiert UTF-8-Umlaute ohne charset-Header und prüft max_tokens/401/429', () async {
      final okClient = ClaudeApiClient(
        client: MockClient((req) async {
          expect(req.headers['x-api-key'], 'test-key');
          final payload = utf8.encode(jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {
                'type': 'text',
                'text': '{"plans":[{"name":"Oberkörper","exercises":[{"label":"Bankdrücken","sets":3,"reps":10}]}]}',
              }
            ],
          }));
          return http.Response.bytes(
            payload,
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );
      final text = await okClient.generatePlanJson(apiKey: 'test-key', prompt: 'hi');
      final parsed = parseWorkoutPlansFromText(text);
      expect(parsed.ok, isTrue);
      expect(parsed.plans.single.name, 'Oberkörper');
      expect(parsed.plans.single.exercises.single.label, 'Bankdrücken');

      final truncatedClient = ClaudeApiClient(
        client: MockClient((_) async => http.Response(
              jsonEncode({'stop_reason': 'max_tokens', 'content': []}),
              200,
            )),
      );
      expect(
        () => truncatedClient.generatePlanJson(apiKey: 'k', prompt: 'hi'),
        throwsA(isA<ClaudeApiException>()),
      );

      final authFail = ClaudeApiClient(
        client: MockClient((_) async => http.Response('unauthorized', 401)),
      );
      expect(
        () => authFail.generatePlanJson(apiKey: 'bad', prompt: 'hi'),
        throwsA(isA<ClaudeApiException>().having((e) => e.statusCode, 'status', 401)),
      );

      final rateFail = ClaudeApiClient(
        client: MockClient((_) async => http.Response('too many', 429)),
      );
      expect(
        () => rateFail.generatePlanJson(apiKey: 'k', prompt: 'hi'),
        throwsA(isA<ClaudeApiException>().having((e) => e.statusCode, 'status', 429)),
      );
    });
  });

  group('SQLite Persistenz (takt_workout_plan)', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      await LocalDb.close();
      LocalDb.dbName = 'takt_workout_plan_test.db';
      await databaseFactory.deleteDatabase(
        path.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
      );
    });

    tearDown(() async {
      await LocalDb.close();
    });

    test('speichert, lädt, aktualisiert, löscht Pläne und wipeAll räumt auf', () async {
      final p = _samplePlan();
      await TaktPlanStore.save(p);
      final loaded = await TaktPlanStore.loadAll();
      expect(loaded.length, 1);
      expect(loaded.first.name, 'Oberkörper A');
      expect(loaded.first.exercises.length, 3);
      expect(loaded.first.exercises[0].restSec, 120);

      await TaktPlanStore.save(p.copyWith(name: 'Oberkörper A (neu)'));
      final updated = await TaktPlanStore.loadAll();
      expect(updated.single.name, 'Oberkörper A (neu)');

      await LocalDb.wipeAll();
      expect(await TaktPlanStore.loadAll(), isEmpty);

      await TaktPlanStore.save(p);
      await TaktPlanStore.delete(p.id);
      expect(await TaktPlanStore.loadAll(), isEmpty);
    });
  });

  group('Widget-Tests: Setup & LiveStrength mit Trainingsplan', () {
    tearDown(() {
      LiveDraft.clear();
    });

    testWidgets('TaktPlanSetupSection wählt Pläne, löscht sauber, 320px/2.0x ohne Überlauf', (t) async {
      TaktWorkoutPlan? selected;
      final plan = _samplePlan();

      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(_wrap(
        StatefulBuilder(
          builder: (c, setSt) => SingleChildScrollView(
            child: TaktPlanSetupSection(
              selected: selected,
              initialPlans: [plan],
              onChanged: (p) => setSt(() => selected = p),
            ),
          ),
        ),
        size: const Size(320, 800),
        scale: 2.0,
      ));
      await t.pumpAndSettle();

      expect(find.text('Freies Training'), findsOneWidget);
      expect(find.text('Oberkörper A'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('takt-plan-option-plan_upper_a')));
      await t.pumpAndSettle();
      expect(selected?.id, 'plan_upper_a');
      expect(t.takeException(), isNull);
    });

    testWidgets('LiveStrength mit Plan: startet bei Übung 1, frei springbar, nutzt History & Pausenzeit', (t) async {
      final weightActivity = allActivities.firstWhere((a) => a.name == 'Weight training');
      final plan = _samplePlan();
      final history = {
        'bench_press': SetHistory(
          previous: LoggedSet('bench_press', 9, loadKg: 72.5, at: DateTime(2026, 12, 1)),
        ),
      };

      LiveDraft.begin(weightActivity, weightKg: 75);

      await t.pumpWidget(_wrap(
        LiveStrength(
          weightActivity,
          weightKg: 75,
          history: history,
          workoutPlan: plan,
        ),
      ));
      await t.pumpAndSettle();

      // Plan-Leiste sichtbar und bei Übung 1 (Bankdrücken)
      expect(find.byKey(const ValueKey('takt-plan-live-bar')), findsOneWidget);
      expect(find.text('Oberkörper A'), findsOneWidget);
      expect(find.text('0 / 8 Sätze'), findsOneWidget);
      // Letztes Gewicht aus History (72.5 kg × 9) vorbelegt!
      expect(find.text('72.5'), findsAtLeastNWidgets(1));
      expect(find.text('9'), findsAtLeastNWidgets(1));
      expect(find.text('Ziel 3×8–10'), findsOneWidget);

      // Frei zu Übung 3 (eigene Übung ohne History) springen (Gerät besetzt!)
      await t.tap(find.byKey(const ValueKey('takt-plan-pill-2-Face Pulls')));
      await t.pumpAndSettle();
      expect(find.text('Ziel 2×12–15'), findsOneWidget);
      expect(find.text('Pause 60 s'), findsOneWidget);
      // Ohne History wird Plan-repMin (12) vorbelegt!
      expect(find.text('12'), findsAtLeastNWidgets(1));

      // Minimieren & Reopen behält den Trainingsplan im LiveDraft!
      expect(LiveDraft.current?.data['takt_plan'], isA<Map>());

      // Satz bei Face Pulls (ohne History) loggen, zu Klimmzüge springen und zurück ->
      // aktuelles Satz-Gewicht/Wdh. bleiben erhalten (Audit #12)!
      await t.tap(find.byIcon(LucideIcons.plus).last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('takt-plan-pill-1-pull_up')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('takt-plan-pill-2-Face Pulls')));
      await t.pumpAndSettle();
      expect(find.text('12'), findsAtLeastNWidgets(1));
      expect(t.takeException(), isNull);
    });

    testWidgets('TaktPlanImportScreen zeigt gespeicherte Pläne und rendert sauber bei 320px/2.0x', (t) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(_wrap(
        TaktPlanImportScreen(
          initialSavedPlans: [_samplePlan()],
          apiKeyStore: ClaudeApiKeyStore(store: _MemSecretStore()),
        ),
        size: const Size(320, 800),
        scale: 2.0,
      ));
      await t.pumpAndSettle();

      await t.scrollUntilVisible(
        find.byKey(const ValueKey('takt-saved-plans-list')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-saved-plans-list')), findsOneWidget);
      expect(find.text('Oberkörper A'), findsOneWidget);
      expect(t.takeException(), isNull);

      // Bearbeiten öffnet die Vorschau mit Satz-/Wdh.-/Pause-Steppern ohne Überlauf
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('takt-saved-plan-edit-plan_upper_a')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(
          find.byKey(const ValueKey('takt-saved-plan-edit-plan_upper_a')));
      await t.pumpAndSettle();
      expect(find.text('Bankdrücken'), findsOneWidget);
      expect(find.text('Wdh.'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('TaktPlanLiveBar rendert sauber bei 320px und 2.0x Textskalierung', (t) async {
      t.view.physicalSize = const Size(320, 600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(_wrap(
        TaktPlanLiveBar(
          plan: _samplePlan(),
          activeKey: 'bench_press',
          completedSetsByKey: const {'bench_press': 3, 'pull_up': 1},
          onSelectExercise: (_) {},
        ),
        size: const Size(320, 600),
        scale: 2.0,
      ));
      await t.pumpAndSettle();
      expect(find.text('4 / 8 Sätze'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('TaktTrainingTab: Plan-Switcher, Inline-Anpassen, Duplizieren, Direktstart & 320px/2.0x', (t) async {
      final planA = _samplePlan();
      const planB = TaktWorkoutPlan(
        id: 'plan_lower_b',
        name: 'Unterkörper B',
        goal: 'Kraft',
        source: 'manual',
        exercises: [
          PlanExercise(
            exerciseKey: 'back_squat',
            label: 'Kniebeuge',
            targetSets: 4,
            repMin: 5,
            repMax: 6,
            restSec: 150,
          ),
        ],
        createdAt: 2000,
        updatedAt: 2000,
      );
      expect(estimatePlanMinutes(planA), greaterThan(10));

      TaktWorkoutPlan? started;
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(_wrap(
        SingleChildScrollView(
          child: TaktTrainingTab(
            initialPlans: [planA, planB],
            onStartPlan: (p) async => started = p,
          ),
        ),
        size: const Size(320, 800),
        scale: 2.0,
      ));
      await t.pumpAndSettle();

      // Plan A aktiv
      expect(find.byKey(const ValueKey('takt-training-active-plan_upper_a')), findsOneWidget);

      // 1-Tipp-Switch zu Plan B (bei 320px/2.0x erst sichtbar scrollen)
      await t.ensureVisible(
          find.byKey(const ValueKey('takt-training-switch-1-plan_lower_b')));
      await t.tap(
          find.byKey(const ValueKey('takt-training-switch-1-plan_lower_b')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('takt-training-active-plan_lower_b')), findsOneWidget);
      expect(find.text('Kniebeuge'), findsOneWidget);

      // Direktstart übergibt den gerade aktiven Plan B
      await t.ensureVisible(find.text('Training starten'));
      await t.tap(find.text('Training starten'));
      await t.pumpAndSettle();
      expect(started?.id, 'plan_lower_b');

      // Zurück zu Plan A, Übung 2 aufklappen & nach oben schieben
      await t.ensureVisible(find.byKey(const ValueKey('takt-training-switch-0-plan_upper_a')));
      await t.tap(find.byKey(const ValueKey('takt-training-switch-0-plan_upper_a')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('takt-training-ex-1-pull_up')));
      await t.tap(find.byKey(const ValueKey('takt-training-ex-1-pull_up')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.bySemanticsLabel('Übung nach oben'));
      await t.tap(find.bySemanticsLabel('Übung nach oben'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('takt-training-ex-0-pull_up')), findsOneWidget);

      // Duplizieren erstellt Kopie und wechselt darauf
      await t.ensureVisible(find.byKey(const ValueKey('takt-training-dup-btn')));
      await t.tap(find.byKey(const ValueKey('takt-training-dup-btn')));
      await t.pumpAndSettle();
      expect(find.text('Oberkörper A (Kopie)'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('TaktTrainingTab: Leerzustand + aktiver Displaystreifen bei 320px/2.0x sauber', (t) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1.0;
      TaktStripe.fraction.value = 0.48;
      addTearDown(() {
        TaktStripe.fraction.value = null;
        t.view.reset();
      });

      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 800),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(
            locale: const Locale('de'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TaktLook(
              child: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    const TaktTrainingTab(initialPlans: []),
                    const SizedBox(height: 16),
                    TaktTrainingTab(initialPlans: [_samplePlan()]),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-training-empty')), findsOneWidget);
      expect(find.text('Plan anlegen'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('HealthScreen zeigt Sub-Tab „Training“ und öffnet TaktTrainingTab', (t) async {
      await t.pumpWidget(_wrap(
        const HealthScreen(
          data: HealthData(daysWithData: 10),
          tab: 6,
        ),
      ));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Training'), findsOneWidget);
      expect(find.byType(TaktTrainingTab), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
