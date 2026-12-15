---
feature: 17-wiederholungen
freigegeben: 2026-12-05 (Felix)
---
# Spec: Automatische Wiederholungen im Krafttraining (Motra-Ansatz)

## Nutzer und Nutzen
Beim Krafttraining (Liegestütze zu Hause oder Sätze im Gym) sollen Wiederholungen, Satzende und Pausen automatisch über das WHOOP-Band gezählt werden — ähnlich wie bei **Motra AI Fitness Trainer** (von WHOOP für MotionTrace übernommen), aber komplett lokal auf Android, ohne Abo, ohne Cloud und ohne Apple Watch.

Ein wichtiger Alltagspunkt: Das WHOOP-Band wird nicht nur am **Handgelenk**, sondern oft auch am **Oberarm (Bizeps)** getragen. Der Trageort verändert das Bewegungssignal grundlegend (z. B. sind Liegestütze am Oberarm extrem gut messbar, während strikte Bizepscurls am Oberarm kaum ausschwenken). Takt unterstützt daher **beide Trageorte** direkt über einen Umschalter im Live-Screen und passt Signalverarbeitung, Übungsprofile und Lernmuster entsprechend an.

Bisher ist `LiveStrength` in Takt rein manuell (`lib/ui2/activity/live.dart`): Jede Übung, jede Wiederholung und jeder Satz muss von Hand eingetippt werden. Die nötige Sensor-Hardware, die 100-Hz-Protokoll-Decoder und die Trageort-Einstellung (`Wearing.wrist` / `Wearing.bicep`) sind in Takt und `openstrap_protocol` aber bereits vorhanden.

## Einordnung: Was Motra macht vs. was Takt lokal leisten kann
- **Motra (Neural Kinetic Profiling / WHOOP MotionTrace):** Nutzt 6-Achsen-IMU (3-Achsen-Beschleunigung + 3-Achsen-Gyroskop) mit dreistufiger Pipeline:
  1. **Satz-Segmentierung** (aktiv vs. Pause über Bewegungsenergie + Periodizität/Autokorrelation),
  2. **Übungserkennung** (bei Motra ein neuronales Netz auf hunderttausenden gelabelten Sätzen für 200–470+ Übungen plus Lernphase),
  3. **Wiederholungszählung & Tempo** (Hauptachse / Orientierungsänderung + adaptives Bandpass-Filter + Exzentrik/Konzentrik-Zykluserkennung).
- **Realität auf WHOOP-Band + Android in Takt:**
  - **6-Achsen 100 Hz liegt im Protokoll bereits vor:**
    - **WHOOP 5.0 (Gen5):** Live-IMU-Stream (Opcode 106, `0x2B` Record v21) wird durch `proto.parseGen5ImuBuffer` in `accelXg/Yg/Zg` (g) und `gyroXdps/Ydps/Zdps` (deg/s) bei 100 Hz dekodiert — bis zu 100 Samples pro Paket (~1 s Paket-Takt). *Hinweis:* `parseGen5ImuBuffer` verlangt `countA >= 1` und `countB >= 1`; ob Gen5 im Live-Betrieb wirklich `countB > 0` mit aktiven Gyro-Werten liefert (oder `countB == 0` bzw. Null-Werte), prüft Stufe 0 direkt auf dem echten Band.
    - **WHOOP 4.0 (Gen4):** Live-R10 (`0x2B`, `proto.decodeR10Imu`) liefert 100 Hz 6-Achsen-IMU (~1 s Takt); `0x33` (`proto.frameAccel`) liefert 100 Hz 3-Achsen-Accel (~0,1 s Takt, Roh-LSB `÷ 4096` = g).
    - Änderungen an `openstrap_protocol` oder `openstrap_analytics` sind **nicht nötig**.
  - **Kein Cloud-Korpus:** Zero-Shot-Erkennung von 400+ beliebigen Übungen beim allerersten Satz ist ohne Cloud-Trainingsdaten nicht seriös machbar.
  - **Biomechanik je nach Trageort (Handgelenk vs. Oberarm/Bizeps):**
    - **Oberarm (Bizeps):**
      - *Sehr starkes Signal:* Liegestütze, Dips, Bankdrücken, Schulterdrücken, Klimmzüge, Rudern, Seitheben, Butterfly (Oberarm schwenkt ~60–120°, deutlich weniger Handgelenks-Wackeln als am Handgelenk).
      - *Sauberes Vertikal-Signal:* Kniebeugen, Ausfallschritte, Kreuzheben (Oberarm bewegt sich direkt mit dem Rumpf).
      - *Schwaches Signal (Grenze):* Strikte Bizepscurls, Hammercurls, Trizepsdrücken am Kabel (Oberarm liegt ruhig am Körper, nur minimale Kippung/Muskelwölbung) sowie sitzende Beinmaschinen (Beinpresse, Beinstrecker).
    - **Handgelenk:**
      - *Sehr starkes Signal:* Bankdrücken, Schulterdrücken, Bizepscurls, Trizepsdrücken, Rudern, Klimmzüge, Seitheben.
      - *Mittleres/Kipp-Signal:* Liegestütze, Dips (Hand ruht am Boden/Holm → Signal kommt vor allem über ~15–30° Unterarm-Kippung).
      - *Schwaches Signal (Grenze):* Beinmaschinen mit ruhenden Händen an Griffen (Beinpresse, Beinstrecker, sitzendes Wadenheben).
    - **Ehrlichkeitsregel für beide Trageorte:** Wo der gewählte Trageort physikalisch kaum Signal sieht, warnt Takt kurz und erfindet **niemals** Zahlen.

