# Feature 21 – Ski- & Snowboard-Tracking (Spezifikation)

## Ausgangslage
`Skiing` und `Snowboarding` sind im Aktivitätskatalog bereits enthalten und zeichnen lokal GPS-Punkte in `workout_route` auf. Bisher werden sie jedoch wie generisches Wandern/Laufen behandelt:
- Live-Ansicht zeigt Gesamtdistanz inkl. Lift und Lauf-Pace (`min/km`) statt Geschwindigkeit (`km/h`), Höhenmeter abwärts und Abfahrtsstatus.
- `RouteTracker` kappt Tempo bei `25 m/s` (90 km/h) – schnelle Skiabfahrten werden abgeschnitten.
- Auswertung zeigt Aufstiegshöhenmeter (Lift) statt Abfahrtshöhenmeter, keine Abfahrt-/Lift-Trennung, keine Höchst- oder Durchschnittsgeschwindigkeit, kein Gefälle und Lauf-Splits je Kilometer.
- Handy-Bewegungssensoren (Gyroskop, Beschleunigung, Barometer) werden nicht genutzt.

## Ziel
Skifahren und Snowboarden als vollwertigen, lokal-first Ski-Modus in Takt ausbauen – orientiert an den Stärken spezialisierter Ski-Apps (Slopes, Ski Tracks, Carv), streng im Takt-Pult-Design und strikt nach dem Ehrlichkeit-Gebot (keine erfundenen Zahlen).

## Anforderungen

### A1 – Geschwindigkeit ohne 90-km/h-Deckel
- Für `skiing` und `snowboarding` nutzt `RouteTracker` ein plausibles Ski-Limit von `45 m/s` (~162 km/h) statt `25 m/s`, ohne andere Sportarten zu verändern.

### A2 – Automatische Segmentierung (Abfahrt · Lift · Pause)
- Rein aus GPS-Punkten (optional verfeinert durch Barometer-Höhe) werden Segmente in `downhill` (Abfahrt), `lift` (Lift) und `pause` (Pause/Warten) getrennt.
- Kurze Ziehwege oder kurze Stopps (< 20 s) reißen eine Abfahrt nicht auseinander.
- Eine gültige Abfahrt erfordert mindestens `25 m` Höhenverlust und `100 m` Distanz (oder ≥ 15 s).
- Funktioniert auch rückwirkend für bereits gespeicherte Ski-/Snowboard-Sessions, die nur GPS-Punkte enthalten.

### A3 – Echte Ski-Kennzahlen aus GPS
- **Höhenmeter abwärts** (nur Abfahrten, nicht Liftrauschen) als Hauptwert.
- **Höchstgeschwindigkeit** (robust gegen Einzel-GPS-Ausreißer, km/h bzw. mph je nach Einheit) und **Ø Abfahrtsgeschwindigkeit** (nur Abfahrten, nie durch Lift oder Warten verwässert).
- **Pistenkilometer** (nur Abfahrt) getrennt von Lift- und Gesamtdistanz.
- **Anzahl Abfahrten**, **Gipfel-/Talhöhe**, **Zeitaufteilung** (Abfahrt / Lift / Pause).
- **Gefälle (Ø und Max)** je Abfahrt in Grad (°) und Prozent (%) über gleitende Horizontal-Fenster, inklusive grober Pisten-Einordnung (Blau < 14°, Rot 14–22°, Schwarz ≥ 22°).
- **Ø und Max. Puls** je Abfahrt aus den Band-Daten, falls vorhanden.

### A4 – Bewegungssensor-Analyse (Kurvendynamik, G-Kraft, Sprünge)
- Während einer laufenden Ski-/Snowboard-Session zeichnet ein stromsparender nativer Android-Sensor-Stream (`TaktSkiSensors`) Beschleunigung, Gyroskop (~25 Hz) und Barometer (~2 Hz) lokal auf – 0 % Aktivität außerhalb von Ski/Snowboard.
- **Lageunabhängige Kurvenerkennung:** Projektion der Gyro-Drehrate auf den Gravitationsvektor (`ω_yaw = ω · ĝ`) erkennt Links- und Rechtsschwünge unabhängig von der Lage des Handys in der Jackentasche.
- **Abgeleitete Dynamik-Metriken (nur wenn echte Sensor- & GPS-Daten vorliegen, sonst ausgelassen):**
  - **Schwünge gesamt** und **Links-/Rechts-Symmetrie (%)**.
  - **Ø und engster Kurvenradius** (`R = v / |ω_eff|`, geclampt auf plausible 3–80 m).
  - **Ø und max. Schräglage** (`atan(v · |ω_eff| / g)`).
  - **Max. G-Kraft** (tiefpassgefilterte Belastung während Abfahrten).
  - **Sprünge & längste Airtime** (freier Fall `< 0,35 g` für ≥ 0,25 s + Landungs-Peak `≥ 1,8 g`).
- Alle Sensor-Schätzungen tragen eine ehrliche Quellen-Fußnote („Aus Handy-Sensoren & GPS geschätzt“).

### A5 – Live-Ski-Cockpit
- Eigener Live-Screen für Ski/Snowboard in `LiveShell` im Takt-Pult-Design:
  - Phasen-Anzeige (Abfahrt / Lift / Pause / GPS sucht),
  - großes Tempo-Display (`km/h` in Doto-Punktziffern),
  - 2×2-Kacheln (Top-Speed, Höhenmeter ↓, Abfahrten, Pisten-km bzw. Max. G / Schwünge),
  - Live-Puls & Live-Route (Abfahrten farbig, Lift gestrichelt),
  - letzte abgeschlossene Abfahrt als Kurzzeile.

### A6 – Ski-Auswertung in der Trainingsübersicht
- **Übersicht:** Hero-Karte (Höhenmeter abwärts), 4 Highlight-Kacheln, Zeitaufteilungs-Balken (Abfahrt/Lift/Pause), farbcodierte Pistenkarte mit Abfahrts-Filter, ablesbares Höhen- & Tempo-Profil (Wischen/Tippen), Kurvendynamik-Karte mit Links/Rechts-Symmetrie-Balken (nur bei vorhandenen Sensordaten), Pulskurve & Zonen.
- **Tab „Abfahrten“:** Jede Abfahrt einzeln mit Tempo-Balken, Höhenmetern, Distanz, Gefälle, Dauer, Puls und (falls vorhanden) Schwüngen/Radius/G-Kraft; Markierung der schnellsten & längsten Abfahrt.
- **Tab „Grafiken“:** Tempo-Verlauf, Höhenprofil, Herzfrequenz (und G-Kraft falls vorhanden).

### A7 – Takt-Konventionen & Qualität
- Jede Zahl auf allen neuen Ski-Screens steckt in `StripeDodge` (Feature 02).
- Kein Text-Overflow auf 360 px Breite und 1.3× Schriftgröße.
- Keine erfundenen Werte bei fehlenden Daten (kein GPS, keine Höhe, kein Gyro, kein Band).
- Vollständig lokal gespeichert (SQLite `takt_ski_telemetry`), sauber kaskadiert bei Löschen einer Session.
