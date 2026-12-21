// Feature 03: alles, was der Takt-Kopf des Schlaf-Tabs zeigt, als reines
// Modell. [buildSleepView] rechnet ohne Datenbank (testbar), [loadTaktSleep]
// holt die Werte aus dem Repository und schreibt die Tagesnotiz.

import '../../data/local_repository.dart';
import '../../ui2/screens/home_screen.dart' show envValue, pointsOf;
import '../../ui2/screens/sleep_detail.dart' show SleepData;
import '../../ui2/charts.dart' show SleepStage;
import '../now.dart';
import 'night_log.dart';
import 'sleep_score.dart';

/// Eine Nacht in der Siebener-Reihe.
class NightBar {
  const NightBar(this.day, this.score);
  final String day;
  final int? score;
}

/// Eine Nacht im Regelmäßigkeitsdiagramm. Zeiten in Minuten ab 20:00 des
/// Vorabends, damit eine Nacht als ein Balken von oben nach unten läuft.
class WeekNight {
  const WeekNight(this.day, {this.bed, this.wake, this.bedRec, this.wakeRec});
  final String day;
  final int? bed, wake, bedRec, wakeRec;
}

/// Ein Abschnitt der Nacht, als Anteil 0…1 des Fensters im Bett.
class Run {
  const Run(this.from, this.to);
  final double from, to;
}

class TaktSleepView {
  const TaktSleepView({
    this.day,
    this.score = const NightScore(reason: NoScore.noNight),
    this.sleptMin,
    this.needMin,
    this.needParts,
    this.inBedMin,
    this.awakeMin,
    this.onsetTs,
    this.wakeTs,
    this.effPct,
    this.awakenings,
    this.regularity,
    this.regularity7,
    this.regularity28,
    this.regularityPrevDay,
    this.nights = const [],
    this.week = const [],
    this.bedRecTonight,
    this.wakeRecTonight,
    this.asleep = const [],
    this.awake = const [],
  });

  /// Der Tag, an dessen Morgen die Nacht endete. `null`: keine Nacht.
  final String? day;
  final NightScore score;
  final int? sleptMin, needMin, inBedMin, awakeMin, onsetTs, wakeTs;

  /// Teile des Bedarfs, wenn die Notiz vom Vortag da ist.
  final NightNote? needParts;
  final double? effPct, awakenings;

  /// Regelmäßigkeit (50/50 aus 7 und 28 Tagen, bzw. vorhandenes Fenster)
  /// plus die drei einzelnen Fenster zur Anzeige.
  final int? regularity, regularity7, regularity28, regularityPrevDay;
  final List<NightBar> nights;
  final List<WeekNight> week;
  final int? bedRecTonight, wakeRecTonight;
  final List<Run> asleep, awake;

  bool get hasNight => day != null && sleptMin != null;
}

int? _noon(String day) {
  final d = DateTime.tryParse('$day 12:00:00');
  return d == null ? null : d.millisecondsSinceEpoch ~/ 1000;
}

double? _at(Object? chart, String day) {
  final noon = _noon(day);
  if (noon == null) return null;
  for (final p in pointsOf(chart)) {
    if (p.t == noon) return p.v.toDouble();
  }
  return null;
}

/// Minuten ab 20:00 des Vorabends von [day] für den Zeitpunkt [ts].
int? _sinceEvening(String day, int? ts) {
  if (ts == null) return null;
  final d = DateTime.parse(day);
  final evening = DateTime(d.year, d.month, d.day - 1, 20);
  return DateTime.fromMillisecondsSinceEpoch(ts * 1000).difference(evening).inMinutes;
}

/// Eine Uhrzeit (Minuten nach Mitternacht) auf derselben Achse.
int? _clockSinceEvening(int? minOfDay) {
  if (minOfDay == null) return null;
  return minOfDay >= 20 * 60 ? minOfDay - 20 * 60 : minOfDay + 4 * 60;
}

class _SriPairEntry {
  const _SriPairEntry(this.date, this.sri, this.agreement, this.cases);
  final String date;
  final double sri;
  final double? agreement, cases;
}

class _RegularityWindow {
  const _RegularityWindow({this.combined, this.week, this.month, this.prevDay});
  final double? combined, week, month, prevDay;
}

final _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

