// TAKT (Feature 18): Screen zum Erstellen, Diktieren, Bearbeiten und
// Importieren von Gym-Trainingsplänen (kostenlos über Claude-App oder optional
// direkt per lokal verschlüsseltem API-Key).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../ui2/activity/catalogue.dart' show exerciseByKey;
import '../../ui2/activity/exercise_picker.dart'
    show ExercisePickMode, showExercisePicker;
import '../../ui2/grammar.dart' show BigButton, Pressable, Surface;
import '../../ui2/theme.dart';
import '../header.dart';
import '../look.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'claude_api_client.dart';
import 'plan_claude.dart';
import 'plan_models.dart';
import 'plan_parser.dart';
import 'plan_store.dart';

class TaktPlanImportScreen extends StatefulWidget {
  const TaktPlanImportScreen({
    super.key,
    this.initialPlan,
    this.apiKeyStore,
    this.apiClient,
    this.initialSavedPlans,
  });

  /// Wenn gesetzt, öffnet direkt die Bearbeitungs-Vorschau für diesen Plan.
  final TaktWorkoutPlan? initialPlan;
  final ClaudeApiKeyStore? apiKeyStore;
  final ClaudeApiClient? apiClient;

  /// Optional für Widget-Tests ohne SQLite.
  final List<TaktWorkoutPlan>? initialSavedPlans;

  @override
  State<TaktPlanImportScreen> createState() => _TaktPlanImportScreenState();
}

class _TaktPlanImportScreenState extends State<TaktPlanImportScreen> {
  // 0 = Diktieren / Einfügen, 1 = Neu mit Claude
  int _mode = 0;

  final _dictateCtrl = TextEditingController();
  final _extraCtrl = TextEditingController();
  final _manualJsonCtrl = TextEditingController();

  PlanGoal _goal = PlanGoal.hypertrophy;
  int _daysPerWeek = 3;
  int _durationMin = 50;
  PlanEquipment _equipment = PlanEquipment.gym;

  bool _hasApiKey = false;
  bool _busy = false;
  bool _saving = false;
  bool _showManualJsonBox = false;
  String? _statusMessage;
  String? _errorMessage;

  List<TaktWorkoutPlan> _savedPlans = const [];
  List<TaktWorkoutPlan>? _previewPlans;
  final List<TextEditingController> _nameCtrls = [];

  ClaudeApiKeyStore get _keyStore => widget.apiKeyStore ?? ClaudeApiKeyStore();
  ClaudeApiClient get _apiClient => widget.apiClient ?? ClaudeApiClient();

  @override
  void initState() {
    super.initState();
    if (widget.initialPlan != null) {
      _setPreview([widget.initialPlan!]);
    }
    if (widget.initialSavedPlans != null) {
      _savedPlans = List<TaktWorkoutPlan>.of(widget.initialSavedPlans!);
    } else if (widget.initialPlan == null) {
      _loadSavedPlans();
    }
    _checkApiKey();
  }

