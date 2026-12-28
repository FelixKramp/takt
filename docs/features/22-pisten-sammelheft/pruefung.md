# Feature 22 – Abschlussprüfung (Pisten-Sammelheft)

**Datum:** 29.12.2026 · **Geprüfter Commit:** `fc165ae57` (erste Prüfung: `b21155868`, zweite: `5e3ee4fec`, Stand vor dem Feature: `487e2be01`)

**Urteil:** **BESTANDEN.** Alle 9 Anforderungen sind erfüllt, die beiden mittleren Befunde der zweiten Prüfung (N1, N2) sind behoben. Es bleibt ein neuer mittlerer Befund (**G1**): Ohne Barometer kann eine lange Hüttenrast mitten auf einer Piste den Haken und die Zeit dieser einen Fahrt kosten. Kein schwerer Befund, kein Sicherheitsbefund.

**Warum G1 kein ❌ ist:** Mit Barometer, dem Normalfall in Feature 21, bleibt der Haken bei 45 Minuten Rast erhalten. Ohne Barometer hängt der Verlust davon ab, wie stark die GPS-Höhe in der Hütte schwankt. Das ließ sich nur simulieren, nicht an einem echten Skitag messen. Fällt diese Annahme anders aus, ist A3 für Handys ohne Barometer und für ältere Skitage neu zu bewerten.

**Womit geprüft:** vorhandene Tests, eigene Tests (synthetische Spuren und zwei echte Skigebiete, zum großen Teil durch den echten Aufzeichnungsfilter der App geschickt), der Abgleicher der zweiten Prüfung als Vergleich („vorher“), eine komplette Session mit GPS und Luftdruck in der laufenden App (Emulator), Code-Durchsicht. „Belegt“ heißt: in Test oder App nachgestellt. „Vermutet“ heißt: nur aus dem Code gelesen.

---

## Anforderungen

| Anforderung | Ergebnis | Nachweis |
|---|---|---|
| **A1** Gebiet finden, laden, offline | ✅ bestanden | Seit der zweiten Prüfung unverändert (Diff fasst Suche und Laden nicht an), Tests grün. Laden aus dem Netz nicht wiederholt. |
| **A2** Aufbereitung | ✅ bestanden | Seit der zweiten Prüfung unverändert, Tests grün. |
| **A3** Automatisches Abhaken | ✅ bestanden, Einschränkung **G1** | 90 s Halt oben, in der Mitte oder unten: Haken bei 72 von 72 und 26 von 26 echten Pisten (vorher 58–68 und 22–23). Varianten mitten im Kartenstück: 18 von 18 (vorher 12). Schwellen exakt (Piste 0,74 nein / 0,75 ja, Lift 0,59 nein / 0,60 ja), Korridor stimmt (34 m ja / 36 m nein, Lift 39 m ja / 41 m nein), Wiederholung liefert dieselben Treffer. |
| **A4** Manuell bestätigen/korrigieren | ✅ bestanden | App: Haken entfernt, 5 Fahrten ausgeblendet; erneut getippt, alle 5 samt Zeiten zurück. Handhaken über „Alle Zeiten“ entfernt: Die später abgeglichene Fahrt zählt. Zufällige Tippfolgen: kein Tipp ohne Wirkung, keine andere Saison verändert. |
| **A5** Saison und „Alle Zeiten“ | ✅ bestanden | Seit der zweiten Prüfung unverändert, Tests grün. |
| **A6** Oberfläche und Karte | ✅ bestanden | Seit der zweiten Prüfung unverändert, Tests grün. Übersicht, Liste und Detail in der App gesehen. |
| **A7** Einstieg | ✅ bestanden | Seit der zweiten Prüfung unverändert, Tests grün. Zeile im Setup und Karte in der Zusammenfassung in der App gesehen. |
| **A8** Konventionen, Datenschutz | ✅ bestanden | Oberfläche und Netz seit der zweiten Prüfung unverändert, Tests für 360 px und 1,3-fache Schrift grün. |
| **A9** Bestzeit | ✅ bestanden, Einschränkung **G1** | App: Piste mit 922 m, 90 s Halt 18 Höhenmeter unter dem Start: 153,8 s gemessen, 153,8 s erwartet, Anzeige 2:34. Echte Karten mit 90 s Halt: Zeit bei 68–69 von 70 und 26 von 26 (vorher 10 und 6 bei Halt nahe Start oder Ziel). |

---

## Frühere Befunde