## Zielbild in drei klaren Stufen
1. **Stufe 0 – Hardware-Verifikation & Aufzeichnung (Vorstufe, klein):**
   - Optionaler, lokal gespeicherter Roh-IMU-Mitschnitt einzelner Test-Sätze (JSONL im App-Cache, Export über Teilen-Menü) mit Trageort (`bicep` / `wrist`), Übung und echter Wiederholungszahl als Label — inklusive Roh-Header-Diagnose für `0x2B`-Pakete (`len`, `inner[1]`, `countA`, `countB`), auch wenn `parseGen5ImuBuffer` `null` liefert.
   - Prüft auf dem echten Band in 2 Minuten drei offene Hardware-Fakten vor dem Feintuning:
     - (a) Liefert Gen5 im Live-Opcode-106 `countB > 0` mit echten Gyro-Werten, `countB > 0` mit Nullen/Konstanten, oder `countB == 0` (reines Accel)?
     - (b) Wie stabil ist die effektive Hz-Rate bei aktivem Bildschirm und bei gesperrtem Bildschirm in der Hosentasche?
     - (c) Wie sehen reale Signale am **Oberarm (Bizeps)** bei Liegestützen, Zug-/Druckübungen und ggf. isolierten Armübungen aus?
2. **Stufe 1 – Live-Wiederholungszähler für die gewählte Übung mit Trageort-Umschalter (Kern-MVP):**
   - Läuft direkt im bestehenden Krafttraining-Screen (`LiveStrength`, `Track.sets`: `weight_training`, `powerlifting`, `bodyweight`, `calisthenics`, `functional`).
   - Direkt in der Live-Zähler-Karte sitzt ein kompakter 1-Tipp-Umschalter **Handgelenk | Oberarm** (vorbelegt aus Takts Geräte-Trageort `device.wearing`, jederzeit im Training umschaltbar).
   - Nutzer wählt wie gewohnt die Übung über den bestehenden Übungs-Picker (solange noch keine Übung gewählt ist, bleibt der bekannte „Übung wählen“-Zustand bestehen) und hat den Live-Zähler aktiv (Standard: **Ein**, wenn Band verbunden).
   - Takt erkennt **Satzstart** (mit Rückrechnung der ersten 1–2 Wiederholungen aus dem Ringpuffer), zählt **Wiederholungen live**, erkennt **Satzende** nach ruhiger Pause, übernimmt die gezählten Wiederholungen direkt ins Satz-Eingabefeld (solange der Nutzer die Zahl nicht manuell geändert hat) und bietet 1-Tipp-Speichern sowie jederzeitige `±1`-Korrektur.
   - Optional (per Schalter, Standard **Aus**): **Auto-Log nach Satzende** (5 s Countdown mit Abbrechen/Korrigieren) und automatischer Start des bestehenden Pausen-Timers.
