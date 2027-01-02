# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2027-01-02 · **Letzter Commit:** `main` = `origin/main` (Build 64) · **Version:** 0.5.1+64

## Zuletzt dazugekommen
- 02.01. (Claude + Antigravity, Build 64): **Feature 25 – Ski genauer** (`lib/takt/ski/gpx/`, `edit/`, `season/`, `remind/`, `route_hints.dart`, `TaktSkiFence.kt`):
  - Echtes gehaltenes Höchsttempo (≥ 2 s, `HeldPeak`) samt Hangfaktor am Gefälle, konsistent in Skitag, Abfahrt, Sammelheft und Live-Ansicht; eine Abfahrt zählt zwischen zwei Liften (inkl. flacher Verbindungsgondel und Gondel-GPS-Lücke).
  - Aufnahme hängt nicht am Bluetooth (`FOREGROUND_SERVICE_TYPE_LOCATION`), übersteht App-Abbruch (hängt an, Lücke sichtbar, 12-h-Fenster für Ski), Trainingstage ohne Band bleiben im Tages-Schalter von „Heute“ sichtbar; Hinweis vor dem Start bei Akku-/Standort-Bremse.
  - GPX-Import (lokal, Duplikat-/Überschneidungsschutz), nachträgliches Korrigieren in der Zeitleiste (`takt_ski_edits`, Original bleibt erhalten, Heute/Verlauf/Detail/Sammelheft/Saison rechnen neu), Saison-Übersicht (`takt_ski_day_stats`), ab Werk ausgeschaltete Erinnerung an Talstationen (mit Start-Knopf auch nach Kaltstart).
  - Geprüft: **BESTANDEN** in Runde 3 (`docs/features/25-ski-genauer/pruefung.md`), 348/348 Ski-Tests + Kotlin-Tests + Lint 0.
- 01.01. (Claude): **Feature 24 – Ernährung** in separatem Worktree (`24-ernaehrung`): Spec und Architektur Etappe 1.
- 30.12. (Claude, Build 63): **Feature 23 – Echte Karte (basemap.at, offline) und Abfahrts-Seite** (**BESTANDEN**).
- 29.12. (Claude, Build 62): **Feature 22 – Pisten-Sammelheft** (OpenStreetMap, offline, **BESTANDEN**).
- 27.12. (Antigravity, Build 61): **Feature 21 – Ski- & Snowboard-Tracking** (**BESTANDEN**).

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein Firmware-Downgrade; offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Schon vor Feature 22 rot: `app_state_sync_dispose` (1), `health_workout_export_delete_gate` (1), `reset_quiesces_ingest` (3), `settings_report_l10n` (4), `ui2_tokens` (1). `test/takt/today_screen_test.dart` hängt.
- Schwere Rechentests (`derive_*`, `lowres_validation`, `synthetic_e2e`) allein mit `--timeout 600s` starten.

## Offen
- Feature 25 Build 64 aufs echte Handy installieren (lag beim Bau nicht am USB-Kabel) und Features 21–25 auf einer echten Piste prüfen.
- Feature 22, Befund **G1** (mittel): Ohne Barometer kann eine lange Rast mitten auf der Piste Haken und Zeit kosten.
- Feature 23/25 Hinweise: Minutenlang stotterndes GPS (H7 Feature 23), einzelne 404-Kachel (H4 Feature 23), `skiTilt` > 80 % vs. 100 % (H1 Feature 25), `KeepAliveWorker` ohne Band (H4 Feature 25).
- `takt_today_screen.dart`, `_loadLastValues`: greift nach dem Schließen noch auf den Bildschirm zu (alter Fehler, nur im Protokoll).
- Am echten Gerät offen: Live-Puls in Pult mit Band, 7-/28-Tage-Regelmäßigkeit, Feature 19; ohne Verbindung fehlt der Puls im Basis-Modus.
- Mac-App (noch nicht freigegeben); Benachrichtigungstexte in `l10n`; iOS-Simulator-Build.
