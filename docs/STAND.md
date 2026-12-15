# Stand

Übergabe zwischen Agenten (Claude Code, Antigravity). Beschreibt nur den
**aktuellen** Stand (höchstens ~30 Zeilen, öffentlich — nichts Privates).

**Aktualisiert:** 2026-12-14 · **Letzter Commit:** `10fd0968` (Build 39) · **Version:** 0.5.1+56 (uncommittet: Builds 40–56 inkl. Feature 17, Feature 18 & 0x2A37-Basis-Modus)

## Zuletzt dazugekommen
- 14.12. (Antigravity, Builds 55–56): **Regelmäßigkeit (SRI) für HR-only-Nächte & automatische Effizienz-Ausblendung** (`crossday_pipeline.dart`, `sleep_text.dart`, `sleep_head.dart`): `_crossDaySri` fällt bei Nächten ohne Hypnogramm (0x2A37-Basis-Modus) sauber auf `[onset_sec, wake_sec)` zurück; ohne gemessene Effizienz werden Effizienz-Zeile und -Karte im Schlaf-Tab automatisch ausgeblendet (Gewichtung 75 % / 25 %) und erscheinen sofort wieder, sobald ein Band wieder Bewegungsdaten liefert.
- 10.12. (Antigravity, Builds 53–54): **0x2A37-Basis-Modus durchgängig verdrahtet & Heute-Schritte-Fix** (`db.dart`, `standard_hr_recorder.dart`, `ble_engine.dart`, `app_state.dart`, `vendor_sleep.dart`, `substrate.dart`, `derive_prepare.dart`, `derivation_engine.dart`, `local_repository_impl.dart`, `wake_day.dart`, `band_status_banner.dart`, `settings.dart`):
  - Standard-BLE-HRS (`0x2A37`, Puls + RR) wird live in SQLite (`decoded_onehz` / `decoded_rr` / `device_coverage`, ohne echte WHOOP-Zeilen zu überschreiben, `ResetGate`- und `resetAllData`-sicher) gespeichert; vorhandene `takt_hrs/*.jsonl`-Mitschnitte werden beim Start inkrementell im Hintergrund-Isolate nachimportiert.
  - Ehrliche HR-only-Schlaferkennung (Dauer + Regelmäßigkeit über ruhige Tages-HR-Baseline, keine erfundenen Schlafphasen, inkl. manueller Korrektur) speist **HRV, Ruhepuls, Batterie/Readiness, Strain, Körperalter und Auto-Workouts** komplett lokal.
  - Heute-Kachel **Schritte** zeigt Live-Handy-/Band-Schritte sofort ohne Antippen (ohne höhere `strap_counter`-Werte zu überschreiben).
  - Falscher `strapNeedsReboot`/`SET_CLOCK`-Loop auf 50.43-Firmware (inkl. Reconnect) unterdrückt; Hinweis-Banner „Firmware 50.43 · Basis-Modus aktiv“ liegt in den Einstellungen statt dauerhaft auf Heute.
- 09.12.: Nacht-Mitschnitt `0x2A37` (Build 52), Live-Puls über `0x2A37` (Build 51), Lade-Status-Fix (`batteryPackRemoved`), 50.43-Sperre-Erkennung & Puls-Status.
- 05.–08.12.: Belastungs-Ladebalken, 2×-Doppeltippen-Schutz, Find-My-Alarm & Taschenlampe, Feature 18 (Gym-Trainingspläne + Batterie-Startwert-Verlauf), Feature 17 (Auto-Wiederholungen + Alterungstempo + Journal-Scorecard).

## Auf dem Gerät geprüft
- 10.12.: 24h-Praxistest `0x2A37` auf WHOOP 5.0 (fw 50.43): nahezu 100 % 1-Hz-Abdeckung bei BT-Verbindung, saubere RR-Intervalle, geringer Akkuverbrauch. Build 53 per `adb install -r` installiert und live im Logcat verifiziert.
- Früher: Workouts, Gehen, Claude-Screen, Effizienz, Find-My-Alarm, Lade-Status & 0x2A37-Live-Puls (Pixel 8).

## Entscheidungen & Grenzen (50.43 ohne Abo)
- Kein Umgehen von WHOOP-Zertifikaten, kein inoffizielles Firmware-Downgrade; ausschließlich offener Standarddienst `0x180D/0x2A37` + `0x180F` + Handy-Schrittzähler.
- Funktioniert im Alltag mit Handy in Bluetooth-Reichweite: Live-Puls, HRV, Ruhepuls, Schlafdauer/Regelmäßigkeit + Wecker, Batterie/Readiness, Strain, Körperalter, HR-basierte Auto-Workouts, Handy-Schritte.
- Bleibt prinzipbedingt gesperrt ohne Abo: Offline-Speicher am Band (z. B. Sport ohne Handy in der Nähe), Band-Beschleunigungssensor (Band-Schritte, Schlafphasen, Feature-17-IMU auf 50.43).
- Bekannt: Drei Heute-Tests (A8, A9) kurz nach Mitternacht rot, mit `TZ=Asia/Tokyo` grün.

## Offen
- Builds 40–56 sortieren und committen.
- Benachrichtigungstexte in `l10n` überführen; iOS-Simulator-Build vorbereiten.
