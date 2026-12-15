# Plan: Automatische Wiederholungen im Krafttraining (Feature 17)

Anforderungs-IDs aus `spec.md` (W0–W14, R1–R15).
Blueprint-Hinweis (`CLAUDE.md`): Nach Freigabe von `spec.md` durch Felix kann bei Bedarf eine kompakte `architektur.md` abgespalten oder dieser Plan direkt als Bauvorlage genutzt werden. Alle Tests tragen die Anforderungs-ID im Namen (`W1: …`), Commits folgen `17-<Aufgabe>: <was>`.

Alle neuen Module leben unter `lib/takt/reps/`. Upstream-Dateien werden nur minimal und mit `// TAKT (Feature 17)`-Markern berührt. Keine Änderungen an `openstrap_protocol` oder `openstrap_analytics`, keine neuen Pub-Dependencies (reines Dart; `share_plus` ist bereits in `pubspec.yaml` enthalten).

---

## Architektur-Überblick (Datenfluss & Besitzverhältnisse)

```text
WHOOP Band (100 Hz BLE — Handgelenk ODER Oberarm/Bizeps)
  ├── Gen5: 0x2B (v21 Gen5ImuBuffer)
  │     → proto.parseGen5ImuBuffer(proto.hexToBytes(hex)) (6-Achsen: g + dps)
  │     → Fallback falls countB == 0: direkter countA-Slice (g) in imu_sample.dart
  └── Gen4: 0x2B (R10) → proto.decodeR10Imu(hex) (6-Achsen: g + dps; bevorzugt)
            0x33       → proto.frameAccel(hex) (3-Achsen Roh-LSB ÷ 4096 → g; nur ohne R10)
          │
          ▼  (AppState._onLiveFrame — parallel vor Pedometer, Gait-Gate bleibt strikt)
  TaktImu6Frame (normierte g + optional dps + gemessene Hz-Rate + hasLiveGyro)
          │
          ▼  (TaktRepController — BESITZT AppState, gekoppelt an startWorkout/stopWorkout/deleteWorkout)
  ┌─────────────────────────────────────────────────────────────────────┐
  │ 0. Trageort & 2D-Profil (exercise_motion_profile.dart)              │
  │    • RepWearLocation { wrist, bicep } — vorbelegt aus device.wearing│
  │    • (exercise_key, wearLocation) → strongMove / tiltOnly /         │
  │      bodyVertical / lowSignal (eigene Gewichte & Schwellenwerte)    │
  │ 1. Vorverarbeitung (rep_signal.dart)                                │
  │    • Gravity-Trennung (Low-Pass EMA ~0.35 Hz → gVec, dynAccel)      │
  │    • Kippwinkel-Kanal (Neigung von gVec + integrierte Gyro-Rotation)│
  │    • Bandpass-Glättung (0.15–3.0 Hz, entfernt Zittern & Drift)      │
  │ 2. Hauptachsen-Projektion & Profil-Fusion (rep_signal.dart)         │
  │    • Gleitende 3D-PCA (Power-Iteration über 4-s-Fenster, 3×3 Cov.)  │
  │    • Gewichtung je Profil & Trageort (z. B. Bizeps: glatter Schwenk │
  │      bei Liegestützen/Drücken/Rudern; Vertikal-Kanal bei Squats)    │
  │ 3. Segmentierung & Rep-Zähler (rep_counter.dart)                    │
  │    • 10-s-Ringpuffer für Rückrechnung von Rep 1–2                   │
  │    • Autokorrelation (0.7–7.0 s) + Energie-Gate → Set-Start         │
  │    • Adaptiver Peak-Valley-Zyklusdetektor mit Hysterese & Refraktär │
  │    • 3.5-s-Ruhe-Timeout → Set-Ende + Übergabe an LiveStrength       │
  │ 4. Stufe 2: Lokaler Fingerabdruck (rep_matcher.dart)                │
  │    • 32-Punkt normierter Zyklus + 8 Features + wear_location        │
  │    • DTW + k-NN in SQLite (filtert strikt auf selben Trageort)      │
  └─────────────────────────────────────────────────────────────────────┘
          │  (schmale Bridge-Schnittstelle über ActivityHost — kein AppState-Import in live.dart)
          ▼
  LiveStrength (lib/ui2/activity/live.dart + lib/takt/reps/rep_live_card.dart)
    • TaktRepLiveCard hört per eigenem ListenableBuilder (trotz bodyFollowsClock: false)
    • Kompakter 1-Tipp-Umschalter: Handgelenk | Oberarm (leert Puffer, lädt neues Profil)
    • Pre-Fill in REPS-Stepper nur wenn nicht manuell editiert, ±1 jederzeit möglich
    • Überlebt Minimieren/Wiederöffnen über _LiveSessionBar._resume() & LiveDraft
```

