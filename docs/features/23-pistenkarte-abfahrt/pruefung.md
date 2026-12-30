# Feature 23 – Abschlussprüfung (Echte Karte und Abfahrts-Seite)

**Datum:** 30.12.2026 · **Geprüfter Commit:** `06d033f73` · Stand vor dem Feature: `7eac07538`

**Urteil: BESTANDEN.** B1 bis B7 sind erfüllt. Der letzte offene Befund **N2** (zwei GPS-Löcher kurz nacheinander wurden durchgezogen) ist behoben. Kein schwerer, mittlerer oder kleiner Befund offen, nur Hinweise.

**Grenze des Urteils:** Was eine GPS-Lücke ist, misst dieser Bericht an der Definition in `architektur.md`: über 10 s und 60 m, und mehr als dreimal so lang wie der übliche Schritt in Bewegung rundherum. Ausformuliert steht sie dort erst seit dem geprüften Commit. Fällt das GPS minutenlang fast ganz aus, gelten danach einzelne lange Schritte nicht als Lücke (H7). Wer dort jeden Schritt über 10 s und 60 m offen sehen will, müsste die Definition ändern.

**Womit geprüft:** eigene Tests mit erfundenen Skitagen, bei denen jedes echte GPS-Loch bekannt ist, Vergleich mit `7eac07538`, `e03d01b57` und `ba6cadd51`, laufende App im Emulator (Quelltext im installierten Build mit dem Commit verglichen), absichtlich eingebaute Fehler in Klonen, Code-Durchsicht. „Belegt“ heißt: in Test oder App nachgestellt.

**Umfang:** Seit `ba6cadd51` hat sich in der App nur geändert, wie der übliche Punktabstand bestimmt wird. B7 und alles, was daran hängt, wurde komplett neu geprüft, B1 bis B6 in einer kurzen Stichprobe an der App. Was aus früheren Runden stammt, ist mit (vorher) gekennzeichnet.

---

## Anforderungen

| Anforderung | Ergebnis | Wie geprüft |
|---|---|---|
| **B1** Karte laden, dann offline | ✅ bestanden | App: Die geladene Karte erscheint nach einem Kaltstart ohne Netzverkehr. Anhalten, Löschen beim Laden, kaputte Antworten und „Weiter laden“ mit lokalem Server (vorher), Code unverändert. |
| **B2** Datenschutz | ✅ bestanden | App: Kaltstart, Skitag, zwei Abfahrten, Abspielen und Tageskarte ergaben 0 Byte Netzverkehr auf dem ganzen Gerät. Inhalt der Anfragen und `PRIVACY.md` (vorher). |
| **B3** Karte unter den Pisten | ✅ bestanden | App, dunkel: Skitag, Abfahrt, Übersicht und große Karte, Linien liegen auf den Wegen, die Quelle steht dabei. Hell und Landesgrenze (vorher). |
| **B4** Abfahrt öffnen | ✅ bestanden | App: aus der Liste, durch Tippen auf die Tageskarte und als Fahrt im Pisten-Detail öffnet sich die richtige Abfahrt. |
| **B5** Verlauf und Abspielen | ✅ bestanden | App: Punkt läuft auf Karte und Profil mit, Anhalten hält ihn fest, Tippen ins Profil und auf die Karte setzt ihn. Animationen aus (vorher). |
| **B6** Besondere Stellen und Werte | ✅ bestanden | App: alle neun Werte einer Abfahrt gleich wie in der Liste, Sprung auf den Halt zeigt 0 km/h, „Platz 2 von 2“ stimmt mit dem Pisten-Detail überein. Randfall H2. |
| **B7** Konventionen und Ehrlichkeit | ✅ bestanden | Bei sekündlichem GPS mit seltenen bis vielen Ausfällen: 77 663 simulierte Löcher, 0 übersehen, keine Lücke ohne Ausfall gemeldet. Das Loch in der App ist auf Karte und Profil offen, der Hinweis steht da. 22 000 Punkte rechnen in rund 0,1 s. Tests für Displaystreifen und Überlauf grün. Grenze siehe H7. |

---

## Befunde

**Schwer, Mittel, Klein:** keine.

### Hinweise