  @override
  void dispose() {
    _dictateCtrl.dispose();
    _extraCtrl.dispose();
    _manualJsonCtrl.dispose();
    for (final c in _nameCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _checkApiKey() async {
    final has = await _keyStore.hasKey();
    if (mounted) setState(() => _hasApiKey = has);
  }

  Future<void> _loadSavedPlans() async {
    try {
      final list = await TaktPlanStore.loadAll();
      if (mounted) setState(() => _savedPlans = list);
    } catch (_) {}
  }

  Future<void> _deleteSavedPlan(TaktWorkoutPlan plan) async {
    if (widget.initialSavedPlans == null) {
      await TaktPlanStore.delete(plan.id);
    }
    if (!mounted) return;
    setState(() {
      _savedPlans = [for (final p in _savedPlans) if (p.id != plan.id) p];
    });
  }

  void _setPreview(List<TaktWorkoutPlan> plans) {
    for (final c in _nameCtrls) {
      c.dispose();
    }
    _nameCtrls
      ..clear()
      ..addAll([for (final p in plans) TextEditingController(text: p.name)]);
    _previewPlans = List<TaktWorkoutPlan>.of(plans);
    _errorMessage = null;
  }

  String? _activePrompt() {
    if (_mode == 0) {
      final raw = _dictateCtrl.text.trim();
      if (raw.isEmpty) {
        setState(
            () => _errorMessage = 'Erst deinen Plan reinsprechen oder einfügen.');
        return null;
      }
      return buildDictatedPlanPrompt(raw);
    }
    return buildNewPlanPrompt(PlanGeneratorSpec(
      goal: _goal,
      daysPerWeek: _daysPerWeek,
      durationMin: _durationMin,
      equipment: _equipment,
      extraNotes: _extraCtrl.text,
    ));
  }

  Future<void> _sendToClaudeApp() async {
    final prompt = _activePrompt();
    if (prompt == null) return;
    setState(() {
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final target = await sendPlanPromptToClaudeApp(context, prompt);
      if (!mounted) return;
      setState(() {
        _statusMessage = target == PlanShareTarget.claudeApp
            ? 'An Claude geschickt — kopiere Claudes JSON-Antwort und tippe unten auf „Zwischenablage einlesen“.'
            : 'Prompt geteilt — kopiere Claudes JSON-Antwort und tippe unten auf „Zwischenablage einlesen“.';
      });
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: prompt));
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Prompt in die Zwischenablage kopiert. Füge ihn in Claude ein und lies danach die Antwort ein.';
      });
    }
  }

  Future<void> _generateDirectWithApi() async {
    if (_busy) return;
    final prompt = _activePrompt();
    if (prompt == null) return;
    final key = await _keyStore.readKey();
    if (!mounted) return;
    if (key == null) {
      setState(() => _errorMessage = 'Kein Claude-API-Key gefunden.');
      return;
    }
    setState(() {
      _busy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final raw = await _apiClient.generatePlanJson(apiKey: key, prompt: prompt);
      if (!mounted) return;
      final parsed = parseWorkoutPlansFromText(raw, source: 'claude');
      if (!parsed.ok) {
        setState(() {
          _errorMessage = parsed.error ?? 'Antwort konnte nicht gelesen werden.';
          _manualJsonCtrl.text = raw;
          _showManualJsonBox = true;
        });
        return;
      }
      setState(() {
        _setPreview(parsed.plans);
        if (parsed.warnings.isNotEmpty) {
          _statusMessage = parsed.warnings.join('\n');
        }
      });
    } on ClaudeApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage =
          'Unerwarteter Fehler bei Claude. Bitte über die Claude-App versuchen.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    _importRawText(data?.text ?? '');
  }

  void _importRawText(String raw) {
    final parsed = parseWorkoutPlansFromText(raw, source: 'claude');
    if (!parsed.ok) {
      setState(() {
        _errorMessage = parsed.error;
        _showManualJsonBox = true;
      });
      return;
    }
    setState(() {
      _setPreview(parsed.plans);
      _statusMessage = parsed.warnings.isEmpty
          ? null
          : parsed.warnings.join('\n');
    });
  }

  void _startManualPlan() {
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _setPreview([
        TaktWorkoutPlan(
          id: 'plan_$now',
          name: 'Mein Gym-Plan',
          source: 'manual',
          exercises: const [],
          createdAt: now,
          updatedAt: now,
        ),
      ]);
    });
  }

  Future<void> _addExerciseToPreview(int planIndex) async {
    final plans = _previewPlans;
    if (plans == null || planIndex < 0 || planIndex >= plans.length) return;
    final existing = {
      for (final e in plans[planIndex].exercises) e.exerciseKey,
    };
    final picked = await showExercisePicker(
      context,
      mode: ExercisePickMode.add,
      selectedKeys: existing,
    );
    if (picked == null || !mounted) return;
    if (existing.contains(picked)) {
      setState(() =>
          _statusMessage = 'Diese Übung ist in dem Plan schon enthalten.');
      return;
    }
    final def = exerciseByKey(picked);
    final lang = Localizations.localeOf(context).languageCode;
    final ex = PlanExercise(
      exerciseKey: picked,
      label: def?.labelFor(lang) ?? picked,
    );
    setState(() {
      final p = plans[planIndex];
      plans[planIndex] = p.copyWith(exercises: [...p.exercises, ex]);
      _statusMessage = null;
    });
  }

  void _updateExercise(int planIndex, int exIndex, PlanExercise updated) {
    final plans = _previewPlans;
    if (plans == null) return;
    final p = plans[planIndex];
    final next = List<PlanExercise>.of(p.exercises);
    next[exIndex] = updated;
    setState(() => plans[planIndex] = p.copyWith(exercises: next));
  }

  void _removeExercise(int planIndex, int exIndex) {
    final plans = _previewPlans;
    if (plans == null) return;
    final p = plans[planIndex];
    final next = List<PlanExercise>.of(p.exercises)..removeAt(exIndex);
    setState(() => plans[planIndex] = p.copyWith(exercises: next));
  }

  Future<void> _savePreview() async {
    if (_saving) return;
    final plans = _previewPlans;
    if (plans == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final toSave = <TaktWorkoutPlan>[];
    for (var i = 0; i < plans.length; i++) {
      final name = _nameCtrls[i].text.trim();
      final ex = plans[i].exercises;
      if (ex.isEmpty) {
        setState(() => _errorMessage =
            '„${name.isEmpty ? plans[i].name : name}“ braucht mindestens eine Übung.');
        return;
      }
      toSave.add(plans[i].copyWith(
        name: name.isEmpty ? 'Trainingsplan ${i + 1}' : name,
        updatedAt: now,
      ));
    }
    setState(() => _saving = true);
    try {
      await TaktPlanStore.saveAll(toSave);
      if (!mounted) return;
      Navigator.of(context).pop<List<TaktWorkoutPlan>>(toSave);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Speichern fehlgeschlagen. Bitte nochmal versuchen.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = Pult.orangeFor(p.dark);
    final inPreview = _previewPlans != null;

    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: TaktHeader(
                  inPreview
                      ? (widget.initialPlan != null
                          ? 'Plan bearbeiten'
                          : 'Plan prüfen')
                      : 'Trainingspläne',
                  back: true,
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x10),
                  children: [
                    if (inPreview)
                      ..._buildPreview(c, p, accent)
                    else
                      ..._buildCreator(c, p, accent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildCreator(BuildContext c, P p, Color accent) => [
        // Modus-Umschalter
        Wrap(
          spacing: S.x2,
          runSpacing: S.x2,
          children: [
            _Chip(
              key: const ValueKey('takt-plan-mode-dictate'),
              label: 'Diktieren / Einfügen',
              selected: _mode == 0,
              accent: accent,
              onTap: () => setState(() {
                _mode = 0;
                _errorMessage = null;
              }),
            ),
            _Chip(
              key: const ValueKey('takt-plan-mode-generate'),
              label: 'Mit Claude erstellen',
              selected: _mode == 1,
              accent: accent,
              onTap: () => setState(() {
                _mode = 1;
                _errorMessage = null;
              }),
            ),
            _Chip(
              key: const ValueKey('takt-plan-mode-manual'),
              label: 'Manuell',
              selected: false,
              accent: accent,
              onTap: _startManualPlan,
            ),
          ],
        ),
        const SizedBox(height: S.x4),

        if (_mode == 0) ...[
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StripeDodge(
                  line: true,
                  child: Text(
                    'Deinen Plan diktieren oder einfügen',
                    style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: S.x1),
                StripeDodge(
                  line: true,
                  child: Text(
                    'Einfach über das Tastatur-Mikro reinsprechen oder als Text einfügen. Claude baut daraus deinen fertigen Takt-Plan inkl. Übungs-Mapping.',
                    style: F.cap.copyWith(color: p.ink2, height: 1.4),
                  ),
                ),
                const SizedBox(height: S.x3),
                TextField(
                  key: const ValueKey('takt-plan-dictate-field'),
                  controller: _dictateCtrl,
                  minLines: 4,
                  maxLines: 8,
                  style: F.body.copyWith(color: p.ink),
                  decoration: InputDecoration(
                    hintText:
                        'z. B. Oberkörper A: Bankdrücken 3×8, Klimmzüge 3×8–10, Langhantelrudern 3×10 …',
                    hintStyle: F.cap.copyWith(color: p.ink3),
                    filled: true,
                    fillColor: p.card2,
                    border: OutlineInputBorder(
                      borderRadius: R.rSm,
                      borderSide: BorderSide(color: p.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: R.rSm,
                      borderSide: BorderSide(color: p.line),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionLabel('Ziel', p),
                const SizedBox(height: S.x2),
                Wrap(
                  spacing: S.x2,
                  runSpacing: S.x2,
                  children: [
                    for (final g in PlanGoal.values)
                      _Chip(
                        label: g.label,
                        selected: _goal == g,
                        accent: accent,
                        onTap: () => setState(() => _goal = g),
                      ),
                  ],
                ),
                const SizedBox(height: S.x4),
                _SectionLabel('Tage pro Woche', p),
                const SizedBox(height: S.x2),
                Wrap(
                  spacing: S.x2,
                  runSpacing: S.x2,
                  children: [
                    for (final d in const [2, 3, 4, 5])
                      _Chip(
                        label: '$d Tage',
                        selected: _daysPerWeek == d,
                        accent: accent,
                        onTap: () => setState(() => _daysPerWeek = d),
                      ),
                  ],
                ),
                const SizedBox(height: S.x4),
                _SectionLabel('Dauer pro Einheit', p),
                const SizedBox(height: S.x2),
                Wrap(
                  spacing: S.x2,
                  runSpacing: S.x2,
                  children: [
                    for (final m in const [35, 45, 50, 60, 75])
                      _Chip(
                        label: '$m min',
                        selected: _durationMin == m,
                        accent: accent,
                        onTap: () => setState(() => _durationMin = m),
                      ),
                  ],
                ),
                const SizedBox(height: S.x4),
                _SectionLabel('Equipment', p),
                const SizedBox(height: S.x2),
                Wrap(
                  spacing: S.x2,
                  runSpacing: S.x2,
                  children: [
                    for (final eq in PlanEquipment.values)
                      _Chip(
                        label: eq.label,
                        selected: _equipment == eq,
                        accent: accent,
                        onTap: () => setState(() => _equipment = eq),
                      ),
                  ],
                ),
                const SizedBox(height: S.x4),
                _SectionLabel('Vorgaben & Fokus (optional, diktierbar)', p),
                const SizedBox(height: S.x2),
                TextField(
                  key: const ValueKey('takt-plan-extra-field'),
                  controller: _extraCtrl,
                  minLines: 2,
                  maxLines: 5,
                  style: F.body.copyWith(color: p.ink),
                  decoration: InputDecoration(
                    hintText:
                        'z. B. Handball Di+Do, Knie schonen, Fokus Schulterstabilität & Sprungkraft',
                    hintStyle: F.cap.copyWith(color: p.ink3),
                    filled: true,
                    fillColor: p.card2,
                    border: OutlineInputBorder(
                      borderRadius: R.rSm,
                      borderSide: BorderSide(color: p.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: R.rSm,
                      borderSide: BorderSide(color: p.line),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: S.x4),

        if (_errorMessage != null) ...[
          Surface(
            color: p.on(C.red).withValues(alpha: 0.12),
            child: StripeDodge(
              line: true,
              child: Text(
                _errorMessage!,
                style: F.cap.copyWith(color: p.on(C.red), height: 1.4),
              ),
            ),
          ),
          const SizedBox(height: S.x3),
        ],

        if (_statusMessage != null) ...[
          Surface(
            color: accent.withValues(alpha: 0.12),
            child: StripeDodge(
              line: true,
              child: Text(
                _statusMessage!,
                style: F.cap.copyWith(color: p.ink, height: 1.4),
              ),
            ),
          ),
          const SizedBox(height: S.x3),
        ],

        if (_hasApiKey) ...[
          BigButton(
            _busy ? 'Claude baut Plan…' : 'Direkt erzeugen',
            icon: LucideIcons.sparkles,
            color: C.orange,
            onTap: _busy ? null : _generateDirectWithApi,
          ),
          const SizedBox(height: S.x2),
        ],

        BigButton(
          'An Claude senden',
          icon: LucideIcons.send,
          color: _hasApiKey ? C.purple : C.orange,
          onTap: _busy ? null : _sendToClaudeApp,
        ),

        const SizedBox(height: S.x4),

        // Schritt 2: Claudes Antwort einlesen
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StripeDodge(
                line: true,
                child: Text(
                  'Claudes Antwort übernehmen',
                  style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: S.x1),
              StripeDodge(
                line: true,
                child: Text(
                  'Wenn du in der Claude-App die JSON-Antwort kopiert hast, reicht ein Tipp:',
                  style: F.cap.copyWith(color: p.ink2, height: 1.4),
                ),
              ),
              const SizedBox(height: S.x3),
              BigButton(
                'Zwischenablage einlesen',
                icon: LucideIcons.clipboardPaste,
                color: C.purple,
                onTap: _busy ? null : _importFromClipboard,
              ),
              const SizedBox(height: S.x2),
              Pressable(
                key: const ValueKey('takt-plan-toggle-paste'),
                onTap: () =>
                    setState(() => _showManualJsonBox = !_showManualJsonBox),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: StripeDodge(
                    line: true,
                    child: Text(
                      _showManualJsonBox
                          ? 'Textfeld ausblenden'
                          : 'Oder Antwort manuell einfügen',
                      style: F.cap.copyWith(color: accent, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              if (_showManualJsonBox) ...[
                const SizedBox(height: S.x2),
                TextField(
                  key: const ValueKey('takt-plan-json-field'),
                  controller: _manualJsonCtrl,
                  minLines: 4,
                  maxLines: 8,
                  style: F.cap.copyWith(color: p.ink),
                  decoration: InputDecoration(
                    hintText: '{"plans": [...]}',
                    hintStyle: F.cap.copyWith(color: p.ink3),
                    filled: true,
                    fillColor: p.card2,
                    border: OutlineInputBorder(
                      borderRadius: R.rSm,
                      borderSide: BorderSide(color: p.line),
                    ),
                  ),
                ),
                const SizedBox(height: S.x2),
                BigButton(
                  'Text prüfen',
                  icon: LucideIcons.check,
                  color: C.purple,
                  onTap: () => _importRawText(_manualJsonCtrl.text),
                ),
              ],
            ],
          ),
        ),

        if (_savedPlans.isNotEmpty) ...[
          const SizedBox(height: S.x4),
          Surface(
            key: const ValueKey('takt-saved-plans-list'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StripeDodge(
                  line: true,
                  child: Text(
                    'Gespeicherte Pläne',
                    style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: S.x2),
                for (var i = 0; i < _savedPlans.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: S.x2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StripeDodge(
                          line: true,
                          child: Text(
                            _savedPlans[i].name,
                            style: F.body.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        StripeDodge(
                          line: true,
                          child: Text(
                            '${_savedPlans[i].exercises.length} Übungen · ${_savedPlans[i].totalSets} Sätze',
                            style: F.over.copyWith(color: p.ink3),
                          ),
                        ),
                        const SizedBox(height: S.x1),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Pressable(
                              key: ValueKey('takt-saved-plan-edit-${_savedPlans[i].id}'),
                              semanticLabel: 'Plan bearbeiten',
                              onTap: () => setState(() => _setPreview([_savedPlans[i]])),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(LucideIcons.pencil, size: 15, color: p.ink2),
                              ),
                            ),
                            Pressable(
                              key: ValueKey('takt-saved-plan-delete-${_savedPlans[i].id}'),
                              semanticLabel: 'Plan löschen',
                              onTap: () => _deleteSavedPlan(_savedPlans[i]),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(LucideIcons.trash2, size: 15, color: p.ink3),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ];

  List<Widget> _buildPreview(BuildContext c, P p, Color accent) {
    final plans = _previewPlans!;
    return [
      if (_errorMessage != null) ...[
        Surface(
          color: p.on(C.red).withValues(alpha: 0.12),
          child: StripeDodge(
            line: true,
            child: Text(
              _errorMessage!,
              style: F.cap.copyWith(color: p.on(C.red), height: 1.4),
            ),
          ),
        ),
        const SizedBox(height: S.x3),
      ],
      if (_statusMessage != null) ...[
        Surface(
          color: accent.withValues(alpha: 0.12),
          child: StripeDodge(
            line: true,
            child: Text(
              _statusMessage!,
              style: F.cap.copyWith(color: p.ink, height: 1.4),
            ),
          ),
        ),
        const SizedBox(height: S.x3),
      ],
      for (var pi = 0; pi < plans.length; pi++) ...[
        Surface(
          key: ValueKey('takt-plan-preview-$pi'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrls[pi],
                style: F.t2.copyWith(color: p.ink),
                decoration: InputDecoration(
                  labelText: 'Plan-Name',
                  labelStyle: F.cap.copyWith(color: p.ink3),
                  isDense: true,
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(color: p.line),
                  ),
                ),
              ),
              if (plans[pi].notes != null && plans[pi].notes!.isNotEmpty) ...[
                const SizedBox(height: S.x2),
                StripeDodge(
                  line: true,
                  child: Text(
                    plans[pi].notes!,
                    style: F.cap.copyWith(color: p.ink2, height: 1.4),
                  ),
                ),
              ],
              const SizedBox(height: S.x3),
              for (var ei = 0; ei < plans[pi].exercises.length; ei++) ...[
                if (ei > 0) Divider(height: 1, color: p.line),
                _PreviewExerciseRow(
                  exercise: plans[pi].exercises[ei],
                  onChanged: (updated) => _updateExercise(pi, ei, updated),
                  onRemove: () => _removeExercise(pi, ei),
                ),
              ],
              const SizedBox(height: S.x3),
              Pressable(
                key: ValueKey('takt-plan-add-ex-$pi'),
                onTap: () => _addExerciseToPreview(pi),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.plus, size: 15, color: accent),
                      const SizedBox(width: S.x1),
                      Flexible(
                        child: StripeDodge(
                          child: Text(
                            'Übung hinzufügen',
                            style: F.cap.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: S.x4),
      ],
      BigButton(
        _saving
            ? 'Speichert…'
            : (plans.length > 1
                ? '${plans.length} Pläne speichern'
                : 'Plan speichern'),
        icon: LucideIcons.check,
        color: C.orange,
        onTap: _saving ? null : _savePreview,
      ),
      if (widget.initialPlan == null) ...[
        const SizedBox(height: S.x2),
        Pressable(
          onTap: () => setState(() {
            _previewPlans = null;
            _errorMessage = null;
          }),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x2),
              child: StripeDodge(
                line: true,
                child: Text(
                  'Zurück zur Übersicht',
                  style: F.cap.copyWith(color: p.ink2),
                ),
              ),
            ),
          ),
        ),
      ],
    ];
  }
}

class _PreviewExerciseRow extends StatelessWidget {
  const _PreviewExerciseRow({
    required this.exercise,
    required this.onChanged,
    required this.onRemove,
  });

  final PlanExercise exercise;
  final ValueChanged<PlanExercise> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x2 + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StripeDodge(
            line: true,
            child: Text(
              exercise.label,
              style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: S.x2,
            runSpacing: 2,
            children: [
              StripeDodge(
                line: true,
                child: Text(
                  '${exercise.targetSummary} · ${exercise.restSec} s Pause'
                  '${exercise.targetKg != null ? ' · ${exercise.targetKg!.toStringAsFixed(exercise.targetKg! % 1 == 0 ? 0 : 1)} kg' : ''}',
                  style: F.over.copyWith(color: p.ink2),
                ),
              ),
              StripeDodge(
                line: true,
                child: Text(
                  exercise.isCatalogExercise ? 'Auto-Rep-Profil' : 'Eigene Übung',
                  style: F.over.copyWith(
                    color: exercise.isCatalogExercise ? p.on(C.green) : p.ink3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          Wrap(
            spacing: S.x2,
            runSpacing: S.x1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _MiniStepper(
                label: 'Sätze',
                minusSemantic: 'Weniger Sätze',
                plusSemantic: 'Mehr Sätze',
                onMinus: () => onChanged(
                  exercise.copyWith(
                    targetSets: (exercise.targetSets - 1).clamp(1, 20),
                  ),
                ),
                onPlus: () => onChanged(
                  exercise.copyWith(
                    targetSets: (exercise.targetSets + 1).clamp(1, 20),
                  ),
                ),
              ),
              _MiniStepper(
                label: 'Wdh.',
                minusSemantic: 'Weniger Wiederholungen',
                plusSemantic: 'Mehr Wiederholungen',
                onMinus: () {
                  final nextMin = (exercise.repMin - 1).clamp(1, 200);
                  final nextMax = (exercise.repMax - 1).clamp(nextMin, 200);
                  onChanged(exercise.copyWith(repMin: nextMin, repMax: nextMax));
                },
                onPlus: () {
                  final nextMin = (exercise.repMin + 1).clamp(1, 200);
                  final nextMax = (exercise.repMax + 1).clamp(nextMin, 200);
                  onChanged(exercise.copyWith(repMin: nextMin, repMax: nextMax));
                },
              ),
              _MiniStepper(
                label: 'Pause',
                minusSemantic: 'Kürzere Pause',
                plusSemantic: 'Längere Pause',
                onMinus: () => onChanged(
                  exercise.copyWith(
                    restSec: (exercise.restSec - 15).clamp(15, 600),
                  ),
                ),
                onPlus: () => onChanged(
                  exercise.copyWith(
                    restSec: (exercise.restSec + 15).clamp(15, 600),
                  ),
                ),
              ),
              Pressable(
                semanticLabel: 'Übung entfernen',
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(LucideIcons.trash2, size: 15, color: p.ink3),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStepper extends StatelessWidget {
  const _MiniStepper({
    required this.label,
    required this.minusSemantic,
    required this.plusSemantic,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String minusSemantic;
  final String plusSemantic;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: p.card2,
        borderRadius: R.rSm,
        border: Border.all(color: p.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Pressable(
            semanticLabel: minusSemantic,
            onTap: onMinus,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(LucideIcons.minus, size: 13, color: p.ink2),
            ),
          ),
          Flexible(
            child: StripeDodge(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.over.copyWith(color: p.ink2),
              ),
            ),
          ),
          Pressable(
            semanticLabel: plusSemantic,
            onTap: onPlus,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(LucideIcons.plus, size: 13, color: p.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, this.p);
  final String text;
  final P p;

  @override
  Widget build(BuildContext context) => StripeDodge(
        line: true,
        child: Text(
          text,
          style: F.over.copyWith(color: p.ink3, fontWeight: FontWeight.w700),
        ),
      );
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.16) : p.card2,
          borderRadius: R.rSm,
          border: Border.all(color: selected ? accent : p.line),
        ),
        child: StripeDodge(
          line: true,
          child: Text(
            label,
            style: F.cap.copyWith(
              color: selected ? accent : p.ink2,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
