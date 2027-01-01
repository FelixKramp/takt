// Der neue Heute-Tab: Ringe, Live-Puls, Karten, Aktivitäten. In dieser Reihenfolge.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../now.dart';
import '../../data/day_label.dart' show dayLabelBefore, todayLabel;
import '../../data/db.dart' show LocalDb;
import '../../data/journal_fields.dart' show JournalMetricValue;
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart' show displayFixed;
import '../../models/activity_suggestion.dart';
import '../../models/metric.dart';
import '../../state/app_state.dart';
import '../../state/clock_format.dart' show formatClockMinute;
import '../../ui2/activity/catalogue.dart';
import '../../ui2/activity/day_strain.dart' show DayStrainDetail;
import '../../ui2/activity/picker.dart' show ActivityPicker;
import '../../ui2/activity/summary.dart' show ActivityResult, ActivitySummary;
import '../../ui2/profile/profile.dart' show ProfileAvatar;
import '../../ui2/screens/home_screen.dart';
import '../../ui2/screens/journal_compose.dart';
import '../../ui2/screens/log_workout.dart' show LogWorkout, bumpInsights;
import '../../ui2/screens/workout_screen.dart'
    show taktRecentSports, taktWorkoutPicker, taktWorkoutResult;
import '../../ui2/screens/metric_detail.dart';
import '../../ui2/screens/sleep_detail.dart';
import '../../ui2/ui2.dart';
import '../brand.dart';
import '../journal/journal_config.dart';
import '../journal/morning_sheet_flow.dart';
import '../journal/morning_sheet_rule.dart';
import '../look.dart';
import '../pult_tokens.dart';
import '../takt_text.dart';
import '../update_check.dart';
import 'activity_items.dart';
import 'activity_list.dart';
import 'auto_confirm.dart';
import 'band_status_banner.dart';
import 'day_pulse.dart';
import 'dial_ring.dart';
import '../battery/battery.dart';
import '../battery/battery_detail.dart';
import '../battery/load_recovery_week.dart';
import '../claude/claude_screen.dart' show shareWeek;
import '../claude/week_prompt.dart';
import '../header.dart';
import 'freshness.dart';
import 'intake_card.dart';
import 'minute_tick.dart';
import 'pulse_display.dart';
import 'visibility.dart';
import 'today_order.dart';
import 'wake_day.dart';
import '../sleep/sleep_head.dart' show durHm;
import '../sleep/sleep_head_loader.dart';
import '../sleep/sleep_score.dart';
import '../sleep/sleep_tab_data.dart' show loadTaktSleep;
import '../stress/day_stress.dart';
import '../stress/takt_stress_view.dart';
import '../walk/phone_motion.dart';
import '../stripe/stripe.dart';

const _kSportPick = 'takt.sport.';

class TaktTodayScreen extends StatefulWidget {
  const TaktTodayScreen({super.key});

  @override
  State<TaktTodayScreen> createState() => _TaktTodayScreenState();
}