List<_SriPairEntry> _sriPairs(Object? regularityEnv) {
  final v = envValue(regularityEnv);
  final byDate = <String, _SriPairEntry>{};
  for (final p in (v?['pairs'] as List?) ?? const []) {
    if (p is! Map) continue;
    final date = p['date'];
    if (date is! String || !_isoDay.hasMatch(date)) continue;
    final parsed = DateTime.tryParse(date);
    if (parsed == null || dayLabel(parsed) != date) continue;
    final ag = p['agreement'];
    final ca = p['cases'];
    final sri = p['sri'];
    if (ag == null && ca == null) {
      if (sri is! num || !sri.isFinite || sri < -100 || sri > 100) continue;
      byDate[date] = _SriPairEntry(date, sri.toDouble(), null, null);
      continue;
    }
    if (ag is! num ||
        ca is! num ||
        !ag.isFinite ||
        !ca.isFinite ||
        ag < 0 ||
        ca <= 0 ||
        ag > ca) {
      continue;
    }
    final computed = 200.0 * ag / ca - 100.0;
    final val = (sri is num && sri.isFinite && sri >= -100 && sri <= 100)
        ? sri.toDouble()
        : computed;
    byDate[date] = _SriPairEntry(date, val, ag.toDouble(), ca.toDouble());
  }
  return byDate.values.toList();
}

String _daysBefore(String day, int days) {
  final d = DateTime.parse(day);
  final shifted = DateTime.utc(d.year, d.month, d.day - days);
  return '${shifted.year.toString().padLeft(4, '0')}-'
      '${shifted.month.toString().padLeft(2, '0')}-'
      '${shifted.day.toString().padLeft(2, '0')}';
}

double? _windowSri(List<_SriPairEntry> pairs, String from, String to) {
  final matched = [
    for (final p in pairs)
      if (p.date.compareTo(from) >= 0 && p.date.compareTo(to) <= 0) p,
  ];
  if (matched.isEmpty) return null;
  final allWeighted = matched.every((p) => p.agreement != null && p.cases != null);
  if (allWeighted) {
    var ag = 0.0, ca = 0.0;
    for (final p in matched) {
      ag += p.agreement!;
      ca += p.cases!;
    }
    if (ca <= 0) return null;
    return 200.0 * ag / ca - 100.0;
  }
  var sum = 0.0;
  for (final p in matched) {
    sum += p.sri;
  }
  return sum / matched.length;
}

_RegularityWindow _regularityFor(List<_SriPairEntry> pairs, String day) {
  final r7 = _windowSri(pairs, _daysBefore(day, 6), day);
  final r28 = _windowSri(pairs, _daysBefore(day, 27), day);
  final rPrev = _windowSri(pairs, day, day);
  final combined =
      (r7 != null && r28 != null) ? 0.5 * r7 + 0.5 * r28 : (r28 ?? r7);
  return _RegularityWindow(combined: combined, week: r7, month: r28, prevDay: rPrev);
}

List<Run> _runs(List<SleepStage?> cols, bool Function(SleepStage s) keep) {
  final out = <Run>[];
  int? start;
  for (var i = 0; i <= cols.length; i++) {
    final s = i < cols.length ? cols[i] : null;
    final on = s != null && keep(s);
    if (on && start == null) start = i;
    if (!on && start != null) {
      out.add(Run(start / cols.length, i / cols.length));
      start = null;
    }
  }
  return out;
}

int? _round(num? v) => v?.round();

