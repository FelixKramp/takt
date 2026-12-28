# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2026-12-29 · **Letzter Commit:** `main` = `origin/main` (Build 62) · **Version:** 0.5.1+62

## Zuletzt dazugekommen
- 29.12. (Claude, Build 62): **Feature 22 – Pisten-Sammelheft** (`lib/takt/ski/booklet/`, drei additive Tabellen `takt_ski_resorts`, `takt_ski_checkins`, `takt_ski_booklet_overrides`, Kartendaten von OpenStreetMap, danach offline):
  - Pisten und Lifte je Skigebiet werden aus der GPS-Spur abgehakt, auch rückwirkend; Bestzeit pro Piste; Saison und „Alle Zeiten“; Karte; Haken von Hand korrigierbar. Einstieg im Ski-Startscreen und in der Ski-Zusammenfassung.
  - Regeln: Piste ab 75 % vom Hauptweg, Lift ab 60 %. Fahrten werden an den Wendepunkten der Höhe getrennt (`piste_matcher.dart`).
  - Geprüft: `flutter analyze` 0, Takt-Suite grün, zwei echte Skigebiete simuliert, Emulator, unabhängiger Prüfer **BESTANDEN** (dritte Runde, `docs/features/22-pisten-sammelheft/pruefung.md`).
- 27.12. (Antigravity, Build 61): **Feature 21 – Ski- & Snowboard-Tracking** (**BESTANDEN**).
- 23.12. (Claude, Build 60): **Feature 20 – Live-Puls für den Startbildschirm „Pult“**.
- 21.12. (Antigravity, Build 59): **Regelmäßigkeit im Schlaf-Tab über 7 und 28 Tage** (**BESTANDEN**).

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein Firmware-Downgrade; offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Schon vor Feature 22 rot: `app_state_sync_dispose` (1), `health_workout_export_delete_gate` (1), `reset_quiesces_ingest` (3), `settings_report_l10n` (4), `ui2_tokens` (1). `test/takt/today_screen_test.dart` hängt.

## Offen
- Feature 22, Befund **G1** (mittel): Ohne Barometer kann eine lange Rast mitten auf der Piste Haken und Zeit dieser Fahrt kosten. Dazu fehlt ein Test mit schwankender Höhe im Stand.
- Feature 22 auf einer echten Piste prüfen (bisher nur simuliert und im Emulator).
- Build 61 am echten Gerät: Ski-Tracking draußen, Live-Puls in Pult mit Band, 7-/28-Tage-Regelmäßigkeit, Feature 19.
- Ohne Verbindung zum Handy fehlt der Puls im Basis-Modus dauerhaft (Band liefert nichts nach), betrifft vor allem Training.
- Mac-App (vorgeschlagen, Bau noch nicht freigegeben); Benachrichtigungstexte in `l10n`; iOS-Simulator-Build.
