// Feature 25 – Texte für Saison, Import und Zeitleiste (Deutsch/Englisch).
import 'package:flutter/widgets.dart';

import '../booklet/booklet_text.dart';
import '../gpx/gpx_read.dart' show GpxProblem;
import '../ski_live_view.dart' show formatSkiDist, formatSkiVert, skiVertUnit;
import '../ski_models.dart';

class SkiDayText {
  const SkiDayText(this.t);
  final BookletText t;

  static SkiDayText of(BuildContext c) => SkiDayText(BookletText.of(c));

  String _(String german, String english) => t.de ? german : english;

  // ── Werte ────────────────────────────────────────────────────────────────

  String drop(double m) => formatSkiVert(m, t.units);
  String get dropUnit => skiVertUnit(t.units);
  String vertical(double m) => '${drop(m)} $dropUnit';
  String dist(double m) => formatSkiDist(m, t.units);
  String get distUnit => t.units?.distanceUnit ?? 'km';

  static const _de = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  static const _en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String day(int ms, {bool year = false}) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${(t.de ? _de : _en)[d.weekday - 1]} ${t.day(ms, year: year)}';
  }

  /// `10:42:05`
  String second(int ms) {
    final s = DateTime.fromMillisecondsSinceEpoch(ms).second;
    return '${t.time(ms)}:${s.toString().padLeft(2, '0')}';
  }

  String duration(int ms) {
    final sec = ms ~/ 1000;
    if (sec < 60) return '$sec s';
    final min = (sec / 60).round();
    return min < 60 ? '$min min' : '${min ~/ 60} h ${min % 60} min';
  }

  String runs(int n) => t.de
      ? '$n ${n == 1 ? 'Abfahrt' : 'Abfahrten'}'
      : '$n ${n == 1 ? 'run' : 'runs'}';

  // ── Saison ───────────────────────────────────────────────────────────────

  String get season => _('Skisaison', 'Ski season');
  String get seasonSub =>
      _('Alle Skitage auf einen Blick', 'All ski days at a glance');
  String get vert => _('Höhenmeter', 'Vertical');
  String get days => _('Skitage', 'Ski days');
  String get km => _('Pisten-$distUnit', 'Downhill $distUnit');
  String get runsTitle => _('Abfahrten', 'Runs');
  String get top => _('Top-Speed', 'Top speed');
  String lifts(int n) => t.dayLifts(n);
  String on(int ms) => _('am ${t.day(ms)}', 'on ${t.day(ms)}');
  String perDay(String v) => _('Ø $v am Tag', 'avg $v a day');
  String get daysOver => _('SKITAGE', 'SKI DAYS');
  String get noGps => _('ohne GPS', 'no GPS');
  String get noDays => _('Noch kein Skitag', 'No ski days yet');
  String get noDaysWhy => _(
      'Starte beim nächsten Mal das Workout Skifahren oder Snowboarden, oder '
          'übernimm einen Tag aus einer anderen App.',
      'Start the Skiing or Snowboarding workout next time, or bring in a day '
          'from another app.');
  String get noDaysSeason =>
      _('In dieser Saison noch kein Skitag.', 'No ski days this season yet.');
  String get cannotOpen => _('Das Training lässt sich gerade nicht öffnen.',
      'This workout cannot be opened right now.');

  // ── Import ───────────────────────────────────────────────────────────────

  String get import => _('Skitag aus Datei übernehmen', 'Import a ski day');
  String get importWhy => _(
      'In Slopes und vielen anderen Apps lässt sich ein Skitag als GPX-Datei '
          'exportieren. Die Datei bleibt auf dem Handy.',
      'Slopes and many other apps can export a ski day as a GPX file. The file '
          'stays on this phone.');
  String get importing => _('Lese den Skitag …', 'Reading the ski day …');
  String imported(String day, int runs, int lifts) => _(
      'Skitag vom $day übernommen: ${this.runs(runs)}, ${this.lifts(lifts)}',
      'Ski day of $day imported: ${this.runs(runs)}, ${this.lifts(lifts)}');
  String known(String day) => _('Der Skitag vom $day ist schon da.',
      'The ski day of $day is already here.');
  String get view => _('Ansehen', 'View');
  String get overlapTitle =>
      _('An dem Tag gibt es schon einen Skitag', 'There is already a ski day');
  String overlapWhy(String from, String to) => _(
      'Von $from bis $to Uhr ist schon einer gespeichert. Behältst du beide, '
          'zählen die Abfahrten doppelt.',
      'One is already saved from $from to $to. If you keep both, the runs '
          'count twice.');
  String get keepBoth => _('Beide behalten', 'Keep both');
  String get cancel => _('Abbrechen', 'Cancel');
  String problem(GpxProblem p) => switch (p) {
        GpxProblem.broken => _(
            'Takt kann die Datei nicht lesen. Exportiere den Skitag nochmal, '
                'und zwar als GPX.',
            'Takt cannot read this file. Export the ski day again, as GPX.'),
        GpxProblem.noTrack => _(
            'In der Datei steckt kein aufgezeichneter Weg.',
            'There is no recorded track in this file.'),
        GpxProblem.noTime => _(
            'In der Datei fehlen die Uhrzeiten. Tempo und Dauer wären geraten.',
            'The file has no times. Speed and duration would be guesses.'),
        GpxProblem.noRun => _('In der Datei steckt keine Abfahrt.',
            'There is no downhill run in this file.'),
        GpxProblem.tooBig => _('Die Datei ist zu groß für einen Skitag.',
            'The file is too big for a ski day.'),
      };
  String get nothingChanged =>
      _('Nichts übernommen', 'Nothing was imported');
  String source(String app) => app.isEmpty
      ? _('Importiert', 'Imported')
      : _('Importiert aus $app', 'Imported from $app');

  // ── Zeitleiste ───────────────────────────────────────────────────────────

  String get timeline => _('Zeitleiste', 'Timeline');
  String get editTimeline => _('Zeitleiste bearbeiten', 'Edit timeline');
  String get editWhy => _('Lift falsch erkannt? Heimfahrt mit drauf?',
      'Wrong lift? Drive home recorded?');
  String get edited => _('Von dir korrigiert', 'Corrected by you');
  String get timelineHint => _(
      'Tippe auf einen Abschnitt, um ihn umzustellen, zu kürzen oder zu '
          'löschen.',
      'Tap a section to change, shorten or delete it.');
  String kind(SkiSegmentKind k) => switch (k) {
        SkiSegmentKind.downhill => _('Abfahrt', 'Run'),
        SkiSegmentKind.lift => _('Lift', 'Lift'),
        SkiSegmentKind.pause => _('Pause', 'Break'),
      };
  String run(int n) => '${kind(SkiSegmentKind.downhill)} $n';
  String get lost => _('Kein GPS', 'No GPS');
  String get deleted => _('Gelöscht', 'Deleted');
  String get undelete => _('Zurückholen', 'Bring back');
  String get was => _('Das war', 'This was');
  String get part => _('Zieh die Griffe, um nur einen Teil zu wählen.',
      'Drag the handles to pick only a part.');
  String get from => _('Anfang', 'Start');
  String get to => _('Ende', 'End');
  String get keepPart =>
      _('Auf diesen Teil kürzen', 'Shorten to this part');
  String get deleteAll => _('Abschnitt löschen', 'Delete section');
  String get deletePart => _('Diesen Teil löschen', 'Delete this part');
  String get deleteRest => _('Ab hier alles löschen', 'Delete everything after');
  String get deleteRestWhy => _('zum Beispiel die Fahrt nach Hause',
      'for example the drive home');
  String get changed => _('Neu gerechnet.', 'Recalculated.');
  String get undo => _('Rückgängig', 'Undo');
  String get nothingLeft => _(
      'So bliebe vom Skitag nichts übrig. Lösch lieber das ganze Training.',
      'Nothing of the ski day would be left. Delete the workout instead.');
  String get restore =>
      _('Original wiederherstellen', 'Restore original');
  String get restoreTitle => _('Original wiederherstellen?', 'Restore original?');
  String get restoreWhy => _('Alle deine Korrekturen an diesem Skitag gehen weg.',
      'All your corrections to this ski day are removed.');
  String get restoreYes => _('Wiederherstellen', 'Restore');
  String get loadNote => _(
      'Belastung und Kalorien gelten weiter für die ganze Aufnahme.',
      'Strain and calories still cover the whole recording.');
}
