# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2026-12-30 · **Letzter Commit:** `main` = `origin/main` (Build 63) · **Version:** 0.5.1+63

## Zuletzt dazugekommen
- 30.12. (Claude, Build 63): **Feature 23 – Echte Karte und Abfahrts-Seite** (`lib/takt/ski/run/`, `lib/takt/ski/booklet/basemap_*.dart`):
  - Kartenbild von basemap.at (CC-BY 4.0, nur Österreich) lädt nach einem Tipp im Sammelheft und liegt danach offline unter Pisten, Skitag und Abfahrt. Kacheln sind Dateien im App-Ordner, keine Datenbanktabelle.
  - Jede Abfahrt hat eine eigene Seite: Linie nach Tempo, Profil nach Steilheit, Abspielen (10×), Sprungmarken, Tempobereiche, Platz und Abstand zur Bestzeit.
  - Am Ski-Analyzer geändert: Jeder Profilpunkt kennt Ort, Puls, Schrittweite und ob davor GPS fehlt (`SkiProfilePoint.gap`). Über eine Lücke wird nie gezeichnet und nie Gefälle gerechnet; was eine Lücke ist, steht in `architektur.md` (Feature 23) und `_usualStepMs`. Die Uhrzeit einer Fahrt im Heft zählt ab dem Losfahren, auch nach langer Rast (`piste_matcher.dart`). Ältere Skitage übernehmen das über „Skitage neu abgleichen“.
  - Geprüft: **BESTANDEN** (`docs/features/23-pistenkarte-abfahrt/pruefung.md`).
- 29.12. (Claude, Build 62): **Feature 22 – Pisten-Sammelheft** (`lib/takt/ski/booklet/`, OpenStreetMap, offline). Piste ab 75 %, Lift ab 60 % gefahren (**BESTANDEN**).
- 27.12. (Antigravity, Build 61): **Feature 21 – Ski- & Snowboard-Tracking** (**BESTANDEN**).
- 23.12. (Claude, Build 60): **Feature 20 – Live-Puls für den Startbildschirm „Pult“**.

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein Firmware-Downgrade; offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Schon vor Feature 22 rot: `app_state_sync_dispose` (1), `health_workout_export_delete_gate` (1), `reset_quiesces_ingest` (3), `settings_report_l10n` (4), `ui2_tokens` (1). `test/takt/today_screen_test.dart` hängt.
- Schwere Rechentests (`derive_*`, `lowres_validation`, `synthetic_e2e`) laufen unter Last in die 30-s-Grenze: allein mit `--timeout 600s` starten.

## Offen
- Feature 22, Befund **G1** (mittel): Ohne Barometer kann eine lange Rast mitten auf der Piste Haken und Zeit dieser Fahrt kosten. Dazu fehlt ein Test mit schwankender Höhe im Stand.
- Feature 21: Fällt das GPS in der Gondel länger als eine Minute aus, zählt Takt zwei Lifte statt einem.
- Feature 23, Hinweise aus der Prüfung: Stottert das GPS minutenlang, bleiben einzelne kurze Aussetzer unerkannt (H7). Antwortet der Kartenserver einmal mit 404, bleibt die Kachel leer, bis man die Karte entfernt und neu lädt (H4).
- Feature 21: Stehen über 60 s ohne GPS-Punkte fehlt in der Aufteilung Abfahrt/Lift/Pause (H5).
- Feature 21 bis 23 auf einer echten Piste prüfen (bisher simuliert, echte Pistendaten, Emulator).
- `takt_today_screen.dart`, `_loadLastValues`: greift nach dem Schließen noch auf den Bildschirm zu (alter Fehler, nur im Protokoll sichtbar).
- Am echten Gerät offen: Live-Puls in Pult mit Band, 7-/28-Tage-Regelmäßigkeit, Feature 19.
- Ohne Verbindung zum Handy fehlt der Puls im Basis-Modus dauerhaft (Band liefert nichts nach), betrifft vor allem Training.
- Mac-App (vorgeschlagen, Bau noch nicht freigegeben); Benachrichtigungstexte in `l10n`; iOS-Simulator-Build.
