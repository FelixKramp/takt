# Feature 25 – Unabhängige Abschlussprüfung (Runde 3)

**Datum:** 02.01.2027 · **Geprüfter Commit:** `23a2f3712` (Stand vor dem Feature: `0d9525b22`, Stand Runde 2: `09980987d`)

**Gesamturteil: BESTANDEN.** Alle drei verbliebenen mittleren Befunde aus Runde 2 (**N1**, **M3-Rest**, **N2**) sowie die Hinweise **N3**, **N4** und **N5** sind sauber behoben. Der kompakte Diff `09980987d..23a2f3712` (8 Produktionsdateien) führt keine neuen Fehler oder Regressionen ein. Alle Anforderungen (**A1–A7**, **B1–B3**, Randfälle und Nicht-Ziele) sind erfüllt; offen bleiben lediglich dokumentierte, nicht blockierende Hinweise.

**Womit geprüft:** Statische Analyse (`flutter analyze --no-pub`), vollständige Code-Durchsicht des Diffs `09980987d..23a2f3712` samt umliegender Pfade, bestehende Dart- und Kotlin-Testsuiten inkl. A7-Abgleich mit echten privaten Skitagen (`TAKT_SKI_DAYS`), 17 eigene Wegwerf-Unit-, DB- und Widget-Tests mit gezielten Gegenbeispielen für N1, M3-Rest, N2 und N3–N5 (anschließend wieder gelöscht) sowie Live-Stichprobe des Debug-Builds `23a2f3712` auf dem Android-Emulator (`emulator-5554`, ohne Logcat-Fehler).

---

## Anforderungen im Überblick