---

## Dateistruktur (neu vs. punktuelle Hooks)

### Neue Dateien unter `lib/takt/reps/`
1. `lib/takt/reps/imu_sample.dart` — `TaktImu6Frame`, `RawImuHeaderDiag` (`len`, `pkt`, `inner[1]`, `countA`, `countB`), Decoder-Adapter (`decodeTaktImu6Frame(int pt, String hex)`) über `openstrap_protocol`:
   - Gen5 `0x2B`: `proto.parseGen5ImuBuffer(proto.hexToBytes(hex))` (liefert direkt `g` + `dps`), plus Fallback für den Fall `countB == 0` (liest nur `countA`-Accel-Block in `g`, ohne `openstrap_protocol` anzufassen),
   - Gen4 `0x2B` R10: `proto.decodeR10Imu(hex)` (liefert direkt `g` + `dps`), bevorzugt gegenüber `0x33`,
   - Gen4 `0x33`: `proto.frameAccel(hex)` (nur wenn kein R10 fließt; rechnet `xs/ys/zs` per `÷ 4096.0` in `g` um),
   - automatische Gyro-Aktivitätsprüfung (`hasLiveGyro`: Varianz > Rauschboden) und echte Hz-Ratenmessung.
2. `lib/takt/reps/exercise_motion_profile.dart` — `RepWearLocation` (`wrist`, `bicep`) + 2D-Zuordnung `(exercise_key, RepWearLocation)` → `MotionProfile` (`strongMove`, `tiltOnly`, `bodyVertical`, `lowSignal`) samt Schwellenwerten (Amplitude, Zyklusdauer, Kanalgewichte für Linear-Accel, Gravitations-Kippwinkel, Vertikal-Komponente, Gyro):
   - **Oberarm (`bicep`):** Liegestütze/Dips/Bankdrücken/Schulterdrücken/Klimmzüge/Rudern/Seitheben → `strongMove` (starker Oberarm-Schwenk, ruhigere Linear-Peaks als am Handgelenk); Kniebeugen/Ausfallschritte/Kreuzheben → `bodyVertical`; isolierte Unterarm-/Oberarm-fixierte Übungen (Bizepscurls, Hammercurls, Trizepsdrücken am Kabel) & Beinmaschinen → `lowSignal` (mit trageort-spezifischem Hinweis).
   - **Handgelenk (`wrist`):** Bankdrücken/Curls/Trizeps/Schulterdrücken/Rudern/Klimmzüge → `strongMove`; Liegestütze/Dips → `tiltOnly`; Kniebeugen/Ausfallschritte/Kreuzheben → `bodyVertical`; Beinmaschinen → `lowSignal`.
