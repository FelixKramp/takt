// Feature 25, A7 – Abgleich mit echten Skitagen, privat.
//
// Echte Skitage sind Bewegungsdaten und kommen nicht ins öffentliche Projekt.
// Der Test liest sie aus dem Ordner in TAKT_SKI_DAYS und wird ohne ihn
// übersprungen. Je Tag liegen dort `name.gpx` und `name.json` mit den Zahlen
// der Vergleichs-App: {"runs": 9, "lifts": 9, "topKmh": 60.1, "dropM": 3000}.
//
//   TAKT_SKI_DAYS=/pfad flutter test test/takt/ski_real_day_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/ski/gpx/gpx_read.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';

void main() {
  final dir = Platform.environment['TAKT_SKI_DAYS'];
  final days = dir == null
      ? const <File>[]
      : [
          for (final f in Directory(dir).listSync())
            if (f is File &&
                f.path.endsWith('.gpx') &&
                File(f.path.replaceAll('.gpx', '.json')).existsSync())
              f,
        ];

  test('A7: Abfahrten und Lifte gleich, Höchsttempo auf 3 km/h, Höhenmeter '
      'auf 5 %', () {
    expect(days, isNotEmpty);
    for (final f in days) {
      final want = jsonDecode(
              File(f.path.replaceAll('.gpx', '.json')).readAsStringSync())
          as Map<String, dynamic>;
      final day = readGpxDay(f.readAsBytesSync());
      final a = analyzeSkiSession(points: day.points)!;
      final name = f.uri.pathSegments.last;
      // ignore: avoid_print
      print('$name: ${a.runs.length} Abfahrten, ${a.liftCount} Lifte, '
          '${(a.maxSpeedMps! * 3.6).toStringAsFixed(1)} km/h, '
          '${a.totalVerticalDropM!.round()} Hm, '
          '${(a.downhillDistanceM / 1000).toStringAsFixed(1)} km');
      expect(a.runs.length, want['runs'], reason: '$name: Abfahrten');
      expect(a.liftCount, want['lifts'], reason: '$name: Lifte');
      expect(a.maxSpeedMps! * 3.6, closeTo(want['topKmh'] as num, 3),
          reason: '$name: Höchsttempo');
      final drop = (want['dropM'] as num).toDouble();
      expect(a.totalVerticalDropM!, closeTo(drop, drop * .05),
          reason: '$name: Höhenmeter');
    }
  }, skip: dir == null ? 'TAKT_SKI_DAYS nicht gesetzt' : false);
}