- **H7 – Fast totes GPS über Minuten (belegt, deutlich besser als vorher):** Ein Loch wird nur noch übersehen, wenn mindestens die Hälfte der 30 nächsten Fahrschritte selbst lange Löcher sind. Dann sieht es für die App aus wie ein Handy, das nur selten misst.

  | GPS weg | Übersehen jetzt | `ba6cadd51` |
  |---|---|---|
  | 47 % und 64 % der Zeit | 0 von 30 026 | 14 |
  | 76 % | 2 von 19 431 | 94 |
  | 88 % | 37 von 20 098 (0,2 %) | 1117 |
  | 92 % | 841 von 18 567 (4,5 %) | 3464 |
  | 97 % | 7292 von 14 026 (52 %) | 7814 |

  - *Im echten Betrieb denkbar:* Das GPS stottert, für 30 bis 270 s kommen nur 3 bis 30 % der Messungen durch, zum Beispiel weil sie zu ungenau sind. Übersehen: 219 von 5249 Löchern (vorher 1738), meist 11 bis 12 s lang, zwischen Schritten von 3 bis 15 s. Betroffen sind 75 von 3487 Abfahrten. Bei 16 davon ist das maximale Gefälle über 2° zu hoch, im schlimmsten Fall um 21° (vorher bei 169). Wie oft ein echtes Handy so stottert, ist nicht gemessen.
  - *Gondel mit sehr schlechtem Empfang:* 132 von 1503 übersehen, nur auf der Liftlinie, keine Abfahrt betroffen.
  - *Konstruiert:* ab 16 Löchern hintereinander mit je einem einzelnen Punkt dazwischen (vorher ab 6), am Anfang oder Ende der Aufzeichnung ab 10. Außerdem 16 Rutscher in Folge, die jeweils komplett im Loch liegen, mit Halten dazwischen (dort war `ba6cadd51` besser). Ein normaler Fahrschritt je Rutscher genügt, und alles bleibt offen.
  - *Sehr kurze Aufzeichnungen:* 29 von 39 810 übersehen, unverändert, nur unter 2 Minuten und mit kaum einem normalen Punkt.
- **H8 – Umgekehrt zu viel Lücke (belegt, harmlos):** Misst das Handy nur alle 7, 12 oder 30 s, kann das erste Stück nach einem Halt als Lücke gelten. Das ist gleich oder seltener als vorher (12 s: 174 statt 220 Schritte von 8780, 30 s: 74 statt 87 von 4989). An ganzen Tagen unverändert: bei 12 s 81 von 555 Abfahrten mit dem Hinweis „kein GPS“. Bei sekündlichem GPS geht das nur, wenn der Ort nach über 10 s Stehen um mehr als 60 m springt (nachgestellt ab 12 s und 70 m). Dann bleibt das Stück offen, obwohl das GPS nicht weg war, sondern falsch lag.
- **H9 – Rest in den Tests:** 16 absichtlich eingebaute Fehler, 11 bemerkt, darunter die Rückfälle auf N1 und N2 und alle drei verschobenen Stehgrenzen. Nicht bemerkt: 10 oder 30 statt 15 Schritte je Seite, Faktor 2 statt 3, der kürzeste statt des mittleren Schritts, und wenn auf der Tageskarte das letzte Stück fehlt.
- **H10 – Loch von genau 11 bis 12 s neben langsamem Schieben (nur konstruiert):** Bei exakt gleichmäßigen Punkten alle 4 s (rund 1,55 m/s) wird es durchgezogen, das maximale Gefälle zeigt dann 23 bis 24° statt 14°. War schon vorher so. Mit GPS-Zittern kam es kein einziges Mal vor (14 400 Versuche, davon 1800 genau in diesem Bereich).
- **H2 – Schnellste Stelle (vorher belegt, selten):** Bei 2 von 1967 Abfahrten steht in der Zeile ein etwas höheres Tempo als nach dem Sprung. Code unverändert, nicht neu gemessen.
- **H4 – Einzelne fehlende Kachel (vorher belegt):** Antwortet der Anbieter einmal mit 404, bleibt dort dauerhaft das gröbere Bild. Abhilfe: Kartenbild entfernen und neu laden.
- **H5 – Pausen in der Zeitaufteilung (nicht aus Feature 23):** Stehen über 60 s ohne neue Punkte zählt nirgends.

---

## Was aus den vorherigen Befunden wurde