| Nr | Runde | Stand | Nachweis |
|---|---|---|---|
| **S1** Lift mit Halt | 1 | **behoben** | Alle Halts von 30 bis 300 s erkannt, auf echten Karten 34 von 34 und 8 von 8 Runden mit 90 s Halt. |
| **S1-Rest** Kurzer Lift mit Halt | 2 | **behoben** | Lifte mit 30, 40 und 48 Höhenmetern, 70 und 120 s Halt: Haken da (vorher keiner). |
| **M1** Haken bei verzweigten Pisten | 1 | **behoben** | 60, 65 oder 70 % vom Hauptweg gefahren: 0 falsche Haken auf 94 echten Pisten. |
| **M2** Sportart geändert | 1 | **behoben** | Test mit Wechsel hin und zurück weiter in Ordnung. |
| **M3** Backup mischt Messstrecken | 1 | **behoben** | In der zweiten Prüfung belegt. Der Abgleich startet jetzt auch nach einem abgebrochenen Import (Code gelesen). |
| **K1** Falscher Saison-Chip | 1 | **behoben** | Unverändert seit der zweiten Prüfung. |
| **K2** Prozent 1 zu niedrig | 1 | **behoben** | Unverändert seit der zweiten Prüfung. |
| **K3** Halt hinter der Startlinie | 1 | **behoben** | 4 m hinter der Linie: 234 s bei 232 s Soll, in allen Läufen. |
| **K3-Rest** Halt direkt auf der Linie | 2 | **offen, klein** | Siehe unten. |
| **K4** „Alle Zeiten“ aus und an | 1 | **behoben** | Handhaken kommen zurück, wenn der zweite Tipp innerhalb einer Stunde folgt. |
| **K5** Runden am Übungshang | 1 | **offen, dokumentiert** | Lift 130 m: 0 bis 20 von 25 Fahrten gezählt, je nach Tempo. Ab 160 m alle 25. |
| **N1** Halt nahe Start oder Ziel | 2 | **behoben** | 1000-m-Piste, 65 s Halt nach 100 m: 167,9 s. 450-m-Piste, 90 s Halt: Haken und Zeit da (vorher nichts). Echte Karten und App siehe A3 und A9. |
| **N2** Variante mitten im Kartenstück | 2 | **behoben** | 0 von 18 echten Wegen ohne Haken (vorher 6), auch der künstliche Fall geht. |
| **N3** „Alle Zeiten“ verwechselt Haken | 2 | **behoben**, alter Rest | Beide neuen Fälle stimmen. Rest siehe unten. |
| **N4** Uhrzeit nach Rast an der Talstation | 2 | **behoben**, kleiner Rest | 60 Minuten direkt am Lift: Uhrzeit stimmt auf Sekunden. Rest siehe unten. |
| **N5** Zwei Liftfahrten als eine | 2 | **behoben** | Abfahrt dazwischen ohne GPS: 2 Fahrten. |

---

## Sicherheit und Datenschutz

Kein Befund. Der Diff enthält keine Netzaufrufe, keine Logausgaben und keine Secrets. Der Abgleich läuft weiter nur lokal.

## Regressionen

- `flutter analyze`: 0 Probleme. Sammelheft-Tests **111/111**, Feature-21-Tests **24/24** grün.
- ⚪ Ganze Suite nicht wiederholt. Laut Auftrag liefen die Takt-Suite und die Tests rund um App-Zustand und Training auf diesem Stand grün, bis auf `reset_quiesces_ingest`, das schon vor dem Feature rot war.
- **Fehltreffer auf echten Karten:** Pisten 3 und 0, Lifte 1 und 1, jeweils wie vorher. In ganzen Runden kommt einmal in 42 Runden ein Übungslift von 82 m neu dazu.
- **Höhenrauschen beim Fahren:** 6 Runden am Tag, GPS-Höhe mit bis zu 15 m Streuung: alle Pisten, Zeiten und Lifte richtig, genau wie vorher.
- **Anfang und Ende mittendrin:** Haken nach 75 % bzw. 60 % wie gefordert, gleiches Ergebnis wie vorher.
- **Lift 10 oder 25 m neben der Piste:** 4 Runden, je 4 Pisten- und Liftfahrten richtig.
- **Flache Pisten:** 900 m mit 26–60 Höhenmetern werden jetzt meist richtig gezählt. Vorher fehlten vor allem die Lifte.
- **Wenige, doppelte oder fehlende Punkte:** 6000 zufällige Kurzspuren ohne Absturz.
- **Leistung:** 8-Stunden-Tag (22 000 Punkte) 141–298 ms, vorher 138–195 ms.

**Taugen die neuen Tests?** N1, N2, N4, N5, der S1-Rest und beide neuen N3-Fälle haben jetzt je einen Test. Lücke: Kein Test lässt die Höhe während einer Rast schwanken (G1).

---

## Offene Befunde

### Schwer

Keine.

### Mittel

**G1 – Lange Rast mitten auf der Piste kostet ohne Barometer den Haken und die Zeit (A3, A9), belegt in der Simulation, neu durch die Zerlegung nach Höhe**
`lib/takt/ski/booklet/piste_matcher.dart:128`, `:132`
- **Nachstellen:** Lift, dann Piste 1500 m mit 300 Höhenmetern. Nach 53 % 45 Minuten Rast 25 m neben der Piste, danach bis unten fahren. Nur GPS-Höhe, während der Aufzeichnung mit träger Schwankung, waagerechtes GPS-Wandern in der Rast 6 m.

