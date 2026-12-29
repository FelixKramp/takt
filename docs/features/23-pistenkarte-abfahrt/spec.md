# Feature 23 – Echte Karte und Abfahrts-Seite (Spezifikation)

**Status: Von Felix am 29.12.2026 freigegeben (Kartenstil „Nacht“, im hellen Design hell).**

## Ausgangslage
Die Pistenkarte (Feature 22) zeigt nur Linien auf leerem Grund, die Karte eines Skitags (Feature 21) ebenso. Ohne Berge, Orte und Wege ist schwer zu erkennen, wo man ist. Einzelne Abfahrten stehen nur als Karte mit ein paar Werten in einer Liste, antippen kann man sie nicht.

## Ziel
Unter den Pisten liegt eine richtige Karte, auch ohne Empfang. Jede Abfahrt lässt sich antippen und zeigt ihren Verlauf auf der Karte, im Profil und als Abspielung.

## Nicht-Ziele
- Keine Karte außerhalb Österreichs (dort bleibt es bei den Linien). Weitere Länder sind ein eigenes Feature.
- Keine Navigation, kein 3D, kein Video-Export.
- Keine Karte in der Live-Ansicht während der Fahrt und im Teilen-Bild.
- Kein direkter Fahrt-gegen-Fahrt-Vergleich auf der Karte.

## Anforderungen

### B1 – Karte laden, dann offline
- **Ausgangslage:** Ein Skigebiet in Österreich ist geladen oder wird gerade geladen.
- **Handlung:** Nutzer tippt auf „Karte laden“ (im Heft oder direkt beim Laden des Gebiets).
- **Erwartetes Ergebnis:** Takt nennt vorher die ungefähre Größe und lädt das Kartenbild des Gebiets mit Fortschritt aufs Handy. Danach ist die Karte ohne Netz da. Abbruch oder Netzfehler lassen das Heft heil, „Weiter laden“ holt nur, was fehlt. Die Karte lässt sich einzeln entfernen und verschwindet mit dem Gebiet und mit „Alle Daten löschen“.

### B2 – Datenschutz
- Ohne Tipp auf „Karte laden“ geht keine Anfrage raus. Beim Ansehen der Karte geht nie eine raus.
- Angefragt wird nur der Ausschnitt des Skigebiets, nie die gefahrene Spur oder der Standort. Der Hinweis nennt den Anbieter. `PRIVACY.md` beschreibt es.

### B3 – Karte unter den Pisten
- **Ausgangslage:** Karte ist geladen.
- **Handlung:** Nutzer öffnet Übersicht, große Pistenkarte, Skitag oder Abfahrts-Seite.
- **Erwartetes Ergebnis:** Berge, Orte, Wald, Wege und Gipfel liegen passgenau unter den Linien, dunkel im dunklen und hell im hellen Design. Pisten bleiben in beiden klar lesbar, Zoomen und Antippen gehen wie bisher. Die Quelle steht auf der Karte. Ohne geladene Karte sieht alles aus wie heute.

### B4 – Abfahrt öffnen
- **Ausgangslage:** Ein Skitag mit erkannten Abfahrten.
- **Handlung:** Nutzer tippt eine Abfahrt an: in der Liste „Abfahrten“, auf der Karte des Skitags oder als Fahrt im Detail einer Piste.
- **Erwartetes Ergebnis:** Es öffnet sich die Seite genau dieser Abfahrt mit Nummer, Uhrzeit und, falls im Sammelheft erkannt, Pistennummer, Name und Farbe. Passt keine Abfahrt zur Fahrt, ist die Zeile nicht antippbar.

### B5 – Verlauf und Abspielen
- **Handlung:** Nutzer wischt über das Profil, tippt auf die Karte oder drückt „Abspielen“.
- **Erwartetes Ergebnis:** Ein Punkt läuft auf Karte und Profil gemeinsam mit. Darunter stehen Tempo, Höhe, Gefälle und Puls an dieser Stelle. Die Linie auf der Karte ist nach Tempo gefärbt, die Fläche im Profil nach Steilheit (Blau unter 14°, Rot 14 bis 22°, Schwarz ab 22°), das Tempo liegt als Linie darüber. Abspielen läuft in 10-facher Geschwindigkeit und lässt sich anhalten. Sind Animationen im System aus, springt der Punkt in Schritten.

### B6 – Besondere Stellen und Werte
- **Erwartetes Ergebnis:** Antippbar sind schnellste Stelle, steilste Stelle und längster Halt (ab 10 Sekunden), jeweils mit Entfernung vom Start; der Punkt springt dorthin. Dazu Top- und Durchschnittstempo, Dauer, Höhenmeter, Länge, Gefälle, Puls sowie Schwünge, Kurvenradius, G-Kraft und Sprünge, wenn gemessen. Ein Balken zeigt, wie viel Zeit in welchem Tempobereich lag.
- Gab es auf derselben Piste mindestens zwei gestoppte Fahrten, stehen Platz und Abstand zur Bestzeit dabei.

### B7 – Konventionen und Ehrlichkeit
- Fehlt ein Wert (Puls, Höhe, Sensoren), fehlt die Anzeige. In GPS-Lücken wird nichts erfunden, die Linie bleibt dort offen.
- Dieselbe Kennzahl ist auf der Abfahrts-Seite und in der Liste gleich.
- Jede Zahl der Oberfläche steckt in `StripeDodge` (Beschriftungen im Kartenbild sind Teil des Bildes). Kein Überlauf bei 360 px und 1,3-facher Schrift.
- Ein Skitag mit 22 000 Punkten öffnet und spielt ohne sichtbares Ruckeln.