3. `lib/takt/reps/rep_signal.dart` — Reine Signalverarbeitung (ohne Flutter/BLE/DB): Gravity-EMA, Linear-Accel, Vertikal-Projektion (entlang `gVec` für `bodyVertical`), Kippwinkel-Delta, Bandpass-Filter (0,15–3,0 Hz), 3×3-Kovarianz-PCA (Power-Iteration, 100 % pure Dart). Nutzt Kanalgewichte aus `MotionProfile`.
4. `lib/takt/reps/rep_counter.dart` — Reine Zustandsmaschine (`idle` → `warming` → `counting` → `setReady` / `noSignal` / `lowRate`), 10-s-Ringpuffer mit Rückrechnung der ersten Zyklen, Autokorrelations-Gate, Geh-Abweisung, adaptiver Peak-Valley-Detektor, Ruhe-Timeout, sauberer `reset()` bei Profil- oder Trageort-Wechsel.
5. `lib/takt/reps/rep_recorder.dart` — (Stufe 0) Optionaler, standardmäßig deaktivierter Roh-IMU-Mitschnitt einzelner Test-Sätze inkl. `RawImuHeaderDiag` (auch bei `parseGen5ImuBuffer == null`) und `wear_location` (`bicep`/`wrist`) als JSONL im App-Cache + Export analog `lib/takt/claude/claude_share.dart` (`Share.shareXFiles([XFile.fromData(...)], sharePositionOrigin: origin)` mit injizierbarer Share-Funktion für Unit-Tests) + 1-Tipp-Löschen.
6. `lib/takt/reps/rep_controller.dart` — `TaktRepController extends ChangeNotifier` (besitzt `AppState`, an `startWorkout` / `stopWorkout` / `deleteWorkout` gebunden, überlebt Route-Minimieren und `_LiveSessionBar._resume()`).
   - Initialisiert `wearLocation` aus `LocalDb.deviceWearingRaw()` (`Wearing.bicep` → `bicep`, sonst `wrist`), oder aus dem zuletzt vom Nutzer gewählten Rep-Counter-Trageort in `Prefs` (`lib/state/prefs.dart`). Umschalten im Workout (`setWearLocation`) aktualisiert sofort Profil + `RepCounter.reset()`, ohne `device.wearing` / `wearing_set_ts` (Schritt-Kalibrierung) ungewollt anzufassen.
   - Liest `isConnected`, `engine.bluetoothBlocker` (plus Bluetooth-Adapterstatus analog `band_status_banner.dart`) und `device.standardHrFallback` direkt aus `AppState` und publiziert einen eindeutigen ehrlichen Status (`ready`, `counting`, `setReady`, `paused`, `resting`, `disconnected`, `bluetoothOff`, `radioFallback`, `lowRate`, `noSignal`).
   - Nutzt synchrones `Prefs` (`lib/state/prefs.dart`, wie `LiveDraft` und `week_prompt.dart`) für Einstellungen (Ein/Aus, Auto-Log-Toggle, optional Band-Buzz, Trageort-Präferenz).
   - Verwaltet 5-s-Auto-Log-Countdown (`Timer` lebt hier in `lib/takt/reps/`, NICHT in `lib/ui2/` → `test/ui2_tokens_test.dart` bleibt sauber!), lokale Handy-Haptik bei Satzende (`R12`), und Pausen-/Rest-Zustände (`setPaused`, `setResting`, `setExerciseKey`).
7. `lib/takt/reps/rep_bridge.dart` — Schmale Schnittstelle (`LiveRepBridge` + `LiveRepSnapshot` inkl. `wearLocation`, `motionProfile`, `setWearLocation`), die `ActivityHost` an `LiveStrength` weiterreicht, damit `lib/ui2/activity/live.dart` weiterhin frei von `AppState`-/`LocalDb`-Imports bleibt.
8. `lib/takt/reps/rep_live_card.dart` — Kompakter Takt-Pult-Baustein für `LiveStrength` (eigener `ListenableBuilder` trotz `bodyFollowsClock: false`):
   - Status-Badge, große Doto-Rep-Zahl im `StripeDodge`,
   - **1-Tipp-Trageort-Umschalter `Handgelenk | Oberarm`** (kompakter Segmented-Chip, klar sichtbar ohne Überladen),
   - Ein/Aus-Schalter, Auto-Log-Countdown-Leiste,
   - ehrliche, trageort-spezifische Hinweise bei fehlendem Signal oder `lowSignal` (z. B. Oberarm + Bizepscurl).
