---
feature: 19-wochenueberblick
freigegeben: 2026-12-15 (Felix)
---
# Spec: Wochenüberblick im Körperalter-Screen

## Nutzer und Nutzen
Der Wochenüberblick, der bisher als eigenes Web-Dashboard existiert, wandert direkt in die Körperalter-Ansicht — kein eigener Tab. Zwei neue Karten ergänzen den Screen, ohne Vorhandenes (7-Tage-Wert, Verlauf, Empfehlungen, Faktoren-Liste) doppelt zu bauen:
1. **Radar** — zeigt alle verfügbaren Körperalter-Faktoren im Vergleich 7 Tage gegen 30 Tage in Prozent vom jeweiligen Ziel.
2. **Vier Wochen** — zeigt die laufende Woche und die drei Vorwochen (Mo–So) für Strain, Schlaf, Ruhepuls und HRV als Wochenbalken samt kurzem Wochensatz.

## Kernablauf & Rechenregeln

### 1. Radar (7 Tage vs. 30 Tage)
- **Voraussetzung:** Körperalter ist bereit und mindestens drei Faktoren haben Messwerte.
- **Fehlende Faktoren:** Ein fehlender Faktor bekommt keine Achse (nie Wert 0).
- **Prozent vom Ziel:**
  - „ab N“ (Schlafregelmäßigkeit ab 75 SRI, Schritte ab 8000/Tag, moderat ab 150 Min./Wo., intensiv ab 45 Min./Wo.): `Wert / N`
  - „unter N“ (Ruhepuls unter 58 bpm): `N / Wert`
  - Bereich `a–b` (Schlafdauer 7,0–8,0 Std., Kraft 30–60 Min./Wo.): `Wert / a`
- **Skala & Darstellung:** Referenzring bei 100 %, außen bei 150 % gekappt. 7 Tage orange gefüllt, 30 Tage blau gestrichelt. Beschriftung für Vorlesefunktion vorhanden.
- **Interaktion:** Tippen auf einen Faktor im Radar springt in der Faktoren-Liste zur zugehörigen Zeile und klappt sie auf.

### 2. Vier Wochen
- **Zeitraum:** Laufende Kalenderwoche (Mo–So) plus die drei Wochen davor (28 Tage). ISO-Kalenderwoche (auch über Jahreswechsel sauber).
- **Durchschnitte:** Schnitt ausschließlich über gemessene Tage. Der laufende Tag zählt nicht mit. Nicht gemessene Tage zählen nicht als 0. Eine Woche ohne Messwerte für eine Kennzahl zeigt „–“.
- **Kennzahlen & Farben:** Vier Wochenbalken-Blöcke mit Zahl und Kalenderwoche:
  - Strain (aktuelle Woche `ink`, Vorwochen grau)
  - Schlaf (aktuelle Woche `blue`, Vorwochen grau)
  - Ruhepuls (aktuelle Woche `orange`, Vorwochen grau)
  - HRV (aktuelle Woche `orange`, Vorwochen grau)
- **Basis-Modus-Hinweis:** Der Basis-Modus (z. B. HR-only ohne Schlafphasen/Effizienz) wird aus den gespeicherten Daten erkannt, nicht über ein festes Datum. Liegt ein Wechsel zwischen Voll- und Basis-Modus im 4-Wochen-Zeitraum, sind die betroffenen Wochen markiert und tragen einen kurzen Hinweis zur eingeschränkten Vergleichbarkeit.
- **Wochensatz:** Steht über den Balken und entsteht aus festen Regeln (aktuelle Woche gegen Schnitt der Vorwochen):
  - HRV > 8 % darüber: „Dein Herz ist ausgeruht“ · > 8 % darunter: „Dein Herz braucht Ruhe“ · sonst: „Dein Herz ist im Schnitt“
  - Schritte > 10 % darunter: „deine Beine weniger beschäftigt“ · > 10 % darüber: „du warst viel unterwegs“ · sonst: „Bewegung wie sonst“
  - Fehlen Werte (aktuelle Woche oder Vorwochen) für einen der beiden Teile, entfällt dieser Teil. Fehlen beide, entfällt der Satz komplett.
- **Ladeverhalten:** Lädt nachträglich, ohne das Öffnen des Körperalter-Screens zu blockieren.

### 3. Anordnung & Design
- Beide neuen Abschnitte (`radar` und `weeks`) lassen sich im Körperalter-Anpassen-Screen verschieben und ausblenden.
- Bei einer bereits gespeicherten Reihenfolge landen neue Abschnitte automatisch vor „Hinweis & Methode“ (`method`), nicht dahinter.
- Deutsch und Englisch, Hell- und Dunkelmodus, große Schrift ohne Überlauf, Farben und Größen ausschließlich aus dem Takt-Designsystem, jede Zahl in `StripeDodge` (Zeilen mit `line: true`).

## Akzeptanzkriterien (Entwurf)
*(Hinweis: Präfix `WO` statt `W`, da `W1`–`W11` bereits durch Feature 17 belegt sind.)*

- **WO1** – Körperalter bereit und mindestens drei Faktoren vorhanden → Radar zeigt 7 und 30 Tage in Prozent vom Ziel (100-%-Ring, Kappe bei 150 %, 7 Tage orange gefüllt, 30 Tage blau gestrichelt).
- **WO2** – Faktor fehlt → seine Achse entfällt, kein Wert 0.
- **WO3** – Tipp auf einen Faktor im Radar → Liste springt zu seiner Zeile und klappt sie auf.
- **WO4** – „Vier Wochen“ zeigt Strain, Schlaf, Ruhepuls und HRV als Wochenbalken mit Zahl und Kalenderwoche.
- **WO5** – Der laufende Tag zählt nicht, nicht gemessene Tage zählen nicht als 0, eine Woche ohne Werte zeigt „–“.
- **WO6** – Wechsel zum Basis-Modus liegt im Zeitraum → betroffene Wochen sind markiert, mit kurzem Hinweis (aus den Daten erkannt, kein festes Datum).
- **WO7** – Über den Balken steht ein Satz zur Woche nach festen Regeln (HRV ±8 %, Schritte ±10 %). Fehlen Werte, entfällt der jeweilige Teil.
- **WO8** – Beide Abschnitte lassen sich verschieben und ausblenden. Bei schon gespeicherter Reihenfolge landen sie vor „Hinweis & Methode“.
- **WO9** – Deutsch und Englisch, hell und dunkel, große Schrift ohne Überlauf, jede Zahl weicht dem Displaystreifen aus.

## Randfälle
- Weniger als drei vorhandene Faktoren oder Körperalter noch nicht bereit: Radar-Karte wird nicht gezeigt.
- Tippen im Radar auf einen Faktor, wenn die Faktoren-Liste ausgeblendet ist: kein Absturz, keine leere Aktion.
- Jahreswechsel (z. B. KW 52/53 → KW 1): Wochenreihenfolge und KW-Nummer bleiben chronologisch und korrekt.
- Alle vier Wochen im selben Modus (nur Voll-Modus oder nur Basis-Modus): kein Wechsel-Hinweis nötig.

## Nicht-Ziele
- Kein eigener Tab in der Hauptnavigation.
- Keine Duplikate von 7-Tage-Wert, Verlauf, Empfehlungen oder Faktoren-Liste.
- Keine neue Datenspeicherung oder Änderungen an Protokoll/Analytics.