class _TaktTodayScreenState extends State<TaktTodayScreen>
    with RevisionReload, WidgetsBindingObserver {
  final _syncGate = SyncOnOpenGate();
  HomeData _data = const HomeData();
  Metric _hrv = Metric.empty;
  NightScore? _sleepScore;

  /// Empfohlene Bett- und Aufstehzeit für heute Nacht, wie unten im Schlaf-Tab.
  TonightRec? _tonight;
  ChartPoint? _hrvLast, _rhrLast;
  List<ActivityItem> _items = const [];
  String? _day;
  String? _activeDay;
  String? _selectedDay;
  List<String> _availableDays = const [];
  DayPulseData _dayPulse = const DayPulseData();
  DayStressAnalysis? _dayStress;
  double? _dayStrainPeak;
  int? _wakeSec;
  bool _sleepRejected = false;
  bool _confirmingWake = false;
  bool _wasBusy = false;
  bool _morningSheetOpen = false;
  final Map<String, int> _autoConfirmTickThrough = {};
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    taktTodayVisible.addListener(_onVisible);
    taktTodayReturned.addListener(_toTop);
    unawaited(refreshTaktUpdate());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      reload();
      _syncIfDue();
      // Morgenblatt sofort beim Öffnen, nicht erst nach dem Laden (14.11.).
      unawaited(_checkAndShowMorningSheet(null, taktNow()));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    taktTodayVisible.removeListener(_onVisible);
    taktTodayReturned.removeListener(_toTop);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    reload();
    _syncIfDue();
    unawaited(_checkAndShowMorningSheet(null, taktNow()));
    unawaited(refreshTaktUpdate());
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_selectedDay != null) {
      setState(() => _selectedDay = null);
      reload();
    }
    unawaited(_checkAndShowMorningSheet(null, taktNow()));
  }

  void _onVisible() {
    if (!taktTodayVisible.value) return;
    _syncIfDue();
    reload();
    unawaited(_checkAndShowMorningSheet(null, taktNow()));
  }

  void _syncIfDue() {
    if (!mounted) return;
    final app = context.read<AppState>();
    if (_syncGate.shouldSync(taktNow(), paired: app.isPaired)) {
      unawaited(app.syncNow().catchError((Object _) {}));
    }
  }

  /// Prüft bei jedem Minutentick, ob ein neuer Kalendertag oder Wachtag
  /// begonnen hat — oder ob eine offene Aktivitätserkennung gerade ihre
  /// 30-Minuten-Frist erreicht hat und nun bestätigt werden kann.
  void _onTick() {
    if (!mounted) return;
    final now = taktNow();
    final calToday = todayLabel(now);
    final nowSec = now.millisecondsSinceEpoch ~/ 1000;
    final app = context.read<AppState>();
    final throughSec = app.lastRecordAt != null
        ? app.lastRecordAt!.millisecondsSinceEpoch ~/ 1000
        : null;
    final busy = app.syncingNow || app.deriving || app.derivePending;
    final newlyReady = <String>[];
    if (!busy && throughSec != null) {
      for (final i in _items) {
        final s = i.suggestion;
        if (s == null || i.strain != null) continue;
        final settledAt = (i.endTs ?? s.endTs) + kSettleSeconds;
        if (nowSec >= settledAt &&
            throughSec >= settledAt &&
            _autoConfirmTickThrough[s.id] != throughSec) {
          newlyReady.add(s.id);
        }
      }
      for (final id in newlyReady) {
        _autoConfirmTickThrough[id] = throughSec;
      }
    }
    if (_day != calToday ||
        (_activeDay != null &&
            _activeDay != calToday &&
            now.hour >= kWakeDayCutoffHour) ||
        newlyReady.isNotEmpty) {
      reload();
    }
    if (now.hour >= kMorningSheetFromHour) {
      unawaited(_checkAndShowMorningSheet(null, now));
    }
  }

  bool _dayLoading = false;

  void _selectDay(String day) {
    final calToday = _day ?? todayLabel(taktNow());
    final active = _activeDay ?? calToday;
    setState(() {
      _selectedDay = day == active ? null : day;
      _dayLoading = true;
    });
    reload();
  }

  @override
  void reload() => unawaited(_load());

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    final token = beginRead(#taktToday);
    final l = AppLocalizations.of(context);
    final app = context.read<AppState>();
    final dataThrough = app.lastRecordAt;
    final busy = app.syncingNow || app.deriving || app.derivePending;
    try {
      final prefs = await SharedPreferences.getInstance();
      // TAKT (Feature 15): Ein Gang, in dem das Handy Fahrrad gemeldet hat,
      // ist eine Fahrt. Die eigene Wahl geht vor.
      final motion = await PhoneMotion.load();
      String sportOf(ActivitySuggestion s) =>
          prefs.getString('$_kSportPick${s.id}') ??
          (s.sport == 'walking'
              ? phoneSportFor(motion, s.startTs, s.endTs,
                  nowMs: taktNow().millisecondsSinceEpoch)
              : null) ??
          activityByName(s.sport)?.typeKey ??
          'other';
      final now = taktNow();
      final calToday = todayLabel(now);
      final left = await autoConfirmWorkouts(
        pending: repo.pendingActivities,
        confirm: (s) => repo.confirmActivity(s, workoutType: sportOf(s)),
        dataThrough: dataThrough,
        derivedAt: _derivedAt,
        busy: busy,
        now: now,
      );
      final loaded = await loadTaktDay(repo, selectedDay: _selectedDay, now: now, l: l);
      final isActive = loaded.dayId == loaded.activeDayId || loaded.dayId == calToday;
      unawaited(_loadStress(loaded.dayId));
      // W26: Lade den Schlafscore nur EINMAL für den tatsächlich bestimmten Tag:
      _loadSleepScore(wantDay: loaded.dayId, updateTabBand: isActive);
      _loadLastValues(loaded.activeDayId);

      final dayDt = DateTime.parse(loaded.dayId);
      final workoutRange = now.difference(dayDt).inDays >= 7 ? 'month' : 'week';
      final week = await repo.getWorkouts(range: workoutRange);
      final raw = week['workouts'];
      var workouts = [
        for (final w in (raw is List ? raw : const []))
          if (w is Map) w.cast<String, dynamic>(),
      ];
      // W21: Für Tage > 30 Tage liefert getWorkouts('month') keine Einträge mehr
      // (die jüngeren aber schon): Sessions des Tages direkt laden, sonst aus
      // der Tages-Timeline. Die gibt es nur an Tagen mit Band-Daten.
      if (now.difference(dayDt).inDays > 29) {
        try {
          workouts = await repo.sessionsBetween(
              loaded.window.fromSec, loaded.window.toSec);
        } catch (_) {}
      }
      if (workouts.isEmpty && now.difference(dayDt).inDays > 29) {
        try {
          final tl = await repo.getDayTimeline(loaded.dayId);
          final sessions = tl['sessions'] as List?;
          if (sessions != null && sessions.isNotEmpty) {
            workouts = [
              for (final s in sessions)
                if (s is Map) s.cast<String, dynamic>(),
            ];
          }
        } catch (_) {}
      }
      final dayPulse = isActive
          ? const DayPulseData()
          : await DayPulseData.load(repo, loaded.dayId, window: loaded.window);
      if (!stillNewest(#taktToday, token)) return;
      setState(() {
        _dayLoading = false;
        _day = todayLabel(now);
        _activeDay = loaded.activeDayId;
        if (_selectedDay == loaded.activeDayId) _selectedDay = null;
        _availableDays = loaded.availableDays;
        _data = loaded.data;
        _hrv = loaded.hrv;
        _dayStrainPeak = loaded.strainPeak;
        _wakeSec = isActive ? loaded.window.wakeSec : null;
        _sleepRejected = loaded.sleepRejected;
        _dayPulse = dayPulse;
        _items = todayActivities(
          workouts,
          dayDt,
          pending: isActive ? left : const [],
          sportOf: sportOf,
          fromSec: loaded.window.fromSec,
          toSec: loaded.window.toSec,
        );
        final pendingIds = {
          for (final i in _items)
            if (i.suggestion != null) i.suggestion!.id,
        };
        _autoConfirmTickThrough.removeWhere((id, _) => !pendingIds.contains(id));
      });
      unawaited(_checkAndShowMorningSheet(loaded, now).then((_) => _checkWeekPrompt()));
    } catch (_) {
      if (mounted) setState(() => _dayLoading = false);
    }
  }

  /// Prüft, ob das Morgenblatt automatisch eingeblendet werden soll (J1, J7, J21, J22, J25).
  Future<void> _checkAndShowMorningSheet(TaktDayLoaded? loaded, DateTime now) async {
    final calToday = todayLabel(now);
    final browsingPastDay = _selectedDay != null && _selectedDay != calToday;
    if (_morningSheetOpen || !mounted || browsingPastDay || !taktTodayVisible.value) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    // Sofort belegen: Start, Wiederöffnen und fertiges Laden prüfen
    // gleichzeitig, das Blatt darf trotzdem nur einmal kommen.
    _morningSheetOpen = true;
    try {
      final calYesterday = dayLabelBefore(calToday, 1);
      if (calYesterday == null) return;

      final prefs = await SharedPreferences.getInstance();
      final lastShown = prefs.getString(kJournalSheetLastKey);

      final config = await JournalConfig.load();
      final sheetQuestionsYesterday = config.sheetQuestionsYesterday;
      final sheetQuestionsToday = config.sheetQuestionsToday;

      final metricsByDay = await LocalDb.journalMetricsByDay(sinceDaysEpoch: calYesterday);
      final existingYesterday = {
        for (final e
            in (metricsByDay[calYesterday] ?? const <String, JournalMetricValue>{}).entries)
          e.key: e.value.value,
      };
      final existingToday = {
        for (final e in (metricsByDay[calToday] ?? const <String, JournalMetricValue>{}).entries)
          e.key: e.value.value,
      };

      final decision = checkMorningSheetRule(
        now: now,
        activeDayId: loaded?.activeDayId,
        calToday: calToday,
        todayHasSleep: loaded?.todayHasSleep ?? false,
        nightInProgress: loaded?.nightInProgress ?? false,
        lastDismissedOrCompletedDay: lastShown,
        sheetQuestionsYesterday: sheetQuestionsYesterday,
        sheetQuestionsToday: sheetQuestionsToday,
        existingYesterdayAnswers: existingYesterday,
        existingTodayAnswers: existingToday,
      );

      if (!decision.shouldShow || !mounted) return;

      await presentMorningSheet(
        context,
        config: config,
        calYesterday: calYesterday,
        calToday: calToday,
        initialYesterday: decision.yesterdayAnswers,
        initialToday: decision.todayAnswers,
        onOpenFullJournal: () {
          if (mounted) {
            Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => JournalCompose(date: calToday)));
          }
        },
      );
    } catch (_) {
      // Leise ignorieren, damit Today-Screen nicht gestört wird
    } finally {
      _morningSheetOpen = false;
    }
  }

  /// Feature 16: sonntags das Blatt zum Teilen der Woche. Teilt sich die Sperre
  /// mit dem Morgenblatt, nie beide zugleich.
  Future<void> _checkWeekPrompt() async {
    if (_morningSheetOpen || !mounted || _selectedDay != null || !taktTodayVisible.value) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final now = taktNow();
    if (!WeekPrompt.due(now)) return;
    _morningSheetOpen = true;
    try {
      WeekPrompt.markAsked(now);
      await showWeekPrompt(context, onShare: () async {
        if (mounted) await shareWeek(context);
      });
    } finally {
      _morningSheetOpen = false;
    }
  }

  /// Wann der Tag, an dem das Training endete, zuletzt vollständig gerechnet
  /// wurde. Teilergebnisse zählen nicht.
  Future<DateTime?> _derivedAt(ActivitySuggestion s) async {
    final end = DateTime.fromMillisecondsSinceEpoch(s.endTs * 1000);
    final row = await LocalDb.dayResult(DateFormat('yyyy-MM-dd').format(end));
    final at = row?['computed_at'];
    if (at is! num || row?['partial'] == 1 || row?['skipped'] == 1) return null;
    return DateTime.fromMillisecondsSinceEpoch(at.toInt());
  }

  /// Feature 08, T1: Übersicht des Trainings, sonst die Sportart-Wahl (T2).
  Future<void> _openWorkout(ActivityItem item) async {
    // Ein zweiter Tipp während des Ladens öffnet nichts doppelt (Prüfung 08).
    if (_openingId != null) return;
    setState(() => _openingId = item.id);
    try {
      await _openWorkoutOnce(item);
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  String? _openingId;

  Future<void> _openWorkoutOnce(ActivityItem item) async {
    final app = context.read<AppState>();
    double? weight;
    try {
      weight = ((await app.repo?.getProfile())?['weight_kg'] as num?)?.toDouble();
    } catch (_) {
      // Ohne Gewicht fehlt nur der Kaloriensatz.
    }
    final target = await taktWorkoutTarget(
      item,
      (id) => taktWorkoutResult(app, id),
      weightKg: weight,
    );
    if (!mounted) return;
    if (target == null) return _pickSport(item, weightKg: weight);
    await _push(target);
  }

  Future<void> _pickSport(ActivityItem item, {double? weightKg}) async {
    final s = item.suggestion;
    var picking = false;
    final recent = await taktRecentSports(context.read<AppState>());
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        // Feature 09, W3: Die Sportart-Wahl im Takt-Design.
        builder: (_) => TaktLook(
          child: ActivityPicker(
            recent: recent,
            weightKg: weightKg,
            onPick: (pc, activity) async {
              if (picking) return;
              picking = true;
              try {
                if (s != null) {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setString('$_kSportPick${s.id}', activity.typeKey);
                }
                // Auch bei offener Erkennung: Sie kann während der Wahl gespeichert
                // worden sein. Gibt es die Zeile nicht, ändert das nichts.
                await LocalDb.setSessionType(item.id, activity.typeKey);
              } catch (_) {
                picking = false;
                return;
              }
              if (!pc.mounted) return;
              bumpInsights(pc);
              Navigator.of(pc).pop();
            },
          ),
        ),
      ),
    );
    if (mounted) await _load();
  }

  /// Bestätigt eine offene Erkennung sofort, wenn das Training bereits vorbei
  /// ist — so wird die Belastung direkt ohne 30-Min-Wartezeit berechnet.
  Future<void> _confirmWorkoutNow(ActivityItem item) async {
    final s = item.suggestion;
    if (s == null || _openingId != null) return;
    final app = context.read<AppState>();
    if (app.syncingNow) return;
    final repo = repoOf(context);
    if (repo == null) return;
    setState(() => _openingId = item.id);
    var failed = false;
    try {
      await repo.confirmActivity(s, workoutType: item.type);
      if (mounted) bumpInsights(context);
    } catch (_) {
      failed = true;
    }
    try {
      if (mounted) await _load();
    } finally {
      if (mounted) {
        setState(() {
          if (_openingId == item.id) _openingId = null;
        });
        if (failed) {
          final de = Localizations.localeOf(context).languageCode == 'de';
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                de
                    ? 'Konnte gerade nicht gespeichert werden — gleich nochmal versuchen.'
                    : 'Could not save right now — try again shortly.',
              ),
            ),
          );
        }
      }
    }
  }

  Future<void> _discard(ActivityItem item) async {
    if (_openingId != null) return;
    final repo = repoOf(context);
    if (repo == null) return;
    final s = item.suggestion;
    try {
      if (s != null) {
        await repo.discardActivity(s);
      } else {
        // Über AppState, damit ein noch laufendes Workout mit beendet wird.
        await context.read<AppState>().deleteWorkout(item.id);
      }
    } catch (_) {
      // Zum Beispiel eine veraltete Erkennung: Die Liste zeigt danach den
      // aktuellen Stand, und man kann es erneut versuchen.
    }
    if (!mounted) return;
    bumpInsights(context);
    await _load();
  }

  /// Feature 03: Score der gezeigten Nacht für den Schlafring, getrennt vom
  /// Laden des Heute-Screens, damit Ringe, Puls und Aktivitäten nicht auf
  /// die Schlafabfragen warten. Schreibt nebenbei die Tagesnotiz, auch wenn
  /// der Schlaf-Tab nie geöffnet wird.
  Future<void> _loadSleepScore({String? wantDay, bool updateTabBand = true}) async {
    // Aufgerufen nach einem await: Der Screen kann schon weg sein.
    if (!mounted) return;
    final repo = repoOf(context);
    if (repo == null) return;
    final token = beginRead(#taktSleepScore);
    try {
      final view = await loadTaktSleep(repo, want: wantDay);
      final score = view.score;
      if (updateTabBand) TaktSleepBand.current.value = score.band;
      if (mounted && stillNewest(#taktSleepScore, token)) {
        setState(() {
          _sleepScore = score;
          final bed = view.bedRecTonight, wake = view.wakeRecTonight;
          _tonight = bed == null || wake == null ? null : (bed: bed, wake: wake);
        });
      }
    } catch (_) {
      // Ohne Score bleibt der Schlafring wie in A2.
    }
  }

  Future<void> _loadStress(String dayLabel) async {
    if (!mounted) return;
    final repo = repoOf(context);
    if (repo == null) return;
    final token = beginRead(#taktTodayStress);
    try {
      final analysis = await DayStressCalculator.loadForDay(repo, dayLabel);
      if (mounted && stillNewest(#taktTodayStress, token)) {
        setState(() => _dayStress = analysis);
      }
    } catch (_) {
      // Wenn keine Stressdaten geladen werden können
    }
  }

  /// Letzte gespeicherte HRV und letzter Ruhepuls aus dem Verlauf, dieselbe
  /// Quelle wie die Detailansicht. Eigenständig und nicht abgewartet wie der
  /// Schlafscore, damit `_load` nicht länger braucht (G2).
  List<ChartPoint> _weekRecovery = const [], _weekStrain = const [];

  /// Höchster Strain je Tag der Woche, aus den Tageskurven (B2′).
  Map<DateTime, double> _peaks = const {};

  static DateTime _today0() {
    final n = taktNow();
    return DateTime(n.year, n.month, n.day);
  }

  Future<void> _loadLastValues(String activeDay) async {
    final repo = repoOf(context);
    if (repo == null) return;
    final token = beginRead(#taktLastValues);
    try {
      ChartPoint? last(Map<String, dynamic> chart) {
        final pts = pointsOf(chart);
        return pts.isEmpty ? null : pts.reduce((a, b) => b.t > a.t ? b : a);
      }

      final hrv = last(await repo.getChart('hrv'));
      final rhr = last(await repo.getChart('resting_hr'));
      if (stillNewest(#taktLastValues, token)) {
        setState(() {
          _hrvLast = hrv;
          _rhrLast = rhr;
        });
      }
    } catch (_) {
      // Ohne Verlauf bleiben die Karten beim heutigen Wert oder beim Strich.
    }
    // Feature 04, D6: die Woche der Batterie. Eigener Versuch, damit ein
    // Fehler hier HRV und Ruhepuls nicht mitnimmt (Prüfung 04, H5).
    try {
      final recovery = pointsOf(await repo.getChart('recovery'));
      final strain = pointsOf(await repo.getChart('strain'));
      // W14: Die Säulen rechnen nach Wachtagen, wie der Tages-Schalter. Nach
      // Kalendertagen standen dort für denselben Tag andere Werte (12,0 gegen
      // 12,34), und die Belastung nach Mitternacht zählte zweimal.
      final t0 = _today0();
      final dayIds = [
        for (var i = 0; i < 7; i++)
          DateFormat('yyyy-MM-dd').format(DateTime(t0.year, t0.month, t0.day - i)),
      ];
      final byDay = await wakeDayStrainPeaks(repo, dayIds, activeDay: activeDay);
      final peaks = <DateTime, double>{
        for (final e in byDay.entries) DateTime.parse(e.key): e.value,
      };
      if (stillNewest(#taktLastValues, token)) {
        setState(() {
          _weekRecovery = recovery;
          _weekStrain = strain;
          _peaks = peaks;
        });
      }
    } catch (_) {
      // Ohne Verlauf keine Wochenkarte.
    }
  }

  /// Live-Training starten: Sportartenwahl, danach Einrichtung und Live-Bild
  /// (bei Laufen mit GPS) wie im Aktivität-Tab.
  Future<void> _startWorkout() async {
    final app = context.read<AppState>();
    final picker = await taktWorkoutPicker(app);
    if (mounted) await _push(picker);
  }

  /// Alles, was Heute öffnet, steht in der Takt-Haut (Feature 06/07).
  Future<void> _push(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TaktLook(child: w)));
    if (mounted) await _load();
  }

  /// TAKT 27.11.: Der Batterie-Balken bestätigt die erkannte Nacht direkt.
  /// Eine bestätigte Nacht gilt sofort als fertig (`recoveryStateOf`), die
  /// Batterie wird also gleich gerechnet statt erst 30 Minuten nach dem
  /// Aufwachen. Vorher öffnete der Tipp den Schlaf-Screen, der bei einer
  /// normal erkannten Nacht nur „Zeiten selbst setzen“ anbot.
  Future<void> _confirmWake() async {
    if (_confirmingWake) return;
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final de = Localizations.localeOf(context).languageCode == 'de';
    // Mitten im Sync endet die Nacht noch beim letzten angekommenen Wert.
    // Das jetzt zu bestätigen, würde sie abschneiden.
    if (app.syncingNow) {
      messenger?.showSnackBar(SnackBar(
        content: Text(de
            ? 'Das Band synct noch. Gleich nochmal tippen.'
            : 'The band is still syncing. Tap again in a moment.'),
      ));
      return;
    }
    final day = _day ?? todayLabel(taktNow());
    final wake = _wakeSec;
    setState(() => _confirmingWake = true);
    try {
      await app.confirmSleep(day);
    } on SleepCorrectionUnavailable {
      if (mounted) setState(() => _confirmingWake = false);
      if (mounted) {
        await _push(taktRingTarget(HomeRingKind.sleep, day: _selectedDay ?? _activeDay));
      }
      return;
    } catch (_) {
      if (mounted) setState(() => _confirmingWake = false);
      messenger?.showSnackBar(SnackBar(
        content: Text(de
            ? 'Batterie ließ sich nicht berechnen.'
            : 'Could not calculate the battery.'),
      ));
      return;
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() => _confirmingWake = false);
    final at = wake == null
        ? null
        : formatClockMinute(() {
            final t = DateTime.fromMillisecondsSinceEpoch(wake * 1000);
            return t.hour * 60 + t.minute;
          }());
    // Nur „berechnet“ sagen, wenn die Batterie wirklich dasteht. Ein
    // gescheiterter Rechenlauf wird in `confirmSleep` nur geloggt.
    final ready = _data.readiness.value != null;
    final since = de ? 'Wach seit ${at ?? '–'} bestätigt' : 'Awake since ${at ?? '–'} confirmed';
    messenger?.showSnackBar(SnackBar(
      content: Text(ready
          ? (de ? '$since, Batterie berechnet.' : '$since, battery calculated.')
          : (de ? '$since. Batterie kommt gleich.' : '$since. Battery is on its way.')),
      action: SnackBarAction(
        label: de ? 'Rückgängig' : 'Undo',
        onPressed: () async {
          try {
            await app.clearSleepOverride(day);
          } catch (_) {}
          if (mounted) await _load();
        },
      ),
    ));
  }

  Future<void> _refresh() async {
    final app = context.read<AppState>();
    if (app.isPaired) {
      try {
        await app.syncNow().timeout(const Duration(seconds: 90));
      } catch (_) {
        // Auch ein gescheiterter Sync liest neu, was angekommen ist.
      }
    }
    await _load();
  }

  @override
  Widget build(BuildContext c) {
    final syncing = c.select<AppState, bool>((a) => a.syncingNow);
    final workoutRunning = c.select<AppState, bool>((a) => a.activeWorkout != null);
    final busy = c.select<AppState, bool>((a) => a.syncingNow || a.deriving || a.derivePending);
    // Am Ende einer Berechnung neu lesen: Erst jetzt darf ein abgeschlossenes
    // Training gespeichert werden, und niemand sonst stößt das an.
    if (_wasBusy && !busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reload();
      });
    }
    _wasBusy = busy;
    final calToday = _day ?? todayLabel(taktNow());
    final activeDay = _activeDay ?? calToday;
    final shownDay = _selectedDay ?? activeDay;
    final isToday = shownDay == activeDay || shownDay == calToday;
    final shownDt = DateTime.parse(shownDay);
    final activeDt = isToday ? shownDt : DateTime.parse(activeDay);
    final peaks = {
      ..._peaks,
      if (isToday && _dayStrainPeak != null)
        DateTime(activeDt.year, activeDt.month, activeDt.day): _dayStrainPeak!,
    };
    // Alles, was den Provider liest, vor dem Builder (nur in build erlaubt).
    final lastData = lastDataAtOf(c);
    final deriving = derivingOf(c);
    final watch = isToday ? bodyWatchOf(c, _data, isToday ? shownDay : activeDay) : null;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ValueListenableBuilder<List<TodaySection>>(
        valueListenable: TodayOrder.current,
        builder: (_, order, _) => ValueListenableBuilder<Set<TodaySection>>(
          valueListenable: TodayOrder.hidden,
          builder: (_, hidden, _) => TaktTodayView(
            order: order,
            hidden: hidden,
            onArrange: () => _push(const TodayArrangeScreen()),
            scroll: _scroll,
            data: _data,
            hrv: _hrv,
            sleepScore: _sleepScore,
            tonight: isToday ? _tonight : null,
            hrvLast: isToday ? _hrvLast : null,
            rhrLast: isToday ? _rhrLast : null,
            strainPeak: _dayStrainPeak ?? _peaks[DateTime.parse(shownDay)],
            dayStepper: _availableDays.length > 1
                ? TaktDayStepper(
                    key: const ValueKey('takt-today-stepper'),
                    day: shownDay,
                    days: _availableDays,
                    labelOf: (d, de) =>
                        d == calToday ? (de ? 'Heute' : 'Today') : dayShortLabel(d, de),
                    onDay: _selectDay,
                  )
                : null,
            week: _weekRecovery.isEmpty && _weekStrain.isEmpty
                ? null
                : batteryWeek(
                    recovery: _weekRecovery,
                    strain: _weekStrain,
                    today: activeDt,
                    // Wie der Ring: in der Nacht noch keine Ladung (B1).
                    todayMorning: !isToday || _data.recoveryState == 'night_in_progress'
                        ? null
                        : _data.readiness.value?.toDouble(),
                    todayStrain: isToday ? _data.strain.value?.toDouble() : null,
                    peaks: peaks,
                  ),
            items: _items,
            busyActivityId: _openingId,
            lastData: lastData,
            syncing: syncing,
            deriving: deriving,
            wakeSec: isToday ? _wakeSec : null,
            sleepRejected: _sleepRejected,
            pulse: isToday
                ? PulseDisplay(
                    onTap: () => _push(
                      TaktPulseDetail(
                        initialDay: shownDay,
                        activeDay: activeDay,
                        days: _availableDays,
                      ),
                    ),
                  )
                : TaktDayPulseCard(data: _dayPulse),
            dayStress: _dayStress,
            water: TaktWaterCard(day: shownDay),
            caffeine: TaktCaffeineCard(day: shownDay, isToday: isToday),
            bandBanner: const TaktBandStatusBanner(),
            header: const ProfileAvatar(accent: C.domHome),
            watch: watch,
            loading: _dayLoading,
            isToday: isToday,
            onRing: (k) => _push(taktRingTarget(k, day: shownDay)),
            onConfirmWake: isToday ? _confirmWake : null,
            confirmingWake: _confirmingWake,
            onCard: (key) => _push(MetricDetail(key)),
            onOpen: _openWorkout,
            onConfirmNow: _confirmWorkoutNow,
            onTick: _onTick,
            onDiscard: _discard,
            onLog: () => _push(const LogWorkout()),
            // Läuft schon ein Training, bringt die Leiste unten dorthin zurück.
            onStart: workoutRunning ? null : _startWorkout,
          ),
        ),
      ),
    );
  }
}

/// Wohin ein Ring führt. Der Schlafring öffnet den Schlaf-Screen mit dem
/// Takt-Kopf, wie im Schlaf-Tab (Gerätetest 0.2.0, E1).
Widget taktRingTarget(HomeRingKind k, {String? day}) => switch (k) {
  // Feature 04, D4: Der erste Ring ist die Batterie.
  HomeRingKind.recovery => BatteryDetail(day: day),
  HomeRingKind.strain => DayStrainDetail(day: day),
  HomeRingKind.sleep => SleepDetail(
    day: day,
    head: (d) => TaktSleepHeadLoader(day: d),
  ),
};

/// Reine Darstellung, dadurch ohne Band und ohne Datenbank testbar.
class TaktTodayView extends StatelessWidget {
  const TaktTodayView({
    super.key,
    required this.data,
    required this.pulse,
    this.hrv = Metric.empty,
    this.items = const [],
    this.busyActivityId,
    this.lastData,
    this.syncing = false,
    this.deriving = false,
    this.wakeSec,
    this.sleepRejected = false,
    this.header,
    this.watch,
    this.loading = false,
    this.isToday = true,
    this.onRing,
    this.onConfirmWake,
    this.confirmingWake = false,
    this.onCard,
    this.onOpen,
    this.onConfirmNow,
    this.onDiscard,
    this.onLog,
    this.onStart,
    this.onTick,
    this.now,
    this.scroll,
    this.sleepScore,
    this.hrvLast,
    this.rhrLast,
    this.week,
    this.strainPeak,
    this.dayStepper,
    this.dayStress,
    this.water,
    this.caffeine,
    this.bandBanner,
    this.tonight,
    this.order = kDefaultTodayOrder,
    this.hidden = const {},
    this.onArrange,
  });

  /// TAKT 14.11.: Reihenfolge der Abschnitte unter den Ringen.
  final List<TodaySection> order;

  /// Ausgeblendete Abschnitte aus „Heute anordnen“.
  final Set<TodaySection> hidden;

  /// Öffnet „Heute anordnen“. Null: kein Knopf.
  final VoidCallback? onArrange;

  /// TAKT 14.11.: empfohlene Bett- und Aufstehzeit für heute Nacht. Null:
  /// keine Zeile (vergangener Tag oder noch kein Schlafbedarf).
  final TonightRec? tonight;

  /// Feature 04, B2′: der höchste Strain heute, für den Batterie-Ring.
  final double? strainPeak;

  /// Optionaler Tages-Schalter in der Kopfzeile zwischen `takt` und Profil-Icon.
  final Widget? dayStepper;

  /// Optionaler Stressverlauf des gezeigten Tages.
  final DayStressAnalysis? dayStress;

  /// Optionale Wasser- & Koffein-Karten für den gezeigten Tag.
  final Widget? water;
  final Widget? caffeine;

  /// Optionaler Verbindungs- / Bluetooth-Hinweis ganz oben über den Ringen.
  final Widget? bandBanner;

  final HomeData data;
  final bool loading;
  final bool isToday;

  /// Feature 04, D6: die letzten sieben Tage der Batterie. Null oder ohne
  /// einen Tag mit Ladung: keine Wochenkarte.
  final List<BatteryDay>? week;

  /// Letzter gespeicherter Wert aus dem Verlauf (wie in der Detailansicht).
  /// Gilt nur, wenn die heutige Nacht noch keinen Wert hat, und trägt dann
  /// seinen Tag im Label (Gerätetest 0.2.0, G2).
  final ChartPoint? hrvLast, rhrLast;

  /// Feature 03, C11: Schlafscore der letzten Nacht. Mit Score zeigt der
  /// Schlafring ihn in der Farbe der Stufe, ohne bleibt er wie in A2.
  final NightScore? sleepScore;
  final Metric hrv;
  final Widget pulse;
  final List<ActivityItem> items;
  final String? busyActivityId;
  final DateTime? lastData;
  final bool syncing;
  final bool deriving;
  final int? wakeSec;
  final bool sleepRejected;
  final Widget? header;
  final List<Widget>? watch;
  final void Function(HomeRingKind)? onRing;

  /// TAKT 27.11.: Antippen des Batterie-Balkens bestätigt den erkannten Schlaf
  /// direkt, damit die Batterie sofort gerechnet wird. Null: der Balken öffnet
  /// wie bisher den Schlaf-Screen.
  final VoidCallback? onConfirmWake;

  /// Die Bestätigung läuft gerade, der Balken zeigt „Wird berechnet…“.
  final bool confirmingWake;
  final void Function(String)? onCard;
  final void Function(ActivityItem)? onOpen;
  final void Function(ActivityItem)? onConfirmNow;
  final void Function(ActivityItem)? onDiscard;
  final VoidCallback? onLog;
  final VoidCallback? onStart;
  final VoidCallback? onTick;
  final DateTime? now;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = TaktText.of(c);
    final l = AppLocalizations.of(c);
    final effectiveData = loading ? const HomeData() : data;
    final score = loading ? null : sleepScore?.score;
    final slept = effectiveData.sleepMin.value;
    final rings = [
      for (final k in HomeRingKind.values)
        if (k == HomeRingKind.recovery)
          batteryRing(effectiveData, l, t, strainPeak: loading ? null : strainPeak)
        else if (k == HomeRingKind.strain && effectiveData.strain.value != null)
          RingView(
            kind: k,
            label: ringViewOf(k, effectiveData, l).label,
            value: displayFixed(effectiveData.strain.value!, 1),
            frac: (effectiveData.strain.value! / 21).clamp(0, 1).toDouble(),
          )
        else if (k == HomeRingKind.sleep && score != null)
          RingView(
            kind: k,
            label: ringViewOf(k, effectiveData, l).label,
            value: '$score',
            sub: slept == null ? '' : t.hoursShort(durHm(slept)),
            frac: score / 100,
          )
        else
          ringViewOf(k, effectiveData, l),
    ];
    final colors = {
      HomeRingKind.recovery: Pult.orange,
      HomeRingKind.strain: p.ink,
      // Ohne Score neutral. Blau ist die Farbe für „gut“ und sprang beim
      // Laden auf Orange oder Rot um (Gerätetest 0.5.1).
      HomeRingKind.sleep: score != null ? sleepScore!.band!.fill : p.ink2,
    };
    final gaps = [
      for (final r in rings)
        if (r.why != null && r.why!.isNotEmpty) r.why!,
    ];
    return ListView(
      controller: scroll,
      padding: pad,
      children: [
        const SizedBox(height: S.x3),
        if (dayStepper == null)
          Row(
            children: [
              Text(kAppName.toLowerCase(), style: F.t2.copyWith(color: p.ink)),
              const SizedBox(width: S.x3),
              Expanded(
                child: MinuteTick(
                  onTick: onTick,
                  builder: (_) => StripeDodge(
                    line: true,
                    child: Text(
                      (syncing || deriving)
                          ? t.syncing
                          : freshnessText(lastData, now ?? taktNow(), t),
                      key: const ValueKey('takt-status'),
                      textAlign: TextAlign.end,
                      style: F.cap.copyWith(color: p.ink2),
                    ),
                  ),
                ),
              ),
              if (header != null) ...[const SizedBox(width: S.x3), header!],
            ],
          )
        else
          Row(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 86),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      kAppName.toLowerCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.t2.copyWith(color: p.ink),
                    ),
                    MinuteTick(
                      onTick: onTick,
                      builder: (_) {
                        final status = (syncing || deriving)
                            ? t.syncing
                            : freshnessText(lastData, now ?? taktNow(), t);
                        final child = StripeDodge(
                          line: true,
                          child: Text(
                            status,
                            key: const ValueKey('takt-status'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: F.cap.copyWith(color: p.ink2),
                          ),
                        );
                        return status.isEmpty
                            ? Visibility(visible: false, maintainState: true, child: child)
                            : child;
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: S.x2),
              Expanded(child: dayStepper!),
              if (header != null) ...[const SizedBox(width: S.x2), header!],
            ],
          ),
        ?bandBanner,
        const SizedBox(height: S.x3),
        Row(
          key: const ValueKey('takt-rings'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final r in rings)
              Expanded(
                child: () {
                  final morningFrac = r.kind == HomeRingKind.recovery && !loading
                      ? batteryMorningFrac(effectiveData)
                      : null;
                  final liquidFrac = r.kind == HomeRingKind.recovery &&
                          morningFrac != null &&
                          r.measured &&
                          !r.calibrating
                      ? r.frac
                      : null;
                  final extra = morningFrac != null
                      ? t.batteryOf((morningFrac * 100).round())
                      : null;
                  if (r.kind == HomeRingKind.recovery) {
                    return TaktLiquidDialRing(
                      r,
                      color: colors[r.kind]!,
                      onTap: onRing == null ? null : () => onRing!(r.kind),
                      liquidFrac: liquidFrac,
                      peakFrac: morningFrac,
                      extraSemantics: extra,
                    );
                  }
                  return DialRing(
                    r,
                    color: colors[r.kind]!,
                    onTap: onRing == null ? null : () => onRing!(r.kind),
                  );
                }(),
              ),
          ],
        ),
        MinuteTick(
          builder: (_) {
            final wait = loading
                ? null
                : batteryWaitStatus(
                    data: effectiveData,
                    isToday: isToday,
                    now: now ?? taktNow(),
                    wakeSec: wakeSec,
                    sleepRejected: sleepRejected,
                    syncing: syncing,
                    deriving: deriving,
                  );
            if (wait != null) {
              return Padding(
                padding: const EdgeInsets.only(top: S.x3),
                child: _BatteryWaitBar(
                  status: wait,
                  confirming: confirmingWake,
                  // Mit erkannter Aufwachzeit bestätigt der Tipp den Schlaf
                  // hier und die Batterie kommt sofort. Ohne Aufwachzeit gibt
                  // es nichts zu bestätigen, dann geht es zum Schlaf-Screen,
                  // wo man die Zeiten selbst setzt.
                  direct: wakeSec != null && onConfirmWake != null,
                  onConfirmSleep: confirmingWake || !wait.canConfirmSleep
                      ? null
                      : wakeSec != null && onConfirmWake != null
                          ? onConfirmWake
                          : onRing != null
                              ? () => onRing!(HomeRingKind.sleep)
                              : null,
                ),
              );
            }
            if (gaps.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: S.x2),
              child: StripeDodge(
                line: true,
                child: Text(gaps.first, style: F.cap.copyWith(color: p.ink2)),
              ),
            );
          },
        ),
        // TAKT 14.11.: Unter den Ringen in der Reihenfolge, die Felix gewählt
        // hat (Heute anordnen). Ausgeblendete Abschnitte werden übersprungen.
        for (final id in normalizeTodayOrder(order))
          if (!hidden.contains(id))
          ...switch (id) {
            TodaySection.tonight => [
              if (tonight != null && !loading) ...[
                const SizedBox(height: S.x3),
                KeyedSubtree(
                  key: const ValueKey('takt-tonight'),
                  child: _TonightCard(
                    rec: tonight!,
                    onTap: onRing == null ? null : () => onRing!(HomeRingKind.sleep),
                  ),
                ),
              ],
            ],
            TodaySection.pulse => [
              const SizedBox(height: S.x3),
              KeyedSubtree(key: const ValueKey('takt-pulse'), child: pulse),
            ],
            TodaySection.cards => [
              const SizedBox(height: S.x3),
              Row(
                key: const ValueKey('takt-cards'),
                children: [
                  Expanded(
                    child: _lastCard(
                      t,
                      t.hrv,
                      loading ? Metric.empty : hrv,
                      loading ? null : hrvLast,
                      'ms',
                      () => onCard?.call('hrv'),
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: _lastCard(
                      t,
                      t.restingHr,
                      effectiveData.rhr,
                      loading ? null : rhrLast,
                      '',
                      () => onCard?.call('resting_hr'),
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: _Card(
                      t.steps,
                      _num(effectiveData.steps, ''),
                      () => onCard?.call('steps'),
                    ),
                  ),
                ],
              ),
            ],
            TodaySection.water => [
              if (water != null) ...[
                const SizedBox(height: S.x3),
                KeyedSubtree(key: const ValueKey('takt-water'), child: water!),
              ],
            ],
            TodaySection.caffeine => [
              if (caffeine != null) ...[
                const SizedBox(height: S.x3),
                KeyedSubtree(key: const ValueKey('takt-caffeine'), child: caffeine!),
              ],
            ],
            TodaySection.stress => [
              if (dayStress != null && dayStress!.hasData) ...[
                const SizedBox(height: S.x3),
                TaktStressCard(analysis: dayStress!),
              ],
            ],
            TodaySection.watch => [
              if (watch != null) ...[const SizedBox(height: S.x3), ...watch!],
            ],
            TodaySection.activities => [
              const SizedBox(height: S.x5),
              KeyedSubtree(
                key: const ValueKey('takt-activities'),
                child: ActivityList(
                  items: items,
                  isPastDay: !isToday,
                  busyId: busyActivityId,
                  lastData: lastData,
                  syncing: syncing,
                  deriving: deriving,
                  now: now,
                  onOpen: onOpen,
                  onConfirmNow: isToday ? onConfirmNow : null,
                  onDiscard: onDiscard,
                  onLog: onLog,
                  onStart: onStart,
                ),
              ),
            ],
            // Feature 04, D6, ab 14.11. als Belastung & Erholung (wie WHOOP):
            // Strain und Morgenladung als Linien, Tage über dem Limit rot. Die
            // Belastung steht schon, solange die Batterie noch lernt.
            TodaySection.week => [
              if (week != null && week!.any((d) => d.morning != null || d.strain != null)) ...[
                const SizedBox(height: S.x5),
                TaktLoadRecoveryWeek(days: week!, today: now ?? taktNow()),
              ],
            ],
          },
        if (onArrange != null) ...[
          const SizedBox(height: S.x5),
          Center(
            child: Pressable(
              key: const ValueKey('takt-arrange'),
              onTap: onArrange!,
              semanticLabel: t.arrange,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
                child: Text(t.arrange, style: F.cap.copyWith(color: p.ink2)),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Karte mit dem heutigen Wert, sonst dem letzten aus dem Verlauf samt Tag.
  Widget _lastCard(
    TaktText t,
    String label,
    Metric today,
    ChartPoint? last,
    String unit,
    VoidCallback onTap,
  ) {
    if (today.value != null || last == null) return _Card(label, _num(today, unit), onTap);
    final at = DateTime.fromMillisecondsSinceEpoch(last.t * 1000);
    final n = now ?? taktNow();
    final isToday = at.year == n.year && at.month == n.month && at.day == n.day;
    final v = displayFixed(last.v, 0);
    return _Card(
      isToday ? label : '$label, ${t.dayOf(at, n)}',
      unit.isEmpty ? v : '$v $unit',
      onTap,
    );
  }

  static String _num(Metric m, String unit) {
    final v = m.value;
    if (v == null) return '–';
    final n = displayFixed(v, 0);
    return unit.isEmpty ? n : '$n $unit';
  }
}

/// Bett- und Aufstehzeit, Minuten nach Mitternacht.
typedef TonightRec = ({int bed, int wake});

/// TAKT 14.11.: Wann heute ins Bett, damit der Schlafbedarf reicht. Dieselbe
/// Empfehlung wie unten im Schlaf-Tab; Antippen öffnet den Schlaf.
class _TonightCard extends StatelessWidget {
  const _TonightCard({required this.rec, this.onTap});
  final TonightRec rec;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = TaktText.of(c);
    Widget part(String label, int min) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StripeDodge(child: Text(formatClockMinute(min), style: Pult.digits(32, p.ink))),
          const SizedBox(height: S.x1),
          Text(label, style: F.cap.copyWith(color: p.ink2)),
        ],
      ),
    );
    return Pressable(
      onTap: onTap ?? () {},
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x4),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: R.rSm,
          border: Border(
            top: BorderSide(color: p.line),
            left: BorderSide(color: p.line),
            right: BorderSide(color: p.line),
            bottom: BorderSide(color: p.line, width: 3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.tonightTitle, style: F.cap.copyWith(color: p.ink2)),
            const SizedBox(height: S.x2),
            Row(
              children: [
                part(t.toBed, rec.bed),
                const SizedBox(width: S.x3),
                part(t.getUp, rec.wake),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.label, this.value, this.onTap);
  final String label, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x4),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: R.rSm,
          border: Border(
            top: BorderSide(color: p.line),
            left: BorderSide(color: p.line),
            right: BorderSide(color: p.line),
            bottom: BorderSide(color: p.line, width: 3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StripeDodge(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: Pult.digits(32, p.ink)),
              ),
            ),
            const SizedBox(height: S.x1),
            Text(label, style: F.cap.copyWith(color: p.ink2)),
          ],
        ),
      ),
    );
  }
}

