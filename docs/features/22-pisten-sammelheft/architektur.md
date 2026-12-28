# Feature 22 – Pisten-Sammelheft (Architektur)

## Leitidee & Datenschutz
- **GPS-Tracks bleiben 100 % auf dem Gerät.** Zum Laden eines Skigebiets werden ausschließlich ein Suchbegriff oder eine grobe Such-Koordinate (auf ~1 km gerundet) an die öffentliche OpenStreetMap-Overpass-/Nominatim-Schnittstelle gesendet. Der gesamte Pisten-Abgleich läuft rein lokal in Dart (schwere Läufe in einem Hintergrund-Isolate, nie auf dem UI-Thread).
- **Alles unter `lib/takt/ski/booklet/`** (neuer Code sauber gekapselt, Upstream-Dateien nur mit winzigen `TAKT (Feature 22)`-Haken).

## Modulstruktur (`lib/takt/ski/booklet/`)
| Datei | Aufgabe |
|---|---|
| `booklet_models.dart` | Werttypen: Gebiet, Piste, Lift, Skisaison (1.10.–30.9.), Fahrt, Handkorrektur, daraus berechneter Fortschritt (`ResortProgress`) und Tagesbeitrag (`sessionEntries`). |
| `geo_line.dart` | Meter-Ebene, Projektion auf Linien, Vereinfachen (Douglas-Peucker). |
| `osm_resort_parser.dart` | Overpass-Antwort → Gebiet. Fasst Teilstücke zusammen, verkettet sie bergab (Ende → Anfang < 30 m), legt die Messstrecke `timedLine` fest (`null`, wenn < 80 % des Hauptwegs oder < 200 m). |
| `osm_resort_client.dart` | Netz: Suche nach Name (Overpass, dann Ort über Nominatim), Umkreis 15 km, Download. Zweiter Server als Ersatz, Größenlimit, drei Fehlerarten. |
| `piste_matcher.dart` | Reiner Abgleich einer GPS-Spur gegen Pisten und Lifte samt Zeit. |
| `booklet_store.dart` | Einziger Datenbankzugriff. Alle Schreibvorgänge laufen nacheinander, der Abgleich im Isolate (`off_main.dart`). |
| `booklet_map.dart` | Offline-Karte. Ohne Zahlen, weil gemalter Text dem Displaystreifen nicht ausweichen kann. |
| `booklet_screen.dart`, `booklet_widgets.dart`, `booklet_search.dart` | Heft, Detailblatt, Suchblatt. `BookletView` ist frei von Datenbank und Netz. |
| `booklet_entry.dart` | Zeile im Ski-Setup, Karte in der Ski-Zusammenfassung. |
| `booklet_text.dart` | Texte (de/en) und Formate. |

### So wird abgeglichen
- **Berg- und Abfahrten** trennt allein die Höhe: Ein neuer Abschnitt beginnt, wenn es 25 Höhenmeter in die andere Richtung geht. Rasten, ein stehender Lift oder ein kurzer Gegenanstieg teilen nichts, egal wo sie liegen. An den Umkehrpunkten überlappen die Abschnitte um 10 Höhenmeter.
- **Abdeckung** misst Fortschritt entlang der Linie in 15-m-Stücken: 75 % bei Pisten, 60 % bei Liften. Kreuzen oder im Lift darüberfahren deckt nichts ab.
- **Hauptweg** ist der längste Weg von oben nach unten (kleine Kartenlücken überbrückt). Gezählt werden alle auf der Piste gefahrenen Meter, also auch die auf einer Variante, geteilt durch die Länge des Hauptwegs. Jeder Schritt zählt nur für das nächstgelegene Teilstück, parallele Linien also nicht doppelt. Eine kurze Abzweigung allein reicht so nicht.
- **Uhrzeit** einer Fahrt ist der Moment, in dem es wirklich losgeht, nicht der Beginn der Rast davor. In der Gondel dürfen GPS-Punkte bis zu 3 Minuten oder 600 m fehlen.
- **Falsch herum gezeichnete Pisten** zählen nur, wenn die Spur dabei wirklich fällt (mindestens 5 m und 4 % des Wegs).
- **Lücken** über 60 s zählen auf Pisten nicht als gefahren. Für die Zeit gilt die engere Regel der Spec (> 10 s und > 60 m).
- **Pausen des Nutzers** speichert die Ski-Telemetrie mit (`pausesMs`), das GPS läuft in der Pause weiter.
- **Kartenschnipsel** unter 150 m gehen in der angrenzenden Piste mit gleicher Nummer oder gleichem Namen auf.
- **Ausblenden (A4)** gilt für Fahrten bis zu diesem Moment. Eine spätere echte Fahrt zählt wieder.
- Unter 25 Höhenmetern gibt es weder Abfahrt noch Liftfahrt, solche Pisten lassen sich nur von Hand abhaken. An Übungshängen knapp darüber (bis etwa 30 Höhenmeter) können mehrere Runden als eine Fahrt zählen.
- **Ohne Barometer** (nur GPS-Höhe, auch Skitage von vor Feature 21) kann eine lange Rast mitten auf der Piste die Fahrt teilen, wenn die GPS-Höhe im Stand um rund 25 m schwankt. Dann fehlen Haken und Zeit dieser einen Fahrt (Befund G1 in `pruefung.md`, simuliert, nicht an echten Skitagen gemessen).

