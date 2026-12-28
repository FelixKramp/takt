# Feature 22 – Unabhängige Nachprüfung (Pisten-Sammelheft)

**Datum:** 28.12.2026 · **Geprüfter Commit:** `5e3ee4fec` (erste Prüfung: `b21155868`, Stand vor dem Feature: `487e2be01`)

**Urteil:** **NACHBESSERN.** 7 von 9 Anforderungen bestanden, **A3 und A9 nicht**. Der schwere Befund der ersten Prüfung (Lift mit Halt) ist bis auf sehr kurze Lifte behoben. Offen sind zwei mittlere Befunde: Ein längerer Halt kurz nach dem Start oder kurz vor dem Ende einer Piste kostet die Zeit und teils den Haken (**N1**), und manche Varianten bekommen trotz voller Fahrt keinen Haken (**N2**). Kein schwerer Befund, kein Sicherheitsbefund, keine Regression außerhalb des Features.

**Womit geprüft:** vorhandene Tests, eigene Tests (synthetische Spuren und zwei echte Skigebiete, jeweils durch den echten Aufzeichnungsfilter der App geschickt), der alte Abgleicher als Vergleich, eine komplette Session mit GPS und Luftdruck in der laufenden App (Emulator), Code-Durchsicht. „Belegt“ heißt: in Test oder App nachgestellt. „Vermutet“ heißt: nur aus dem Code gelesen.

---

## Anforderungen

| Anforderung | Ergebnis | Nachweis |
|---|---|---|
| **A1** Gebiet finden, laden, offline | ✅ bestanden | App im Flugmodus: Heft, Treffer und Karte sind da. Die Suche meldet „Keine Verbindung … Deine bisherigen Daten sind sicher“ mit „Nochmal versuchen“. Das Laden aus dem Netz wurde nicht wiederholt: Der Netz-Teil ist seit der ersten Prüfung unverändert und war dort in der App belegt. |
| **A2** Aufbereitung | ✅ bestanden | Echte Daten beider Gebiete erneut eingelesen: Zusammenführen, Filtern und Sortieren wie gefordert. Kaputte und riesige Antworten ohne Absturz. |
| **A3** Automatisches Abhaken | ❌ **nicht bestanden** | Ganz gefahrene Pisten ohne Haken, Reproduktion in **N1** und **N2**, dazu der Rest von **S1**. In Ordnung: Schwellen exakt (Piste 0,74 nein / 0,75 ja, Lift 0,59 nein / 0,60 ja), Korridor (Piste 34 m ja / 36 m nein, Lift 39 m ja / 41 m nein), Richtung, keine Doppelten. Ohne langen Halt bekommen alle 70 und 27 getesteten echten Pisten ihren Haken. |
| **A4** Manuell bestätigen/korrigieren | ✅ bestanden | App: „Haken entfernen“ blendet 2 Fahrten aus, „Wieder zählen“ holt sie samt Zeit zurück. Zufällige Tippfolgen: kein Tipp ohne Wirkung, keine andere Saison verändert. Randfälle unter „Alle Zeiten“: **N3**. |
| **A5** Saison und „Alle Zeiten“ | ✅ bestanden | Grenze 30.9./1.10. stimmt. Anzahl, Datum, Tempo und Zeit folgen dem Zeitraum. Der markierte Chip passt jetzt immer zum Inhalt (**K1**). |
| **A6** Oberfläche und Karte | ✅ bestanden | Fortschritt, Karte, Filter, Listen und Detailblatt in der App durchgegangen. Alle Prozentwerte bis 1200 Pisten nachgerechnet: 0 falsch (**K2**). |
| **A7** Einstieg | ✅ bestanden | App: Zeile „1 Gebiet geladen“ im Ski-Setup, Karte mit „1 Piste · 1 Lift · 2 neu“ in der Zusammenfassung. Bei Mountainbiken nichts davon, weder im Setup noch in der Zusammenfassung. |
| **A8** Konventionen, Datenschutz | ✅ bestanden | 360 px, 1,3-fache Schrift, hell/dunkel, Deutsch/Englisch, alle Streifenlagen, echte Schriften: 0 Überläufe, jede Zahl im `StripeDodge`. Netz siehe Sicherheit. |
| **A9** Bestzeit | ❌ **nicht bestanden** | „Stopps zählen mit“ gilt nicht für einen Halt über 60 s nahe Start oder Ziel, siehe **N1**. In Ordnung: Zeiten auf dem Hauptweg (App: 35,8 s bei rund 35,5 s Soll), 90-%-Regel, Lückenregel, Messstrecke bei 70 von 72 und 26 von 26 Pisten ab 222 m Hauptweg. |

