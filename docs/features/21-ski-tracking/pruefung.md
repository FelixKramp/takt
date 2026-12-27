# Feature 21 – Unabhängige Prüfung (Ski- & Snowboard-Tracking)

**Finales Urteil (Runde 2):** **BESTANDEN** (0× P0, 0× P1 offen)

Alle Befunde aus Runde 1 (P0-1, P1-1 bis P1-7, P2-1 bis P2-6) sowie die zusätzlichen Emulator-Befunde (festgefrorenes Barometer, `Position.speed == 0.0`-Fallback, `TaktLook`-Erhalt über Picker → Setup → Live → Summary, 1,0-g-Stand-Filter) wurden sauber umgesetzt und gegen Quellcode, `flutter analyze` und Tests verifiziert.

---

## Runde 2 – Nachprüfung

### Ausgeführte Prüfungen
- `flutter analyze`: **0 Probleme**
- Ski-Testsuite (`ski_analyzer_test`, `ski_imu_test`, `ski_ui_test`, `ski_shots_test`): **23/23 bestanden**
- Regressions-Suite (`route_math_test`, `route_tracker_test`, `route_types_match_catalogue_test`, `workout_route_test`, `app_state_workout_route_test`, `ui2_activity_test`, `workout_controller_test`, `takt/workout_takt_test`, `takt/overflow_sweep_test`, `db_integrity_test`, `db_paged_import_export_test`): **270/270 bestanden**
- Konventions- & Privacy-Check: Neuer Code unter `lib/takt/ski/`, punktuelle `TAKT (Feature 21)`-Marker, keine rohen Farben/Schriftgrößen, kein Eingriff in `protocol`/`analytics`, keine privaten Daten.

### Verifikation der behobenen Befunde

| Befund | Prüfung in Runde 2 | Status |
|---|---|---|
| **P0-1** Live-Bridge nach Frischstart | `PersistentSkiBridge` in `ski_controller.dart` und `WorkoutController._skiBridge` existiert bereits vor `startWorkout`; `AppState.liveSkiBridge` ist non-null; `attach`/`detach` im Lebenszyklus; Test mit Listener vor `attach` grün. | **Behoben** |
| **P1-1** Live-Run-Split nach 2 s Stopp | `_nonDownhillSinceMs` in `ski_controller.dart:255-282` erzwingt echte > 20-s-Toleranz (bzw. Lift-Wechsel); Test mit 8-s-Stopp mitten in der Abfahrt grün. | **Behoben** |
| **P1-2** Lift als „Abfahrt“ ohne GPS-Höhe | `_detectPhase()` liefert bei fehlender Höhe konsequent `SkiSegmentKind.pause` (`ski_controller.dart:294-296`); Test grün. | **Behoben** |
| **P1-3** Mislabeling „Pisten-km“ | Distanz-Kachel schaltet bei Fallback auf `totalDistanceM` ehrlich auf `Gesamt-km` / `Total km` um (`ski_summary_views.dart:166-171`); Widget-Test grün. | **Behoben** |
| **P1-4** 25-Hz-Rebuild-Sturm | IMU-Callback drosselt auf ≥ 500 ms (≤ 2 Hz) + Signatur-Vergleich in `_emitIfChanged()` (`ski_controller.dart:147-151, 377-409`); Test mit 50 Frames (≤ 5 Emits) grün. | **Behoben** |
| **P1-5** Backup/Restore & DB-Salvage | `takt_ski_telemetry` ergänzt in `_salvageTables` (`db.dart:315`), `_restoreTables` (`db.dart:12052`) und `schemaHealth` (`db.dart:13400`); DB-Integritäts- & Import/Export-Tests grün. | **Behoben** |
| **P1-6** `TaktSkiSensors.kt` Threading/Leak | `onListen` ruft vorab `onCancel(null)` auf; `@Volatile private var active` schützt `onSensorChanged` und `main.post`; 40-ms-Drosselung nutzt `SystemClock.elapsedRealtime()`. | **Behoben** |
| **P1-7** Pause, farbige Live-Route (A5), A3-Felder | `LiveSki` koppelt `onPauseChanged` → `ski?.setPaused(paused)`; Live-Route nutzt `LiveSkiSnapshot.liveRoute` + `SkiRoutePainter` (farbig/gestrichelt); `TaktSkiRunsTab` zeigt `Ø`/`Max` Gefälle in ° und % sowie `avgHr / maxHr bpm`. | **Behoben** |
| **P2-1** `stopWorkout`-Retry | `_pendingSkiTelemetryJson` in `WorkoutController` überlebt fehlgeschlagenes `putSession` und wird erst nach erfolgreichem `saveSkiTelemetry` bzw. Cancel geleert. | **Behoben** |
| **P2-2** 1-Frame-Landung | `_processJump` schließt Freifall vor der Landungsprüfung ab (`ski_imu.dart:348-375`); Test grün. | **Behoben** |
| **P2-3** `gSeries`-Verdichtung | `_downsampleGSeries` bildet zeitachsentreu auf max. 240 Bins über `[startTsMs, endTsMs]` ab (`ski_analyzer.dart:702-719`). | **Behoben** |
| **P2-4** Ehrlichkeit & Konsistenz | Live-Tempo `–` bei `null`; `_heroStatName` vermeidet doppelte Dauer ohne Höhe; Ski-spezifischer Leerzustand im Tab „Abfahrten“ ohne GPS; Höhen-Grafik fällt auf `ski.profile` zurück; Live-Höhenmeter geglättet + erst nach Run-Abschluss gebankt; `architektur.md` angeglichen. | **Behoben** |
| **P2-5** Overflow-Härtung & Tests | `Flexible` + `FittedBox` bei Scrub-Header, Symmetrie-Badge und Kacheln; Overflow-Test auf 360 px / 1.3× um Scrub, LiveSki und aktiven `TaktStripe` erweitert. | **Behoben** |
| **P2-6** `distanceKm` > 90 km/h | `_withRoute` nutzt bei Ski `ski.totalDistanceM / 1000` (45-m/s-Limit). | **Behoben** |
| **Zusatz** Emulator-/Praxisfixes | Eingefrorenes Barometer fällt in Live & Analyzer auf GPS zurück; `Position.speed == 0.0` bei echter Bewegung fällt auf Positionsdifferenz zurück; `TaktLook` bleibt über Picker → Setup → Live → Summary erhalten; `SkiMotionSummary.hasAnyMetric` verlangt `maxG >= 1.15` (1,0 g Stand-Gravitation erzeugt keine Kurvendynamik-Karte). | **Bestätigt** |

