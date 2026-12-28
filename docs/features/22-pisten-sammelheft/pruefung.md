# Feature 22 – Unabhängige Prüfung (Pisten-Sammelheft)

**Datum:** 28.12.2026 · **Geprüfter Commit:** `b21155868` (Vergleichsstand für Regressionen: `487e2be01`)

**Urteil:** **NACHBESSERN.** 8 von 9 Anforderungen bestanden, **A3 nicht bestanden**: Hält ein Lift unterwegs länger als etwa 45 s, wird er nicht abgehakt. Kein Sicherheitsbefund, keine neue Regression an Feature 21 oder anderen Sportarten.

**Womit geprüft:** vorhandene Tests, eigene Tests (synthetische Spuren, zwei echte Skigebiete mit 86/46 und 31/15 Pisten/Liften, Zufallsfolgen, feindliche Kartendaten, Oberfläche), laufende App im Emulator, Code-Durchsicht. „Belegt“ heißt: in Test oder App nachgestellt. „Vermutet“ heißt: nur aus dem Code gelesen.

---

## Anforderungen

| Anforderung | Ergebnis | Nachweis |
|---|---|---|
| **A1** Gebiet finden, laden, offline | ✅ bestanden | App: Suche „Flachau“ (3 Treffer) und „Snow Space Salzburg“, „Mein Standort“, zwei weitere Gebiete geladen (17/9 und 460/231 Pisten/Lifte, das große in rund 12 s), aktualisiert, mit Rückfrage entfernt. Im Flugmodus klare Meldung mit „Nochmal versuchen“, danach klappt es; Heft, Karte und Listen laufen offline. |
| **A2** Aufbereitung | ✅ bestanden | Echte Daten: gleiche Nummer/Name und Farbe zusammengeführt, unbenannte Stücke und Flächen fehlen, Lifte gruppiert, Sortierung 2, 7, 8, 12, 12a. Kaputte oder riesige Antworten führen nicht zum Absturz. |
| **A3** Automatisches Abhaken | ❌ **nicht bestanden** | Lift mit Halt wird nicht erkannt, siehe **S1** (dort der Reproduktionsweg). Dazu Haken weit unter 60 % der Pistenlänge bei verzweigten Pisten, siehe **M1**. In Ordnung: 60-%-Schwelle bei einfachen Pisten exakt (0,59 nein, 0,60 ja), Korridor (34 m ja, 36 m nein), Richtung, Tempo je Piste, keine Doppelten bei wiederholtem Abgleich, Abgleich nach Session-Ende in der App. |
| **A4** Manuell bestätigen/korrigieren | ✅ bestanden | App: Handhaken „von Hand“ ohne Tempo und Zeit; ausgeblendeter Treffer bleibt nach „Neu abgleichen“ und nach Kartenaktualisierung weg, „Wieder zählen“ holt ihn zurück. 300 zufällige Tipps ohne Fehler im gewählten Zeitraum. Randfall **K4**. |
| **A5** Saison und „Alle Zeiten“ | ✅ bestanden | Grenze 30.9./1.10. stimmt; Anzahl, Datum, Tempo und Bestzeit wechseln mit der Saison (Test und App). Randfall **K1**. |
| **A6** Oberfläche und Karte | ✅ bestanden | Fortschritt nach Farbe, Karte (kräftig/blass, Lifte gestrichelt, Auswahl hervorgehoben), Filter, Suche, Listen und Detailblatt in der App durchgegangen. Rundung siehe **K2**. |
| **A7** Einstieg | ✅ bestanden | App: Zeile im Ski- und Snowboard-Setup („1 Gebiet geladen“), Karte in der Zusammenfassung mit „Neue Bestzeit“; bei Wandern nichts zu sehen. |
| **A8** Konventionen, Datenschutz | ✅ bestanden | 360 px und 1,3-fache Schrift, hell/dunkel, Deutsch/Englisch, vier Streifenlagen, lange Namen, über 100 Pisten: kein Überlauf, jede Zahl im `StripeDodge`. In der App bei 360 dp/1,3× gegengeprüft. Netz siehe Sicherheit. |
| **A9** Bestzeit | ✅ bestanden | Messstrecke 5–95 %, 90-%-Regel, Lückenregel und Stopps nachgerechnet. App: Fahrt mit Pause auf der Messstrecke bekommt Haken und Tempo, aber keine Zeit. Neue Bestzeit erst ab der zweiten Zeit. Randfälle **M3**, **K3**. |

---

## Sicherheit und Datenschutz

Kein Befund.

