# Feature 22 – Pisten-Sammelheft (Spezifikation)

## Ausgangslage
Feature 21 (Ski- & Snowboard-Tracking) zeichnet bereits GPS-Routen (1 Hz), Abfahrten, Lifte und Top-Speed lokal auf dem Handy auf. Bisher weiß Takt aber nicht, *welche* konkreten Pisten und Lifte eines Skigebiets befahren wurden — es gibt kein Sammelheft zum Abhaken nach Skigebiet und Saison.

## Ziel
Ein offline-fähiges **Pisten- & Lift-Sammelheft** für beliebige Skigebiete weltweit (auf Basis freier OpenStreetMap-Daten), das aufgezeichnete Ski-/Snowboard-Tage automatisch (und rückwirkend) abgleicht, Fortschritt nach Skisaison oder über alle Zeiten zeigt und nahtlos im Takt-Pult-Design sitzt — ohne die Hauptnavigation im Sommer zu überladen.

## Nicht-Ziele
- Kein Live-Tracking-Zwang gegen die Pistenkarte während der Abfahrt (spart Akku; Abgleich läuft lokal beim Beenden einer Session und auf Abruf).
- Keine kostenpflichtigen oder proprietären Skigebiets-APIs / Accounts.
- Kein neuer Haupt-Tab in der unteren Takt-Leiste.
- Kein Routing / Navigation auf der Piste.
- Keine Live-Stoppuhr und keine Bestzeit-Ansage während der Fahrt; Zeiten erscheinen erst nach dem Skitag.

## Anforderungen

### A1 – Skigebiet finden, laden & offline speichern
- **Ausgangslage:** Nutzer öffnet das Pisten-Sammelheft.
- **Handlung:** Tippt auf „Skigebiet in der Nähe“ (nutzt Koordinaten der letzten Ski-Sessions oder den aktuellen Standort) oder sucht nach einem Namen (z. B. „Flachau“, „Snow Space Salzburg“, „Zauchensee“).
- **Erwartetes Ergebnis:** Takt sucht passende Skigebiete/Teilgebiete (über freie OpenStreetMap-Daten), zeigt Treffer zur Auswahl an und lädt nach Bestätigung alle Abfahrtspisten (Nummer, Name, Farbe, Verlauf) und Lifte (Name, Typ, Verlauf) einmalig lokal aufs Handy. Danach funktionieren Sammelheft, Karte und Abgleich 100 % offline. Netzwerkfehler liefern eine klare, wiederholbare Meldung ohne Datenverlust. Geladene Gebiete können im WLAN aktualisiert oder entfernt werden.

### A2 – Saubere Pisten- & Lift-Aufbereitung
- **Ausgangslage:** Kartendaten enthalten oft zerstückelte Einzelabschnitte derselben Piste oder unbenannte Verbindungsstücke.
- **Handlung:** Skigebiet wird geladen.
- **Erwartetes Ergebnis:** Zusammengehörige Pistenabschnitte im selben Gebiet mit gleicher Nummer/Name und Schwierigkeit werden zu einer sammelbaren Piste zusammengeführt (inkl. Gesamtlänge in Metern); unbenannte Abschnitte ohne Nummer und Name sowie reine Flächen-Umrisse werden herausgefiltert. Lifte werden analog nach Name/Typ gruppiert. Pisten sind übersichtlich sortiert (numerisch nach Pistennummer, dann alphabetisch).