3. **Stufe 2 – Lokaler Lernmodus: Eigene Übungen automatisch erkennen (Motra-Lernphase, 100 % lokal):**
   - Jeder bestätigte Satz mit gutem Signal legt optional einen kompakten, rein lokalen Bewegungs-Fingerabdruck in SQLite ab (normierter Referenz-Zyklus + Achsen-/Spektral-Merkmale + **Trageort**, < 2 KB pro Satz).
   - Matching vergleicht strikt nur Muster vom **selben Trageort** (`bicep` mit `bicep`, `wrist` mit `wrist`). Ab 3 bestätigten Sätzen pro Übung (und mind. 2 gelernten Übungen am aktiven Trageort) schlägt Takt beim Satzstart die wahrscheinlichste **eigene** Übung vor — 1-Tipp-Übernahme oder Korrektur, Null Cloud, Null Fremdbibliotheken.

*(Optional später / Stufe 3, explizit nicht im ersten Build: Tempo/TUT-Anzeige exzentrisch vs. konzentrisch, Auswertung im Claude-Bericht und Übungsvorlagen/Trainingspläne.)*

## Regeln und Verhalten

### Sensor- und Stream-Regeln
- **R1 – Eigener Live-Stream-Besitzer (Vorder- und Hintergrund während aktivem Krafttraining):** Der 100-Hz-IMU-Stream wird nur eingeschaltet, wenn ein Krafttraining (`Track.sets`) läuft UND der Live-Zähler aktiv ist (neuer Owner `strengthRepTracking` in `LiveStreamOwners` / `LiveStreamController`, streng an `activeWorkout != null` gebunden). Auf Android hält `EdgeTrackingService` die Verbindung auch bei gesperrtem Bildschirm (Hosentasche) offen; beim Beenden, Abbrechen oder Deaktivieren schaltet der Reconciler den Stream sofort wieder aus.
- **R2 – Kein Einfluss auf Schritte:** Während eines Krafttrainings darf der aktive 100-Hz-IMU-Stream **niemals** Schritte im Live-Pedometer oder in `live_coverage` verbuchen (bestehendes `isGaitStepType`-Gate bleibt strikt erhalten und wird per Test abgesichert).
- **R3 – 6-Achsen mit automatischem 3-Achsen-Fallback & Gen4-Deduplizierung:**
  - Liefert das Band valide Gyroskop-Daten (Varianz über Rauschboden), kombiniert der Zähler 3-Achsen-Linearbeschleunigung, Gravitations-Kippwinkel und 3-Achsen-Gyroskop.
  - Sind Gyro-Daten abwesend oder konstant Null (z. B. Gen4 `0x33` oder falls Gen5-Gyro nicht aktiv ist), degradiert der Zähler nahtlos auf 3-Achsen-Accel + Gravitations-Kippwinkel. Falls Gen5 im Live-Betrieb `countB == 0` senden sollte, liest `lib/takt/reps/imu_sample.dart` den `countA`-Accel-Block direkt aus dem v21-Frame (ohne `openstrap_protocol` zu ändern).
  - Auf Gen4 (wo `imuOn` sowohl R10 `0x2B` als auch `0x33` aktiviert) wird strikt dedupliziert: sobald R10 (`0x2B`, 6-Achsen) ankommt, wird `0x33` im Rep-Pfad ignoriert, um doppelte 200-Hz-Einspeisung auszuschließen; `0x33` dient nur als Rückfall ohne R10.
- **R4 – Ehrliche Verbindungs- und Ratenprüfung:**
  - Bluetooth aus (`engine.bluetoothBlocker` / Bluetooth-Adapterstatus), Band nicht verbunden, `standardHrFallback` aktiv oder gemessene IMU-Rate < 25 Hz: Der Zähler zeigt klar den jeweiligen Grund an („Bluetooth ist aus“ / „Band nicht verbunden“ / „Funkverbindung schwach — nur Puls aktiv“ / „Signal zu langsam“), pausiert das Zählen und zählt **nicht** fehlerhaft weiter.
  - Nie erfundene Zahlen: Ist das Bewegungssignal am gewählten Trageort während eines Satzes zu schwach, bleibt der Zähler bei einem Strich / „Keine Bewegung erkannt — manuell eintragen“ statt Zufallszahlen zu produzieren.
