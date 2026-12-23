---
feature: 20-live-puls-launcher
beauftragt: 2026-12-23 (Felix)
---
# Spec: Live-Puls für den Startbildschirm „Pult“

## Nutzer und Nutzen
Felix' eigener Android-Startbildschirm „Pult“ zeigt den Live-Puls, ohne dass Takt offen ist. Das Band sendet ihn
ohnehin rund einmal je Sekunde an Takt; Takt reicht ihn nur weiter.

## Ablauf
Pult bindet sich an `TaktPulseService`, solange seine Puls-Karte zu sehen ist, und meldet sich an. Ab dann schickt Takt
jeden neuen Stand: Puls, Zeitpunkt, live ja/nein, Grund (`PulseReason`), die letzten Messwerte (höchstens 90).

| Richtung | Nachricht (`Message.what`) | Inhalt |
|---|---|---|
| Pult → Takt | 1 anmelden, 2 abmelden | `replyTo` |
| Takt → Pult | 10 Stand | `bpm` int (0 = keiner), `at` ms, `live`, `reason` (oder leer), `trace` int[] |

## Abnahmekriterien
- **L1** – Ein neuer Live-Wert geht sofort raus, derselbe Stand nie zweimal.
- **L2** – Ohne Live-Puls kommt der letzte echte Wert mit Zeitpunkt und Grund; gab es keinen, keine Zahl. Solange Takt
  noch startet, wird nichts behauptet.
- **L3** – Schaut niemand zu, hört Takt nicht zu und schickt nichts. Der Bluetooth-Strom bleibt unangetastet.
- **L4** – Nur Pult bekommt den Puls: Paketname und Signatur des Absenders müssen stimmen, sonst keine Antwort.
- **L5** – Läuft Takt nicht und ist ein Band gekoppelt, startet das Anmelden den Aufzeichnungsdienst (und damit Dart).
  Ohne gekoppeltes Band bleibt Dart aus.

## Nicht-Ziele
Andere Werte als der Puls, andere Apps als Pult, iOS.

## Bausteine
`TaktPulse.kt` (Dienst, Prüfung, Kanal `takt/pulse`), `lib/takt/pult_pulse.dart` (hört `AppState` zu),
`liveHrAtMs` in `app_state.dart`. Tests: `test/takt/pult_pulse_test.dart`.