### A3 – Automatisches & rückwirkendes GPS-Abhaken
- **Ausgangslage:** Mindestens ein Skigebiet ist geladen und es existieren gespeicherte Ski-/Snowboard-Sessions mit GPS-Punkten (neu oder älter).
- **Handlung:** Eine Ski-/Snowboard-Session wird beendet, ein neues Skigebiet wird geladen oder der Nutzer tippt „Abgleichen“.
- **Erwartetes Ergebnis:**
  - Jede Abfahrt wird gegen die Pisten des Gebiets geprüft: Eine Piste gilt als automatisch befahren, wenn mindestens **75 %** ihres Hauptwegs innerhalb eines Korridors von `≤ 35 m` in Abfahrtsrichtung abgedeckt wurden (bloßes Kreuzen zählt nicht). **Hauptweg** ist der längste durchgehende Weg von oben nach unten. Wer eine Variante nimmt, sammelt dort genauso Meter, das Maß bleibt der Hauptweg. *(Geändert am 28.12.2026 mit Freigabe, vorher 60 % der Pistenlänge.)*
  - Jede Liftfahrt wird gegen die Lifte des Gebiets geprüft: Ein Lift gilt als automatisch genutzt, wenn mindestens **60 %** seiner Länge innerhalb `≤ 40 m` aufwärts abgedeckt wurden.
  - Gespeichert werden pro Befahrung: Piste/Lift, Session, Zeitstempel (Start), Skisaison und (bei Pisten) gemessenes Top-Speed auf dieser Piste.
  - Der Abgleich ist **idempotent**: Wiederholtes Abgleichen derselben Sessions erzeugt keine doppelten Einträge.

### A4 – Manuelles Bestätigen & Korrigieren
- **Ausgangslage:** Eine Piste/ein Lift wurde wegen GPS-Ungenauigkeit knapp verfehlt oder fälschlich erkannt.
- **Handlung:** Nutzer tippt einen Eintrag an und setzt oder entfernt den Haken manuell.
- **Erwartetes Ergebnis:** Manuelle Haken werden sofort gespeichert (klar markiert, ohne erfundenes Tempo). Manuell entfernte Auto-Treffer bleiben als „ignoriert“ gespeichert und tauchen beim nächsten Abgleich nicht erneut auf, bis der Nutzer sie wieder aktiviert.

### A5 – Skisaison & „Alle Zeiten“
- **Ausgangslage:** Nutzer betrachtet ein geladenes Skigebiet.
- **Handlung:** Schaltet zwischen Skisaisons (z. B. `2026/27`, definiert vom 1. Oktober bis 30. September) und `Alle Zeiten` um.
- **Erwartetes Ergebnis:** Fortschritt, Abhak-Status, Fahrtenanzahl, letztes Datum, Best-Tempo sowie die Bestzeit (A9) spiegeln exakt den gewählten Zeitraum wider. Historische Daten anderer Saisons bleiben erhalten.

### A6 – Sammelheft-Oberfläche & Gebietskarte
- **Ausgangslage:** Nutzer öffnet ein Skigebiet im Sammelheft.
- **Handlung:** Wechselt zwischen Übersicht/Karte, Pisten-Liste und Lifte-Liste, filtert nach Status/Farbe und tippt Einträge an.
- **Erwartetes Ergebnis:**
  - **Fortschritts-Karte:** „X / Y Pisten“ (inkl. Prozent), Aufschlüsselung nach Farbe (Blau, Rot, Schwarz) und „X / Y Lifte“.
  - **Gebietskarte:** Alle Pisten farbcodiert (abgefahren kräftig, offen blass/gedimmt) und Lifte gestrichelt; ausgewählte Piste wird hervorgehoben.
  - **Pisten-Liste:** Filterchips (`Alle`, `Offen`, `Gefahren`, `Blau`, `Rot`, `Schwarz`), Suchfeld, Nummer-Badge in Pistenfarbe, Name, Länge, Haken, Anzahl Fahrten, zuletzt gefahren, Best-Tempo und Bestzeit (nur bei echtem GPS-Wert).
  - **Lifte-Liste:** Filter (`Alle`, `Offen`, `Gefahren`), Lift-Typ (Gondel, Sessel, Schlepplift), Haken, Anzahl Fahrten, zuletzt gefahren.