9. `lib/takt/reps/rep_template.dart` & `lib/takt/reps/rep_matcher.dart` — (Stufe 2) Fingerabdruck-Extraktion (gemittelter 32-Punkt-Zyklus + 8 Achsen-/Energie-Features + `wearLocation`), SQLite-Persistenz (`takt_rep_template`), lokales DTW-/k-NN-Matching strikt gefiltert auf den aktiven `wearLocation` mit Konfidenz-Gate.

### Punktuelle Upstream-Hooks (alle mit `// TAKT (Feature 17)` markiert)
*Wichtige Guardrail:* Alle Änderungen in `lib/ui2/` müssen `test/ui2_tokens_test.dart` erfüllen (keine rohen `Duration(...)`, `Color(0x...)`, `fontSize:`, `GestureDetector`/`InkWell`, keine unregistrierten Public-Widget-Klassen).

1. `lib/ble/ble_state.dart` — Neues Feld `final bool strengthRepTracking` in `LiveStreamOwners` (Standard `false`); in `desiredLiveStreams`: `wantImu` schließt `o.strengthRepTracking` ein (weiterhin durch `!standardHrFallback` begrenzt). Bestehenden Test `test/app_state_live_bookkeeping_test.dart` (`expectSame`) mitpflegen.
2. `lib/state/live_stream_controller.dart` — Neues Flag `_strengthRepTracking` + Setter `setStrengthRepTracking(bool active)` → setzt `strengthRepTracking: workoutType != null && _strengthRepTracking` (bewusst **ohne** `!_background()`, damit gesperrter Bildschirm in der Hosentasche via `EdgeTrackingService` funktioniert, aber strikt an `workoutType != null` gekoppelt, damit beim Stopp niemals ein Stream hängen bleibt) und ruft `nudge()`.
3. `lib/state/app_state.dart` — Besitzt `TaktRepController` (Initialisierung inkl. `LocalDb.deviceWearingRaw()` beim Start eines Krafttrainings, Reset/Stopp in `stopWorkout` / `deleteWorkout`). In `_onLiveFrame(int pt, String hex, int? recTs)`: Wenn `_repController.isListening`, Roh-Frame `(pt, hex, nowMs)` parallel an `_repController.onRawFrame(...)` weiterleiten — **ohne** den bestehenden Pedometer-Pfad oder dessen `isGaitStepType`-Gate zu verändern.
4. `lib/ui2/screens/workout_screen.dart` — `activityHost(app, ...)` übergibt `app.liveRepBridge` an `ActivityHost` (deckt damit automatisch `WorkoutScreen`, `taktWorkoutPicker` von Heute UND `_LiveSessionBar._resume()` in `lib/app.dart` ab).
5. `lib/ui2/activity/live.dart` — Minimale Hooks:
   - `ActivityHost` erhält optionales `final LiveRepBridge? reps;` (Standard `null`).
   - `LiveShell` erhält optionales `final ValueChanged<bool>? onPauseChanged;` → ruft bei Pause/Resume den Callback (synchronisiert `TaktRepController.setPaused`).
   - `LiveStrength`:
     - Bei `plan.isEmpty`: bestehender „Übung wählen“-Zustand unverändert (Zähler wartet passiv, kein störender Block).
     - Bei gewählter Übung und `restLeft.value == 0`: `TaktRepLiveCard` über dem `REPS`-Stepper (mit eigenem `ListenableBuilder`, weil `bodyFollowsClock: false`).
     - Bei `restLeft.value > 0`: `restLeft.addListener` meldet `setResting(restLeft.value > 0)` an die Bridge (Zähler pausiert in der Satzpause, kein Fehlalarm beim Trinken/Umstecken).
     - Neues lokales Flag `_repsManuallyEdited` (auf `true` bei manuellem `±1`-Tipp; zurückgesetzt bei `logSet()`, `goExercise()`, `addExercise()`, `changeExercise()`): bei `setReady` wird `repCount` nur übernommen, wenn `!_repsManuallyEdited`.