---

## Frühere Befunde

| Nr | Stand | Nachweis |
|---|---|---|
| **S1** Lift mit Halt | **behoben**, kleiner Rest | Echte Lifte ab 400 m mit 30, 60 oder 90 s Halt: 29 von 29 und 11 von 11 (vorher 0). Auch gut: mehrere Halts, Halt kurz nach dem Einstieg oder vor dem Ausstieg, zwei Lifte direkt nacheinander, derselbe Lift zweimal, Mittagspause an der Talstation, GPS-Ausfall in der Gondel bis rund 3 Minuten. In der App: Lift mit 90 s Halt abgehakt. **Rest:** siehe unten, „S1-Rest“. |
| **M1** Haken bei verzweigten Pisten | **behoben** | Neue Regel greift: Mit 62 % des Hauptwegs wird keine von 83 Pisten mehr abgehakt. Nebenwirkung siehe **N2**. |
| **M2** Sportart geändert | **behoben** | App: Skitag auf Mountainbiken gestellt, Fahrten sofort aus dem Heft; zurück auf Skifahren, Fahrten und Zeit sofort wieder da. |
| **M3** Backup mischt Messstrecken | **behoben** | Test über den echten Import-Weg der App: Danach gehören alle Zeiten zur selben Messstrecke, auch wenn die Piste eine andere Kennung hat. |
| **K1** Falscher Saison-Chip | **behoben** | Test: Markierung und Tipps gelten für dieselbe Saison. |
| **K2** Prozent 1 zu niedrig | **behoben** | 29 von 50 zeigt 58 %. |
| **K3** Halt hinter der Startlinie | **teilweise** | Der alte Reproduktionsweg stimmt jetzt (233,7 s bei 232 s Soll). Direkt auf der Linie ist die Zeit weiter manchmal zu kurz: 1000-m-Piste, 180 s Halt auf der Linie, 6 von 12 Läufen (vorher 8). |
| **K4** „Alle Zeiten“ aus und an | **behoben**, neue Nebenwirkung | Handhaken beider Saisons kommen zurück. Nebenwirkung siehe **N3**. |
| **K5** Runden am Übungshang | **offen, dokumentiert** | Bei 26 Höhenmetern zählen 3 Runden als 1 Fahrt. Steht jetzt als Grenze in der Architektur. |

---

## Sicherheit und Datenschutz

Kein Befund. Die Korrekturen fassen den Netz-Teil nicht an, schreiben keine Orte oder Suchtexte ins Log und enthalten keine Secrets. Der neue Abgleich nach Backup und App-Start läuft nur lokal. `PRIVACY.md` passt weiter.

## Regressionen

- `flutter analyze`: 0 Probleme. Sammelheft-Tests **103/103**, Feature-21-Tests **24/24** grün.
- **Ganze Suite** (695 Dateien): 10 Tests rot, und zwar **dieselben 10 auch auf `487e2be01`**: `app_state_sync_dispose` (1), `health_workout_export_delete_gate` (1), `reset_quiesces_ingest` (3), `settings_report_l10n` (4), `ui2_tokens` (1). Zwölf weitere Dateien waren nur unter paralleler Last rot und sind einzeln grün.
- ⚪ `today_screen_test` ausgelassen, hängt schon länger.
- **App-Start beendet eine alte Ski-Session:** Treffer samt Zeit stehen danach im Heft (Test über den echten Weg).
- **Löschen/Backup:** alte Datenbank und altes Backup ohne die neuen Tabellen in Ordnung, Löschen während des Abgleichs ohne Reste.
- **Leistung:** 8-Stunden-Tag (22 000 Punkte) 116–214 ms, vorher 116–172 ms. 12 000 Treffer laden: 50 ms.