- **Netz nur nach Tipp:** Suchen, Letzter Skitag, Mein Standort, Laden, Karte aktualisieren. Öffnen, Abgleich und Karte laufen ohne Netz.
- **Was rausgeht:** Suchbegriff, ein auf zwei Nachkommastellen (rund 1 km) gerundeter Ort oder Kennung/Rahmen des Gebiets, dazu nur der App-Name. Keine Spur, keine Session-Daten. Nur https.
- **Fremde Daten:** Größenlimit 24 MB, Zeitlimits, Suchtext kann die Abfrage nicht verändern, SQL durchgehend mit Platzhaltern. Feindliche Antworten (riesige Koordinaten, `null`, 200 000 Klammern, Fehlermeldung statt Daten) ohne Absturz.
- **Lokal:** keine Logausgaben mit Ort oder Suchtext, keine Secrets im Commit, System-Backup aus, die drei Tabellen kommen nicht in Fehlerberichte (Test grün). `PRIVACY.md` passt dazu.

## Regressionen

- `flutter analyze`: 0 Probleme. Sammelheft-Tests: **90/90 grün**.
- Restliche Suite (687 Testdateien): Feature-21-Tests und Fehlerbericht-Test grün. Rot, aber **auf dem Vorgänger-Commit genauso rot**, also nicht von Feature 22: `app_state_sync_dispose` (1), `health_workout_export_delete_gate` (1), `reset_quiesces_ingest` (3), `settings_report_l10n` (4), `ui2_tokens` (1).
- Nur unter paralleler Last rot, einzeln grün: `app_state_pairing_confirmation`, `oura_link`, `standard_hr_pipeline`, `synthetic_e2e`, `morning_after_sport`, `lowres_validation` (Zeitüberschreitung, einzeln 37/37 auf beiden Ständen).
- ⚪ `today_screen_test` ausgelassen, hängt schon länger.
- **Löschen/Backup:** Alte Datenbank ohne die neuen Tabellen wird ergänzt, altes Backup lässt sich einspielen. Löschen von Session, Gebiet oder allem hinterlässt keine Reste, auch während eines laufenden Abgleichs (per Test; das Löschen einer Session wurde nicht in der App durchgespielt). Lücke beim Wiederherstellen: **M3**.
- Setup und Zusammenfassung anderer Sportarten unverändert.

---

## Befunde

### Schwer

**S1 – Lift mit Halt bekommt keinen Haken (A3), belegt**
`lib/takt/ski/booklet/piste_matcher.dart:107-119`, `343-364`
- **Nachstellen:** Spur mit einem Punkt pro Sekunde entlang eines Lifts (5 m/s, bergauf), bei 50 % der Strecke 60 s Stillstand, danach weiter bis oben. Abgleichen: kein Eintrag, obwohl der ganze Lift abgedeckt ist.
- **Ausmaß:** Mit echten Kartendaten 0 von 40 Liften ab 400 m erkannt; bei 30 s Halt 40 von 40. Es reichen etwa 45 s Stillstand mit GPS-Punkten oder 60 s ohne, ebenso ein GPS-Ausfall über 60 s, jeweils ungefähr zwischen 40 und 60 % der Strecke.
- **Ursache:** Jeder Lift-Abschnitt wird einzeln geprüft. Der Halt teilt die Fahrt in zwei Stücke unter 60 %. Abfahrten werden über Pausen hinweg zusammengeführt, Lifte nicht.
- **Verwandt:** Starkes Höhenrauschen zerlegt Lifte genauso (Streuung um 7 m: 8 von 10 erkannt, um 12 m: 1 von 10).
- Ein Test für diesen Fall fehlt.

### Mittel

**M1 – Haken bei verzweigten Pisten weit unter 60 % der Länge (A3), belegt**
`osm_resort_parser.dart:442-445`, `piste_matcher.dart:275-287`, `300`
- Es reichen 60 % *eines* Wegs, und dieser Weg muss selbst nur 60 % des Hauptwegs lang sein.
- **Nachstellen:** Rosskopfabfahrt (blau, 5233 m) nur 1123 m fahren: Haken nach 21 %. Weitere: Gamskogel Weltcup-Abfahrt oberer Teil 22 %, Sonntagskogel I 26 %, Steilhang Mulde 27 %, Talabfahrt 36 %. Insgesamt 25 von 83 Pisten ab 400 m schon unter der Hälfte ihrer Länge.
- Die Spec verlangt „mindestens 60 % ihrer Länge“, die Architektur erlaubt „60 % eines durchgehenden Wegs“. Das ist eine Produktentscheidung: Spec anpassen oder Regel enger fassen. Angezeigt wird die volle Länge.

