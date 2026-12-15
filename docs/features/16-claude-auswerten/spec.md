---
feature: 16-claude-auswerten
freigegeben: 2026-11-23 (Felix)
---
# Spec: Mit Claude auswerten

## Nutzer und Nutzen
Felix will seine Werte mit Claude besprechen, ohne sie abzutippen, über sein vorhandenes Claude-Abo.

## Warum dieser Weg
- Ein Claude-Login in fremden Apps ist nicht erlaubt, ein API-Schlüssel kostet extra.
- Claudes Health-Connect-Anbindung gilt laut Anthropic nur in den USA; Strain und Batterie fehlen dort.
- Ein eigener Connector braucht einen öffentlich erreichbaren Server mit Gesundheitsdaten. Nicht gewollt.

## Umsetzung (Build 44)
- Eintrag „Mit Claude auswerten“ in den Einstellungen (bis Build 46 ein Knopf auf Heute), Bildschirm mit Zeitraum (7 oder 28 Tage), Frage (drei fertige oder eigene)
  und Vorschau des ganzen Textes.
- `lib/takt/claude/claude_report.dart`: Text und Lesen. Werte aus denselben Verläufen wie die App,
  Strain wie auf Heute als höchster Stand des Wachtags (`wakeDayStrainPeaks`).
- `lib/takt/claude/claude_share.dart`: öffnet die Claude-App, ohne sie das Teilen-Menü.
- Zweiter Knopf „Woche für den Rückblick teilen“ (Build 46): die letzten 7 Tage als
  `Takt-Woche <Datum>.txt` über das Teilen-Menü, gelesen außerhalb der App.
- Sonntagsblatt (Build 47, `week_prompt.dart`): auf Heute, 10 bis 18 Uhr, höchstens einmal vor und
  einmal ab 16 Uhr, nicht mehr nach dem Teilen. Schalter in den Einstellungen. Teilt die Sperre mit
  dem Morgenblatt. Ein abgebrochenes Teilen zählt nicht.

## Regeln
- Nichts verlässt das Handy ohne Tipp auf „An Claude geben“. Geteilt wird genau die Vorschau.
- Nie dabei: Journal, Briefing-Link, privat markierte Trainings.
- Was nicht gemessen wurde, ist ein Strich (nie 0). Importierte Tage tragen einen Stern.

## Akzeptanzkriterien
- **CL1–CL8, CL14** in `test/takt/claude_report_test.dart`, **CL9–CL13** in `claude_screen_test.dart`.
- **CL15** – Auf dem Gerät öffnet der Knopf Claude mit dem Text. Bestätigt von Felix (Build 44).
- **CL16** – Der Text gibt Claude die Form der Antwort vor: Grafiken, drei Beobachtungen, ein Ziel (Build 45).
- **CL17, CL18** – Wochendatei: nur Werte, immer 7 Tage (Build 46).
- **CL19** – Die geteilte Datei kommt mit diesem Namen in Google Drive an. *Noch offen.*
- **CL20, CL21** – Sonntagsblatt: Regel in `claude_screen_test.dart`, echter Heute-Screen in
  `today_week_prompt_test.dart` (Build 47). Auf dem Gerät: erster Sonntag steht aus.