**Taugen die neuen Tests?** Gegen den alten Code laufen gelassen, werden 10 davon rot, sie können also scheitern. Lücken: kein Test für einen Halt in den ersten oder letzten 25 Höhenmetern (N1), für eine Abzweigung mitten im Kartenstück (N2) und für den Weg über den App-Start. Dass der Abgleich nach einem Backup anspringt, prüft der vorhandene Test nur per Textsuche im Quellcode.

---

## Offene Befunde

### Schwer

Keine.

### Mittel

**N1 – Halt nahe Start oder Ziel kostet die Zeit, auf kurzen Pisten auch den Haken (A9, A3), belegt (Test und App)**
`lib/takt/ski/booklet/piste_matcher.dart:124`, `lib/takt/ski/ski_analyzer.dart:76`, `424`, `555`
- **Nachstellen (Zeit):** Piste 1000 m mit 150 Höhenmetern, 100 m fahren, 65 s stehen, zu Ende fahren. Haken ja, aber keine Zeit. Mit 55 s Halt kommt die richtige Zeit (157,9 s).
- **Nachstellen (Haken):** Piste 450 m mit 70 Höhenmetern, 130 m fahren, 90 s stehen, zu Ende fahren. Kein Haken; der alte Stand hat ihn noch gesetzt.
- **App:** Kuchlberg-Rinne zweimal gefahren, beim zweiten Mal 90 s Halt 18 Höhenmeter unter dem Start: Der zweite Lauf steht als „ohne Zeit“ im Detail. Eine 440-m-Verbindung mit 90 s Halt fehlt ganz. Die App verspricht an derselben Stelle „Stehenbleiben zählt mit“.
- **Ausmaß auf echten Karten** (90 s Halt, je 20 Höhenmeter vom Ende entfernt):

| | Gebiet 1 Haken | Gebiet 1 Zeit | Gebiet 2 Haken | Gebiet 2 Zeit |
|---|---|---|---|---|
| ohne Halt oder 40 s Halt | 70 von 70 | 65–66 von 68 | 27 von 27 | 26 von 26 |
| Halt unter dem Start | 56 (vorher 63) | 10 | 21 (vorher 25) | 6 |
| Halt über dem Ziel | 55 (vorher 65) | 11 | 21 (vorher 26) | 7 |

- **Ursache:** Im Stand kommen keine neuen GPS-Punkte. Nach 60 s teilt Feature 21 die Abfahrt, und ein Stück unter 25 Höhenmetern gilt dort nicht als Abfahrt. Der Abgleicher nimmt nur gültige Abfahrten, das kurze Stück fehlt ihm.
- **Neu oder alt:** Die fehlende Zeit gab es schon vorher, die erste Prüfung hat nur Halts in der Mitte getestet. Die verlorenen Haken hat die 75-%-Regel verstärkt. Gerade der Halt kurz nach dem Ausstieg ist auf der Piste Alltag.

**N2 – Variante, die mitten aus einem Kartenstück abzweigt, bekommt keinen Haken (A3), belegt (Test und App)**
`lib/takt/ski/booklet/osm_resort_parser.dart:453-471`, `lib/takt/ski/booklet/piste_matcher.dart:293-302`
- **Nachstellen:** Piste als ein Kartenstück von 1500 m, dazu eine Variante gleicher Nummer, die bei 1000 m abzweigt und 700 m lang ist. Oben starten, über die Variante bis unten fahren (1700 m auf der Piste): kein Haken. Ist dieselbe Karte an der Abzweigung geteilt, kommt der Haken.
- **App:** Piste 14 (Flachauwinkl) über die Variante gefahren, 1352 m bei 1406 m Hauptweg: kein Haken.
- **Ausmaß:** 6 von 18 solchen Wegen auf echten Karten bleiben ohne Haken, obwohl 80–107 % der Hauptweg-Länge gefahren wurden. Drei davon hat erst die 75-%-Regel verloren (Sonntagskogel II, Stegbach, Talabfahrt-Kirchwald).
- **Ursache:** Wege entstehen nur, wo ein Kartenstück am Ende des anderen beginnt. Das gefahrene obere Stück und die Variante werden deshalb nie zusammengezählt. Die Spec sagt: „Wer eine Variante nimmt, sammelt dort genauso Meter.“

### Klein