/// Feature 08, T1 und T2: Was das Antippen eines Trainings öffnet. Ein
/// gespeichertes Training öffnet seine Übersicht. Eine nicht gespeicherte
/// Erkennung oder ein Training, das sich nicht laden lässt, ergibt null, dann
/// bleibt es bei der Sportart-Wahl.
Future<Widget?> taktWorkoutTarget(
  ActivityItem item,
  Future<ActivityResult?> Function(String id) load, {
  double? weightKg,
}) async {
  if (item.suggestion != null) return null;
  try {
    final r = await load(item.id);
    return r == null ? null : ActivitySummary(r, weightKg: weightKg);
  } catch (_) {
    return null;
  }
}

/// Fortschrittsbalken unter den Ringen, solange die morgendliche Batterie noch
/// auf die 30-Minuten-Wachbestätigung oder den Band-Sync wartet.
class _BatteryWaitBar extends StatelessWidget {
  const _BatteryWaitBar({
    required this.status,
    this.onConfirmSleep,
    this.direct = false,
    this.confirming = false,
  });

  final BatteryWaitStatus status;
  final VoidCallback? onConfirmSleep;

  /// Der Tipp rechnet die Batterie direkt (statt den Schlaf-Screen zu öffnen).
  final bool direct;
  final bool confirming;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final rem = status.remainingMin;
    // Nichts läuft und es gibt keine Nacht: kein Balken, der Fortschritt vorgibt.
    final idle =
        status.noNight && !status.syncing && !status.deriving && !confirming;
    final rightLabel = confirming
        ? (de ? 'Wird berechnet…' : 'Calculating…')
        : rem != null && rem > 0
        ? (de ? 'noch ~$rem Min' : '~$rem min left')
        : status.syncing
            ? (de ? 'Band synct…' : 'Syncing band…')
            : (de ? 'Wird berechnet…' : 'Calculating…');

