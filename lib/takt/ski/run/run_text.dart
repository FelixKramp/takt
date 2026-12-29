// Feature 23 – Texte der Abfahrts-Seite (Deutsch/Englisch).
import 'package:flutter/widgets.dart';

import '../booklet/booklet_text.dart';

class RunText {
  const RunText(this.t);
  final BookletText t;

  static RunText of(BuildContext c) => RunText(BookletText.of(c));

  String _(String german, String english) => t.de ? german : english;

  bool get imperial => t.units?.isImperial == true;

  String title(int n) => _('Abfahrt $n', 'Run $n');
  String get open => _('Abfahrt ansehen', 'View run');
  String openRun(int n) => _('Abfahrt $n ansehen', 'View run $n');

  String get play => _('Abspielen', 'Play');
  String get pause => _('Anhalten', 'Pause');
  String get altitude => _('Höhe', 'Altitude');
  String get slope => _('Gefälle', 'Pitch');
  String get pulse => _('Puls', 'Pulse');

  String get course => _('VERLAUF', 'PROFILE');
  String get speed => _('Tempo', 'Speed');
  String get blue => _('unter 14°', 'under 14°');
  String get red => '14–22°';
  String get black => _('ab 22°', '22° and up');
  String get start => _('Start', 'Start');
  String get finish => _('Ziel', 'Finish');
  String get gapNote => _('Offene Stellen: Dort hatte das Handy kein GPS.',
      'Open parts: the phone had no GPS there.');

  String get fastest => _('Schnellste Stelle', 'Fastest point');
  String get steepest => _('Steilste Stelle', 'Steepest point');
  String get halt => _('Längster Halt', 'Longest stop');
  String after(double m) => _('nach ${t.length(m)}', 'after ${t.length(m)}');

  String get top => _('Top', 'Top');
  String get avg => 'Ø';
  String get duration => _('Dauer', 'Time');
  String get drop => _('Höhenmeter', 'Vertical');
  String get length => _('Länge', 'Length');
  String get avgSlope => _('Ø Gefälle', 'Avg pitch');
  String get maxSlope => _('Max. Gefälle', 'Max pitch');
  String get avgPulse => _('Ø Puls', 'Avg pulse');
  String get maxPulse => _('Max. Puls', 'Max pulse');
  String get turns => _('Schwünge', 'Turns');
  String get radius => _('Ø Radius', 'Avg radius');
  String get force => _('Max. G-Kraft', 'Max g-force');
  String get jumps => _('Sprünge', 'Jumps');

  String get howFast => _('SO SCHNELL WARST DU', 'YOUR SPEED');

  String rank(int n, int of) => _('Platz $n von $of', '$n of $of');

  /// Grenzen der Tempobereiche in der eingestellten Einheit.
  List<int> get limits => imperial ? const [10, 20, 30] : const [20, 35, 50];
  List<double> get limitsMps =>
      [for (final v in limits) v / (imperial ? 2.236936 : 3.6)];
  List<String> get bands => [
        '0–${limits[0]}',
        '${limits[0]}–${limits[1]}',
        '${limits[1]}–${limits[2]}',
        '${limits[2]}+',
      ];
}
