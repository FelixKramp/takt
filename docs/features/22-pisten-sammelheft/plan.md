# Plan: Pisten-Sammelheft

Fortschritt: 9/9 Aufgaben · fertig gebaut, unabhängig geprüft

| Anforderung | Aufgaben |
|---|---|
| A1 | 1, 3, 4, 6 |
| A2 | 1 |
| A3 | 2, 4 |
| A4 | 1, 4, 6 |
| A5 | 1, 6 |
| A6 | 5, 6 |
| A7 | 7 |
| A8 | 3, 6, 7, 8 |
| A9 | 1, 2, 4, 6, 7 |

## Aufgaben
- [x] **1** – Modelle, Skisaison, Fortschritt und Karten-Parser · erfüllt A2, A4, A5, A9 · Dateien: `booklet_models.dart`, `osm_resort_parser.dart` · Test: `test/takt/ski_booklet_parser_test.dart`, `ski_booklet_progress_test.dart`
- [x] **2** – Abgleich GPS-Spur gegen Pisten und Lifte samt Bestzeit · erfüllt A3, A9 · nach 1 · Datei: `piste_matcher.dart` · Test: `ski_booklet_matcher_test.dart`
- [x] **3** – Gebietssuche und Download · erfüllt A1, A8 · nach 1 · ∥ mit 2 · Datei: `osm_resort_client.dart` · Test: `ski_booklet_client_test.dart`
- [x] **4** – Speichern, rückwirkend abgleichen, Löschkaskaden, Backup, Pausen in der Ski-Telemetrie · erfüllt A1, A3, A4, A9 · nach 2 und 3 · Dateien: `booklet_store.dart`, `lib/data/db.dart`, `ski_models.dart`, `ski_controller.dart` · Test: `ski_booklet_store_test.dart`
- [x] **5** – Gebietskarte · erfüllt A6 · nach 1 · Datei: `booklet_map.dart` · Test: `ski_booklet_ui_test.dart`
- [x] **6** – Sammelheft-Screen, Suche, Detail · erfüllt A1, A4–A6, A8, A9 · nach 4 und 5 · Dateien: `booklet_screen.dart`, `booklet_widgets.dart` · Test: `ski_booklet_ui_test.dart`
- [x] **7** – Einstiege in Setup und Ski-Zusammenfassung, Abgleich nach dem Beenden · erfüllt A7, A8, A9 · nach 6 · Dateien: `booklet_entry.dart`, `setup.dart`, `summary.dart`, `workout_controller.dart` · Test: `ski_booklet_entry_test.dart`
- [x] **8** – Gegenprobe mit echten Kartendaten (simulierte Abfahrten), Bildschirmfotos, Emulator · A1–A9 · nach 7 · Emulator: Suche und Laden live, zwei Skitage rückwirkend, Live-Fahrt samt neuer Bestzeit im Flugmodus
- [x] **9** – Unabhängige Prüfung, Doku, Version · nach 8 · drei Runden, zuletzt **bestanden** (`pruefung.md`), offen und mittel: G1

`∥` = parallel baubar.