- **R5 – Paket-Takt ehrlich handhaben:** Da Gen5 v21 und Gen4 R10 Blöcke von ~1 s (~100 Samples) senden, verarbeitet die Pipeline ganze Blöcke inkrementell sample-genau; die Anzeige aktualisiert sich mit jedem ankommenden Block (~1 Hz auf Gen5, ~10 Hz auf Gen4 `0x33`).

### Trageort-, Zähl- und Segmentierungsregeln (Stufe 1)
- **R6 – Orientierungsunabhängig:** Der Zähler funktioniert links wie rechts, am Handgelenk wie am Oberarm und bei leicht verdrehtem Band ohne feste Achsen-Annahme (dynamische Hauptachse / 3D-PCA + Gravitations-Kippwinkel).
- **R7 – Trageort-Umschalter (`Handgelenk` | `Oberarm`) & 2D-Bewegungsprofil:**
  - In `TaktRepLiveCard` gibt es einen direkten 1-Tipp-Umschalter zwischen **Handgelenk** (`wrist`) und **Oberarm** (`bicep`).
  - **Vorbelegung:** Beim Start eines Trainings übernimmt der Zähler den eingestellten Geräte-Trageort aus `LocalDb.deviceWearingRaw()` (`Wearing.bicep` → Oberarm, sonst Handgelenk), sofern der Nutzer keinen abweichenden Rep-Counter-Standard gewählt hat. Das Umschalten im Workout ändert **nicht** stillschweigend `device.wearing` / `wearing_set_ts` (schützt die tägliche Schritt-Kalibrierung), sondern steuert gezielt die Rep-Auswertung (und leert beim Umschalten sauber den laufenden Ringpuffer).
  - **Einfluss auf die Berechnung (2D-Matrix `Übung × Trageort`):** Jede Kombination aus `exercise_key` und Trageort (`wrist` / `bicep`) ergibt eines von vier Profilen mit eigenen Schwellenwerten und Kanalgewichten:
    - `strongMove` — großes Schwenk-/Bewegungssignal (am **Oberarm**: u. a. Liegestütze, Dips, Bankdrücken, Schulterdrücken, Klimmzüge, Rudern, Seitheben; am **Handgelenk**: u. a. Bankdrücken, Curls, Trizeps, Schulterdrücken, Rudern, Klimmzüge). Am Oberarm stärkerer Fokus auf glatte Oberarm-Neigung/Gyro mit leicht ruhigeren Linear-Accel-Grenzen.
    - `tiltOnly` — ein Segment bleibt fixiert, das andere kippt nur moderat (am **Handgelenk**: Liegestütze, Dips; Kippwinkel-Kanal dominant, niedrigere Linear-Schwelle).
    - `bodyVertical` — Kniebeugen, Ausfallschritte, Kreuzheben (vertikale Rumpf-Beschleunigung dominant; am **Oberarm** besonders ruhig und sauber gegen Hand-Wackeln).
    - `lowSignal` — gewählter Trageort bewegt sich bei sauberer Ausführung kaum (am **Oberarm**: strikte Bizepscurls, Hammercurls, Trizepsdrücken am Kabel, sitzende Beinmaschinen; am **Handgelenk**: Beinpresse, Beinstrecker, Beinbeuger, sitzendes Wadenheben). Zeigt vorab einen kurzen, trageort-spezifischen Hinweis (z. B. am Oberarm bei Curls: „Am Oberarm kaum Bewegung bei Curls — manuell zählen oder Band ans Handgelenk“), zählt aber trotzdem mit, falls der Nutzer es wünscht, ohne Zahlen zu erfinden.
