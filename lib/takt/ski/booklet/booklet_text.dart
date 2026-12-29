// Feature 22 – Texte und Formate des Pisten-Sammelhefts (Deutsch/Englisch).
import 'package:flutter/widgets.dart';

import '../../../l10n/decimal_text.dart' show displayFixed;
import '../../../state/units_controller.dart';
import '../../../ui2/screens/home_screen.dart' show unitsOf;
import '../ski_live_view.dart' show formatSkiDist, formatSkiSpeed, skiSpeedUnit;
import 'basemap_store.dart' show BasemapError;
import 'booklet_models.dart';
import 'osm_resort_client.dart' show ResortLoadError;

class BookletText {
  const BookletText(this.de, this.units);
  final bool de;
  final UnitsController? units;

  static BookletText of(BuildContext c) => BookletText(
      Localizations.localeOf(c).languageCode == 'de', unitsOf(c));

  String _(String german, String english) => de ? german : english;

  // ── Werte ────────────────────────────────────────────────────────────────

  String length(double m) {
    if (units?.isImperial != true && m < 1000) return '${m.round()} m';
    return '${formatSkiDist(m, units)} ${units?.distanceUnit ?? 'km'}';
  }

  String speed(double mps) =>
      '${formatSkiSpeed(mps, units)} ${skiSpeedUnit(units)}';

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// `1:52`, ab einer Stunde `1:02:05`.
  static String clock(int sec) {
    final h = sec ~/ 3600, m = sec % 3600 ~/ 60, s = sec % 60;
    return h > 0 ? '$h:${_two(m)}:${_two(s)}' : '$m:${_two(s)}';
  }