6. `lib/data/db.dart` — (Erst in Stufe 2, `schemaVersion` 58 → 59): Tabelle `takt_rep_template` (`id`, `exercise_key`, `wear_location`, `profile`, `has_gyro`, `cycle_json`, `features_json`, `reps`, `created_at`) mit Index auf `(wear_location, exercise_key)` in **allen drei Stellen** anlegen: `onCreate`, `onUpgrade` (`if (oldV < 59)`), UND `_repairOpenSchema` (`AGENTS.md §3.11`), geprüft mit `test/data_ownership_test.dart`.

---

## Schrittfolge (Phasen, Test-Driven: Rot vor Grün)

### Phase 0: Realdaten-Check auf dem Pixel 8 + WHOOP-Band am Bizeps (W0)
*Ziel: Vor dem Feintuning echte 100-Hz-Signale von Felix' Band am Oberarm sehen — kein Blindflug bei Schwellenwerten, `countB` und Hosentaschen-Hz-Rate!*
- [ ] **17-0a** `imu_sample.dart`: `decodeTaktImu6Frame` (Gen5 v21 + `countB == 0`-Fallback + `RawImuHeaderDiag`, Gen4 R10 mit `0x33`-Deduplizierung, Gen4 `0x33` mit `÷ 4096.0`) + Gyro-Aktivitätsprüfung + Hz-Messung. Unit-Tests (`W0`, `W2`) mit echten Byte-Fixtures.
- [ ] **17-0b** `LiveStreamOwners.strengthRepTracking` + `LiveStreamController` + `AppState`-Hook (R1, R2) + Anpassung `test/app_state_live_bookkeeping_test.dart`. Unit-Tests (`W1`, `W2`): Stream schaltet bei Krafttraining an/aus (auch im Hintergrund bei aktivem Workout), Pedometer bleibt strikt bei 0 Schritten.
- [ ] **17-0c** `rep_recorder.dart` + kleiner Diagnose-Schalter (versteckt im Menü / Entwickler-Eintrag): 1 Test-Satz am **Oberarm** aufnehmen (z. B. 10 Liegestütze, 10 Rudern/Drücken, 10 Bizepscurls als Grenzfall, 15 s Ruhe, 15 s Gehen), JSONL inkl. `wear_location: bicep` lokal speichern & per `Share.shareXFiles` teilen (`W0`).
- **Haltepunkt nach Phase 0:** Kurze Auswertung der echten Mitschnitte von Felix' Band:
  1. Liefert Gen5 Opcode 106 `countB > 0` mit echten Gyro-Werten, Nullen oder `countB == 0`?
  2. Wie hoch ist die echte Hz-Rate bei Screen an vs. gesperrtem Screen in der Hosentasche?
  3. Wie stark und sauber sind Oberarm-Signale bei Liegestützen, Oberkörper-Übungen und Curls?
  → Daraus kalibrieren wir die echten Schwellenwerte für Phase 1!

