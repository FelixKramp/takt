# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2026-12-27 · **Letzter Commit:** lokal `main` (Build 61, unpushed; Basis `origin/main` `10fd0968`) · **Version:** 0.5.1+61

## Zuletzt dazugekommen
- 27.12. (Antigravity, Build 61): **Feature 21 – Ski- & Snowboard-Tracking** (`lib/takt/ski/`, `TaktSkiSensors.kt`, additive Tabelle `takt_ski_telemetry`):
  - Eigenes Live-Ski-Cockpit (Tempo > 90 km/h via `maxSpeedMps: 45`, 1-Hz-Android-GPS, Abfahrt/Lift/Pause-Erkennung, Live-Pistenkarte) und Takt-Pult-Zusammenfassung (Übersicht, Abfahrten, Grafiken).
  - GPS + Barometer + orientierungsunabhängige Handy-IMU: Höhenmeter, Gefälle (Blau/Rot/Schwarz), Kurvendynamik (Links/Rechts-Symmetrie, Kurvenradius, Schräglage, G-Kraft, Sprünge/Airtime), ehrliche Absenz-Zustände.
  - Geprüft: `flutter analyze` 0 Fehler, Ski-/Regressions-Tests grün (`TZ=Asia/Tokyo`), Debug-APK im Android-Emulator (Live-Route + Summary + Abfahrten) verifiziert, unabhängiger Prüfer **BESTANDEN** (`docs/features/21-ski-tracking/pruefung.md`).
- 23.12. (Claude, Build 60): **Feature 20 – Live-Puls für den Startbildschirm „Pult“** (`TaktPulse.kt`, `lib/takt/pult_pulse.dart`), im Emulator geprüft.
- 21.12. (Antigravity, Build 59): **Regelmäßigkeit im Schlaf-Tab über 7 und 28 Tage** (50/50-Schnitt, **BESTANDEN**).
- 16.12. (Claude, Build 58): **Morgen ohne Batterie nach Abendsport behoben**.
- 15.12. (Antigravity, Build 57): **Feature 19 – Wochenüberblick im Körperalter-Screen** (**BESTANDEN**).

## Auf dem Gerät geprüft
- 14.12.: HR-only-SRI & automatische Effizienz-Ausblendung (Builds 55–56) sowie 24h-Praxistest `0x2A37` auf WHOOP 5.0 (fw 50.43) verifiziert.

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein Firmware-Downgrade; offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Bekannt: `test/takt/today_screen_test.dart` (`A8: Abgeschlossenes Training wird gespeichert`) hängt aktuell / läuft in Timeout; übrige Takt-Tests grün (`TZ=Asia/Tokyo` umgeht Mitternachts-Randfälle).

## Offen
- Build 61 am echten Gerät prüfen (Ski-Tracking draußen / Piste, Live-Puls in Pult mit echtem Band, 7-/28-Tage-Regelmäßigkeit, Nacht nach Abendsport, Feature 19); Pushen nach `origin/main` erst nach Freigabe.
- Ohne Verbindung zum Handy fehlt der Puls im Basis-Modus dauerhaft (Band liefert nichts nach), betrifft vor allem Training.
- Mac-App (vorgeschlagen, Bau noch nicht freigegeben); Benachrichtigungstexte in `l10n`; iOS-Simulator-Build.