## Persistenz (additiv in `lib/data/db.dart`, ohne Schema-Version-Bump)
Drei additive Tabellen in `_repairOpenSchema`, `_createUserTables`, `_salvageTables`, `_restoreTables` und `wipeAll`:
1. `takt_ski_resorts (id TEXT PRIMARY KEY, name TEXT NOT NULL, bbox_json TEXT NOT NULL, payload_json TEXT NOT NULL, updated_ts INTEGER NOT NULL)` — speichert Pisten & Lifte inkl. komprimierter Geometrie komplett offline (~35 KB für 86 Pisten).
2. `takt_ski_checkins (resort_id TEXT NOT NULL, item_kind TEXT NOT NULL, item_id TEXT NOT NULL, session_id TEXT NOT NULL, run_index INTEGER NOT NULL, ts_ms INTEGER NOT NULL, max_speed_mps REAL, duration_ms INTEGER, PRIMARY KEY (resort_id, item_kind, item_id, session_id, run_index))` — automatische GPS-Treffer; die Saison folgt aus `ts_ms`; kaskadiert beim Löschen einer Session (`deleteSession`, `deleteDays`) und beim Löschen eines Gebiets.
3. `takt_ski_booklet_overrides (resort_id TEXT NOT NULL, item_kind TEXT NOT NULL, item_id TEXT NOT NULL, season TEXT NOT NULL, state TEXT NOT NULL, updated_ts INTEGER NOT NULL, PRIMARY KEY (resort_id, item_kind, item_id, season))` — `state IN ('checked', 'dismissed', 'removed')`: von Hand abgehakt, erkannte Fahrten ausgeblendet, oder Merker für einen über „Alle Zeiten“ entfernten Handhaken (eine Stunde lang rückholbar).

Beim Wiederherstellen gewinnen der neuere Kartenstand und die neuere Handkorrektur; Treffer eines Skitags kommen nur als Ganzes zurück.

Wird die Sportart eines Skitags geändert, zählen seine Treffer sofort nicht mehr (die Abfrage prüft die Sportart mit). Nach dem Einspielen eines Backups läuft der Abgleich neu, damit alle Zeiten zum geladenen Kartenstand gehören.

Nach einer Gebiets-Aktualisierung werden die Treffer Skitag für Skitag aus `workout_route` neu berechnet und ersetzt, Reste verschwundener Pisten entfernt; Handkorrekturen bleiben. Skitage ohne gespeicherte Spur behalten ihre Treffer.

**Gegenprobe mit echten Kartendaten (28.12.2026, OpenStreetMap), simulierte Abfahrten mit ~7 m GPS-Streuung und Schwüngen:**

| | großes Gebiet | kleines Gebiet |
|---|---|---|
| Pisten im Heft | 86 | 31 |
| erkannt (ab 130 m Länge) | 76 von 76 | 29 von 29 |
| davon ab 222 m mit 90 s Halt kurz nach dem Start, in der Mitte oder kurz vor dem Ziel | 72 von 72 | 26 von 26 |
| fälschlich zusätzlich | 3 (kurze Nachbarstücke) | 0 |
| Messstrecke vorhanden | 70 von 73 Pisten ab 222 m | 26 von 28 |
| Zeit gemessen, mittlere Abweichung | 66 von 70, 0,0 s | 25 von 26, 0,1 s |
| Lifte erkannt | 41 von 46 (Rest ≤ 113 m) | 14 von 15 |

Ohne Messstrecke bleiben Pisten mit größeren Lücken in der Karte.

## Punktuelle Upstream-Haken (`TAKT (Feature 22)`)
1. `lib/data/db.dart`: drei additive Tabellen, Löschkaskade, Backup-Listen.
2. `lib/ui2/activity/setup.dart`: Klickbare Zeile „Pisten-Sammelheft“ unter dem Ski-Tracking-Hinweis (nur bei `isSkiSport`).
3. `lib/state/workout_controller.dart`: Abgleich im Hintergrund, sobald eine Ski-Session gespeichert ist, auch wenn sie erst beim nächsten App-Start beendet wird.
4. `lib/ui2/activity/summary.dart`: `TaktSkiDayCard` unter der Ski-Übersicht. Wurde der Tag noch nie abgeglichen, holt sie das nach.
5. `lib/state/app_state.dart`: Abgleich nach dem Einspielen eines Backups.
6. `lib/data/recent_slice.dart`: die drei Tabellen kommen nie in einen Fehlerbericht.

## Externe Dienste & Kosten
- **OpenStreetMap (Overpass API + Nominatim):** kostenlos, kein API-Key, kein Account, keine manuelle Einrichtung für Felix nötig. Nur auf expliziten Nutzer-Tipp aktiv; danach 100 % offline.