    return Surface(
      key: const ValueKey('takt-battery-wait'),
      onTap: onConfirmSleep,
      pad: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Pult.orange,
                ),
              ),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(
                  idle
                      ? (de ? 'Noch keine Nacht erkannt' : 'No night found yet')
                      : (de ? 'Batterie wird berechnet' : 'Calculating battery'),
                  style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                ),
              ),
              if (!idle) ...[
                const SizedBox(width: S.x2),
                StripeDodge(
                  line: true,
                  align: 1,
                  child: Text(
                    rightLabel,
                    key: const ValueKey('takt-battery-wait-eta'),
                    style: F.cap.copyWith(
                      color: Pult.orangeFor(p.dark),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (!idle) ...[
            const SizedBox(height: S.x2),
            ClipRRect(
              borderRadius: R.rPill,
              child: LinearProgressIndicator(
                key: const ValueKey('takt-battery-wait-bar'),
                value: status.progress,
                minHeight: 6,
                backgroundColor: p.track,
                valueColor: const AlwaysStoppedAnimation<Color>(Pult.orange),
              ),
            ),
          ],
          if (onConfirmSleep != null) ...[
            const SizedBox(height: S.x2),
            StripeDodge(
              line: true,
              child: Text(
                direct
                    ? (de
                        ? 'Fertig nach 30 Min Wachzeit · Tippen, wenn du wach bist'
                        : 'Ready after 30 min awake · Tap if you are up')
                    : (de
                        ? 'Tippen, um die Schlafzeiten zu setzen'
                        : 'Tap to set your sleep times'),
                style: F.over.copyWith(color: p.ink3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
