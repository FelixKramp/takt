# Feature 21 – Ski- & Snowboard-Tracking (Architektur)

## Modulstruktur (neuer Code unter `lib/takt/ski/`)
- `lib/takt/ski/ski_models.dart`: Unveränderliche Datenmodelle (`SkiSegmentKind`, `SkiSegment`, `SkiRun`, `SkiTurn`, `SkiJump`, `SkiMotionSummary`, `SkiTelemetryData`, `SkiProfilePoint`, `SkiAnalysis`, `LiveSkiSnapshot`, `isSkiSport`).
- `lib/takt/ski/ski_imu.dart`: Reine, deterministische IMU-Signalverarbeitung (Gravitations-Tiefpass, `ω_yaw = ω · ĝ`, Schwung-Zustandsmaschine mit Kurvenradius/Schräglage/G-Kraft, Freifall-Sprungerkennung, Barometer-Höhendelta).
- `lib/takt/ski/ski_analyzer.dart`: Reine GPS+Sensor-Analyse-Engine (Barometer-/GPS-Höhenfusion, Abfahrt-/Lift-/Pause-Segmentierung mit Ziehweg-Toleranz, spike-robuste Höchstgeschwindigkeit, Gefälleberechnung, HR-Zuordnung je Abfahrt, Verknüpfung mit IMU-Schwüngen/Sprüngen).
- `lib/takt/ski/ski_sensors.dart`: Plattform-Bridge zu `takt/ski_sensors` (EventChannel) und `takt/ski_sensors_info` (MethodChannel), komplett mockbar für Tests.
- `lib/takt/ski/ski_controller.dart`: Live-Koordinator während einer laufenden Ski-/Snowboard-Session; kombiniert GPS-Fixes + IMU-Stream zu `ValueListenable<LiveSkiSnapshot>` und exportiert `SkiTelemetryData` beim Beenden.
- `lib/takt/ski/ski_live_view.dart`: Live-Ski-Cockpit im Takt-Pult-Design (genutzt in `liveFor` über `LiveShell`).
- `lib/takt/ski/ski_painters.dart`: CustomPainter für farbcodierte Ski-Pistenkarte (Abfahrten nach Speed blau→orange, Lifte gestrichelt, Fokus auf einzelne Abfahrt) und ablesbares Höhen-/Tempo-Profil mit Scrub-Marker.
- `lib/takt/ski/ski_summary_views.dart`: Alle UI-Bausteine für die Ski-Auswertung (Hero, Highlight-Kacheln, Zeitaufteilungs-Balken, Pistenkarte, Höhen-/Tempo-Scrub, Kurvendynamik-Karte mit Links/Rechts-Tug-of-War, Abfahrten-Tab, Ski-Grafiken).

## Nativer Android-Sensor-Kanal
- `android/app/src/main/kotlin/wtf/openstrap/openstrap_edge/TaktSkiSensors.kt`: Registriert in `NativeChannels.kt`. Hört nur solange Dart den EventChannel abonniert hat (~25 Hz Accel/Gyro/Gravity, ~2 Hz Barometer).

## Persistenz (additiv, ohne Schema-Versions-Konflikt)
- `lib/data/db.dart`: Tabelle `takt_ski_telemetry (session_id TEXT PRIMARY KEY, payload_json TEXT NOT NULL, updated_ts INTEGER NOT NULL)` angelegt in `_repairOpenSchema` und `_createUserTables`, kaskadiert in `deleteSession` und `deleteDays`.
- Methoden: `saveSkiTelemetry(sessionId, json)` und `skiTelemetry(sessionId)`.

## Punktuelle Upstream-Haken (`TAKT (Feature 21)`)
1. `lib/gps/route_tracker.dart`: Speed-Clamping nutzt `maxSpeedMps` statt hartkodiertem `kMaxPlausibleSpeedMps` (Default identisch, 100 % abwärtskompatibel); optionaler `onPoint`-Callback speist `TaktSkiController` aus dem bestehenden GPS-Stream.
2. `lib/state/workout_controller.dart` & `lib/state/app_state.dart`: Ski-`maxSpeedMps = 45.0` für `isSkiSport(type)`, Lebenszyklus von `TaktSkiController` (Start bei Ski-Workout, Speichern bei `stopWorkout`, Aufräumen bei Cancel/Dispose).
3. `lib/ui2/activity/live.dart`: `ActivityHost` trägt optional `LiveSkiBridge? ski`; `liveFor` öffnet für `isSkiSport` das `LiveSki`-Cockpit in `LiveShell`.
4. `lib/ui2/activity/setup.dart`: Kompakte Info-Zeile zu GPS + Bewegungssensoren bei Ski/Snowboard.
5. `lib/ui2/activity/summary.dart`: `ActivityResult` trägt optional `SkiAnalysis? ski`; bei `r.ski != null` rendert `ActivitySummary` die Ski-Hero-Karte, Ski-Übersicht, den Tab „Abfahrten“ und Ski-Grafiken.
6. `lib/ui2/screens/workout_screen.dart`: `_withRoute` + `_detailOf` + `_finishSession` laden `takt_ski_telemetry` und berechnen `SkiAnalysis` für `isSkiSport` (mit GPS-Punkten, HR-Samples und optionalen Sensordaten).