| Anforderung | Ergebnis | Prüfnachweis |
|---|---|---|
| **A1** Höchsttempo ist echt | ✅ bestanden | **N1 behoben:** Bei `run.maxSpeedMps == null` (spärliche Punkte > 15 s mit Plattform-Tempo oder isolierter 1-s-Sprung) bleiben `profile.speedMps` im Run, `RunTrack.speedMps` und `RunTrack.fastest` `null`, und `TaktRunScreen` rendert ohne Absturz und ohne „Schnellste Stelle“-Zeile (auch bei synthetischem `SkiRun(maxSpeedMps: null)` mit gefülltem Profil und Halt sowie bei `alts == null` mit 1-s-Sprung). Normale Abfahrten (70 km/h über 3 s, schnellste Stelle, Tempobereiche, Sammelheft, Lifts im Profil) ohne Regression; GPS-Zittern und Live-Pausen bereits in Runde 2 belegt. |
| **A2** Tempo am Hang zählt Höhe mit | ✅ bestanden | (Runde 2) Grün in `ski_genauer_test.dart` und `ski_run_track_test.dart` (~10 % bei 45 % Gefälle, waagerechtes Gefälle, Rückfall auf Faktor 1 bei fehlender/springender Höhe); in Runde 3 unverändert grün. |
| **A3** Skitag bleibt ohne Band sichtbar | ✅ bestanden | (Runde 2) `ski_day_visible_test.dart`, `wake_day_test.dart` (in Runde 3 erneut grün) und Emulator-Stichprobe: Tage ohne Band bleiben im Tages-Schalter erreichbar, Band-Werte stehen ehrlich als „–“. |
| **A4** Aufnahme hängt nicht am Bluetooth | ✅ bestanden | (Runde 2) Kotlin-Tests (`TaktRouteServiceTypesTest` 4/4) und Dart-Tests in Runde 3 erneut grün; reiner Standort-Dienst mit Weg-Benachrichtigung. |
| **A5** Hinweis vor dem Start | ✅ bestanden | (Runde 2) `ski_route_hints_test.dart` (in Runde 3 erneut grün) und Emulator-Prüfung aus Runde 2. |
| **A6** Skitage aus Slopes übernehmen | ✅ bestanden | (Runde 2) M4 (linearer GPX-Parser ohne Backtracking) und K3 (4-s-SnackBar, `persist: false`) behoben; in Runde 3 zusätzlich **N4** (`SkiImportButton.dispose()` blendet aktive SnackBar bei Zurück sofort aus und stürzt bei Unmount während laufendem Import nicht ab) per Widget-Test belegt. |
| **A7** Abgleich mit Slopes | ✅ bestanden | In Runde 3 erneut mit privaten echten Skitagen über `TAKT_SKI_DAYS` ausgeführt (`ski_real_day_test.dart` bestanden); keine privaten GPX-Dateien im Repo (`git ls-files`). |
| **B1** Erinnerung im Skigebiet | ✅ bestanden | (Runde 2) K2 (`_liftBottoms` für mehrteilige Lifte/Verzweigungen) und H5 (`KEY_BOOT` bei 0 Stationen) behoben; Kotlin (`TaktSkiFenceTest` 3/3) und Dart-Tests in Runde 3 erneut grün. |
| **B2** Skitag nachträglich korrigieren | ✅ bestanden | **N2 behoben:** `_legsWithEdits` schneidet nur den erzwungenen Bereich aus überlappenden Auto-Legs gleicher Art aus und erhält unberührte Reststücke links und rechts. Per Gegenbeispiel-Tests belegt: Lift + Umsteigen + flache Gondel (`{l1, l2}`), Piste + 20-min-Pause + umgestellte Piste in beiden Reihenfolgen (`{p1, p2}`), Mittelstück eines Auto-Legs überschrieben (`{p1, p2, p3}` und `{l1, l2, l3}`), mehrere erzwungene Abschnitte auf demselben Auto-Leg (`{p1..p5}`), Bestzeiten ohne Duplikate. Zudem **N3** (doppelter Aufruf `trimSkiResult` bei Mitte-Löschen idempotent für Dauer und `hr.length`) und **N5** (`getDayTimeline` liefert gekürzte `duration_min` und stellt sie nach Reset wieder her) belegt; M5, M6, K3, K4, H2 bereits aus Runde 2. |
| **B3** Saison auf einen Blick | ✅ bestanden | (Runde 2) M6 (Cache-Invalidierung über `takt_ski_edits` auch nach Restore) und H3 (`vertDays`); in Runde 3 Tests und Emulator-Stichprobe (Saison-Ansicht, Skitage, Abfahrten) ohne Fehler. |
| **Randfälle** (schlechtes GPS / App beendet) | ✅ bestanden | **M3-Rest behoben:** `TaktSkiController.onRoutePoint` erkennt GPS-Lücken jetzt vor Höhenglättung und Barometer-Anker und setzt `_recentGpsAlts`, `_baroAnchorGpsAlt` sowie `_lastAltM` zurück. Per Gegenbeispiel-Tests belegt: nach `replay()` + 10-min-/1500-m-Lücke auf 50 / 150 / 300 m tieferer flacher Höhe entstehen 0 m zusätzliche Höhenmeter, 1 Abfahrt (keine Phantom-Abfahrt), keine Lücken-Strecke, `liveRoute` markiert die Lücke; bei `alt: null` nach Lücke bleibt `currentAltM == null`; mit aktivem Barometer (Neustart nach `replay()` sowie durchlaufendes Barometer während GPS-Lücke) kein Höhensprung; echte zweite Abfahrt nach Lücke wird sauber gezählt; normale Abfahrt mit kurzem Halt ohne Regression. |
| **Nicht-Ziele** | ✅ bestanden | (Runde 2) Keine Freunde, Ranglisten, Schneeberichte, 3D-Karten oder fremde Grafiken/Code; bestehende Skitage werden nicht nachträglich umgerechnet. |

---

## Was aus den Befunden wurde