  static const _monthsEn = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String day(int ms, {bool year = false}) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return de
        ? '${d.day}.${d.month}.${year ? d.year : ''}'
        : '${d.day} ${_monthsEn[d.month - 1]}${year ? ' ${d.year}' : ''}';
  }

  String time(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${_two(d.hour)}:${_two(d.minute)}';
  }

  String distance(double m) {
    if (m < 500) return _('hier', 'here');
    final v = units == null ? m / 1000 : units!.distanceValue(m);
    return '${displayFixed(v, v < 10 ? 1 : 0)} ${units?.distanceUnit ?? 'km'}';
  }

  /// Abgerundet, damit 100 % erst bei der letzten Piste stehen. Der winzige
  /// Zuschlag fängt Rechenfehler ab: 29 von 50 sind 58 %, nicht 57 %.
  String percent(double f) => '${(f * 100 + 1e-9).floor()} %';

  // ── Namen ────────────────────────────────────────────────────────────────

  String title(BookletItem i) => switch (i) {
        ResortPiste(:final name, :final ref) =>
          name.isNotEmpty ? name : '${_('Piste', 'Run')} $ref',
        ResortLift(:final name, :final liftKind) =>
          name.isNotEmpty ? name : lift(liftKind),
        _ => i.name,
      };

  String difficulty(PisteDifficulty d) => switch (d) {
        PisteDifficulty.blue => _('Blau', 'Blue'),
        PisteDifficulty.red => _('Rot', 'Red'),
        PisteDifficulty.black => _('Schwarz', 'Black'),
        PisteDifficulty.other => _('Route', 'Route'),
      };

  String lift(LiftKind k) => switch (k) {
        LiftKind.gondola => _('Gondel', 'Gondola'),
        LiftKind.chair => _('Sessellift', 'Chairlift'),
        LiftKind.drag => _('Schlepplift', 'Drag lift'),
        LiftKind.carpet => _('Förderband', 'Magic carpet'),
        LiftKind.funicular => _('Standseilbahn', 'Funicular'),
      };

  // ── Oberfläche ───────────────────────────────────────────────────────────

  String get booklet => _('Pisten-Sammelheft', 'Piste booklet');
  String get allTime => _('Alle Zeiten', 'All time');
  String get overview => _('Übersicht', 'Overview');
  String get pistes => _('Pisten', 'Runs');
  String get lifts => _('Lifte', 'Lifts');
  String get all => _('Alle', 'All');
  String get open => _('Offen', 'Open');
  String get ridden => _('Gefahren', 'Ridden');
  String get mapTitle => _('PISTENKARTE', 'PISTE MAP');
  String get mapName => _('Pistenkarte', 'Piste map');
  String get enlarge => _('Karte groß öffnen', 'Open large map');
  String get mapHint => _('Tippe auf eine Piste oder einen Lift.',
      'Tap a run or a lift.');
  String get credit => _('Karte: © OpenStreetMap-Mitwirkende',
      'Map: © OpenStreetMap contributors');
  String get searchPiste => _('Name oder Nummer', 'Name or number');
  String get nothingFound => _('Nichts gefunden.', 'Nothing found.');
  String get none => _('Hier ist noch nichts drin.', 'Nothing here yet.');
  String get noLifts => _('Für dieses Gebiet sind keine Lifte eingetragen.',
      'No lifts are mapped for this resort.');
  String get byHand => _('von Hand', 'by hand');
  String get tick => _('Als gefahren abhaken', 'Mark as ridden');
  String get untick => _('Haken entfernen', 'Remove tick');
  String get countAgain => _('Wieder zählen', 'Count again');
  String get details => _('Details', 'Details');

  String rides(int n) =>
      de ? '$n ${n == 1 ? 'Fahrt' : 'Fahrten'}' : '$n ${n == 1 ? 'ride' : 'rides'}';
  String hidden(int n) => de
      ? '$n ${n == 1 ? 'erkannte Fahrt' : 'erkannte Fahrten'} ausgeblendet'
      : '$n detected ${n == 1 ? 'ride' : 'rides'} hidden';
  String last(String d) => _('zuletzt $d', 'last $d');
  String count(CountOf n) => _('${n.done} von ${n.total}', '${n.done} of ${n.total}');

  // Detail
  String get bestTime => _('Bestzeit', 'Best time');
  String get bestSpeed => _('Top-Speed', 'Top speed');
  String get ridesTitle => _('Fahrten', 'Rides');
  String get noTiming => _('Keine Zeitmessung möglich', 'Timing not possible');
  String get noTimingWhy => _(
      'Diese Piste ist zu kurz oder hat eine Lücke in der Karte. '
          'Tempo und Haken gibt es trotzdem.',
      'This run is too short or has a gap in the map. '
          'Speed and ticks still work.');

  /// [variants]: Die Piste verzweigt sich, gemessen wird auf dem Hauptweg.
  String noTimeYet({bool variants = false}) =>
      _(
          'Noch keine Zeit. Sie zählt, wenn du die Piste in einem Zug von oben '
              'bis unten fährst. Stehenbleiben zählt mit.',
          'No time yet. It counts when you ride the run from top to bottom in '
              'one go. Stops are included.') +
      (variants
          ? _(' Bei Varianten wird der längste Weg gestoppt.',
              ' With variants, the longest way is timed.')
          : '');
  String get best => _('Bestzeit', 'Best');
  String get noTime => _('ohne Zeit', 'no time');
  String get manualNote => _(
      'Von Hand abgehakt, deshalb ohne Tempo und Zeit.',
      'Ticked by hand, so without speed or time.');

  // Suche
  String get findTitle => _('Skigebiet laden', 'Load a ski resort');
  String get findWhy => _(
      'Takt holt Pisten und Lifte einmal aus OpenStreetMap. Danach geht alles '
          'offline. Deine Strecken bleiben auf dem Handy.',
      'Takt fetches runs and lifts from OpenStreetMap once. After that it all '
          'works offline. Your tracks stay on this phone.');
  String get nameHint => _('z. B. Flachau', 'e.g. Flachau');
  String get search => _('Suchen', 'Search');
  String get nearby => _('In der Nähe', 'Nearby');
  String get lastDay => _('Letzter Skitag', 'Last ski day');
  String get here => _('Mein Standort', 'My location');
  String get searching => _('Suche Skigebiete …', 'Searching resorts …');
  String get loading => _('Lade Pisten und Lifte …', 'Loading runs and lifts …');
  String get matching =>
      _('Gleiche deine Skitage ab …', 'Matching your ski days …');
  String get noHits => _('Kein Skigebiet gefunden', 'No ski resort found');
  String get noHitsWhy => _(
      'Probier den Namen des Ortes oder eines Nachbarorts.',
      'Try the name of the village or one nearby.');
  String get load => _('Laden', 'Load');
  String get update => _('Aktualisieren', 'Update');
  String get noLocation => _('Kein Standort', 'No location');
  String get noLocationWhy => _(
      'Takt darf deinen Standort gerade nicht lesen. Such stattdessen nach '
          'dem Namen.',
      'Takt cannot read your location right now. Search by name instead.');
  String get again => _('Nochmal versuchen', 'Try again');

  String errorTitle(ResortLoadError e) => switch (e) {
        ResortLoadError.offline => _('Keine Verbindung', 'No connection'),
        ResortLoadError.busy =>
          _('Kartenserver ausgelastet', 'Map server is busy'),
        ResortLoadError.empty => _('Keine Pisten eingetragen', 'No runs mapped'),
      };
  String errorWhy(ResortLoadError e) => switch (e) {
        ResortLoadError.offline => _(
            'Prüf dein Internet. Deine bisherigen Daten sind sicher.',
            'Check your internet connection. Your data is safe.'),
        ResortLoadError.busy => _(
            'Das passiert ab und zu und dauert meist nur eine Minute. Deine '
                'bisherigen Daten sind sicher.',
            'This happens now and then and usually lasts about a minute. '
                'Your data is safe.'),
        ResortLoadError.empty => _(
            'Für dieses Gebiet kennt OpenStreetMap keine benannten Abfahrten. '
                'Probier ein Nachbargebiet.',
            'OpenStreetMap has no named runs for this resort. Try one nearby.'),
      };

  // Verwaltung
  String get emptyTitle => _('Welche Pisten bist du schon gefahren?',
      'Which runs have you ridden?');
  String get emptyWhy => _(
      'Lade dein Skigebiet. Takt hakt dann ab, was du gefahren bist, auch '
          'rückwirkend für frühere Skitage.',
      'Load your ski resort. Takt then ticks off what you rode, including '
          'earlier ski days.');
  String get addResort => _('Weiteres Skigebiet laden', 'Load another resort');
  String get manage => _('Gebiet verwalten', 'Manage resort');
  String get rematch => _('Skitage neu abgleichen', 'Match ski days again');
  String get rematched => _('Abgleich fertig.', 'Matching done.');
  String get updateMap => _('Pisten aktualisieren', 'Update runs');
  String get updated => _('Pisten sind aktuell.', 'Runs are up to date.');
  String asOf(int ms) =>
      _('Stand ${day(ms, year: true)}', 'As of ${day(ms, year: true)}');
  String get remove => _('Gebiet entfernen', 'Remove resort');
  String get removeTitle => _('Gebiet entfernen?', 'Remove resort?');
  String get removeWhy => _(
      'Karte, Haken und Handkorrekturen dieses Gebiets gehen weg. Deine '
          'Skitage bleiben.',
      'Map, ticks and manual changes for this resort are deleted. Your ski '
          'days stay.');
  String get removeYes => _('Entfernen', 'Remove');
  String get removeNo => _('Behalten', 'Keep');
  String get failed => _('Das hat nicht geklappt', 'That did not work');
  String get failedWhy => _('Versuch es gleich nochmal.', 'Please try again.');

  // Kartenbild (Feature 23)
  String megabytes(int bytes) => '${displayFixed(bytes / 1e6, 1)} MB';
  String about(int bytes) =>
      '${_('ca.', 'about')} ${(bytes / 1e6).round().clamp(1, 999)} MB';
  String get basemapWhy => _(
      'Berge, Orte und Wege unter den Pisten, danach auch ohne Empfang. Takt '
          'holt dafür einmal den Ausschnitt dieses Skigebiets von basemap.at. '
          'Deine Strecken bleiben auf dem Handy.',
      'Mountains, villages and paths below the runs, offline afterwards. Takt '
          'fetches the area of this resort from basemap.at once. Your tracks '
          'stay on this phone.');
  String basemapLoad(int bytes) =>
      _('Karte laden · ${about(bytes)}', 'Load map · ${about(bytes)}');
  String basemapMore(int bytes) =>
      _('Karte weiter laden · ${about(bytes)}', 'Resume map · ${about(bytes)}');
  String get basemapRunning => _('Karte lädt …', 'Loading map …');
  String get basemapStop => _('Laden anhalten', 'Pause loading');
  String basemapCount(int done, int total) =>
      _('$done von $total Kartenteilen', '$done of $total map tiles');
  String get basemapRemove => _('Kartenbild entfernen', 'Remove map image');
  String basemapSize(int bytes) => _('${megabytes(bytes)} auf dem Handy',
      '${megabytes(bytes)} on this phone');
  String get basemapRemoveWhy => _(
      'Danach siehst du wieder nur die Linien. Pisten, Haken und Zeiten '
          'bleiben.',
      'You will see only the lines again. Runs, ticks and times stay.');
  String basemapReady(String name) =>
      _('$name ist geladen', '$name is loaded');
  String get basemapSkip => _('Ohne Karte weiter', 'Continue without map');
  String basemapError(BasemapError e) => switch (e) {
        BasemapError.offline => _(
            'Keine Verbindung. Was schon da ist, bleibt.',
            'No connection. What you have is kept.'),
        BasemapError.busy => _(
            'Der Kartenserver antwortet gerade nicht richtig. Probier es '
                'später nochmal.',
            'The map server is not responding properly. Try again later.'),
        BasemapError.storage => _(
            'Die Karte lässt sich nicht speichern. Ist noch Platz auf dem '
                'Handy?',
            'The map cannot be saved. Is there space left on the phone?'),
      };

  // Einstiege
  String loaded(int n) => de
      ? '$n ${n == 1 ? 'Gebiet' : 'Gebiete'} geladen'
      : '$n ${n == 1 ? 'resort' : 'resorts'} loaded';
  String get cardTitle => _('SAMMELHEFT', 'BOOKLET');
  String get dayEmptyWhy => _(
      'Lade dein Skigebiet, dann hakt Takt die Pisten und Lifte von diesem '
          'Tag ab.',
      'Load your resort and Takt ticks off the runs and lifts of this day.');
  String get dayNoMatch => _(
      'Keine Piste aus deinen Gebieten erkannt.',
      'No run from your resorts was recognised.');
  String get openBooklet => _('Sammelheft öffnen', 'Open booklet');
  String get isNew => _('Neu', 'New');
  String get newBest => _('Neue Bestzeit', 'New best time');
  String dayPistes(int n) =>
      de ? '$n ${n == 1 ? 'Piste' : 'Pisten'}' : '$n ${n == 1 ? 'run' : 'runs'}';
  String dayLifts(int n) =>
      de ? '$n ${n == 1 ? 'Lift' : 'Lifte'}' : '$n ${n == 1 ? 'lift' : 'lifts'}';
  String dayNew(int n) => _('$n neu', '$n new');
}
