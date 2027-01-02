# Plan: Feature 25

Fortschritt: 17/18 Aufgaben

| Anforderung | Aufgaben |
|---|---|
| A1 | 1, 2, 4 |
| A2 | 2 |
| A3 | 6 |
| A4 | 5 |
| A5 | 7 |
| A6 | 8, 10 |
| A7 | 3, 9 |
| B1 | 12 |
| B2 | 11 |
| B3 | 10 |

- [x] 25-1 Rohes Tempo speichern, fortgesetzte Aufnahme hängt an (A1, Randfall „App beendet“) — `ski_genauer_test.dart`, `ski_resume_test.dart`
- [x] 25-2 Hangfaktor und gehaltenes Höchsttempo (A1, A2) — `ski_genauer_test.dart`
- [x] 25-3 Abfahrt zwischen zwei Liften, flache Gondel, Lift über GPS-Lücke (A7) — `ski_analyzer_test.dart`, `ski_genauer_test.dart`; springende Höhe in der Bergstation ist kein Lift
- [x] 25-4 Live-Anzeige mit gleicher Regel (A1) — `ski_imu_test.dart`, `ski_genauer_test.dart`
- [x] 25-5 Dienst ohne Bluetooth, Text, Weiterlaufen nach Abbruch (A4, Randfall) — `TaktRouteServiceTypesTest.kt`, `ski_resume_test.dart`
- [x] 25-6 Trainingstage im Tages-Schalter (A3) — `ski_day_visible_test.dart`
- [x] 25-7 Hinweis vor dem Start (A5) — `ski_route_hints_test.dart`
- [x] 25-8 GPX importieren (A6) — `ski_gpx_test.dart`
- [x] 25-9 Abgleich mit echtem Tag, Datei bleibt privat (A7) — `ski_real_day_test.dart` (läuft nur mit `TAKT_SKI_DAYS=<Ordner>`, sonst übersprungen)
- [x] 25-10 Saison auf einen Blick, Import-Knopf (B3, A6) — `ski_season_test.dart`, `ski_season_ui_test.dart`
- [x] 25-11 Skitag korrigieren (B2) — `ski_edit_test.dart`, `ski_timeline_test.dart`
- [x] 25-12 Erinnerung im Skigebiet (B1) — `ski_remind_test.dart`, `ski_remind_ui_test.dart`, `TaktSkiFenceTest.kt`
- [x] 25-13 Ganze Testsuite, Emulator, erste unabhängige Prüfung (`pruefung.md`, 6× Mittel, 4× Klein)
- [x] 25-14 Befunde M1, M2, M3 beheben: echtes Höchsttempo ohne Schnitt-Aufblähung, Live-Peak über Pause kappen, Live-Lücke nach Abbruch (A1, Randfälle) — `ski_genauer_test.dart`, `ski_resume_test.dart`, `ski_run_track_test.dart`
- [x] 25-15 Befund M4 beheben: GPX-Parser ohne quadratisches Backtracking (A6) — `ski_gpx_test.dart`
- [x] 25-16 Befunde M5, M6, K1, K4 (+ H2, H3) beheben: Puls-Löschen, Backup-Cache-Abgleich, Sammelheft-Edits, gekürzte Dauer auf Heute (B2, B3) — `ski_edit_test.dart`, `ski_season_test.dart`
- [x] 25-17 Befunde K2, K3 (+ H5) beheben: Talstation mehrteiliger Lifte, SnackBar-Verhalten (B1, B2, A6) — `ski_remind_test.dart`, `ski_timeline_test.dart`, `ski_season_ui_test.dart`
- [ ] 25-18 Nachprüfung durch frischen Prüfer, Version, STAND, Release-Build
