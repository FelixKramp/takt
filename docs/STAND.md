# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2026-12-23 · **Letzter Commit:** lokal `main` (Build 60, unpushed; Basis `origin/main` `10fd0968`) · **Version:** 0.5.1+60

## Zuletzt dazugekommen
- 23.12. (Claude, Build 60): **Feature 20 – Live-Puls für den Startbildschirm „Pult“** (`TaktPulse.kt`, `lib/takt/pult_pulse.dart`): gebundener Dienst, gibt den Puls nur an Pult weiter (Paket und Signatur geprüft) und nur, solange dort jemand zuschaut. Anmelden weckt bei gekoppeltem Band den Aufzeichnungsdienst. Im Emulator geprüft, ohne echtes Band.
- 21.12. (Antigravity, Build 59): **Regelmäßigkeit im Schlaf-Tab über 7 und 28 Tage** (`sleep_tab_data.dart`, `sleep_text.dart`, `sleep_head.dart`, `docs/features/03-schlafscore/spec.md`):
  - Je Nacht `x` jetzt 50/50-Schnitt aus dem 7-Tage- (`[x − 6 T., x]`) und 28-Tage-SRI (`[x − 27 T., x]`), nach beobachteten Minuten gewichtet (`agreement`/`cases`, Rückfall Mittelwert von `sri` ohne Zählfelder), ohne Zukunftsdaten, strikte Datums-/Zählfeldprüfung und Deduplizierung je Tag.
  - Ohne 7-Tage-Paare zählt der 28-Tage-Wert; ohne Paare in 28 Tagen bleibt es `null` (kein Rückfall auf ältere Werte). Körperalter und Upstream unverändert.
  - Score-Balken zeigt den Rohwert (`<n> · 7/28 T.` bzw. `28 T.`/`7 T.`); Regelmäßigkeits-Karte zeigt groß den Kombi-Wert und darunter `7 Tage · 28 Tage · Vortag` (alles in `StripeDodge`).
  - Geprüft: 80/80 Schlaf-/Heute-Tests grün (`TZ=Asia/Tokyo`), `flutter analyze` 0 Fehler, unabhängiger Prüfer **BESTANDEN**.
- 16.12. (Claude, Build 58): **Morgen ohne Batterie nach Abendsport behoben** (`substrate.dart`, `ble_engine.dart`, `takt_today_screen.dart`, `wake_day.dart`).
- 15.12. (Antigravity, Build 57): **Feature 19 – Wochenüberblick im Körperalter-Screen** (Faktoren-Radar, Vier Wochen, Basis-Modus-Hinweis; **BESTANDEN**).
- 15.12.: Builds 40–56 (Features 16–18, 0x2A37-Basis-Modus, HR-only-SRI, Effizienz-Ausblendung) als Commit `3a33eec9`.

## Auf dem Gerät geprüft
- 14.12.: HR-only-SRI & automatische Effizienz-Ausblendung (Builds 55–56) sowie 24h-Praxistest `0x2A37` auf WHOOP 5.0 (fw 50.43) verifiziert.
- 21.12.: Build 59 als signierte Release-APK gebaut; Installation/Gerätetest folgen direkt im Anschluss. (Nach einem Update zeichnet die App erst nach dem ersten Öffnen wieder auf.)

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein Firmware-Downgrade; offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Bekannt: `test/takt/today_screen_test.dart` (`A8: Abgeschlossenes Training wird gespeichert`) hängt aktuell / läuft in Timeout; übrige Takt-Tests grün (`TZ=Asia/Tokyo` umgeht Mitternachts-Randfälle).

## Offen
- Build 60 auf dem Pixel installieren und den Live-Puls in Pult mit echtem Band prüfen.
- Build 59 (7-/28-Tage-Regelmäßigkeit), Nacht nach Abendsport und Feature-19-Karten am Gerät testen; Pushen nach `origin/main` erst nach Freigabe.
- Ohne Verbindung zum Handy fehlt der Puls im Basis-Modus dauerhaft (Band liefert nichts nach), betrifft vor allem Training.
- Mac-App (vorgeschlagen, Bau noch nicht freigegeben); Benachrichtigungstexte in `l10n`; iOS-Simulator-Build.