**M2 – Sportart geändert, Fahrten bleiben im Heft, belegt (App)**
`booklet_store.dart:273`, `lib/data/db.dart:15777`, `lib/ui2/activity/summary.dart:1104`, `lib/takt/today/takt_today_screen.dart:462`
- **Nachstellen:** Skitag mit Bestzeit öffnen, Sportart auf Wandern ändern, Heft öffnen: Fahrt und Bestzeit zählen weiter (3 Fahrten, 0:57). Erst „Skitage neu abgleichen“ räumt auf (2 Fahrten, 1:04).
- Der vorhandene Test gleicht selbst neu ab und verdeckt das. Der Rückweg zu Ski wird beim Öffnen der Zusammenfassung nachgeholt.

**M3 – Backup mit anderem Kartenstand mischt Messstrecken, belegt (Test)**
`lib/data/db.dart:12168-12175` (kein Abgleich nach dem Einspielen)
- **Nachstellen:** Backup mit altem Pistenverlauf anlegen, Karte aktualisieren, neue Fahrt aufzeichnen, Backup einspielen. Danach stehen Zeiten über verschieden lange Messstrecken nebeneinander (112,6 s auf 1500 m neben 55,9 s auf 750 m), und die kürzere gilt als Bestzeit. Hat die Piste im anderen Stand eine andere Kennung, fehlen ihre Fahrten.
- „Skitage neu abgleichen“ behebt beides. A9 will, dass alle Zeiten zur selben Messstrecke gehören.

### Klein

**K1 – Falscher Saison-Chip markiert, belegt (Test)**, `booklet_screen.dart:352`
Ältere Saison wählen, deren einziger Eintrag ein Handhaken ist, und diesen entfernen. Der Chip verschwindet, markiert ist die aktuelle Saison, Inhalt und weitere Tipps gelten aber noch für die alte.

**K2 – Prozent manchmal 1 zu niedrig, belegt**, `booklet_text.dart:62`
29 von 50 zeigt 57 % statt 58 %, 29 von 100 zeigt 28 %. Rundungsfehler vor dem Abschneiden.

**K3 – Halt direkt hinter der Startlinie fehlt in der Zeit, belegt (Test)**, `piste_matcher.dart:390-393`
Bis etwa 5 m hinter der Linie 120 s stehen, mit normalem GPS-Zittern: Die Linie wird erneut überquert, die Zeit startet neu (113 s statt rund 232 s). A9 sagt „Stopps zählen mit“.

**K4 – „Alle Zeiten“: Haken aus und wieder an verliert Handhaken anderer Saisons, belegt (Test)**, `booklet_store.dart:350-364`
Handhaken in zwei Saisons setzen, unter „Alle Zeiten“ entfernen und wieder setzen: Danach gibt es nur noch den der aktuellen Saison.

**K5 – Übungshang: mehrere Runden zählen als eine Fahrt, belegt (Test)**, `piste_matcher.dart:113`
Bei rund 26 Höhenmetern wird der Lift nicht erkannt, der Höhengewinn trennt knapp nicht: 3 Runden ergeben 1 Fahrt.

### Hinweise (spec-konform oder dokumentiert, in der Praxis unschön)

- Parallele Pisten oder Lifte innerhalb des Korridors werden beide abgehakt.
- Sehr kurze Pisten (bis etwa 300 m) können durch flaches Kreuzen einen Haken bekommen.
- Talfahrt mit einer Gondel gilt als Abfahrt. Liegt eine Piste darunter, bekommt sie Haken und Zeit (synthetisch belegt; mit echten Daten nur zwei Stücke von 64 und 86 m).
- Pisten ohne oder mit unbekannter Farbe heißen „Route“. Das trifft auch sehr schwere Pisten (`extreme`).
- Mini-Pisten unter 25 Höhenmetern lassen sich nur von Hand abhaken (steht in der Architektur).
- Eine vergangene Saison ohne Einträge ist nicht wählbar, dort also auch kein Handhaken möglich.
- Überlappende Gebiete führen getrennte Handkorrekturen.
- Kartenaktualisierung läuft auch über mobile Daten, ohne Hinweis. Die Suche startet erst ab 3 Zeichen.
- Sind alle Fahrten ausgeblendet, steht im Detail trotzdem „Noch keine Zeit“.

### Vermutet (nur aus dem Code, nicht nachgestellt)

- **App-Neustart während einer Session:** Frühere Pausen liegen nur im Speicher (`lib/takt/ski/ski_controller.dart:88-90`). Danach könnte eine Fahrt trotz Pause eine Zeit bekommen.
- **Beim Neustart beendete Sessions** (`lib/state/workout_controller.dart:896-903`) werden nicht sofort abgeglichen, sondern erst beim Öffnen der Zusammenfassung oder per „Neu abgleichen“.
- **Skitage von vor Feature 22** haben keine Pausenangaben, dort kann eine Zeit eine Pause enthalten.