| ID | Status | Nachweis |
|---|---|---|
| **M1** | ✅ behoben (Runde 2 + 3) | Held-Peak ohne `avgSpeed`-Fallback (Runde 2) + saubere Behandlung von `maxSpeedMps == null` in Profil, `RunTrack` und `TaktRunScreen` (**N1**, Runde 3). |
| **M2** | ✅ behoben (Runde 2) | Live-`_runPeak`/`_dayPeak` schneiden über Pause, Lift und manuelle Pause sauber ab. |
| **M3** | ✅ behoben (Runde 2 + 3) | Lücken-Strecke und `liveRoute.gap` (Runde 2) + Reset von `_recentGpsAlts`, `_baroAnchorGpsAlt` und `_lastAltM` vor der Höhenberechnung (**M3-Rest**, Runde 3). |
| **M4** | ✅ behoben (Runde 2) | Linearer GPX-Parser ohne quadratisches Backtracking (`[^<>]*`). |
| **M5** | ✅ behoben (Runde 2) | `ActivityResult.copyWith(..., clearHr: true)` löscht Alt-Pulswerte bei leerem `kept.hr`. |
| **M6** | ✅ behoben (Runde 2) | `kSkiStatsVersion = 2`, Saison-Cache prüft `takt_ski_edits` auch nach Backup-Restore. |
| **K1** | ✅ behoben (Runde 2 + 3) | Einzelne umgestellte Abfahrten/flache Gondeln im Sammelheft (Runde 2) ohne Löschen benachbarter unberührter Pisten/Lifte (**N2**, Runde 3). |
| **K2** | ✅ behoben (Runde 2) | `_liftBottoms` erkennt Talstationen mehrteiliger Lifte und Verzweigungen zuverlässig. |
| **K3** | ✅ behoben (Runde 2) | SnackBar mit `persist: false`, 4 s, `clearSnackBars()` und Aufräumen in `TaktSkiTimelineScreen.dispose()`. |
| **K4** | ✅ behoben (Runde 2) | Gekürzte Skitag-Dauern konsistent in Heute, Verlauf und Detail ohne Änderung an `sessions`. |
| **N1** | ✅ behoben (Runde 3) | `ski_analyzer.dart` (`shown`), `run_track.dart` (`RunTrack.of`) und `run_screen.dart` (`_spots`) schließen ungehaltene Spitzen bei `maxSpeedMps == null` aus und verhindern den Absturz in `TaktRunScreen` (per Unit- und Widget-Tests belegt). |
| **M3-Rest** | ✅ behoben (Runde 3) | `ski_controller.dart` (`onRoutePoint`): Lückenerkennung vor Höhenglättung, Reset von `_recentGpsAlts`, `_baroAnchorGpsAlt`, `_lastAltM`; 50/150/300 m Lücke, `alt: null`, Barometer und zweite Abfahrt per Tests belegt. |
| **N2** | ✅ behoben (Runde 3) | `piste_matcher.dart` (`_legsWithEdits`): schneidet nur erzwungene Intervalle aus Auto-Legs gleicher Art aus; Lift+Gondel, Piste+Pause+Piste (beide Richtungen), Mitte-Split und Mehrfach-Edits per Tests belegt. |
| **N3** | ✅ behoben (Runde 3) | `ski_result.dart:29` nutzt `DateTime.fromMillisecondsSinceEpoch(origEndMs)`; doppelter Aufruf von `trimSkiResult` bei Mitte-Löschen ist für Dauer und `hr.length` idempotent. |
| **N4** | ✅ behoben (Runde 3) | `gpx_import_button.dart` merkt sich `_messenger` in `didChangeDependencies()` und schließt die eigene SnackBar in `dispose()` (inkl. sicherem Unmount während laufendem Import per Widget-Test belegt). |
| **N5** | ✅ behoben (Runde 3) | `local_repository_impl.dart` ruft `applyEditedSkiDurations(timelineSessions)` nun auch in `getDayTimeline` auf (per DB-Test belegt). |
| **H1** | ⚪ offen (Hinweis) | `skiTilt` schaltet > 80 % weiter hart auf `1.0` statt wie in `architektur.md` bei 100 % zu kappen (unverändert seit Runde 1). |
| **H2** | ✅ behoben (Runde 2) | `onChanged` und `insightsRevision` auch bei Zurück während Speichern. |
| **H3** | ✅ behoben (Runde 2) | `SkiTotals.vertDays` teilt nur durch Tage mit Höhe. |
| **H4** | ⚪ offen (Hinweis) | `KeepAliveWorker`-Planung ohne gekoppeltes Band unverändert seit Runde 1. |
| **H5** | ✅ behoben (Runde 2) | `TaktSkiFence.arm` setzt `KEY_BOOT` auch bei 0 Stationen. |
| **H6** | ✅ behoben (Runde 2 + 3) | Regressionstests für alle Befunde aus Runde 1 und Runde 2 (inkl. N1, M3-Rest, N2, N3) sind nun dauerhaft im Repo. |