**S1-Rest – Sehr kurzer Lift mit Halt (A3), belegt (Test)**, `ski_analyzer.dart:80`, `piste_matcher.dart:119-121`
Lift 200 m mit 40 Höhenmetern, in der Mitte 70 s Halt: kein Haken, weil beide Hälften unter 25 Höhenmetern liegen. Betrifft Lifte bis etwa 50 Höhenmeter, in den Testgebieten fünf Übungslifte. Von Hand abhaken geht.

**N3 – „Alle Zeiten“ verwechselt entfernte Handhaken mit ausgeblendeten Fahrten (A4), belegt (Test)**, `booklet_store.dart:361`, `367-371`
- Mittags einen Haken von Hand setzen, unter „Alle Zeiten“ wieder entfernen, danach den Skitag beenden: Die echte Fahrt vom Vormittag ist ausgeblendet. Über die Saison-Ansicht entfernt, passiert das nicht. Neu durch die K4-Korrektur.
- Fehltreffer 2024/25 ausblenden, diesen Skitag löschen, dann unter „Alle Zeiten“ abhaken: Der Haken landet in 2024/25 statt in der aktuellen Saison. Genauso taucht ein vor langer Zeit entfernter Handhaken in seiner alten Saison wieder auf.
- Schon vorher so: Ein ausgeblendeter Fehltreffer zählt wieder, wenn man unter „Alle Zeiten“ den Haken entfernt und neu setzt.

**N4 – Falsche Uhrzeit beim Lift nach einer Rast an der Talstation (A3), belegt (Test)**, `piste_matcher.dart:369-377`
Abfahrt beenden, rund 50 Minuten direkt an der Talstation stehen, dann Lift fahren: Als Start gilt der Beginn der Rast, das Detailblatt zeigt diese Uhrzeit. 200 m entfernt gerastet stimmt sie. Neu.

**N5 – Zwei Liftfahrten zählen als eine, wenn die Abfahrt dazwischen fehlt (A3), belegt (Test)**, `piste_matcher.dart:119-127`
Lift fahren, auf der Abfahrt kein GPS, denselben Lift noch mal fahren: 1 Fahrt statt 2. Der Haken stimmt, nur die Anzahl nicht. Neu.

**K3-Rest – Halt direkt auf der Startlinie (A9), belegt (Test)**, `piste_matcher.dart:398-414`
Siehe Tabelle oben. Umgekehrt zählt ein Halt rund 4 m *vor* der Linie jetzt etwas öfter mit (5–6 von 12 Läufen, vorher 3).

### Hinweise (spec-konform oder dokumentiert)

- Wer an der Startlinie ein Stück zurücksteigt und neu startet, muss mehr als 15 m über die Linie zurück. Sonst zählt der erste Versuch mit.
- Rosskopfabfahrt: 5233 m Länge angezeigt, für den Haken zählt der Hauptweg mit 2562 m. So gewollt, im Heft aber nicht erklärt.
- Skitag umgestellt, als andere Sportart neu abgeglichen und wieder auf Ski gestellt: Die Fahrten kommen erst beim Öffnen der Zusammenfassung oder nach „Neu abgleichen“ zurück.
- GPS-Ausfall in der Gondel über rund 3 Minuten oder 600 m: kein Haken, so dokumentiert.
- Aus der ersten Prüfung gelten weiter: parallele Pisten und Lifte im Korridor werden beide abgehakt, flaches Kreuzen sehr kurzer Pisten kann reichen, Talfahrt mit der Gondel gilt als Abfahrt, Mini-Pisten unter 25 Höhenmetern nur von Hand.

### Vermutet (nur aus dem Code, nicht nachgestellt)

- **App-Neustart während einer Session:** Pausen liegen nur im Speicher (`lib/takt/ski/ski_controller.dart:88-90`). Eine beim Neustart beendete Session kann deshalb trotz Pause eine Zeit bekommen. Weil solche Sessions jetzt sofort abgeglichen werden, wird das eher sichtbar.
- **Abgebrochener Backup-Import:** Der Abgleich startet erst nach einem vollständigen Import (`lib/state/app_state.dart:822`). Bricht er mittendrin ab, können bis zum nächsten „Neu abgleichen“ gemischte Zeiten stehen bleiben.