- **R8 – Fehlalarm-Schutz & Rückrechnung:**
  - Ein Satz startet erst, wenn mindestens **2 aufeinanderfolgende periodische Zyklen** innerhalb plausibler Grenzen erkannt werden (Zyklusdauer 0,7 s bis 7,0 s, Mindest-Amplitude profil- und trageortabhängig).
  - Ein 10-Sekunden-Ringpuffer rechnet dabei die auslösenden ersten 1–2 Wiederholungen sauber mit, sodass der Satz nicht erst bei Rep 3 zu zählen beginnt.
  - Unrhythmische Einzelbewegungen (Hantel aufnehmen, Scheiben wechseln, Trinken, Arm heben) und Geh-Rhythmus lösen keinen Satz aus.
  - Während eines laufenden Pausen-Timers (`restLeft > 0`) oder einer pausierten Trainingssitzung (`LiveShell` Pause) zählt der Zähler nicht mit.
- **R9 – Satzende & Pausen-Übergang:**
  - Bleibt das Signal nach aktivem Satz für **3,5 s** (konfigurierbar 3–5 s) ruhig/unperiodisch, gilt der Satz als beendet.
  - Die erkannte Wiederholungszahl (≥ 1) wird direkt in den bestehenden `REPS`-Stepper übernommen — außer der Nutzer hat den Stepper seit dem letzten Satz/Übungswechsel bereits manuell verändert.
  - Standardmodus: **Bestätigen per Tipp auf „Satz speichern“** (mit `±1`-Korrektur direkt daneben). Optionaler Schalter „Automatisch speichern“ (Standard: **Aus**): 5-Sekunden-Countdown mit sichtbarem Abbrechen/Korrigieren, danach Speichern in `strength_set` + Start des bestehenden Pausen-Timers.
- **R10 – Keine Daten verloren & manueller Weg immer offen:**
  - Der bestehende manuelle Weg (`±1`-Stepper, Gewicht, RPE, Bodyweight-Toggle) funktioniert jederzeit unverändert — auch während oder ganz ohne Live-Zähler.
  - Minimieren und Wiederöffnen von `LiveStrength` (über die Live-Leiste / `LiveDraft`) verliert weder Zählerstand noch gewählten Trageort und hinterlässt keinen offenen IMU-Stream nach Trainingsende.

### UI-, Design- und Datenschutzregeln
- **R11 – Takt-Design & Displaystreifen:**
  - Neuer Code liegt unter `lib/takt/reps/`; Eingriffe in Upstream-Dateien (`live.dart`, `app_state.dart`, `ble_state.dart`, `live_stream_controller.dart`, `workout_screen.dart`, `db.dart`) bleiben punktuell und mit `TAKT (Feature 17)` markiert.
  - `LiveStrength` selbst bleibt im Upstream-Rahmen (keine `TaktLook`-Umstellung des gesamten Upstream-Live-Screens in diesem Feature); die neue Live-Zähler-Karte (`TaktRepLiveCard`) nutzt sauber `theme.dart` / `Pult`-Tokens (keine rohen Farben/Größen, konform zu `test/ui2_tokens_test.dart`).
  - **Jede angezeigte Zahl innerhalb von `TaktRepLiveCard`** (Live-Rep-Zahl, Satz-Status, Hz-Diagnose, Countdown) steht in einem `StripeDodge` (wie Feature 02 / B5).
- **R12 – Schonendes Feedback:**
  - Kein BLE-Band-Buzz pro einzelner Wiederholung (schützt Bandbreite und Akku).
  - Standardmäßig nur lokale Handy-Haptik (`HapticFeedback`) bei erkanntem Satzende (genauso wie der bestehende Pausen-Timer in `LiveStrength`). Band-Buzz bei Satzende nur optional per Schalter (Standard: **Aus**).
- **R13 – 100 % lokal & privatsphärefreundlich:**
  - Alle Berechnungen, Fingerabdrücke (Stufe 2) und optionale Diagnose-Mitschnitte (Stufe 0) bleiben lokal auf dem Gerät. Nichts wird hochgeladen.
  - Diagnose-Mitschnitte (Stufe 0) sind standardmäßig **aus**, werden nur explizit vom Nutzer gestartet und lassen sich jederzeit mit einem Tipp löschen.