### Phase 1: Reiner DSP- & Zähl-Kern (`lib/takt/reps/`, W3–W6, W10)
*Komplett ohne Flutter/BLE/DB testbar — schnell, deterministisch, gegen synthetische UND echte Phase-0-Mitschnitte geprüft.*
- [ ] **17-1a** `exercise_motion_profile.dart`: 2D-Mapping `(exercise_key, RepWearLocation)` → `strongMove` / `tiltOnly` / `bodyVertical` / `lowSignal` über den Katalog (`wger_exercises.g.dart` / `catalogue.dart`). Unit-Tests (`W10`) für Liegestütze, Bankdrücken, Rudern, Klimmzüge, Bizepscurls, Trizepsdrücken, Kniebeugen, Beinpresse an beiden Trageorten.
- [ ] **17-1b** `rep_signal.dart`: Gravity-Separation (EMA), Vertikal-Kanal entlang `gVec`, Kippwinkel-Kanal, Bandpass-Glättung (0,15–3,0 Hz), 3×3-PCA-Hauptachsen-Projektion, 6-Achsen-Fusion + 3-Achsen-Fallback (`R3`, `R6`, `R7`).
- [ ] **17-1c** `rep_counter.dart`:
  - 10-s-Ringpuffer + Autokorrelations-Periodizitätsprüfung (`0,7–7,0 s`),
  - Rückrechnung von Rep 1–2 beim Satzstart (`R8`),
  - Adaptiver Peak-Valley-Zyklusdetektor mit Hysterese & Refraktärzeit (`minRepMs`, `maxRepMs`),
  - Geh-Muster-Abweisung (`W6`),
  - 3,5-s-Ruhe-Timeout → `setReady` (`R9`),
  - Raten-Gate (`< 25 Hz` → `lowRate`, kein falsches Zählen, `R4`),
  - Sauberer Puffer-Reset bei Trageort- oder Profil-Wechsel (`W10`).
- [ ] **17-1d** Umfassende Testsuite `test/takt/rep_counter_test.dart` (`W3`–`W6`, `W9`):
  - `W3`: 10 Reps Standard-Übung bei 4 verschiedenen Band-Rotationen (0°, 90°, 180°, schräg) → exakt 10,
  - `W4`: 12 Liegestütze am **Oberarm (`bicep` / `strongMove`)** → 12 (±0) UND am **Handgelenk (`wrist` / `tiltOnly`)** → 12 (±1), jeweils mit 6-Achsen und 3-Achsen-Fallback,
  - `W5`: Langsame Reps (4,5 s) & schnelle Reps (1,0 s); Zittern < 0,5 s ignoriert,
  - `W6`: 30 s Ruhe, Hantel aufnehmen, Trinken, 110-SPM-Gehen → 0 Sätze / 0 Reps,
  - `W9`: Rate 15 Hz → `lowRate`,
  - Replay-Test gegen echte Phase-0-Aufnahmen (sobald vorhanden).

### Phase 2: Integration in `LiveStrength` & Takt-UI (W7–W12)
- [ ] **17-2a** `rep_bridge.dart` + `rep_controller.dart`: Bindung in `AppState`, Vorbelegung `wearLocation` aus `LocalDb.deviceWearingRaw()` (mit `Prefs`-Override, ohne `device.wearing` zu überschreiben), Synchronisation mit `isConnected` / `engine.bluetoothBlocker` (+ Adapterstatus) / `standardHrFallback`, `Prefs`-Schalter (Ein/Aus, Auto-Log, optional Band-Buzz), 5-s-Auto-Log-Countdown, Handy-Haptik bei Satzende (`R12`), sauberes Pause-/Rest-/Exercise-/WearLocation-Handling.
- [ ] **17-2b** `rep_live_card.dart`: Takt-Pult-UI für den Live-Zähler:
  - Eigener `ListenableBuilder`, Status-Pille (*Bereit*, *Zählt*, *Satz erkannt*, *Pausiert*, *Bluetooth aus*, *Kein Band*, *Funk schwach*, *Signal zu langsam*, *Manuell empfohlen*),
  - **1-Tipp-Trageort-Umschalter `Handgelenk | Oberarm`** (DE) / `Wrist | Upper arm` (EN),
  - Große Ziffer (`Doto`) im `StripeDodge` (`R11`),
  - Dezente Live-Aktivitätsanzeige,
  - Bei `setReady`: Übernahme in `REPS`-Stepper + Hinweis „Übernommen — ±1 zum Korrigieren“, bzw. abbrechbare 5-s-Auto-Log-Leiste.
