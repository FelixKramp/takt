---
feature: 19-wochenueberblick
freigegeben: 2026-12-15 (Felix)
---
# Architektur: Wochenüberblick im Körperalter-Screen

## Überblick
Feature 19 ergänzt den bestehenden Körperalter-Detailscreen (`TaktBodyAgeDetail`) um zwei eigenständige, verschiebbare und ausblendbare Karten (`radar` und `weeks`). Fast der gesamte Code lebt isoliert unter `lib/takt/health/`; im Upstream-Code gibt es genau eine kleine Hilfsabfrage in `lib/data/db.dart` (markiert mit `TAKT (Feature 19)`).

## Bausteine

### 1. Reine Rechnung & Daten-Loader (`lib/takt/health/week_overview.dart`)
Trennt die komplette Logik von der Oberfläche (100 % unit-testbar ohne Widgets oder Datenbank):
- **Radar (`computeRadar(BodyAgeSnapshot)`):**
  - Aktiv ab `snapshot.ready` und mindestens drei vorhandenen Faktoren (`!f.absent && f.value != null`).
  - Stabile Reihenfolge der Achsen entlang `kBodyAgeFactorKeys` (fehlende Faktoren entfallen vollständig, nie Wert 0).
  - Prozent vom Ziel (`ratio`, auf `0.0 .. 1.5` gekappt):
    - `sleep_duration`: `v / 7.0`
    - `sleep_regularity`: `v / 75.0`
    - `resting_hr`: `v > 0 ? 58.0 / v : null`
    - `steps`: `v / 8000.0`
    - `moderate_activity`: `v / 150.0`
    - `intensive_activity`: `v / 45.0`
    - `strength`: `v / 30.0`
  - Jede Achse trägt 30-Tage-Ratio (`ratio30`) und optional 7-Tage-Ratio (`ratio7`, nur wenn `snapshot.recent[key]` vorhanden und gültig ist).
- **Vier Wochen (`computeWeekOverview(days, now:, runningDay:, basisModeDates:)`):**
  - Berechnet die vier ISO-Kalenderwochen (Mo–So): laufende Woche plus die drei Wochen davor.
  - Eigene reine Funktion `isoWeekNumber(DateTime d)` nach ISO 8601 (Donnerstags-Regel) für saubere Jahreswechsel (KW 52/53 → KW 1).
  - Filtert `runningDay` (und eventuelle zukünftige Tage) aus.
  - Bildet pro Woche das arithmetische Mittel ausschließlich über gemessene Tage für `strain`, `sleepHours` (`tst_min / 60`), `rhr`, `rmssd` und intern `steps`. Ohne Messwerte in einer Woche: `null` (Anzeige „–“).
- **Basis-Modus-Erkennung (WO6):**
  - Kein festes Datum. `LocalDb.standardHrDatesInRange(fromSec, toSec)` liefert die lokalen `yyyy-MM-dd`-Tage, an denen `decoded_onehz` Standard-BLE-HRS-Zeilen (`counter = 0 AND hr > 0 AND ax IS NULL AND source IS NULL`) enthält — derselbe exakte Filter wie `LocalDb.hasStandardHrInRange`.
  - Pro Woche wird erfasst, ob gemessene Tage im Basis-Modus (`hasBasisMode`) und/oder im Voll-Modus (`hasFullMode`) liegen.
  - Nur wenn im 4-Wochen-Zeitraum **beide** Modi vorkommen (`hasModeTransition == true`), werden betroffene Wochen markiert (`markedBasisMode`) und der kurze Hinweis eingeblendet.
- **Wochensatz (`buildWeekSentence`, WO7):**
  - Vergleicht den Schnitt der aktuellen Woche gegen den Schnitt der vorhandenen Vorwochen:
    - HRV > +8 %: „Dein Herz ist ausgeruht“ / < −8 %: „Dein Herz braucht Ruhe“ / sonst: „Dein Herz ist im Schnitt“
    - Schritte < −10 %: „deine Beine weniger beschäftigt“ / > +10 %: „du warst viel unterwegs“ / sonst: „Bewegung wie sonst“
  - Fehlt aktuelle Woche oder Vorwochenschnitt für eine der beiden Größen, entfällt nur dieser Teil. Fehlen beide, entfällt der Satz.
- **Loader (`loadWeekOverview`):**
  - Liest gezielt nur die benötigten fünf Verläufe (`strain`, `sleep`, `resting_hr`, `hrv`, `steps`) über `LocalRepository.getChart`, die Wachtag-Strain-Spitzen (`wakeDayStrainPeaks`), `importedDates` und `standardHrDatesInRange` — ohne doppelte Körperalter- oder Trainings-Abfragen.