### Lokale Übungserkennung (Stufe 2)
- **R14 – Lernen aus bestätigten Sätzen (nach Trageort getrennt):**
  - Beim Speichern eines gezählten Satzes (mind. 4 Reps, stabiles Signal) extrahiert Takt optional einen normierten Bewegungs-Fingerabdruck samt `wear_location` (`wrist` / `bicep`) in SQLite-Tabelle `takt_rep_template` (nur kompakte Summary + gemittelter 32-Punkt-Zyklus).
  - Maximal die letzten 10 Fingerabdrücke pro Kombination `(exercise_key, wear_location)` (rollierendes Fenster).
- **R15 – Ehrliche Vorschläge mit Konfidenz-Schwelle:**
  - Erst ab ≥ 2 gelernten Übungen (je mind. 3 Sätze **am selben Trageort**) schlägt Takt bei aktivem Satzstart die Top-Übung vor, und nur wenn der Abstand zum zweitbesten Treffer klar genug ist (Konfidenz-Gate).
  - Sonst bleibt es still bei der gewählten Übung — kein Raten.

## Akzeptanzkriterien

### Stufe 0 (Diagnose & Realdaten-Check)
- **W0** – Ein optionaler Diagnose-Schalter zeichnet einen einzelnen Test-Satz (6-Achsen-IMU + Roh-Header-Diagnose `len`/`inner[1]`/`countA`/`countB` + aktiver Trageort `bicep`/`wrist` + Zeitstempel + manuelles Label „Übung + echte Reps“) lokal auf und exportiert ihn über das Teilen-Menü; ohne aktiven Schalter wird nichts aufgezeichnet.

### Stufe 1 (Live-Rep-Counter MVP inkl. Oberarm/Handgelenk)
- **W1** – Start eines Krafttrainings (`weight_training`, `powerlifting`, `bodyweight`, `calisthenics`, `functional`) mit aktivem Rep-Zähler aktiviert den 100-Hz-IMU-Stream über `LiveStreamOwners.strengthRepTracking` (auch bei gesperrtem Bildschirm während des aktiven Trainings); Stopp, Abbruch oder Deaktivierung schaltet ihn sauber ab.
- **W2** – Während eines Krafttrainings mit aktivem 100-Hz-IMU-Stream zählt der Live-Pedometer exakt 0 Schritte und legt keine `live_coverage`-Geh-Zeilen an; auf Gen4 werden R10 (`0x2B`) und `0x33` im Rep-Pfad sauber dedupliziert (keine 200-Hz-Doppelzählung).
- **W3** – Synthetischer Standard-Satz (10 zyklische Wiederholungen bei 2,0 s/Rep, beliebige 3D-Rotation des Bands) → Zähler meldet exakt 10 Reps (±0), inkl. Rückrechnung der ersten 2 Reps.
- **W4** – **Liegestütze an beiden Trageorten:**
  - Am **Oberarm (`bicep`, Profil `strongMove`)**: 12 Liegestütze mit 75° Oberarm-Schwenk + vertikaler Bewegung → 12 Reps (±0), mit 6-Achsen und 3-Achsen-Fallback.
  - Am **Handgelenk (`wrist`, Profil `tiltOnly`)**: 12 Liegestütze mit kleiner Linearbeschleunigung (0,15 g) und 20° Unterarm-Kippung → 12 Reps (±1), mit 6-Achsen und 3-Achsen-Fallback.
