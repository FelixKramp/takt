// Texte von Takt. Deutsch und Englisch, alles andere fällt auf Englisch zurück.
import 'package:flutter/widgets.dart';

class TaktText {
  const TaktText(this.de);
  final bool de;

  static TaktText of(BuildContext c) =>
      TaktText(Localizations.localeOf(c).languageCode == 'de');

  String get live => de ? 'bpm live' : 'bpm live';
  // TAKT 14.11.: Bettzeit-Karte auf Heute.
  String get tonightTitle => de ? 'Heute Nacht, damit dein Schlaf reicht' : 'Tonight, to get the sleep you need';
  String get toBed => de ? 'ins Bett' : 'to bed';
  String get getUp => de ? 'aufstehen' : 'get up';
  // TAKT 14.11.: Heute anordnen.
  String get arrange => de ? 'Heute anordnen' : 'Arrange Today';
  String get arrangeReset => de ? 'Zurücksetzen' : 'Reset';
  String get arrangeHint => de
      ? 'Halten und ziehen. Batterie, Strain und Schlaf bleiben oben.'
      : 'Hold and drag. Battery, strain and sleep stay on top.';
  String get sectionTonight => de ? 'Bettzeit heute Nacht' : 'Bedtime tonight';
  String get sectionPulse => de ? 'Puls live' : 'Live pulse';
  String get sectionCards => de ? 'HRV, Ruhepuls, Schritte' : 'HRV, resting HR, steps';
  String get sectionWater => de ? 'Wasser' : 'Water';
  String get sectionCaffeine => de ? 'Koffein' : 'Caffeine';
  String get sectionStress => de ? 'Tages-Stress' : 'Daily stress';
  String get sectionWatch => de ? 'Hinweise zum Körper' : 'Body notes';
  String get sectionActivities => de ? 'Aktivitäten' : 'Activities';
  String get sectionWeek => de ? 'Belastung & Erholung' : 'Strain & recovery';
  String lastAt(String time) => de ? 'zuletzt um $time' : 'last at $time';
  String get notConnected => de ? 'Band nicht verbunden' : 'Band not connected';
  String get firmwareLocked =>
      de ? 'Firmware 50.43 sperrt Daten' : 'Firmware 50.43 locks data';
  String get chargingNoLiveHr => de ? 'Lädt · kein Live-Puls' : 'Charging · no live HR';
  String get notWorn => de ? 'Band nicht angelegt' : 'Band not on your wrist';
  String get noLiveHr => de ? 'Kein Live-Puls' : 'No live pulse';
  String get notPaired => de ? 'Noch kein Band gekoppelt' : 'No band paired yet';
  String get pairBand => de ? 'Band koppeln' : 'Pair a band';
  String get pulseTrace =>
      de ? 'Pulsverlauf der letzten Messwerte' : 'Recent heart rate readings';