### 2. Basis-Modus-Abfrage (`lib/data/db.dart`, `TAKT (Feature 19)`)
- Neue statische Methode `LocalDb.standardHrDatesInRange(int fromSec, int toSec)` direkt neben `hasStandardHrInRange`.
- Nutzt den bestehenden Primärschlüssel-Index `(device_id, ts_ms)` auf `decoded_onehz` mit stündlicher Gruppierung (`SELECT DISTINCT (ts_ms / 3600000) * 3600000`) und wandelt die wenigen Zeitstempel in Dart in lokale `yyyy-MM-dd`-Strings um (identische Zeitzone wie `reportDate`).

### 3. Abschnitts-Reihenfolge (`lib/takt/health/body_age_order.dart`)
- `BodyAgeSection` wird um `radar` und `weeks` erweitert.
- Standardreihenfolge: `pace`, `recent`, `radar`, `weeks`, `history`, `tips`, `factors`, `method`.
- `normalizeBodyAgeOrder(order)` fügt fehlende (neu dazugekommene) Abschnitte unmittelbar **vor** `BodyAgeSection.method` ein, falls `method` in `order` vorkommt; erst ohne `method` wird hinten angehängt. Bereits explizit gespeicherte Positionen bleiben unverändert erhalten.

### 4. Radar-Karte (`lib/takt/health/body_age_radar.dart`)
- `TaktBodyAgeRadarCard`: zeigt Titel, Legende (7 Tage orange / 30 Tage blau gestrichelt) und das Radar-Diagramm (`CustomPainter`).
- Zeichnet Hilfsringe (50 %, 100 % betont, 150 % Außenrand), Achsen, 30-Tage-Polygon (blau gestrichelt, `Pult.blue` / `Pult.blueOnDark`) und 7-Tage-Polygon (orange gefüllt + Kontur, `Pult.orangeFor(p.dark)`).
- Achsenbeschriftungen liegen als eigene, tippbare Widgets um das Diagramm herum (`Positioned` / `LayoutBuilder`) mit `Semantics` (Faktorname + 7T/30T-% für Vorlesefunktion) und `ValueKey('takt-radar-axis-<key>')`. So sind sowohl Tippen als auch Vorlesefunktion zuverlässig und ohne eigene Hit-Test-Heuristik erreichbar.
- Alle Zahlen (z. B. `100 %`, Legende) liegen in `StripeDodge(line: true)`.

### 5. Vier-Wochen-Karte (`lib/takt/health/body_age_weeks.dart`)
- `TaktFourWeeksCard`: zeigt optional den Wochensatz oben, darunter die vier Kennzahlenblöcke (Strain, Schlaf, Ruhepuls, HRV) jeweils mit 4 Wochenbalken, Wochenwert und ISO-KW (`KW 50` / `W50`).
- Farben strikt aus `theme.dart` / `Pult`: aktuelle Woche Strain `p.ink`, Schlaf `Pult.blue` / `Pult.blueOnDark`, Ruhepuls & HRV `Pult.orangeFor(p.dark)`; Vorwochen gedämpftes Grau aus `p.ink3`.
- Responsives Raster: bei großer Breite (≥ 460 px) und normaler Schriftgröße (`textScaleFactor < 1.35`) 2×2-Raster; auf Smartphones und bei großer Schrift automatisch 1-spaltig, damit alle KW-Beschriftungen voll lesbar bleiben und nichts überläuft.
- Bei `hasModeTransition`: markierte Wochen tragen einen Stern (`KW 50*`) und eine dezente Kontur/Punktmarkierung; unten steht der kurze Basis-Modus-Hinweis.
- Jede Zahl und jede KW-Zeile liegt in `StripeDodge(line: true)`.

### 6. Integration in `TaktBodyAgeDetail` (`lib/takt/health/body_age_view.dart`)
- `TaktBodyAgeDetail` bekommt optionale Parameter `weekLoader` und `initialWeeks` (Abwärtskompatibilität für alle bestehenden Aufrufer).
- Startet `loadWeekOverview` asynchron nach dem ersten Frame (falls `initialWeeks == null`), ohne den Screen zu blockieren. Während des Ladens zeigt die Karte einen kompakten Ladezustand (bzw. entfällt sauber bei fehlendem Repository in isolierten Tests).
- Hält `_openFactors` (`Set<String>`) und eine `Map<String, GlobalKey>` pro Faktor-Zeile, damit ein Tipp im Radar (`onSelectFactor`) die passende Zeile aufklappt und per `Scrollable.ensureVisible` ins Bild scrollt (sofern der Faktoren-Abschnitt nicht ausgeblendet ist).

## Farb- und Designregeln
- Keine rohen `Color(0x...)` oder `fontSize:` außerhalb von `theme.dart` und `Pult`.
- Hell- und Dunkelmodus über `P.of(c)` und `Pult.orangeFor(p.dark)` / `Pult.blue` / `Pult.blueOnDark`.
- Alle Animationen über `motion(c, ...)` (respektiert „Bewegung reduzieren“).
- Keine Änderungen an `protocol/`, `analytics/` oder anderen Upstream-Screens.