- **W5** – Langsame/kontrollierte Reps (4,5 s/Rep) und schnelle Reps (1,0 s/Rep) werden korrekt gezählt; sehr kurzes Zittern/Absetzen (< 0,5 s) wird ignoriert.
- **W6** – Störbewegungen (30 s Ruhe, einzelnes Anheben einer Hantel, Gehen mit ~110 Schritten/Min) sowie Bewegung während laufendem Pausen-Timer oder pausierter Session erzeugen 0 gezählte Sätze und 0 Reps.
- **W7** – Nach 3,5 s Ruhe am Satzende wechselt der Status auf „Satz erkannt“, übernimmt die gezählten Reps in den `REPS`-Stepper (ohne eine vorherige manuelle `±1`-Eingabe zu überschreiben) und lässt `±1`-Korrektur sowie direktes Speichern in `strength_set` zu; Minimieren/Wiederöffnen von `LiveStrength` behält Zählerstand und Trageort.
- **W8** – Bei aktiviertem Auto-Log startet nach Satzende ein abbrechbarer 5-s-Countdown, speichert danach den Satz und startet den bestehenden Pausen-Timer.
- **W9** – Bei ausgeschaltetem Bluetooth, ohne verbundenes Band, bei `standardHrFallback` oder bei gemessener IMU-Rate < 25 Hz zeigt die Karte klar den jeweiligen Grund an, zählt keine Fake-Reps und blockiert manuelles Loggen nicht.
- **W10** – **Trageort-Umschalter & trageortabhängige Profile:**
  - Beim Start ist der Trageort aus `LocalDb.deviceWearingRaw()` vorbelegt (`Wearing.bicep` → Oberarm, sonst Handgelenk).
  - Ein Tipp auf den Umschalter **Handgelenk | Oberarm** wechselt das Profil sofort, leert den laufenden Puffer, verändert `device.wearing` nicht ungewollt, und passt die Hinweise an (z. B. Liegestütze: `strongMove` am Oberarm vs. `tiltOnly` am Handgelenk; Bizepscurls: `strongMove` am Handgelenk vs. `lowSignal`-Hinweis am Oberarm; Beinpresse: `lowSignal` an beiden). Schwaches Signal erzeugt nie Zufallszahlen.
- **W11** – Alle Zahlen innerhalb von `TaktRepLiveCard` liegen in `StripeDodge` (geprüft am `TaktRepLiveCard`-Teilbaum wie `stripe_today_test.dart`), Layout (inkl. Trageort-Umschalter) passt bei 320 px Breite und Schriftfaktor 2,0, Deutsch & Englisch, und `test/ui2_tokens_test.dart` bleibt grün.
- **W12** – **Praxis-Check auf dem Pixel 8 + WHOOP-Band am Oberarm (Bizeps):** 3 echte Sätze Liegestütze und 3 echte Sätze einer Oberkörper-Gym-Übung (z. B. Bankdrücken, Schulterdrücken oder Rudern) erreichen im Schnitt ≤ ±1 Rep Abweichung pro Satz.

### Stufe 2 (Lokale Übungserkennung)
- **W13** – Bestätigte Sätze (≥ 4 Reps) legen lokale Fingerabdrücke inkl. `wear_location` in `takt_rep_template` ab (max. 10 pro `(exercise_key, wear_location)`, inkl. `LocalDb.wipeAll()`-Kompatibilität) und können gelöscht werden.
- **W14** – Auf getrennten synthetischen/echten Test-Sätzen für mindestens 3 unterschiedliche Übungen am selben Trageort erkennt der lokale Klassifikator nach 3 gelernten Sätzen pro Übung die richtige Übung mit klarer Konfidenz, vermischt `bicep`- und `wrist`-Muster nicht und schlägt bei einer unbekannten Übung nichts Falsches vor.

## Nicht im Umfang (bewusst ausgegrenzt)
- Keine globale 400-Übungen-Zero-Shot-KI aus der Cloud und keine TFLite-/Cloud-Abhängigkeit.
- Kein Reverse Engineering oder Kopieren proprietärer Motra-/WHOOP-Binärdateien oder Modellgewichte.
- Keine Änderungen an `openstrap_protocol` oder `openstrap_analytics`.
- Keine `TaktLook`-Neugestaltung des gesamten Upstream-`LiveStrength`-Screens.
- Keine automatische Gewichtserkennung (kg bleibt manuell im Stepper / aus dem letzten Satz vorbelegt).
- Keine Trainingsplan-Verwaltung oder automatische Muskel-Strain-Umrechnung in Stufe 1 (später optional als Stufe 3).
- Keine Smartphone-Kamera-Pose-Erkennung (wird bewusst übers Band gelöst, damit kein Stativ/Filmen im Gym nötig ist).
