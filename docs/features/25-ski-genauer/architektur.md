---
feature: 25-ski-genauer
freigegeben: 2027-01-01 (Felix: „kannst auch direkt alles bauen“)
---
# Architektur: Skitage genauer und auch ohne Band

## Was der Vergleich mit einem echten Skitag gezeigt hat
Derselbe Tag, aufgezeichnet von Slopes und als GPX durch Takts Rechenweg (Stand Build 63) geschickt:
- Takts Glättung beim Speichern senkt das Höchsttempo um rund 12 km/h.
- Slopes zählt als **eine Abfahrt alles zwischen zwei Liften**, auch mit Stopps dazwischen. Takt
  zerteilt an jedem Halt ab 20 Sekunden.
- Slopes' Tempo ist das rohe GPS-Tempo mal √(1 + Gefälle²).
- Eine Verbindungsgondel ohne Höhengewinn ist bei Slopes ein Lift, bei Takt eine Abfahrt.

## Bausteine
| Baustein | Aufgabe |
|---|---|
| `RouteTracker` (Upstream, markiert) | Schalter: rohes statt geglättetes Tempo speichern (nur Ski); Startnummer der Punkte, damit eine fortgesetzte Aufnahme anhängt |
| `ski_analyzer.dart` | Hangfaktor je Punkt, gehaltenes Höchsttempo, Abfahrt = zwischen zwei Liften, flache Gondel, Korrekturen |
| `ski_controller.dart` | Live: gleiche Tempo-Regel |
| `EdgeTrackingService` (Upstream, markiert) | läuft ohne Bluetooth-Erlaubnis als reiner Standort-Dienst, eigener Text bei Weg-Aufzeichnung |
| `today/wake_day.dart` | Tage mit Training gehören in den Tages-Schalter |
| `ski/gpx/` | GPX lesen und als Training speichern |
| `ski/edit/` | Korrekturen an der Zeitleiste |
| `ski/season/` | Kennzahlen je Skitag und Saison |
| `ski/remind/` + `TaktSkiFence.kt` | Erinnerung an der Talstation |

## Regeln
- **Hangfaktor:** aus der geglätteten Höhe über etwa 8 Sekunden, nie über eine GPS-Lücke, Gefälle bei
  100 % gekappt. Fehlt die Höhe, ist er 1. Gespeichert wird immer das waagerechte Tempo, der Faktor kommt
  beim Auswerten dazu. Beim Import aus Slopes (dort steckt er schon drin) wird er herausgerechnet.
- **Waagerecht bleibt waagerecht:** Gefälle und Lagen auf der Karte rechnen weiter mit der waagerechten
  Strecke; nur Länge und Tempo folgen dem Hang.
- **Höchsttempo:** das höchste Tempo, das über mindestens 2 Sekunden nie unterschritten wurde.
- **Abfahrt:** vom ersten bis zum letzten Fahren zwischen zwei Liften. Ab 15 Minuten Pause am Stück
  (Hütte) beginnt eine neue. Mindestens 15 Höhenmeter und 100 m Weg. Stopps ab 60 Sekunden zählen in
  der Zeitaufteilung als Pause, das Durchschnittstempo rechnet nur mit Fahrzeit.
- **Lift:** wie bisher Aufstieg; dazu eine gerade Fahrt mit gleichbleibendem Tempo ohne Gefälle
  (Verbindungsgondel) und eine GPS-Lücke, die weit führt, ohne dass es bergab ging.

## Daten
Neue lokale Tabellen, angelegt wie die übrigen Takt-Tabellen: `takt_ski_edits` (Korrekturen je Skitag),
`takt_ski_day_stats` (fertige Kennzahlen je Skitag). Beide hängen am Training und verschwinden mit ihm,
mit „Alles löschen“ und stecken in der Sicherung. Importierte Tage sind normale Trainings mit eigener
Herkunft. Die Originalpunkte ändert niemand.

## Fehlerfälle
- App unterwegs beendet: Die Aufnahme hängt an die vorhandenen Punkte an. Im Hintergrund darf Android
  ohne „Standort immer“ kein GPS liefern, deshalb kommt eine Benachrichtigung zum Weitermachen.
- GPX kaputt, leer, ohne Zeiten oder zu groß: Meldung, nichts gespeichert.
- Import überschneidet sich mit vorhandenem Skitag: nachfragen.

## Entscheidungen
- **Karte statt Form für Lifte?** Verworfen: Die Erkennung muss ohne geladenes Gebiet gehen.
- **Alte Skitage umrechnen?** Nicht-Ziel laut Spec.
- **Geofence an Talstationen statt ums Gebiet:** Wer im Gebiet wohnt, verlässt den großen Kreis nie.

## Aufgaben für Felix
- **Für B1 in Android „Standort: Immer zulassen“ einschalten** (nur wenn er die Erinnerung will).