---

## Verbleibende offene Befunde (Runde 3)

### Schwer
Keine.

### Mittel
Keine.

### Klein
Keine.

### Hinweise
- **H1 / H4:** Unverändert aus Runde 1 (`skiTilt` > 80 % vs. 100 %-Kappung in `architektur.md`; `KeepAliveWorker` ohne gekoppeltes Band).
- **H7 (A1 Randfall Profil ohne Abfahrt / `msIn` bei spärlichem Run mit 1-s-Sprung):**
  - An einem Tag *mit* Höhe (`alts != null`), aber *ohne* irgendeine Abfahrt mit gehaltenem Tempo (z. B. reine Liftfahrt ohne Abfahrt, `maxSpeed == null`), lässt `shown(i)` in `ski_analyzer.dart:216-218` bewusst das Tempo außerhalb von Runs durch, damit Lift-Geschwindigkeiten im Tagesprofil sichtbar bleiben; ein einzelner 1-s-GPS-Ausreißer während dieser reinen Liftfahrt erscheint daher im Tagesprofil (während `day.maxSpeedMps` ehrlich `null` bleibt und jeder normale Skitag mit mindestens einer Abfahrt den Deckel `maxSpeed` anwendet).
  - In `RunTrack.msIn` (`run_track.dart:167`) fällt `top` bei `run.maxSpeedMps == null` auf `double.infinity` zurück; tritt in einer sonst spärlichen Abfahrt (> 15 s) zusätzlich ein einzelner 1-s-Positions-Sprung unterhalb von 45 m/s auf, landet diese einzelne Sekunde im obersten Tempobereich (~1 %).
- **H8 (Barometer-Glättung nach vollständigem Sensor-Stopp bei laufender App):** Bei App-Abbruch/Neustart (`replay()`, neuer `SkiImuProcessor`) und bei durchlaufendem Barometer während einer GPS-Lücke tritt kein Höhenfehler auf. Nur wenn die App im Speicher bleibt *und* das System den Drucksensor minutenlang komplett anhält, während sich die Höhe stark ändert, läuft die feste `0.25`-EWMA in `ski_imu.dart:120` (Bestandscode aus Feature 21) für wenige Samples nach, bis sie auf den neuen Druck eingeschwungen ist.

---

## Testläufe (Runde 3)

- **Lint (`flutter analyze --no-pub`):** 0 Probleme.
- **Ski-Tests (`test/takt/ski*.dart` inkl. A7 mit `TAKT_SKI_DAYS`):** **348 / 348 grün** (darunter `ski_real_day_test.dart` aktiv gelaufen und bestanden).
- **Betroffene weitere Dart-Tests** (`test/workout_controller_test.dart`, `test/takt/today_logic_test.dart`, `test/takt/today_cards_test.dart`, `test/takt/today_flow_test.dart`, `test/takt/wake_day_test.dart`): **81 / 81 grün**.
- **Kotlin-Unit-Tests (`Takt*`, mit `--rerun-tasks`):** **7 / 7 grün** (`TaktRouteServiceTypesTest` 4/4, `TaktSkiFenceTest` 3/3).
- **Eigene Wegwerf-Prüftests (`zz_pruef25c_test.dart`, 17 Tests für N1, M3-Rest, N2, N3–N5):** **17 / 17 grün**, Datei anschließend restlos gelöscht.
- **Emulator-Stichprobe (`emulator-5554`, Debug-Build `23a2f3712`):** App startet ohne Fehler; Heute (ohne Band, ehrliche Striche), Skitag (Übersicht/Abfahrten), Abfahrts-Seite (`TaktRunScreen` inkl. Schnellste Stelle & Tempobereiche), Sammelheft und Skisaison öffnen und scrollen ohne Absturz und ohne Logcat-Fehler.

## Nicht geprüft

- Echtes Android-Gerät und reale Piste (reales GPS-/Barometer-/Gondel-Verhalten, reales Geofence-Auslösen über Google Play Services, Akkulaufzeit).
- Echter App-Abbruch durch Android im Realbetrieb bei gesperrtem Bildschirm.
- Komplette restliche Upstream-Testsuite (700+ Dateien) sowie hängender `today_screen_test.dart`.
