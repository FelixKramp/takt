---
feature: 19-wochenueberblick
---
# Plan: Wochenüberblick im Körperalter-Screen

Ablauf streng nach Test-First (TDD). Jeder Test trägt seine Anforderungs-ID (`WO1`–`WO9`).

## Schritte
- [x] **19-1 Reine Rechnung (`lib/takt/health/week_overview.dart`)**
  - Tests zuerst in `test/takt/week_overview_test.dart`:
    - `WO1`/`WO2`: Prozent vom Ziel (ab N, unter N, Bereich a–b, Kappe bei 150 %, fehlender Faktor entfällt, < 3 Faktoren → kein Radar).
    - `WO4`/`WO5`: 4 Kalenderwochen Mo–So, laufender Tag raus, fehlende Tage nicht als 0, leere Woche = `null`, ISO-KW inkl. Jahreswechsel (KW 52/53 → KW 1).
    - `WO6`: Basis-Modus-Wechsel im Zeitraum markiert betroffene Wochen; alle 4 Wochen im selben Modus → kein Wechsel-Hinweis.
    - `WO7`: Wochensatz für alle HRV- (±8 %) und Schritte-Zweige (±10 %), Wegfall fehlender Teile.
  - Danach Implementierung von `week_overview.dart`.

- [x] **19-2 Basis-Modus-Abfrage aus SQLite (`lib/data/db.dart`)**
  - Test zuerst in `test/takt/week_overview_test.dart` (`WO6`): `LocalDb.standardHrDatesInRange` erkennt nur 0x2A37-Zeilen (`counter = 0, ax IS NULL, source IS NULL`) und ignoriert echte WHOOP- und Import-Zeilen.
  - Danach Implementierung in `lib/data/db.dart` (markiert mit `TAKT (Feature 19)`).

- [x] **19-3 Abschnitts-Reihenfolge & Migration (`lib/takt/health/body_age_order.dart`)**
  - Tests zuerst in `test/takt/body_age_overview_ui_test.dart` (`WO8`): `radar` und `weeks` in Standardreihenfolge, verschieb- und ausblendbar, Migration bei gespeicherter Alt-Reihenfolge setzt beide vor `method`.
  - Danach Erweiterung von `body_age_order.dart`.

- [x] **19-4 Radar-Karte (`lib/takt/health/body_age_radar.dart`)**
  - Tests zuerst (`WO1`, `WO2`, `WO3`, `WO9`): Anzeige ab 3 Faktoren, fehlender Faktor ohne Achse, Semantics-Labels vorhanden, Tipp auf Faktor ruft Callback, `StripeDodge` um alle Zahlen, DE/EN, hell/dunkel, große Schrift.
  - Danach Implementierung von `body_age_radar.dart`.

- [x] **19-5 Vier-Wochen-Karte (`lib/takt/health/body_age_weeks.dart`)**
  - Tests zuerst (`WO4`, `WO5`, `WO6`, `WO7`, `WO9`): 4 Kennzahlen mit Balken/Zahl/KW, leere Woche zeigt „–“, Basis-Modus-Markierung + Hinweis nur bei Wechsel, Wochensatz, `StripeDodge` um alle Zahlen, DE/EN, hell/dunkel, 320 px + Schriftfaktor 2,0 ohne Überlauf.
  - Danach Implementierung von `body_age_weeks.dart`.

- [x] **19-6 Integration in `TaktBodyAgeDetail` (`lib/takt/health/body_age_view.dart`)**
  - Tests zuerst (`WO3`, `WO4`, `WO8`, `WO9`): Screen öffnet sofort ohne auf Vier Wochen zu warten, lädt nachträglich; Tipp im Radar scrollt zur Faktor-Zeile und klappt sie auf; kein Fehler bei ausgeblendeter Faktoren-Liste; bestehende `body_age_test.dart` bleiben grün.
  - Danach Integration in `body_age_view.dart`.

- [x] **19-7 Bildschirmfotos, Tests & unabhängige Prüfung**
  - Screenshot-Test in `test/takt/shots_test.dart` ergänzen, `TAKT_SHOTS=1 flutter test test/takt/shots_test.dart` laufen lassen und die PNGs in `build/shots/` visuell prüfen.
  - `flutter analyze`, Takt-Tests und `test/ui2_tokens_test.dart` prüfen.
  - Frischen Subagent ohne Vorwissen gegen Spec (`WO1`–`WO9`) und Konventionen prüfen lassen → `docs/features/19-wochenueberblick/pruefung.md`.

- [x] **19-8 Abschluss (Build 57, Doku)**
  - Build-Nummer in `pubspec.yaml` auf `0.5.1+57` erhöhen, Debug-APK bauen (`flutter build apk --debug --dart-define-from-file=.env`).
  - `docs/STAND.md` neu schreiben (~30 Zeilen) und Feature-Tabelle in `CLAUDE.md` nachziehen (inkl. Features 17, 18, 19).
  - Installation aufs Gerät erst nach Freigabe.
