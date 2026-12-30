// Feature 23 – Kartenbild: Kachelplan, Laden, Fortsetzen, Löschen (B1–B3).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/sync/reset_gate.dart';
import 'package:openstrap_edge/takt/ski/booklet/austria.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_tiles.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/ui2/activity/tiles.dart' show tileXY;

import 'support/booklet_fixture.dart';
import 'support/booklet_sample.dart';

final _jpeg = Uint8List.fromList(
    [0xFF, 0xD8, ...List.filled(996, 7), 0xFF, 0xD9]);

/// Verschiebt das Mustergebiet an einen anderen Ort.
SkiResort _movedTo(double lat, double lng) {
  final r = sampleResort();
  return SkiResort(
    id: r.id,
    name: r.name,
    box: r.box,
    isArea: true,
    lifts: const [],
    pistes: [
      for (final p in r.pistes)
        ResortPiste(
          id: p.id,
          ref: p.ref,
          name: p.name,
          difficulty: p.difficulty,
          lengthM: p.lengthM,
          paths: p.paths,
          lines: [
            for (final l in p.lines)
              [
                for (final q in l)
                  (lat: q.lat - kLat0 + lat, lng: q.lng - kLng0 + lng),
              ],
          ],
        ),
    ],
    updatedMs: 1,
  );
}

