# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2026-12-15 · **Letzter Commit:** lokal `main` (unpushed, Basis `origin/main` `10fd0968`) · **Version:** 0.5.1+57

## Zuletzt dazugekommen
- 15.12. (Antigravity, Build 57): **Feature 19 – Wochenüberblick im Körperalter-Screen** (`week_overview.dart`, `body_age_radar.dart`, `body_age_weeks.dart`, `body_age_order.dart`, `body_age_view.dart`, `db.dart`):
  - **Faktoren-Radar:** 7 Tage (orange gefüllt) gegen 30 Tage (blau gestrichelt) rund um den 100-%-Ring (Kappe 150 %), fehlende Faktoren entfallen, Tipp auf einen Faktor springt zur Zeile und klappt sie auf.
  - **Vier Wochen:** Laufende ISO-KW plus drei Vorwochen (Mo–So) für Strain, Schlaf, Ruhepuls und HRV inkl. festem Wochensatz (HRV ±8 %, Schritte ±10 %), DST-sicher und asynchron geladen.
  - **Basis-Modus-Hinweis:** Erkennt 0x2A37-Tage direkt aus `decoded_onehz` (`standardHrDatesInRange`), markiert betroffene Wochen nur bei Modus-Wechsel im Zeitraum.
  - Beide Karten verschieb- und ausblendbar (Migration vor `method`). Unabhängige Prüfung (`docs/features/19-wochenueberblick/pruefung.md`): **BESTANDEN** (100/100 Tests grün, `flutter analyze` 0 Fehler, Screenshots geprüft).
- 15.12.: Builds 40–56 (Features 16–18, 0x2A37-Basis-Modus, HR-only-SRI, automatische Effizienz-Ausblendung) lokal als Commit `3a33eec9` gesichert.

## Auf dem Gerät geprüft
- 14.12.: HR-only-SRI & automatische Effizienz-Ausblendung (Builds 55–56) sowie 24h-Praxistest `0x2A37` auf WHOOP 5.0 (fw 50.43) verifiziert.
- Feature 19 (Build 57): Debug-APK gebaut, Gerätetest steht noch aus.

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein Firmware-Downgrade; offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Bekannt: `test/takt/today_screen_test.dart` (`A8: Abgeschlossenes Training wird gespeichert`) hängt aktuell / läuft in Timeout; übrige Takt-Tests grün (`TZ=Asia/Tokyo` umgeht Mitternachts-Randfälle).

## Offen
- Build 57 auf dem Gerät testen; Pushen nach `origin/main` erst nach Freigabe.
- Mac-App (vorgeschlagen, Bau noch nicht freigegeben).
- Benachrichtigungstexte in `l10n` überführen; iOS-Simulator-Build vorbereiten.