  String get activities => de ? 'Aktivitäten' : 'Activities';
  String get detected => de ? 'erkannt' : 'detected';
  String get training => 'Training';
  String get waitingForPulse => de ? 'Warte auf den Puls …' : 'Waiting for your pulse…';
  String get noActivities => de
      ? 'Heute noch nichts erkannt. War da ein Training?'
      : 'Nothing detected yet today. Did you train?';
  String get noActivitiesPastDay => de
      ? 'Keine Trainings an diesem Tag aufgezeichnet.'
      : 'No workouts recorded for this day.';
  String get startWorkout => de ? 'Workout starten' : 'Start a workout';
  String get logWorkout => de ? 'Workout nachtragen' : 'Log a workout';
  // Feature 08, T8: Kopf des Nachtragens, klein geschrieben wie alle Köpfe.
  String get logWorkoutHead => de ? 'training nachtragen' : 'log a workout';
  String get retimeHead => de ? 'zeiten ändern' : 'change the times';
  // Feature 04: Batterie.
  String get battery => de ? 'Batterie' : 'Battery';
  String get batteryHead => de ? 'batterie' : 'battery';
  String batteryOf(int pct) => de ? 'von $pct %' : 'of $pct%';
  String batteryMorning(int pct) => de ? 'von $pct % am Morgen' : 'of $pct% this morning';
  String get strainPending => de ? 'Belastung noch nicht berechnet' : 'Strain not scored yet';
  String get batteryToday => de ? 'Verlauf heute' : 'Today';
  String get batteryMorningRow => de ? 'Ladung am Morgen' : 'Charge this morning';
  String get batteryStrainRow => de ? 'Höchste Belastung heute' : 'Peak strain today';
  String get batteryNowRow => de ? 'Stand jetzt' : 'Left now';
  String get batteryRule => de
      ? 'Die Batterie startet mit deiner Erholung. Belastung zieht ab: wenig Belastung wenig, '
          'viel Belastung überproportional. Stand = Ladung × (1 − (Strain ÷ 21)^1,5).'
      : 'The battery starts at your recovery. Strain drains it: a little strain a little, '
          'a lot of strain disproportionately more. Left = charge × (1 − (strain ÷ 21)^1.5).';
  String get batteryWhy => de ? 'So entsteht die Ladung' : 'Where the charge comes from';
  String get batteryWeek => de ? 'Woche' : 'Week';
  String get batteryWeekHelp => de
      ? 'Hell die Ladung am Morgen, voll der Rest am Abend.'
      : 'Light is the morning charge, solid what was left in the evening.';
  // TAKT 14.11.: Belastung & Erholung.
  String get loadRecovery => de ? 'Belastung & Erholung' : 'Strain & recovery';
  String get loadLegend => de ? 'Belastung (0–21)' : 'Strain (0–21)';
  String get chargeLegend => de ? 'Batterie am Morgen' : 'Morning charge';
  String get batteryLeftLegend => de ? 'Batterie-Rest' : 'Battery left';
  String get loadNoneOver => de
      ? 'Kein Tag über dem Limit: Abends blieben überall mindestens 20 % übrig.'
      : 'No day over the limit: at least 20 % was left every evening.';
  String get loadNoCharge => de
      ? 'Die Batterie lernt noch. Sobald sie steht, zeigt die Karte, an welchen Tagen du über dem Limit warst.'
      : 'The battery is still learning. Once it is set, this card shows the days you went over the limit.';
  String batteryOver(String days) =>
      de ? 'Mehr belastet als erholt: $days' : 'Strained more than recovered: $days';
  String weekdayShort(DateTime d) => (de
      ? const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So']
      : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])[d.weekday - 1];

  // Feature 09.
  String get pickSportHead => de ? 'sportart wählen' : 'choose a sport';
  String get recentSports => de ? 'Zuletzt' : 'Recent';
  String get quickSports => de ? 'Häufig' : 'Common';
  String get searchSports => de ? 'Sportart suchen' : 'Search sports';
  String get noSportMatch => de ? 'Keine Sportart passt dazu.' : 'No sport matches that.';
  String get calorieWhy => de
      ? 'Kalorien sind geschätzt: MET-Wert mal Gewicht, verfeinert mit dem Puls.'
      : 'Calories are estimates: MET value times weight, refined by heart rate.';
  String get scrubHint => de ? 'Kurve antippen oder wischen' : 'Tap or swipe the curve';
  String get noReading => de ? 'keine Messung' : 'no reading';
  String get startHere => de ? 'Beginn hier' : 'Start here';
  String get endHere => de ? 'Ende hier' : 'End here';
  String get pulse => de ? 'Puls' : 'Heart rate';
  String get pulseHead => de ? 'puls' : 'heart rate';
  String get pulseToday => de ? 'Puls über den Tag' : 'Heart rate through the day';
  String get pulseMinRow => de ? 'Tiefstwert' : 'Lowest';
  String get pulseAvgRow => de ? 'Durchschnitt' : 'Average';
  String get pulseMaxRow => de ? 'Höchstwert' : 'Highest';
  String get todayCap => de ? 'Heute' : 'Today';
  String get noPulseRecorded => de
      ? 'Für diese Zeit hat das Band keinen Puls aufgezeichnet.'
      : 'The band recorded no heart rate for this time.';
  /// Feature 09: die Gründe aus `validateManualWindow` auf Deutsch.
  String windowError(String kind, String fallback) => !de
      ? fallback
      : switch (kind) {
          'endNotAfterStart' => 'Das Ende muss nach dem Beginn liegen.',
          'tooShort' => 'Ein Training dauert mindestens eine Minute.',
          'tooLong' => 'Das sind mehr als 24 Stunden. Stimmt das Datum?',
          'inFuture' => 'Dieser Zeitraum liegt noch in der Zukunft.',
          'overlapsExisting' => 'Das überschneidet sich mit einem gespeicherten Training.',
          'scoreNotRecomputable' =>
            'Der Puls zu diesem Training ist nicht mehr gespeichert. Neue Zeiten würden Strain und Kalorien löschen.',
          _ => fallback,
        };
  String get hrDrop => de ? 'Pulsabfall nach 1 Min.' : 'HR drop after 1 min';
  String get hrDropWhy => de
      ? 'So weit ist dein Puls in der ersten Minute nach dem Training gefallen. '
          'Mehr ist besser, über 12 gilt als normal.'
      : 'How far your heart rate fell in the first minute after training. '
          'More is better, above 12 counts as normal.';
  String discard(String name) => de ? '$name verwerfen' : 'Discard $name';
  String showAll(int n) => de ? '$n weitere anzeigen' : 'Show $n more';
  String get allToday => de ? 'Aktivitäten heute' : "Today's activities";

  String get hrv => 'HRV';
  String get restingHr => de ? 'Ruhepuls' : 'Resting HR';
  String hoursShort(String hm) => de ? '$hm Std' : '$hm h';
  String get steps => de ? 'Schritte' : 'Steps';
  String get today => de ? 'heute' : 'today';
  String get noValueYet => de ? 'Noch kein Wert.' : 'No value yet.';
  String driverName(String key, String fallback) => switch (key) {
        'hrv' => 'HRV',
        'rhr' => restingHr,
        'resp' => de ? 'Atmung' : 'Breathing',
        'temp' => de ? 'Hauttemperatur' : 'Skin temperature',
        _ => fallback,
      };
  String get driverUsual => de ? 'im üblichen Bereich' : 'within your usual range';
  String driverLower(String by) => de
      ? (by.isEmpty ? 'niedriger als üblich' : '$by niedriger als üblich')
      : (by.isEmpty ? 'lower than usual' : '$by lower than usual');
  String driverHigher(String by) => de
      ? (by.isEmpty ? 'höher als üblich' : '$by höher als üblich')
      : (by.isEmpty ? 'higher than usual' : '$by higher than usual');
  String driverMissing(String why) =>
      (de ? 'nicht verfügbar' : 'not available') + (why.isEmpty ? '' : ': $why');
  String get allReadings => de ? 'Alle Messwerte' : 'All readings';

  /// Von wann ein Kartenwert stammt, der nicht von heute ist: „gestern“, der
  /// Wochentag innerhalb einer Woche, sonst das Datum.
  String dayOf(DateTime d, DateTime now) {
    final a = DateTime(d.year, d.month, d.day);
    final b = DateTime(now.year, now.month, now.day);
    final days = b.difference(a).inHours ~/ 24;
    if (days == 1) return de ? 'gestern' : 'yesterday';
    if (days > 1 && days < 7) {
      const wd = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
      const we = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return (de ? wd : we)[d.weekday - 1];
    }
    return de ? '${d.day}.${d.month}.' : '${d.month}/${d.day}';
  }

  String get syncing => de ? 'Synchronisiert …' : 'Syncing…';
  String get justNow => de ? 'gerade eben' : 'just now';
  String minutesAgo(int m) => de ? 'vor $m Min' : '$m min ago';
  String hoursAgo(int h) => de ? 'vor $h Std' : '$h h ago';
  String get noData => de ? 'noch keine Daten' : 'no data yet';

  String get moreForToday => de ? 'Mehr zu heute' : 'More for today';
  String get moreForTodaySub =>
      de ? 'Plan, Hinweise und Wecker' : 'Plan, tips and alarm';

  String get reportSub => de
      ? 'Erstellt einen Bericht, den du selbst teilen kannst'
      : 'Creates a report you can share yourself';
  String get about => de ? 'Über diese App' : 'About this app';
  String get basedOn => de ? 'Basiert auf OpenStrap' : 'Based on OpenStrap';
  String get sourceCode => de ? 'Quellcode von Takt' : 'Takt source code';
  String get licenseLine =>
      de ? 'Lizenz: AGPL-3.0, Code offen' : 'License: AGPL-3.0, open source';
  String get legal => de
      ? '© OpenStrap-Beitragende und Felix Kramp. Ohne jede Gewähr, kein Medizinprodukt.'
      : '© OpenStrap contributors and Felix Kramp. No warranty, not a medical device.';
  String get display => de ? 'Anzeige' : 'Display';
  String get stripeTitle => de ? 'Displaystreifen' : 'Display stripe';
  String get stripeSub => de
      ? 'Zahlen weichen einem Strich auf dem Display aus'
      : 'Numbers move clear of a line on your screen';
  String get stripeHow => de
      ? 'Schieb die orange Linie genau auf den Strich in deinem Display. Danach rückt jede Zahl daneben.'
      : 'Move the orange line exactly onto the line on your screen. Every number then moves clear of it.';
  String get off => de ? 'aus' : 'off';
  String get save => de ? 'Speichern' : 'Save';
  String get remove => de ? 'Entfernen' : 'Remove';
  String get nudgeLeft => de ? 'Linie ein Stück nach links' : 'Move the line left a little';
  String get nudgeRight => de ? 'Linie ein Stück nach rechts' : 'Move the line right a little';
  String get newVersion => de ? 'Neue Version verfügbar' : 'New version available';
  // Feature 10: Körperalter.
  String get bodyAgeDisclaimer =>
      de ? 'Grobe Schätzung, kein medizinischer Befund.' : 'Rough estimate, not a medical finding.';
  String get bodyAgeOwnApprox => de
      ? 'Eigene Näherung, nicht direkt aus den Studien übernommen: Die linearen Risikowerte und ihre Referenzpunkte sind unsere Annahme.'
      : 'Own approximation, not taken directly from the studies: the linear risk values and their reference points are our assumption.';
  String get bodyAgeWeekNote => de
      ? 'Wochenwert: wird beim ersten Öffnen der Woche festgehalten und ändert sich bis zur nächsten Woche nicht.'
      : 'Weekly value: fixed the first time you open it in a week and unchanged until the next week.';
  String get bodyAgeNoFactors => de
      ? 'Für die sieben Faktoren gibt es in den letzten 30 Tagen noch keine Messwerte.'
      : 'There are no readings for the seven factors in the last 30 days yet.';
  String get bodyAgePaceNote => de
      ? 'Verhältnis des Sterberisikos zu „normal“, kein gemessenes Tempo.'
      : 'Ratio of mortality risk to “normal”, not a measured pace.';
  String get bodyAgeMethod => de
      ? 'Methode: Jeder 30-Tage-Wert wird mit einer linearen Näherung in ein relatives Sterberisiko (RR) übersetzt und nach der 8-Jahres-Faustregel in Jahre umgerechnet (Jahre = ln(RR) / ln(2) × 8). Der Referenzpunkt (RR 1,0) ist ein typischer Erwachsenenwert, nicht das Optimum. Einzelne Faktoren sind auf ±3,0 Jahre, die Summe auf ±10,0 Jahre begrenzt. Alle Studien stammen von Erwachsenen; für Jüngere ist die Zahl eher eine Richtung als ein Messwert. Das Alterungstempo ist das relative Sterberisiko gegenüber „normal“ (2^(Abweichung / 8)), kein gemessenes Tempo, in dem du tatsächlich alterst.'
      : 'Method: Each 30-day value is mapped to a relative mortality risk (RR) with a linear approximation and converted to years with the 8-year rule of thumb (years = ln(RR) / ln(2) × 8). The reference point (RR 1.0) is a typical adult value, not the optimum. Single factors are capped at ±3.0 years, the total at ±10.0 years. All studies are of adults; for younger people the number is more a direction than a measurement. Pace of aging is the relative mortality risk versus “normal” (2^(deviation / 8)), not a measured rate at which you actually age.';
  String get studiesDisclaimer => de
      ? 'Grobe Schätzung, kein medizinischer Befund. Die Studien liefern Richtung und Größenordnung; die linearen Risikowerte darunter sind eine eigene Näherung, nicht direkt aus den Studien übernommen.'
      : 'Rough estimate, not a medical finding. The studies give direction and order of magnitude; the linear risk values built on them are our own approximation, not taken directly from the studies.';
}
