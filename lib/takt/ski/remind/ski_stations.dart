// Feature 25, B1 – Wo ein Skitag losgeht: die Talstationen der geladenen
// Gebiete. Bewacht werden sie einzeln statt als ein Kreis ums Gebiet, sonst
// gäbe es für alle, die im Gebiet wohnen, nie ein Ankommen.
import 'dart:math' as math;

import '../booklet/booklet_models.dart';

/// Android erlaubt je App 100 Orte.
const int kMaxStations = 90;

/// So weit vom Lift darf man parken. Kleiner ginge auf Kosten der Treffer:
/// Android kennt den Ort im Hintergrund oft nur auf 100 m genau.
const double _kReachM = 250;

class SkiStation {
  const SkiStation(this.at, this.radiusM, this.resort);
  final GeoPt at;
  final double radiusM;

  /// Name des Gebiets für die Nachricht.
  final String resort;

  Map<String, Object> toMap() =>
      {'lat': at.lat, 'lng': at.lng, 'r': radiusM, 'name': resort};
}

List<SkiStation> skiStations(Iterable<SkiResort> resorts,
    {int max = kMaxStations}) {
  // Lifte sind auf der Karte bergauf gezeichnet.
  final bottoms = [
    for (final r in resorts)
      for (final l in r.lifts) (at: l.lines.first.first, resort: r.name),
  ];
  // Nahe Stationen zusammenfassen, und zwar so grob, bis alle hineinpassen.
  for (var join = 200.0;; join *= 1.4) {
    final out = <SkiStation>[];
    for (final b in bottoms) {
      final i = out.indexWhere((s) => geoDist(s.at, b.at) <= join);
      if (i < 0) {
        out.add(SkiStation(b.at, _kReachM, b.resort));
      } else {
        final s = out[i];
        out[i] = SkiStation(s.at,
            math.max(s.radiusM, geoDist(s.at, b.at) + _kReachM), s.resort);
      }
    }
    if (out.length <= max) return out;
    // ponytail: Ab gut 2 km wäre „an der Talstation" gelogen. Mehr als 90
    // einzelne Orte hat nur, wer Dutzende Gebiete lädt.
    if (join > 2000) return out.sublist(0, max);
  }
}
