---
feature: 19-wochenueberblick
geprueft: 2026-12-15
basis_commit: 3a33eec9
urteil: BESTANDEN
---
# Prüfung: Wochenüberblick im Körperalter-Screen (Feature 19)

## Urteil: **BESTANDEN**

Nach der Nacharbeit (Runde 2) sind alle drei Blocker (B1–B3) sowie Hinweise 1–7 vollständig und sauber behoben. Alle Anforderungen `WO1`–`WO9`, die Konventionen aus `CLAUDE.md` und die Architekturvorgaben sind erfüllt und durch Tests belegt.

---

## Prüfläufe (Nachprüfung)

- `flutter analyze`: **0 Issues** (`No issues found!`, 6,1 s).
- `TZ=Europe/Berlin flutter test test/takt/week_overview_test.dart test/takt/body_age_overview_ui_test.dart test/takt/body_age_test.dart test/ui2_tokens_test.dart`: **100/100 Tests bestanden, 0 Warnings** (inkl. neuem DST-Regressionstest über die Frühjahrsumstellung am 29.03.2026, echtem WO8-Reihenfolge-Test, WO9-Test mit aktivem Displaystreifen quer über `0.10..0.90` und SQLite-Import-Ausschluss).
- Vorheriger Lauf in `TZ=Asia/Tokyo`: ebenfalls alle Tests grün.
- Screenshots (`build/shots/body_age_overview_light.png`, `body_age_overview_dark.png`): visuell geprüft — Layout, Kontrast, Typografie, 100-%-Ring, Legende, Wochensatz und Fußnote sind in beiden Themes klar und ohne Überlauf.
- Token- & Datenschutzprüfung: keine rohen `Color(0x...)`, keine `fontSize:`, keine `BorderRadius.circular`, kein `.repeat(`, saubere `TAKT (Feature 19)`-Markierung in `lib/data/db.dart`, keine privaten Messwerte oder lokalen Pfade im Diff.

---

## Abdeckungsmatrix WO1–WO9

| ID | Anforderung | Code | Tests (mit ID) | Status |
|---|---|---|---|---|
| **WO1** | Radar ab Körperalter bereit + ≥ 3 Faktoren, 7T orange gefüllt, 30T blau gestrichelt, 100-%-Ring, Kappe 150 % | `week_overview.dart:64–108`, `body_age_radar.dart:35–483` | `week_overview_test.dart:64,105,138`, `body_age_overview_ui_test.dart:182` | Bestanden |
| **WO2** | Fehlender Faktor ohne Achse, nie Wert 0 | `week_overview.dart:99–104`, `body_age_radar.dart:452–455` | `week_overview_test.dart:110,138`, `body_age_overview_ui_test.dart:182` | Bestanden |
| **WO3** | Tipp auf Faktor im Radar → springt zu Zeile & klappt auf; kein Absturz bei ausgeblendeter Liste | `body_age_radar.dart:226–245,330–333`, `body_age_view.dart:393–407,630–649` | `body_age_overview_ui_test.dart:200,224` | Bestanden |
| **WO4** | „Vier Wochen“: Strain, Schlaf, Ruhepuls, HRV mit Balken, Zahl, ISO-KW, asynchrones Laden, DST-sicher | `week_overview.dart:111–130,270–456`, `body_age_weeks.dart`, `body_age_view.dart:356–391` | `week_overview_test.dart:151,169,215,230`, `body_age_overview_ui_test.dart:243,285` | Bestanden |
| **WO5** | Laufender Tag zählt nicht, fehlende Tage nicht als 0, leere Woche zeigt „–“ | `week_overview.dart:295–330`, `body_age_weeks.dart:288–293,365–373` | `week_overview_test.dart:169,230`, `body_age_overview_ui_test.dart:243` | Bestanden |
| **WO6** | Basis-Modus-Wechsel aus Daten erkannt (kein festes Datum), Markierung + Hinweis nur bei Wechsel | `lib/data/db.dart:5182–5211`, `week_overview.dart:332–360`, `body_age_weeks.dart:79–88,239–241,295–299,331` | `week_overview_test.dart:252,276,412`, `body_age_overview_ui_test.dart:243,270` | Bestanden |
| **WO7** | Wochensatz über Balken (HRV ±8 %, Schritte ±10 %), Wegfall bei fehlenden Werten | `week_overview.dart:213–266,362–389`, `body_age_weeks.dart:61–71` | `week_overview_test.dart:304,352`, `body_age_overview_ui_test.dart:243` | Bestanden |
| **WO8** | Verschieben & Ausblenden; Migration vor `method` | `body_age_order.dart:12–45,102–111`, `body_age_view.dart:485–486` | `body_age_overview_ui_test.dart:120,139` | Bestanden |
| **WO9** | DE/EN, hell/dunkel, große Schrift ohne Überlauf, jede Zahl weicht Displaystreifen aus | `body_age_radar.dart`, `body_age_weeks.dart`, `body_age_order.dart` | `body_age_overview_ui_test.dart:307–387` | Bestanden |

---

## Behobene Befunde aus Runde 1

- **B1 (behoben):** `_calendarDayDiff` rechnet nun über `DateTime.utc(y, m, d)` (`lib/takt/health/week_overview.dart:127–130, 300, 413`). Neuer DST-Regressionstest (`test/takt/week_overview_test.dart:230–248`) in `TZ=Europe/Berlin` grün.
- **B2 (behoben):** Viewport in `test/takt/body_age_test.dart:255` auf `Size(390, 2800)` erhöht; Hit-Test-Warning tritt nicht mehr auf.
- **B3 (behoben):** `test/takt/body_age_overview_ui_test.dart` prüft nun echtes Umsortieren (`WO8`, `:165–178`) sowie den aktiven Displaystreifen quer über `0.10..0.90` mit `paintedDigitRects()` inkl. `tearDown` (`WO9`, `:117, 347–386`).
- **Hinweise 1–7 (behoben):**
  - 15-Min.-Buckets (`900000`) + `toSec * 1000 + 999` in `lib/data/db.dart:5195–5199` + Import-Zeilen-Prüfung in `test/takt/week_overview_test.dart:433–463`.
  - Kontraststarke Basis-Modus-Kontur (`p.ink` auf orangen aktuellen Balken) in `lib/takt/health/body_age_weeks.dart:239–241, 295–299`.
  - `RadarData.hasAnyRecent` für konsistente 7-Tage-Legende in `lib/takt/health/week_overview.dart:64` und `lib/takt/health/body_age_radar.dart:50`.
  - `Future<WeekOverview>.sync(loader)` in `lib/takt/health/body_age_view.dart:379`.
  - Nur-Schritte-Tage setzen kein `measured` mehr (`lib/takt/health/week_overview.dart:328–330`).
  - Responsive-Breakpoint in `docs/features/19-wochenueberblick/architektur.md:61` aktualisiert; lokale Pfade/Gerätename aus `docs/features/19-wochenueberblick/plan.md:45` entfernt.

## Verbleibender leichter Hinweis (nicht blockierend)

- **Tap-Target-Höhe der Radar-Achsenlabels** (`lib/takt/health/body_age_radar.dart:207, 325`): `labelH` startet bei `24.0` (< `S.tap = 44`); der darunterliegende Canvas-Sektor (`radius * 1.25`) macht Faktoren per Touch trotzdem gut treffbar, eine größere Label-Höhe wäre lediglich für Screenreader-Fokusboxen noch schöner.