| Schwankung der GPS-Höhe (Streuung) | Haken jetzt | Haken vorher |
|---|---|---|
| 4 m | 30 von 30 | 30 von 30 |
| 6 m | 28 von 30 | 30 von 30 |
| 8 m | 10 von 30 | 30 von 30 |
| 10 m | 4 von 30 | 30 von 30 |

- **Ursache:** Schwankt die Höhe im Stand um 25 m, hält der Abgleicher das für Lift und neue Abfahrt. Die Fahrt zerfällt in zwei Teile, die einzeln unter 75 % bleiben.
- **Grenzen:** Betroffen ist nur die eine Fahrt. Der Haken geht verloren, wenn die Rast grob zwischen 25 und 75 % der Piste liegt; die Zeit auch näher an Start und Ziel. Bis 20 Minuten Rast bei 5 m Streuung: 100 von 100 Haken. Steht das Handy waagerecht ruhig (1 m Wandern), passiert nichts.
- **Mit Barometer:** 45 Minuten Rast, GPS-Höhe mit 12 m Streuung, Wetter bis 3 hPa pro Stunde: 15 von 15 Haken und Zeiten.
- **Wen es trifft:** Handys ohne Barometer und Skitage von vor Feature 21, die rückwirkend abgeglichen werden. Dort gibt es nur GPS-Höhe.
- **Vermutet:** In Gebäuden schwankt GPS-Höhe oft stärker als im Freien. Wie stark auf echten Handys, ist nicht gemessen.
- **Ausweg für den Nutzer:** von Hand abhaken, dann ohne Zeit.

### Klein

**K3-Rest – Halt direkt an der Startlinie (A9), belegt (Test)**, `piste_matcher.dart:477`
120 s Halt genau auf der Linie: 3 bis 6 von 30 Zeiten zu kurz, bei einer 250-m-Piste 17 von 30. Halt 4 m *vor* der Linie: 10 bis 23 von 30 Zeiten zu lang, weil das GPS über die Linie zittert. Ab 15–20 m Abstand stimmt fast alles.

**N4-Rest – Uhrzeit beim Lift, der kurz nach dem Einstieg lange steht (A3), belegt (Test)**, `piste_matcher.dart:285`
5 Minuten Halt nach 30 m Fahrt: Als Start gilt ein Moment rund 200 s zu spät. Haken und Anzahl stimmen. Bis 90 s Halt ist die Uhrzeit richtig.

**N3-Rest – Ausgeblendeter Fehltreffer kommt zurück (A4), belegt (Test)**, `booklet_store.dart:361-383`
In einer Saison ausgeblendet, in einer anderen abgehakt: Wer unter „Alle Zeiten“ den Haken entfernt und neu setzt, holt auch den Fehltreffer zurück. War schon vor dieser Runde so.

**P1 – Parallele Linien derselben Piste, sehr langsam gefahren (A3), belegt (nur künstlich)**, `piste_matcher.dart:390`
Zwei Linien derselben Piste im Abstand von 12 m, dazwischen mit 2 m/s gefahren: Schon 70 % reichen für den Haken (19 von 20 Läufen), bei 4 m/s erst 73 % (11 von 20). Auf den echten Karten kam das bei 4 und 10 m/s nicht vor. Neu.

### Hinweise (spec-konform, dokumentiert oder schon vorher so)

- Gegenanstieg über 25 Höhenmeter mitten auf der Piste teilt die Fahrt, dann fehlt der Haken. Bis 27 m ging es im Test, bei 35 m nicht. Vorher genauso.
- Fällt der Luftdruck während einer 90-Minuten-Rast um 2 hPa pro Stunde oder mehr (Wettersturz), fehlt der Haken auch mit Barometer. Vorher genauso.
- Höhensprung von 60 m für 8 Sekunden oder länger mitten in der Fahrt: kein Haken. Vorher fast genauso.
- GPS-Ausfall in der Gondel über rund 3 Minuten oder 600 m: kein Haken, so dokumentiert.
- Aus den früheren Prüfungen gelten weiter: parallele Pisten und Lifte im Korridor werden beide abgehakt, flaches Kreuzen sehr kurzer Pisten kann reichen, Mini-Pisten unter 25 Höhenmetern gehen nur von Hand, und Pisten mit vielen Varianten zeigen die Gesamtlänge, obwohl der Hauptweg zählt.

### Vermutet (nur aus dem Code, nicht nachgestellt)

- **App-Neustart während einer Session:** Pausen und Barometerwerte werden erst beim Beenden gespeichert (`lib/state/workout_controller.dart:982`, `:1061`). Eine so abgebrochene Session kann trotz Pause eine Zeit bekommen und fällt auf die GPS-Höhe zurück, siehe G1.
