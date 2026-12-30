# Feature 23 – Echte Karte und Abfahrts-Seite (Architektur)

**Status: Von Felix am 29.12.2026 freigegeben.**

## Kartenquelle
**basemap.at** (Verwaltungskarte Österreich, CC-BY 4.0, kostenlos, kein Schlüssel, Nennung „Datenquelle: basemap.at“). Der Anbieter gibt selbst Offline-Pakete heraus. Produkt `bmaphidpi` (512-px-Kacheln).

| Verworfen | Grund |
|---|---|
| tile.openstreetmap.org | Nutzungsregeln verbieten Offline-Speichern und Vorausladen |
| OpenTopoMap | kleiner Spendenserver, nicht für Pakete gedacht |
| Eigenes Relief aus Höhendaten | keine Orte und Namen, deutlich mehr Bau |

Gemessen (Stufen 12–15, ab 15 nur 200 m um Pisten und Lifte): kleines Gebiet 72 Kacheln / 3,1 MB, großes 223 Kacheln / 9,8 MB. Die groben Stufen reichen weit genug über das Gebiet hinaus, dass die Karte auch quer gehalten den Rahmen füllt.

## Bausteine (`lib/takt/ski/`)
| Teil | Aufgabe |
|---|---|
| `booklet/basemap_tiles.dart` | Rein: welche Kacheln braucht ein Gebiet, liegt es in Österreich, Umrechnung Web-Mercator. |
| `booklet/basemap_store.dart` | Laden (höchstens zwei gleichzeitig, fortsetzbar), Dateien im App-Ordner, Größe, Löschen. Einziger Netzzugriff. |
| `booklet/basemap_layer.dart` | Zeichnet nur lokale Kacheln, Stufe nach Zoom, begrenzter Bildspeicher. Dunkel per Farbmatrix aus demselben Bild. |
| `booklet/booklet_map.dart` | Rechnet künftig in Web-Mercator, damit Linien und Kacheln passgenau liegen. |
| `run/run_track.dart` | Rein: eine Abfahrt aus Spur, Profil und Puls → Strecke, Tempo, Höhe, Gefälle, Lücken, besondere Stellen, Tempobereiche. |
| `run/run_screen.dart`, `run/run_painters.dart` | Seite, Karte mit Punkt, Profil, Abspielen. |

- Kacheln liegen als Dateien außerhalb der Datenbank, damit Backups nicht wachsen. Kein neues Datenbankschema.
- Eine Fahrt aus dem Sammelheft findet ihre Abfahrt über die Uhrzeit, weil Heft und Skitag getrennt nummerieren.
- Der Ski-Analyzer legt Ort, Puls und Schrittweite an jeden Profilpunkt. Die Abfahrts-Seite braucht dadurch nur die Auswertung des Tages, egal ob sie aus dem Skitag oder aus dem Heft geöffnet wird.
- Eine GPS-Lücke ist ein Schritt über 10 s und 60 m, der mehr als dreimal so lang dauert wie der übliche Schritt in Bewegung rundherum (je 15 davor und danach). Stehen zählt nicht mit, weil dabei ohnehin selten ein Punkt kommt. Über eine Lücke wird weder gezeichnet noch Gefälle gerechnet.
- Welche Karte passt, entscheidet nur die Lage: Jede Kartenansicht nimmt die Kacheln, die dort liegen, auch von einem Nachbargebiet.
- Ob ein Gebiet in Österreich liegt, sagt ein vereinfachter Grenzverlauf in der App (OpenStreetMap, 1 km genau). Es zählt, wo die Mehrheit der Pisten liegt.
- Gefälle nutzt dasselbe Fenster wie das maximale Gefälle in `ski_analyzer.dart`, sonst widersprechen sich Liste und Seite.
- `flutter_map` bleibt ungenutzt: Karte, Antippen und Tests aus Feature 22 bestehen schon, es fehlt nur die Bildebene.

## Haken in bestehenden Dateien (`TAKT (Feature 23)`)
`lib/state/app_state.dart` („Alle Daten löschen“ entfernt die Kacheln, neben den anderen Dateien außerhalb der Datenbank), `lib/ui2/activity/summary.dart` (reicht die Kennung des Skitags weiter) und `PRIVACY.md`. Der Rest liegt unter `lib/takt/`.

## Aufgaben für Felix
Keine. Kein Konto, keine Kosten.
