---
feature: 25-ski-genauer
freigegeben: 2027-01-01 (Felix, beide Etappen)
---
# Spec: Skitage genauer und auch ohne Band

## Nutzer und Nutzen
Wer mit Takt Ski fährt, will Werten wie dem Höchsttempo trauen können und den Skitag auch dann
wiederfinden, wenn das Band leer zu Hause liegt. Vergleichsmaßstab ist die App Slopes.

## Was gemessen wurde (01.01.2027)
- **Tempo zu niedrig.** Takt speichert ein stark geglättetes Tempo. Nachgestellt mit bekanntem Tempo:
  70 km/h für 3 Sekunden ergeben 61 km/h, 80 km/h für 8 Sekunden ergeben 75 km/h. Gleichmäßiges Fahren
  stimmt (55 zu 55).
- **Höhe fehlt im Tempo.** Takt zählt nur die waagerechte Strecke. Slopes rechnet laut Hilfe
  waagerecht und senkrecht zusammen und wertet nur Tempo, das ein bis zwei Sekunden gehalten wird.
- **Skitag ohne Band ist am nächsten Tag weg.** „Heute“ blättert nur zu Tagen mit Band-Daten.
- **Aufnahme ohne Band läuft**, auch bei ausgeschaltetem Bildschirm. Fehlt aber die Bluetooth-Erlaubnis,
  bricht sie beim Sperren ab (2 gespeicherte Punkte in 94 Sekunden).
- Takt startet nie von selbst und erinnert auch nicht daran.

## Etappe 1: Genau und verlässlich

### A1: Höchsttempo ist echt
- **Ausgangslage:** Abfahrt mit bekanntem Tempo, kurzer Schuss auf 70 km/h für 3 Sekunden.
- **Handlung:** Skitag beenden und auswerten.
- **Erwartetes Ergebnis:** Das Höchsttempo weicht höchstens 2 km/h vom wahren Wert ab. Gewertet wird nur
  Tempo, das mindestens 2 Sekunden gehalten wurde; ein einzelner GPS-Sprung zählt nie. Das gilt für
  Skitag, einzelne Abfahrt, Sammelheft und Live-Anzeige gleich.

### A2: Tempo am Hang zählt die Höhe mit
- **Ausgangslage:** Gleichmäßige Abfahrt mit 45 % Gefälle.
- **Handlung:** Auswerten.
- **Erwartetes Ergebnis:** Tempo und Pistenlänge folgen dem Hang statt der Landkarte (bei 45 % rund 10 %
  mehr). Fehlt die Höhe oder springt sie, bleibt es beim waagerechten Wert.

### A3: Skitag bleibt ohne Band sichtbar
- **Ausgangslage:** Gestern Skitag ohne Band, heute keine Band-Daten.
- **Handlung:** „Heute“ öffnen und einen Tag zurückblättern.
- **Erwartetes Ergebnis:** Der Tag ist da, das Training lässt sich öffnen. Werte vom Band stehen als
  Strich, nichts ist geschätzt. Das gilt für jede Sportart.

### A4: Aufnahme hängt nicht am Bluetooth
- **Ausgangslage:** Bluetooth-Erlaubnis fehlt oder Bluetooth ist aus.
- **Handlung:** Skifahren starten, Handy sperren, fahren.
- **Erwartetes Ergebnis:** Der Weg wird lückenlos aufgezeichnet. Die dauerhafte Benachrichtigung sagt,
  dass Takt gerade den Weg aufzeichnet.

### A5: Hinweis vor dem Start
- **Ausgangslage:** Android darf Takt im Hintergrund bremsen, oder der genaue Standort ist aus.
- **Handlung:** Skifahren auswählen.
- **Erwartetes Ergebnis:** Vor dem Start steht, was fehlt, mit einem Knopf zur passenden Einstellung.
  Starten geht trotzdem. Ist alles in Ordnung, steht dort nichts.

### A6: Skitage aus Slopes übernehmen
- **Ausgangslage:** Aus Slopes exportierte GPX-Datei eines Skitags.
- **Handlung:** In Takt importieren.
- **Erwartetes Ergebnis:** Der Tag erscheint mit Abfahrten, Liften, Karte und Haken im Sammelheft und ist
  als importiert gekennzeichnet. Dieselbe Datei ein zweites Mal legt nichts doppelt an. Eine kaputte oder
  fremde Datei ändert nichts und wird verständlich gemeldet.

### A7: Abgleich mit Slopes
- **Ausgangslage:** Mindestens ein echter Skitag als Datei samt den Zahlen, die Slopes dafür zeigt.
- **Handlung:** Denselben Tag in Takt auswerten.
- **Erwartetes Ergebnis:** Anzahl Abfahrten und Lifte gleich, Höchsttempo höchstens 3 km/h und Höhenmeter
  höchstens 5 % daneben. Abweichungen darüber werden einzeln erklärt. Die Dateien bleiben privat und
  kommen nicht ins öffentliche Projekt.

## Etappe 2: Was Slopes noch gut macht

### B1: Erinnerung im Skigebiet
- **Ausgangslage:** Erinnerung eingeschaltet, Gebiet im Sammelheft geladen, keine Aufnahme läuft.
- **Handlung:** Im Skigebiet ankommen.
- **Erwartetes Ergebnis:** Eine Benachrichtigung pro Tag mit einem Knopf zum Starten. Ab Werk aus, weil
  sie den Standort „immer“ braucht. Der Ort verlässt das Handy nicht.

### B2: Skitag nachträglich korrigieren
- **Ausgangslage:** Falsch erkannter Lift, oder die Autofahrt nach Hause wurde mit aufgezeichnet.
- **Handlung:** In der Zeitleiste Abschnitt umstellen, kürzen oder löschen.
- **Erwartetes Ergebnis:** Alle Werte und das Sammelheft rechnen neu. Die Originalaufnahme bleibt erhalten
  und lässt sich wiederherstellen.

### B3: Saison auf einen Blick
- **Ausgangslage:** Mehrere Skitage.
- **Handlung:** Saison im Sammelheft öffnen.
- **Erwartetes Ergebnis:** Skitage, Höhenmeter, Pistenkilometer, Abfahrten und Höchsttempo der Saison und
  insgesamt. Jeder Skitag ist von dort aus erreichbar.

## Randfälle
- Schlechtes GPS im Wald oder in der Gondel: keine erfundene Strecke, keine Tempospitze.
- App vom System beendet: Beim nächsten Öffnen läuft der Skitag weiter, die Lücke bleibt sichtbar.

## Nicht-Ziele
- Freunde, Ranglisten, Schneebericht, 3D-Karte.
- Code, Grafiken oder Namen aus Slopes. Nachgebaut wird nur, was von außen sichtbar oder in der
  öffentlichen Hilfe beschrieben ist.
- Bereits in Takt gespeicherte Skitage nachträglich umrechnen.

## Quellen
- Höchsttempo bei Slopes: https://slopes.helpscoutdocs.com/article/160-how-is-top-speed-calculated-android
- Akku-Einstellung auf dem Pixel: https://slopes.helpscoutdocs.com/article/237-google-pixel
- Zeitleiste: https://slopes.helpscoutdocs.com/article/86-inaccurate-stats-or-missing-data-android
- Export: https://slopes.helpscoutdocs.com/article/89-can-i-export-my-data-android