- [ ] **17-2c** Punktuelle Integration in `lib/ui2/activity/live.dart` & `lib/ui2/screens/workout_screen.dart` (`TAKT (Feature 17)`):
  - `LiveStrength` bleibt bei ausgeschaltetem Zähler 100 % unverändert (`R10`).
  - `_repsManuallyEdited`-Schutz, `restLeft`-Sync, `LiveShell.onPauseChanged`-Sync, Minimieren/Wiederöffnen über `AppState`-Controller (behält auch Trageort).
- [ ] **17-2d** Widget- & Hygiene-Tests `test/takt/rep_live_ui_test.dart`:
  - `W7`–`W11`: Satz-Übernahme, Schutz bei manuellem `±1`, Minimieren/Wiederöffnen, Auto-Log-Countdown & Abbruch, Bluetooth-aus / Offline / `standardHrFallback` / `lowRate`, Trageort-Vorbelegung aus `Wearing.bicep` + 1-Tipp-Umschalten + trageort-spezifische `lowSignal`-Hinweise (z. B. Oberarm + Bizepscurl vs. Oberarm + Liegestütze), `StripeDodge`-Prüfung am `TaktRepLiveCard`-Teilbaum, 320 px Breite + Schriftfaktor 2,0, DE & EN, plus `test/ui2_tokens_test.dart`.
- [ ] **17-2e** Praxis-Test auf dem Pixel 8 + WHOOP-Band am **Oberarm (Bizeps)** (`W12`): 3 Sätze Liegestütze + 3 Sätze Oberkörper-Gym-Übung, Feinjustierung nur anhand echter Messdaten.

### Phase 3: Lokaler Lernmodus — Eigene Übungen erkennen (Stufe 2, W13–W14)
*Startet erst, nachdem Stufe 1 im echten Training sauber funktioniert.*
- [ ] **17-3a** SQLite-Tabelle `takt_rep_template` in `lib/data/db.dart` (Schema v59: `onCreate`, `onUpgrade`, `_repairOpenSchema`, inkl. Spalte `wear_location`) + CRUD + „Gelernte Muster löschen“ + Check mit `test/data_ownership_test.dart`.
- [ ] **17-3b** `rep_template.dart`: Extrahiert aus jedem bestätigten Satz (≥ 4 Reps, stabiles Signal) einen gemittelten 32-Punkt-Zyklus (Accel + Tilt + optional Gyro) und 8 normierte Merkmale samt `wear_location`; max. 10 Vorlagen pro `(exercise_key, wear_location)` (`R14`).
- [ ] **17-3c** `rep_matcher.dart`: Lokales Multi-Kanal-DTW + Feature-Distanz (k-NN) strikt innerhalb des aktiven `wear_location`, mit Konfidenz-Abstand zum zweitbesten Treffer (`R15`).
- [ ] **17-3d** Dezenter Übungs-Vorschlags-Chip in `TaktRepLiveCard` („Sieht aus wie Liegestütze — Wechseln?“), nur wenn aktiv und über Konfidenz-Schwelle.
- [ ] **17-3e** Tests `test/takt/rep_matcher_test.dart` (`W13`, `W14`: inkl. Trennung `bicep` vs. `wrist`).

### Phase 4: Verifikation & Unabhängige Prüfung
- [ ] **17-4a** `flutter test test/takt` + `flutter test test/ui2_tokens_test.dart` + `flutter test test/app_state_live_bookkeeping_test.dart` + gesamte `flutter test`-Suite + `flutter analyze`.
- [ ] **17-4b** Unabhängiger Prüfer-Subagent prüft Umsetzung gegen `spec.md` (W0–W14) und Takt-Regeln (`pruefung.md`).
- [ ] **17-4c** APK bauen (`flutter build apk --debug --dart-define-from-file=.env` bzw. signierte Release-APK) und `docs/STAND.md` aktualisieren.

