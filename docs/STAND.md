# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2026-12-16 · **Letzter Commit:** lokal `main` (unpushed, Basis `origin/main` `10fd0968`) · **Version:** 0.5.1+58

## Zuletzt dazugekommen
- 16.12. (Claude, Build 58): **Morgen ohne Batterie nach Abendsport behoben.**
  - Schlaferkennung im Basis-Modus (`calendarDays`, `lib/compute/substrate.dart`): Findet die strenge Grenze (Tages-p25 × 0,90) nichts, folgt ab 5 Uhr ein zweiter Versuch mit dem Median des Vortags × 0,90. Schutz: mindestens 4 h Vortagspuls, Deckel bei p25 × 1,10, Ende zwischen 4 und 15 Uhr.
  - Gesperrtes Band: `highFreqSyncPrompt` löst keinen Offload mehr aus (hielt morgens die Berechnung minütlich an).
  - Ohne erkannte Nacht steht auf Heute ab 5 Uhr „Noch keine Nacht erkannt“ und führt zur Eingabe für heute. Der Schlaf-Tab öffnet dann heute statt der Nacht von gestern.
- 15.12. (Antigravity, Build 57): **Feature 19 – Wochenüberblick im Körperalter-Screen** (`week_overview.dart`, `body_age_radar.dart`, `body_age_weeks.dart`, `body_age_order.dart`, `body_age_view.dart`, `db.dart`):
  - **Faktoren-Radar:** 7 Tage (orange gefüllt) gegen 30 Tage (blau gestrichelt) rund um den 100-%-Ring (Kappe 150 %), fehlende Faktoren entfallen, Tipp auf einen Faktor springt zur Zeile und klappt sie auf.
  - **Vier Wochen:** Laufende ISO-KW plus drei Vorwochen (Mo–So) für Strain, Schlaf, Ruhepuls und HRV inkl. festem Wochensatz (HRV ±8 %, Schritte ±10 %), DST-sicher und asynchron geladen.
  - **Basis-Modus-Hinweis:** Erkennt 0x2A37-Tage direkt aus `decoded_onehz` (`standardHrDatesInRange`), markiert betroffene Wochen nur bei Modus-Wechsel im Zeitraum.
  - Beide Karten verschieb- und ausblendbar (Migration vor `method`). Unabhängige Prüfung (`docs/features/19-wochenueberblick/pruefung.md`): **BESTANDEN** (100/100 Tests grün, `flutter analyze` 0 Fehler, Screenshots geprüft).
- 15.12.: Builds 40–56 (Features 16–18, 0x2A37-Basis-Modus, HR-only-SRI, automatische Effizienz-Ausblendung) lokal als Commit `3a33eec9` gesichert.

## Auf dem Gerät geprüft
- 14.12.: HR-only-SRI & automatische Effizienz-Ausblendung (Builds 55–56) sowie 24h-Praxistest `0x2A37` auf WHOOP 5.0 (fw 50.43) verifiziert.
- 16.12.: Build 58 installiert. Offen: ob die Nacht nach dem nächsten Abendsport morgens da ist.
- 16.12.: Build 57 als signierte Release-APK per `adb install -r` installiert, Start, Aufzeichnung und Berechnung laufen. Die Karten von Feature 19 selbst sind noch nicht am Gerät geprüft. Die Debug-APK hat eine andere Signatur und lässt sich nicht über die installierte App spielen. Nach einem Update zeichnet die App erst nach dem ersten Öffnen wieder auf.

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein Firmware-Downgrade; offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Bekannt: `test/takt/today_screen_test.dart` (`A8: Abgeschlossenes Training wird gespeichert`) hängt aktuell / läuft in Timeout; übrige Takt-Tests grün (`TZ=Asia/Tokyo` umgeht Mitternachts-Randfälle).

## Offen
- Ohne Verbindung zum Handy fehlt der Puls im Basis-Modus dauerhaft (Band liefert nichts nach), betrifft vor allem Training.
- Feature-19-Karten auf dem Gerät testen; Pushen nach `origin/main` erst nach Freigabe.
- Mac-App (vorgeschlagen, Bau noch nicht freigegeben).
- Benachrichtigungstexte in `l10n` überführen; iOS-Simulator-Build vorbereiten.