TaktSleepView buildSleepView({
  required SleepData d,
  required Map<String, dynamic> insights,
  required Object? sleepChart,
  required Object? effChart,
  required List<Map<String, dynamic>> windows,
  required Map<String, NightNote> log,
}) {
  final day = d.day;
  final coach = insights['sleep_coach'];
  final coachMap = coach is Map ? coach : const {};
  final needSec = envValue(coachMap['need'])?['need_sec'] as num?;
  final needNow = needSec == null ? null : (needSec / 60).round();
  final strainNow = _round(coachMap['strain_bonus_min'] as num?);
  final napNow = _round(coachMap['nap_credit_min'] as num?);
  final bedTonight = _round(envValue(coachMap['bedtime'])?['bedtime_min_of_day'] as num?);
  final wakeTonight = _round(envValue(coachMap['wake'])?['wake_min_of_day'] as num?);
  final pairs = _sriPairs(insights['regularity']);

  if (day == null) {
    return TaktSleepView(bedRecTonight: bedTonight, wakeRecTonight: wakeTonight);
  }
  final n = d.night;
  final slept = _round(n['duration_min'] as num?);
  final eff = (n['efficiency'] as num?) == null ? null : (n['efficiency'] as num) * 100;

  NightScore scoreFor(String x, {num? dur, num? effPct, _RegularityWindow? reg}) {
    final need = needForNight(x, log, needNow: needNow, strainNowMin: strainNow, napNowMin: napNow);
    return scoreNight(
      durationMin: dur ?? _at(sleepChart, x),
      needMin: need.needMin,
      efficiencyPct: effPct ?? _at(effChart, x),
      regularity: (reg ?? _regularityFor(pairs, x)).combined,
    );
  }

  final regToday = _regularityFor(pairs, day);
  final need = needForNight(day, log, needNow: needNow, strainNowMin: strainNow, napNowMin: napNow);
  final score = scoreFor(day, dur: slept, effPct: eff, reg: regToday);

  final days = <String>[day];
  while (days.length < 7) {
    days.insert(0, prevDay(days.first));
  }
  final nights = [
    for (final x in days)
      NightBar(x, x == day ? score.score : scoreFor(x).score),
  ];

  final byDate = {for (final w in windows) w['date']?.toString(): w};
  final week = [
    for (final x in days.skip(1))
      WeekNight(
        x,
        bed: _sinceEvening(x, x == day ? n['onset_ts'] as int? : byDate[x]?['onset_ts'] as int?),
        wake: _sinceEvening(x, x == day ? n['wake_ts'] as int? : byDate[x]?['wake_ts'] as int?),
        bedRec: _clockSinceEvening(log[prevDay(x)]?.bedRec),
        wakeRec: _clockSinceEvening(log[prevDay(x)]?.wakeRec),
      ),
  ];

  final cols = SleepData.stagesOf(n.cast<String, Object?>());
  return TaktSleepView(
    day: day,
    score: score,
    sleptMin: slept,
    needMin: need.needMin,
    needParts: need.note,
    inBedMin: _round(n['in_bed_min'] as num?),
    awakeMin: _round(n['awake_min'] as num?),
    onsetTs: n['onset_ts'] as int?,
    wakeTs: n['wake_ts'] as int?,
    effPct: eff?.toDouble(),
    awakenings: d.awakenings,
    regularity: _round(regToday.combined),
    regularity7: _round(regToday.week),
    regularity28: _round(regToday.month),
    regularityPrevDay: _round(regToday.prevDay),
    nights: nights,
    week: week,
    bedRecTonight: bedTonight,
    wakeRecTonight: wakeTonight,
    asleep: _runs(cols, (s) => s != SleepStage.awake),
    awake: _runs(cols, (s) => s == SleepStage.awake),
  );
}

/// Liest alles für den Takt-Kopf und schreibt die heutige Tagesnotiz.
Future<TaktSleepView> loadTaktSleep(LocalRepository repo, {String? want}) async {
  final d = await SleepData.load(repo, want: want);
  final insights = await repo.getInsights();
  final coach = insights['sleep_coach'];
  final c = coach is Map ? coach : const {};
  final needSec = envValue(c['need'])?['need_sec'] as num?;
  final debtH = envValue(insights['sleep_debt'])?['debt_hours'] as num?;
  if (needSec != null) {
    TaktNightLog.record(
      dayLabel(taktNow()),
      NightNote(
        needMin: (needSec / 60).round(),
        // TAKT 14.11.: Im Bedarf steckt nur der heutige Anteil der Schuld.
        debtMin: (c['debt_tonight_min'] as num?)?.round() ??
            (debtH == null ? null : (debtH * 60).round()),
        strainMin: (c['strain_bonus_min'] as num?)?.round(),
        napMin: (c['nap_credit_min'] as num?)?.round(),
        bedRec: (envValue(c['bedtime'])?['bedtime_min_of_day'] as num?)?.round(),
        wakeRec: (envValue(c['wake'])?['wake_min_of_day'] as num?)?.round(),
      ),
    );
  }
  return buildSleepView(
    d: d,
    insights: insights,
    sleepChart: await repo.getChart('sleep'),
    effChart: await repo.getChart('efficiency'),
    windows: await repo.sleepWindows(days: 8),
    log: TaktNightLog.read(),
  );
}