---

## Risiken & konkrete Gegenmaßnahmen

| Risiko | Auswirkung | Gegenmaßnahme im Plan |
|---|---|---|
| **Gen5 Live-Opcode-106 liefert `countB == 0` oder Null-Gyro** | `parseGen5ImuBuffer` liefert `null` bzw. kein Dreh-Signal | Phase-0-Roh-Header-Diagnose (`countA`/`countB`); `imu_sample.dart` liest bei `countB == 0` den `countA`-Accel-Slice direkt; `rep_signal.dart` nutzt Gravitations-Kippwinkel (`atan2`) als 3-Achsen-Fallback (`R3`). |
| **Falscher Trageort eingestellt (`Handgelenk` vs. `Oberarm`)** | Liegestütze oder Curls bekommen unpassende Schwellenwerte | Vorbelegung aus Takts `device.wearing` + 1-Tipp-Umschalter direkt auf der Live-Karte, ohne die Schritt-Kalibrierung zu verfälschen (`R7`, `W10`). |
| **Isolierte Armübungen am Oberarm (z. B. strikte Bizepscurls)** | Oberarm bleibt ruhig am Körper → schwaches Signal | 2D-Profil `(Übung × Trageort)` erkennt den Fall (`lowSignal`), warnt ehrlich statt Fake-Reps zu erfinden (`R7`, `W10`). |
| **Liegestütze am Handgelenk** | Stillstehende Hand → kleines Linear-Signal | Am **Oberarm** automatisches `strongMove`-Profil (~75° Schwenk); am **Handgelenk** `tiltOnly`-Profil mit Kippwinkel-Fokus (`R7`, `W4`). |
| **Handy im gesperrten Zustand (Hosentasche) drosselt BLE-Rate** | 100 Hz fällt unter 25 Hz → Zählfehler | `strengthRepTracking` bleibt während aktivem Workout an (`EdgeTrackingService`); fällt die gemessene Rate unter 25 Hz, greift das ehrliche `lowRate`-Gate statt Fantasiezahlen (`R1`, `R4`). |
| **Gen4 schickt `0x2B` R10 und `0x33` gleichzeitig** | Doppelte Samples (200 Hz) verfälschen Zeitachse & Reps | Explizite Deduplizierung in `imu_sample.dart`: R10 (`0x2B`, 6-Achsen) bevorzugt, `0x33` nur wenn kein R10 ankommt (`R3`, `W2`). |
| **Minimieren von `LiveStrength` zerstört Widget-State** | Zähler/Trageort geht verloren oder IMU-Stream bleibt hängen | `TaktRepController` gehört `AppState` (Lebenszyklus = Workout), nicht `_LiveStrengthState`; `LiveStrength` bindet sich nur per `LiveRepBridge` (`R10`). |
| **Fehlzählung in der Satzpause oder bei Workout-Pause** | Falscher Satz durch Trinken/Umstecken | `restLeft`-Listener + `LiveShell.onPauseChanged` pausieren den Zähler; Satzstart braucht ≥ 2 periodische Zyklen + Geh-Abweisung (`R8`). |
| **Pedometer zählt Armbewegungen als Schritte** | Verfälschte Tages-Schritte | Strikte Trennung in `AppState._onLiveFrame`, bestehendes `isGaitStepType`-Gate bleibt unberührt + Regressionstest (`W2`). |
| **Upstream-Merge-Konflikte & `ui2_tokens_test`** | Schwer wartbarer Fork / roter CI-Test | 95 % des Codes isoliert unter `lib/takt/reps/`, nur 5–6 kleine `TAKT (Feature 17)`-Hooks; alle Timer & Tokens sauber in `lib/takt/reps/`. |
