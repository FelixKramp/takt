# Plan: Echte Karte und Abfahrts-Seite

Fortschritt: 9/9 Aufgaben · fertig

| Anforderung | Aufgaben |
|---|---|
| B1 | 1, 2, 4 |
| B2 | 2, 4, 8 |
| B3 | 1, 3, 4, 7 |
| B4 | 6, 7 |
| B5 | 5, 6 |
| B6 | 5, 6 |
| B7 | 3, 4, 5, 6, 7 |

## Aufgaben
- [x] **1** – Kachelplan, Österreich-Grenze, Web-Mercator-Rahmen · erfüllt B1, B3 · Datei: `basemap_tiles.dart` · Test: `test/takt/ski_basemap_test.dart` — grün, Plan trifft die echte Größe auf 0,2 MB
- [x] **2** – Laden, Fortsetzen, Speichern, Löschen · erfüllt B1, B2 · nach 1 · Datei: `basemap_store.dart` · Test: `ski_basemap_test.dart` — grün, echte Pakete 2,9 / 3,3 / 9,3 MB
- [x] **3** – Kartenebene (dunkel und hell) unter der Pistenkarte · erfüllt B3, B7 · nach 1 · Dateien: `basemap_layer.dart`, `booklet_map.dart` · Test: `ski_basemap_ui_test.dart` — grün, mit echten Kacheln angesehen; Kartenbild wird auf seinen Rahmen beschnitten
- [x] **4** – „Karte laden“ im Heft und beim Laden des Gebiets · erfüllt B1, B2, B3, B7 · nach 2 und 3 · Dateien: `basemap_bar.dart`, `booklet_screen.dart`, `booklet_search.dart` · Test: `ski_basemap_ui_test.dart` — grün, dazu `ski_booklet_ui_test.dart` (Schritt nach dem Laden)
- [x] **5** – Verlauf einer Abfahrt rechnen · erfüllt B5, B6, B7 · ∥ mit 1 · Dateien: `ski_analyzer.dart`, `run/run_track.dart` · Test: `ski_run_track_test.dart` — grün, Gefälle-Fenster gemeinsam mit der Liste
- [x] **6** – Abfahrts-Seite mit Abspielen · erfüllt B4–B7 · nach 3 und 5 · Dateien: `run/run_screen.dart`, `run/run_painters.dart`, `run/run_source.dart` · Test: `ski_run_ui_test.dart` — grün; Piste, Platz und Abstand stehen direkt unter der Karte
- [x] **7** – Einstiege: Liste, Karte des Skitags, Fahrten im Heft · erfüllt B3, B4, B7 · nach 6 · Dateien: `ski_summary_views.dart`, `booklet_widgets.dart`, `summary.dart` · Test: `ski_run_ui_test.dart` — grün, dazu `ski_run_source_test.dart` (echte Datenbank, 22 000 Punkte)
- [x] **8** – „Alle Daten löschen“, Datenschutztext · erfüllt B1, B2 · nach 2 · Dateien: `app_state.dart`, `PRIVACY.md` · Test: `ski_basemap_test.dart` — grün, `ski_basemap_reset_test.dart` löscht über den echten Weg
- [x] **9** – Gegenprobe mit echter Karte, Bildschirmfotos, Emulator, unabhängige Prüfung, Version · B1–B7 · nach 8 — bestanden nach vier Runden; die Funde betrafen Kartenladen, Tempo im Halt und vor allem, wann ein GPS-Aussetzer eine Lücke ist

`∥` = parallel baubar.
