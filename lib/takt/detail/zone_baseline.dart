// TAKT: Normalbereich der Herzfrequenzzonen aus den eigenen vergangenen
// Trainings (25.–75. Perzentil je Zone, 0…1 Anteil an der Trainingsdauer).
// Bevorzugt dieselbe Sportart ab 3 Trainings, sonst alle Trainings ab 3.

import 'dart:convert' show jsonDecode;

import '../../data/db.dart' show LocalDb;

typedef ZoneRange = ({double lo, double hi});

/// Berechnet je Zone (0…4) den üblichen Anteil (25.–75. Perzentil, 0…1) aus
/// vergangenen 5-Zonen-Minutenvektoren. Null bei weniger als 3 gültigen
/// Trainings (nie erfundene Normalbereiche).
List<ZoneRange>? computeZoneNormalRanges(List<List<double>> history) {
  final valid = <List<double>>[];
  for (final zm in history) {
    if (zm.length != 5) continue;
    final total = zm.fold<double>(0, (a, v) => v.isFinite && v > 0 ? a + v : a);
    if (total <= 0) continue;
    valid.add([for (final v in zm) v.isFinite && v > 0 ? v / total : 0.0]);
  }
  if (valid.length < 3) return null;

  double pct(List<double> sorted, double q) {
    final pos = q * (sorted.length - 1);
    final lo = pos.floor();
    final hi = pos.ceil();
    if (lo == hi) return sorted[lo];
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - lo);
  }

  return [
    for (var z = 0; z < 5; z++)
      () {
        final col = [for (final s in valid) s[z]]..sort();
        return (lo: pct(col, 0.25), hi: pct(col, 0.75));
      }(),
  ];
}

List<double>? _decodeZones(Object? raw) {
  if (raw == null) return null;
  Object? decoded = raw;
  if (raw is String && raw.isNotEmpty) {
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }
  if (decoded is! List || decoded.length != 5) return null;
  final out = <double>[];
  for (final e in decoded) {
    if (e is! num) return null;
    out.add(e.toDouble());
  }
  return out;
}

/// Lädt die Zonen-Normalbereiche aus den letzten 90 Tagen (nur Metadaten aus
/// `sessions`, kein 1-Hz-Join). Null, wenn zu wenig Historie vorliegt.
Future<List<ZoneRange>?> loadZoneNormalRanges(
  String typeKey, {
  String? excludeSessionId,
}) async {
  try {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final fromSec = nowSec - 90 * 86400;
    final rows = await LocalDb.sessionsInRange(fromSec, nowSec);
    final sameSport = <List<double>>[];
    final allSports = <List<double>>[];
    for (final r in rows) {
      if (excludeSessionId != null && '${r['id']}' == excludeSessionId) continue;
      final zm = _decodeZones(r['zone_min_json'] ?? r['zone_min']);
      if (zm == null) continue;
      allSports.add(zm);
      if ('${r['type']}' == typeKey) sameSport.add(zm);
    }
    return computeZoneNormalRanges(sameSport) ?? computeZoneNormalRanges(allSports);
  } catch (_) {
    return null;
  }
}