| Befund | Stand | Nachweis |
|---|---|---|
| **N2** Zwei Löcher kurz nacheinander | **behoben** | 180 feste Fälle bis in die Abfahrts-Seite: alle offen. 15 600 zufällige Fahrten: 0 betroffen, vorher 1430. Das maximale Gefälle auf der Seite zeigt 14 bis 15° statt bis zu 43° (wahr 14°). |
| **N1** Ein Loch neben langem Stehen | **bleibt behoben** | In den Simulationen kein Fall mehr. Baut man den Fehler wieder ein, wird ein Test rot. |
| **H7** Viele Löcher in Folge | **deutlich besser**, Rest siehe oben | Grenze von 6 auf 16 Löcher gestiegen. |
| **H8** Zu viel Lücke bei seltenem GPS | gleich oder besser | siehe oben |
| **H9** Lücken in den Tests | Stehgrenze **behoben**, Rest offen | siehe oben |
| **H1, H3, H6** | behoben (vorher) | Code unverändert |
| **H2, H4, H5** | bewusst offen | Code unverändert |

---

## Lücken-Regel im Überblick

| Simulation, GPS jede Sekunde | Echte Löcher | Übersehen jetzt | `ba6cadd51` |
|---|---|---|---|
| Ganze Skitage, seltene bis viele Ausfälle | 32 870 | 0 | 59 |
| Einzelne Fahrweisen, gelegentliche Ausfälle | 11 542 | 0 | 8 |
| Einzelne Fahrweisen, viele Ausfälle | 33 251 | 0 | 407 |

Enthalten sind Gondel, Sessel mit Stopps, Schlepplift, Förderband, Ziehwege, lange Halte und Mittagspause mit GPS-Zittern von 2, 4 und 8 m sowie Tagesanfang und Tagesende. Ohne Ausfall wurde nie eine Lücke gemeldet.

**Übergang zwischen dichtem und seltenem GPS:** Bis zu 15 Schritte mit 12 bis 30 s Abstand zwischen dichten Punkten gelten als Lücken, ab 16 als seltenes GPS. Das entspricht der Definition.

**Alt gegen neu, 960 Tage in acht GPS-Lagen:** Zahl der Lifte und Abfahrten, Top-Tempo und Weg sind überall gleich wie vor dem Feature. Gegen `ba6cadd51` ist auch das maximale Gefälle überall gleich. Die Höhenmeter weichen höchstens 4,9 m ab, und das nur bei stark aussetzender Gondel.

**Rechenzeit für 22 000 Punkte** (am Rechner, während andere Tests liefen):

| Tag | Jetzt | `ba6cadd51` | Vor dem Feature |
|---|---|---|---|
| ohne Lücken | 70 ms | 101 ms | 35 ms |
| jeder zehnte Schritt ein Loch | 102 ms | 93 ms | 47 ms |
| jeder zweite Schritt ein Loch | 173 ms | 81 ms | 36 ms |
| lange Halte mit bis zu 20 000 Punkten | 47 bis 49 ms | 34 bis 55 ms | 27 bis 39 ms |

Auch lange Halte bremsen die Suche nicht aus. An der Zeichnung hat sich nichts geändert (vorher rund 2 ms).

## Sicherheit und Datenschutz

Kein Befund. An Laden, Anfragen und Löschen hat sich nichts geändert.

## Regressionen

- **Feature 21:** Auswertung siehe „Alt gegen neu“. Skitag, Liste und Tageskarte in der App stimmen.
- **Feature 22:** Heft, große Karte, Pisten-Detail mit Bestzeit und Fahrtenliste in der App stimmen.

## Testläufe

- **Komplette Suite:** 702 Dateien, 7923 grün, 16 rot. Zehn davon sind die bekannten: `settings_report_l10n` 4, `reset_quiesces_ingest` 3, `app_state_sync_dispose` 1, `health_workout_export_delete_gate` 1, `ui2_tokens` 1. Die anderen sechs (`lowres_validation` 3, `derive_unchanged_skip` 2, `derive_tonight_pending` 1) kamen durch die Last, **allein nachgelaufen 41 von 41 grün**. Kein Ski-Test rot. `today_screen_test` war wie vereinbart ausgenommen.
- **`flutter analyze`:** 0 Probleme.

## Nicht geprüft

- Echtes Handy: Ruckeln beim Abspielen, Rechenzeit, und wie oft das GPS minutenlang stottert (wichtig für H7).
- N2 in der App im Emulator, nur im Test bis in die Abfahrts-Seite.
- Live-Ansicht mit laufendem GPS.
- In dieser Runde nicht wiederholt: Laden, Anhalten und Löschen der Karte, helles Design, Englisch, 360 px mit großer Schrift und Animationen aus in der App. Der Code dazu ist unverändert, die Tests sind grün.