### A7 – Aufgeräumter Einstieg in Takt
- **Ausgangslage:** Nutzer öffnet das Ski-/Snowboard-Setup oder eine Ski-/Snowboard-Zusammenfassung.
- **Handlung:** Tippt auf den Sammelheft-Einstieg.
- **Erwartetes Ergebnis:**
  - Im **Ski-/Snowboard-Setup**: kompakte Zeile zum Öffnen des Pisten-Sammelhefts (zeigt Anzahl geladener Gebiete oder „Skigebiet laden“).
  - In der **Ski-/Snowboard-Zusammenfassung**: eigene Sammelheft-Karte mit den an diesem Skitag erkannten Pisten & Liften (inkl. „Neu“-Markierung) und direktem Sprung ins volle Sammelheft — bzw. bei noch keinem geladenen Gebiet dem Hinweis „Skigebiet laden & diesen Skitag abgleichen“.
  - Außerhalb von Ski/Snowboard kein sichtbarer Einstieg.

### A8 – Takt-Konventionen, Datenschutz & Ehrlichkeit
- Alle Zahlen stecken in `StripeDodge` (Feature 02).
- Kein Layout-Overflow bei 360 px Breite und 1.3× Schriftgröße.
- Keine erfundenen Metriken (z. B. kein Tempo und keine Zeit bei manuellem Haken).
- Alle Sammelheft-Daten liegen ausschließlich lokal auf dem Gerät (SQLite); Netzwerkzugriffe erfolgen nur bei expliziter Gebiets-Suche/-Aktualisierung (freie OpenStreetMap-Abfrage ohne personenbezogene Daten oder Tracking-Spuren — GPS-Tracks verlassen das Gerät niemals!).

### A9 – Bestzeit pro Piste
- **Ausgangslage:** Eine Piste wurde automatisch erkannt (A3), und ihre Kartendaten ergeben eine durchgehende Linie von oben nach unten.
- **Handlung:** Abgleich nach einem Skitag oder rückwirkend; Nutzer öffnet Pisten-Liste, Pisten-Detail oder Ski-Zusammenfassung.
- **Erwartetes Ergebnis:**
  - **Feste Messstrecke:** Gemessen wird zwischen einer festen Start- und Ziellinie, jeweils 5 % der Pistenlänge vom Anfang und Ende eingerückt. So sind alle Fahrten derselben Piste vergleichbar, auch wenn man oben seitlich einfährt.
  - **Nur ganze Fahrten:** Eine Zeit entsteht nur, wenn in *einer* Abfahrt beide Linien in Abfahrtsrichtung überquert und mindestens **90 %** der Messstrecke abgedeckt wurden. Ab 75 % (A3) bleibt es beim Haken ohne Zeit.
  - **Stopps zählen mit** (Zeit läuft wie bei einem Rennen von Linie zu Linie).
  - **Keine Zeit bei Lücken:** Fehlen GPS-Punkte über mehr als 10 Sekunden *und* mehr als 60 m Weg, oder wurde die Aufzeichnung auf der Messstrecke pausiert, gibt es keine Zeit. Stehenbleiben ohne neue Punkte ist keine Lücke.
  - **Verzweigte Pisten:** Hat eine Piste Varianten, wird auf dem Hauptweg gemessen. Hat die Karte Lücken, zählt nur die längste durchgehende Linie, sofern sie mindestens 80 % des Hauptwegs ausmacht; sonst steht im Detail „Keine Zeitmessung möglich“. *(Geändert am 28.12.2026 mit Freigabe, vorher 80 % der Länge samt Varianten.)* Unter 200 m Messstrecke wird nicht gestoppt.
  - **Anzeige:** Bestzeit in Minuten und Sekunden (auf ganze Sekunden, weil GPS sekündlich misst) in Liste und Detail; im Detail zusätzlich alle gestoppten Fahrten mit Datum und Abstand zur Bestzeit. In der Ski-Zusammenfassung wird eine an diesem Tag gefahrene neue Bestzeit markiert, aber erst ab der zweiten gestoppten Fahrt derselben Piste.
  - Manuelle Haken haben nie eine Zeit; ein ignorierter Auto-Treffer (A4) fällt aus der Bestzeit heraus. Lifte haben keine Bestzeit.
  - Aktualisiert ein neuer Kartenstand den Pistenverlauf, werden die Zeiten aus den gespeicherten GPS-Spuren neu berechnet, damit alle zur selben Messstrecke gehören.