void main() {
  group('Plan', () {
    test('B1: nur Gebiete in Österreich bekommen eine Karte', () {
      for (final (name, lat, lng, want) in [
        ('Zauchensee', 47.30, 13.46, true),
        ('Ischgl', 46.99, 10.30, true),
        ('Jungholz', 47.575, 10.447, true),
        ('Kitzbühel', 47.44, 12.38, true),
        ('Garmisch', 47.46, 11.05, false),
        ('Gröden', 46.55, 11.75, false),
        ('St. Moritz', 46.50, 9.83, false),
        ('Berchtesgaden', 47.60, 13.00, false),
        ('Kranjska Gora', 46.48, 13.78, false),
      ]) {
        expect(inAustria((lat: lat, lng: lng)), want, reason: name);
      }
      expect(basemapPlan(_movedTo(46.55, 11.75)), isEmpty);
      expect(basemapPlan(sampleResort()), isNotEmpty);
    });

    test('B1: Plan deckt alle Linien ab, grob zuerst, ohne Dubletten', () {
      final r = sampleResort(), plan = basemapPlan(r), set = plan.toSet();
      expect(set.length, plan.length);
      expect(plan.first.z, 12);
      expect([for (final t in plan) t.z],
          orderedEquals([for (final t in plan) t.z]..sort()));
      for (final i in <BookletItem>[...r.pistes, ...r.lifts]) {
        for (final l in i.lines) {
          for (var k = 1; k < l.length; k++) {
            // Auch mitten auf einem Lift, der nur aus zwei Punkten besteht.
            for (final f in [0.0, .37, .5, 1.0]) {
              final p = (
                lat: l[k - 1].lat + (l[k].lat - l[k - 1].lat) * f,
                lng: l[k - 1].lng + (l[k].lng - l[k - 1].lng) * f,
              );
              for (var z = 12; z <= 15; z++) {
                expect(set, contains(tileAt(p, z)));
              }
            }
          }
        }
      }
      expect(plan.length, lessThan(120));
      expect(basemapBytes(plan), inInclusiveRange(1500000, 6000000));
    });

    test('B1: hochkant ist auch neben dem Gebiet die feinere Karte da', () {
      final r = sampleResort(), set = basemapPlan(r).toSet();
      for (final size in [const Size(380, 700), const Size(380, 260)]) {
        final f = MercatorFrame.fit(resortLinesBox(r)!, size, pad: 12);
        for (final t in f.tilesFor(Offset.zero & size, 13)) {
          expect(set, contains(t), reason: '$size $t');
        }
      }
    });

    test('B3: neben dem Gebiet bleibt kein Loch, auch quer gehalten', () {
      // Verschoben, damit das Gebiet mal mitten, mal am Rand einer Kachel liegt.
      for (var k = 0; k < 24; k++) {
        final r = _movedTo(47.2 + (k % 6) * .013, 13.2 + (k ~/ 6) * .021);
        final set = basemapPlan(r).toSet(), box = resortLinesBox(r)!;
        for (final (size, pad) in const [
          (Size(326, 210), 12.0), // Übersicht
          (Size(411, 740), 12.0), // große Karte, hochkant und quer
          (Size(860, 190), 12.0),
          (Size(296, 280), 20.0), // Skitag, hochkant und quer
          (Size(800, 280), 20.0),
        ]) {
          final f = MercatorFrame.fit(box, size, pad: pad);
          for (final t in f.tilesFor(Offset.zero & size, 12)) {
            expect(set, contains(t), reason: '$k $size $t');
          }
        }
      }
    });
  });

  test('B3: Linien und Kacheln liegen auf demselben Raster', () {
    final box = resortLinesBox(sampleResort())!;
    final f = MercatorFrame.fit(box, const Size(400, 600), pad: 12);
    // Alles passt mit Rand hinein.
    for (final p in [
      (lat: box.minLat, lng: box.minLng),
      (lat: box.maxLat, lng: box.maxLng),
    ]) {
      final o = f.at(p);
      expect(o.dx, inInclusiveRange(11.9, 388.1));
      expect(o.dy, inInclusiveRange(11.9, 588.1));
    }
    // Ein Punkt sitzt im Rechteck seiner Kachel genau da, wo die Kachel ihn
    // zeigt. Unabhängig nachgerechnet mit der Formel des Kachelstandards.
    final p = box.center;
    for (var z = 12; z <= 15; z++) {
      final n = math.pow(2, z), rad = p.lat * math.pi / 180;
      final x = (p.lng + 180) / 360 * n;
      final y = (1 -
              math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) /
          2 *
          n;
      final r = f.rectOf((z: z, x: x.floor(), y: y.floor()));
      expect(f.at(p).dx, closeTo(r.left + (x - x.floor()) * r.width, .01));
      expect(f.at(p).dy, closeTo(r.top + (y - y.floor()) * r.height, .01));
      expect(tileAt(p, z), (z: z, x: x.floor(), y: y.floor()));
      expect(tileXY(p.lat, p.lng, z).x, closeTo(x, 1e-6));
    }
    expect(f.tilesFor(Offset.zero & f.size, 14), contains(tileAt(p, 14)));
  });

  group('Laden', () {
    late Directory dir;
    late List<Uri> asked;
    late SkiResort resort;
    late int total;
    http.Response? Function(int n, http.Request r)? answer;
    var inFlight = 0, most = 0;

    BasemapStore open() => BasemapStore(
          root: () async => dir,
          retryDelay: Duration.zero,
          client: () => MockClient((r) async {
            asked.add(r.url);
            final n = asked.length;
            inFlight++;
            most = math.max(most, inFlight);
            await Future<void>.delayed(const Duration(microseconds: 50));
            inFlight--;
            final a = answer?.call(n, r);
            return a ?? http.Response.bytes(_jpeg, 200);
          }),
        );

    setUp(() {
      dir = Directory.systemTemp.createTempSync('takt_karte');
      asked = [];
      answer = null;
      inFlight = most = 0;
      resort = sampleResort();
      total = basemapPlan(resort).length;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('B2: ohne „Karte laden" geht keine Anfrage raus', () async {
      final s = open();
      await s.ready();
      final st = s.statusOf(resort)!;
      expect((st.done, st.total, st.running), (0, total, false));
      expect(s.covers(resort.box), isFalse);
      expect(s.pathOf(basemapPlan(resort).first), isNull);
      expect(asked, isEmpty);
    });

    test('B1/B2: lädt genau den Plan, höchstens zwei zugleich, dann offline',
        () async {
      final s = open();
      final seen = <int>[];
      s.addListener(() => seen.add(s.statusOf(resort)!.done));
      await s.download(resort);
      final st = s.statusOf(resort)!;
      expect(st.complete, isTrue);
      expect(st.running, isFalse);
      expect(st.bytes, total * _jpeg.length);
      expect(most, 2);
      expect(seen.toSet().length, greaterThan(total ~/ 2)); // Fortschritt
      expect({
        for (final u in asked)
          (
            z: int.parse(u.pathSegments[u.pathSegments.length - 3]),
            y: int.parse(u.pathSegments[u.pathSegments.length - 2]),
            x: int.parse(u.pathSegments.last.split('.').first),
          ),
      }, {
        for (final t in basemapPlan(resort)) (z: t.z, y: t.y, x: t.x),
      });
      expect(asked.map((u) => u.host).toSet(), {'mapsneu.wien.gv.at'});
      // Neustart der App: alles da, nichts wird neu gefragt.
      asked.clear();
      final again = open();
      await again.ready();
      expect(again.statusOf(resort)!.complete, isTrue);
      expect(again.covers(resortLinesBox(resort)!), isTrue);
      expect(File(again.pathOf(basemapPlan(resort).last)!).existsSync(), isTrue);
      await again.download(resort);
      expect(asked, isEmpty);
    });

    test('B1: Netz weg mittendrin, „Weiter laden" holt nur den Rest', () async {
      answer = (n, _) => n > 10 ? throw const SocketException('weg') : null;
      final s = open();
      await s.download(resort);
      final st = s.statusOf(resort)!;
      expect(st.error, BasemapError.offline);
      expect(st.done, inInclusiveRange(9, 10));
      expect(st.running, isFalse);
      final kept = st.done;
      asked.clear();
      answer = null;
      await s.download(resort);
      expect(s.statusOf(resort)!.complete, isTrue);
      expect(s.statusOf(resort)!.error, isNull);
      expect(asked.length, total - kept);
    });

    test('B1: ein Aussetzer wird überbrückt, Fehlerseiten zählen nicht als Karte',
        () async {
      answer = (n, _) => n == 3 ? http.Response('kaputt', 503) : null;
      final s = open();
      await s.download(resort);
      expect(s.statusOf(resort)!.complete, isTrue);

      await s.remove(resort.id);
      asked.clear();
      answer = (_, _) => http.Response('<html>Anmeldung im Hotel-WLAN</html>', 200);
      await s.download(resort);
      expect(s.statusOf(resort)!.done, 0);
      expect(s.statusOf(resort)!.error, BasemapError.busy);
      expect(asked.length, lessThan(6));
    });

    test('B1: hinter der Grenze fehlt die Kachel dauerhaft, nicht der Rest',
        () async {
      final gone = basemapPlan(resort).last;
      answer = (_, r) => r.url.path.endsWith('/${gone.z}/${gone.y}/${gone.x}.jpeg')
          ? http.Response('', 404)
          : null;
      final s = open();
      await s.download(resort);
      expect(s.statusOf(resort)!.complete, isTrue);
      expect(s.pathOf(gone), isNull);
      asked.clear();
      await s.download(resort);
      expect(asked, isEmpty);
    });

    test('B1: gibt es gar keine Kachel, bleibt nichts als fertig stehen',
        () async {
      answer = (_, _) => http.Response('', 404);
      final s = open();
      await s.download(resort);
      expect(s.statusOf(resort)!.done, 0);
      expect(s.statusOf(resort)!.error, BasemapError.busy);
      expect(s.covers(resort.box), isFalse);
    });

    test('B1: nur leere Kacheln und dann angehalten oder offline: kein Rest',
        () async {
      for (final offline in [false, true]) {
        final s = open();
        final from = asked.length;
        answer = (n, _) {
          if (n < from + 10) return http.Response('', 404);
          if (offline) throw const SocketException('weg');
          s.stop(resort.id);
          return http.Response('', 404);
        };
        await s.download(resort);
        final st = s.statusOf(resort)!;
        expect(st.done, 0, reason: 'offline: $offline');
        expect(st.error, offline ? BasemapError.offline : null);
      }
      answer = null;
      final s = open();
      await s.download(resort);
      expect(s.covers(resort.box), isTrue);
    });

    test('B1: eine riesige Antwort wird abgebrochen, nicht zu Ende geladen',
        () async {
      var sent = 0, calls = 0;
      final s = BasemapStore(
        root: () async => dir,
        retryDelay: Duration.zero,
        client: () => MockClient.streaming((r, _) async {
          calls++;
          return http.StreamedResponse(() async* {
            for (var i = 0; i < 400; i++) {
              sent += 100000;
              yield Uint8List(100000);
              await Future<void>.delayed(Duration.zero);
            }
          }(), 200);
        }),
      );
      await s.download(resort);
      expect(s.statusOf(resort)!.error, BasemapError.busy);
      expect(s.statusOf(resort)!.done, 0);
      expect(calls, inInclusiveRange(2, 4));
      expect(sent / calls, lessThan(2.5e6));
    });

    test('B1: hängt der Anbieter, wird die Anfrage beendet und nicht vergessen',
        () async {
      for (final late in [false, true]) {
        final c = _Hanging(afterHeader: late);
        final s = BasemapStore(
          root: () async => dir,
          retryDelay: Duration.zero,
          timeout: const Duration(milliseconds: 30),
          client: () => c,
        );
        await s.download(resort);
        expect(s.statusOf(resort)!.error, BasemapError.offline);
        expect(c.opened, inInclusiveRange(2, 4));
        await pumpEventQueue();
        expect(c.open, 0, reason: 'nach dem Kopf: $late');
        expect(c.most, 2);
      }
    });

    test('B1: Anhalten stoppt ohne Fehlermeldung und lässt Geladenes stehen',
        () async {
      final s = open();
      answer = (n, _) {
        if (n == 12) s.stop(resort.id);
        return null;
      };
      await s.download(resort);
      final st = s.statusOf(resort)!;
      expect(st.error, isNull);
      expect(st.done, inInclusiveRange(9, 13));
      expect(st.complete, isFalse);
    });

    test('B1: Entfernen löscht nur diese Karte, auch während des Ladens',
        () async {
      final other = SkiResort(
        id: 'relation/2',
        name: 'Nachbar',
        box: resort.box,
        isArea: false,
        pistes: resort.pistes.take(1).toList(),
        lifts: const [],
        updatedMs: 1,
      );
      final s = open();
      await s.download(other);
      answer = (n, _) {
        if (asked.length == basemapPlan(other).length + 8) {
          unawaited(s.remove(resort.id));
        }
        return null;
      };
      await s.download(resort);
      await s.remove(resort.id);
      expect(s.statusOf(resort)!.done, 0);
      expect(s.statusOf(other)!.complete, isTrue);
      expect([for (final f in dir.listSync()) f.path.split('/').last],
          ['relation_2']);
      // Die Karte des Nachbarn gilt auch hier, soweit sie reicht.
      expect(s.pathOf(basemapPlan(other).first), isNotNull);
    });

    test('B1: „Alle Daten löschen" nimmt alle Karten mit und stoppt das Laden',
        () async {
      final s = open();
      answer = (n, _) {
        if (n == 9) ResetGate.enter();
        return null;
      };
      addTearDown(ResetGate.leave);
      final run = s.download(resort);
      await run;
      await s.wipe();
      expect(s.statusOf(resort)!.done, 0);
      expect(dir.existsSync() ? dir.listSync() : const [], isEmpty);
      dir.createSync();
    });

    test('B1: halbe Dateien von einem Absturz zählen nicht', () async {
      final t = basemapPlan(resort).first;
      final f = File('${dir.path}/way_1/${t.z}_${t.x}_${t.y}.jpg.part')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      final s = open();
      await s.ready();
      expect(s.statusOf(resort)!.done, 0);
      expect(f.existsSync(), isFalse);
    });
  });
}

/// Ein Anbieter, der nie fertig wird. Zählt, was noch offen ist.
class _Hanging extends http.BaseClient {
  _Hanging({required this.afterHeader});
  final bool afterHeader;
  int opened = 0, open = 0, most = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    opened++;
    most = math.max(most, ++open);
    final end = switch (request) {
      http.Abortable(:final abortTrigger) => abortTrigger,
      _ => null,
    };
    final gone = Completer<List<int>>();
    end?.then((_) {
      open--;
      gone.completeError(http.RequestAbortedException(request.url));
    });
    if (!afterHeader) await gone.future;
    return http.StreamedResponse(Stream.fromFuture(gone.future), 200);
  }
}