### Optionale Hinweise (nicht blockierend)
1. **Test-Detail in `test/takt/ski_ui_test.dart:404-409`:** Bei `360 px` Breite und `1.3×` Schriftgröße liegen die Reiter `Abfahrten` und `Grafiken` in den horizontal scrollbaren `SubTabs` rechts außerhalb des Viewports, sodass `t.tap(find.text(...))` ohne vorheriges `t.ensureVisible(...)` eine Hit-Test-Warnung ausgibt (kein App-Overflow, aber der Test wechselt dort faktisch noch nicht in die beiden Tabs).
2. **Kosmetik in `lib/takt/ski/ski_controller.dart:405`:** `LiveSkiSnapshot.hasBarometer` meldet `_imu.hasBarometer` statt des plausibilitätsgeprüften `useBaro`-Flags; bei eingefrorenem Barometer könnte das Live-Cockpit daher noch `· Barometer` anzeigen, obwohl intern bereits korrekt die GPS-Höhe genutzt wird.

---

## Abgleich gegen Anforderungen (A1–A7)

| Anforderung | Status (Runde 2) |
|---|---|
| **A1** Tempo-Limit 45 m/s für Ski/Snowboard | **Erfüllt** |
| **A2** Segmentierung Abfahrt / Lift / Pause (Live & Offline) | **Erfüllt** |
| **A3** Echte Ski-Kennzahlen aus GPS (inkl. Max-Puls, Gefälle °/%, Pistenfarbe) | **Erfüllt** |
| **A4** Bewegungssensor-Analyse (lageunabhängig, 1-Frame-Landung, Quellen-Fußnote) | **Erfüllt** |
| **A5** Live-Ski-Cockpit (persistente Bridge, Pause, farbige Live-Route, gedrosselt) | **Erfüllt** |
| **A6** Ski-Auswertung in Trainingsübersicht (Übersicht, Abfahrten, Grafiken) | **Erfüllt** |
| **A7** Takt-Konventionen, `StripeDodge`, Overflow, lokale Persistenz inkl. Backup/Restore/Kaskade | **Erfüllt** |

---

## Protokoll Runde 1 (historisch, inzwischen behoben)
Runde 1 ergab das Urteil **NACHBESSERN** wegen:
- **P0-1:** `activityHost(app)` erfasste `app.liveSkiBridge` vor `startWorkout` als `null`, sodass frisch gestartete Ski-Sessions dauerhaft leer blieben.
- **P1-1 bis P1-7:** Live-Run-Split nach ~2 s Stopp (`_runStartMs` statt Pausenstart), Lift als „Abfahrt“ ohne GPS-Höhe, „Pisten-km“-Mislabeling bei Distanz-Fallback, 25-Hz-Rebuild-Sturm in `TaktSkiController._emit`, fehlende Aufnahme von `takt_ski_telemetry` in `_restoreTables`/`_salvageTables`, Listener-Leak/Post-Cancel-Race/Uhrzeitsprung in `TaktSkiSensors.kt`, fehlende Pause-Verdrahtung/Live-Route-Phasen/A3-UI-Felder (`maxHr`, `avgSlopeDeg`, `%`).
- **P2-1 bis P2-6:** Retry-Verlust von `skiTelemetryJson`, 1-Frame-Landung in `_processJump`, fehlendes Downsampling von `gSeries`, kleinere Ehrlichkeit-/Konsistenz-Kantenfälle, Scrub-Overflow-Härtung und `distanceKm`-Limit.
