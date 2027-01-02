// Feature 25, B1 – Erinnerung im Skigebiet: Talstationen, An/Aus, Abmelden.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/remind/ski_remind.dart';
import 'package:openstrap_edge/takt/ski/remind/ski_stations.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/booklet_fixture.dart';

ResortLift _lift(String id, double x, double y) {
  final line = lineOf([(x, y), (x, y + 1200)]);
  return ResortLift(
      id: id,
      name: id,
      liftKind: LiftKind.chair,
      lengthM: 1200,
      lines: [line]);
}

SkiResort _resort(List<ResortLift> lifts,
        {String id = 'way/1', String name = 'Gebiet', int updatedMs = 1}) =>
    SkiResort(
      id: id,
      name: name,
      box: GeoBox.of([for (final l in lifts) ...l.lines.first])!,
      isArea: true,
      pistes: const [],
      lifts: lifts,
      updatedMs: updatedMs,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Talstationen', () {
    test('B1: gewacht wird unten am Lift, nicht oben und nicht ums Gebiet', () {
      final s = skiStations([
        _resort([_lift('a', 0, 0), _lift('b', 5000, 300)], name: 'Nord'),
      ]);
      expect(s, hasLength(2));
      expect(s.first.resort, 'Nord');
      final valley = lineOf([(0, 0)]).single, top = lineOf([(0, 1200)]).single;
      expect(geoDist(s.first.at, valley), lessThan(1));
      expect(geoDist(s.first.at, valley), lessThan(s.first.radiusM));
      expect(geoDist(s.first.at, top), greaterThan(s.first.radiusM));
      expect(s.first.radiusM, inInclusiveRange(150, 400));
    });

    test('B1: Lifte an derselben Talstation zählen einmal und liegen alle '
        'im Kreis', () {
      final lifts = [_lift('a', 0, 0), _lift('b', 120, 0), _lift('c', 0, 90)];
      final s = skiStations([_resort(lifts)]);
      expect(s, hasLength(1));
      for (final l in lifts) {
        expect(geoDist(s.single.at, l.lines.first.first) + 150,
            lessThan(s.single.radiusM));
      }
    });

    test('B1: Android erlaubt 100 Orte; auch 400 Lifte passen, keiner fällt '
        'heraus', () {
      final lifts = [
        for (var i = 0; i < 400; i++)
          _lift('l$i', (i % 20) * 400, (i ~/ 20) * 400),
      ];
      final s = skiStations([_resort(lifts)]);
      expect(s.length, inInclusiveRange(20, kMaxStations));
      expect(kMaxStations, lessThan(100));
      for (final l in lifts) {
        expect(
            s.any((x) => geoDist(x.at, l.lines.first.first) < x.radiusM), isTrue);
      }
    });

    test('B1: ohne Lifte gibt es nichts zu bewachen', () {
      expect(skiStations(const []), isEmpty);
    });

    test('B1: bei mehrteiligem Lift wird die Talstation bewacht, auch wenn '
        'die obere Sektion vorn steht', () {
      // K2: Sektion 2 (Mittelstation → Berg) steht vor Sektion 1 (Tal → Mitte).
      final upper = lineOf([(0, 1000), (0, 2000)]);
      final lower = lineOf([(0, 0), (0, 1000)]);
      final multi = ResortLift(
        id: 'bahn',
        name: 'Bahn',
        liftKind: LiftKind.gondola,
        lengthM: 2000,
        lines: [upper, lower],
      );
      final s = skiStations([_resort([multi])]);
      expect(s, hasLength(1));
      expect(geoDist(s.single.at, lower.first), lessThan(1));
      expect(geoDist(s.single.at, upper.first), greaterThan(500));
    });
  });

  group('An und aus', () {
    final calls = <MethodCall>[];
    late Directory temp;
    late String db;
    Object? armed, setAnswer;
    final taps = <String>[];
    var permission = 3; // immer
    var notifications = true;

    List<Object?> stationsOf(MethodCall c) =>
        (c.arguments as Map)['stations'] as List;
    List<String> names() => [for (final c in calls) c.method];

    setUpAll(() => SharedPreferences.setMockInitialValues({}));

    setUp(() async {
      calls.clear();
      armed = false;
      setAnswer = true;
      permission = 3;
      notifications = true;
      bookletIsolates = false;
      await Prefs.ensureLoaded();
      await (await SharedPreferences.getInstance()).clear();
      temp = await Directory.systemTemp.createTemp('takt_remind');
      db = LocalDb.dbName;
      sqfliteFfiInit();
      await LocalDb.close();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = path.join(temp.path, 'r.db');
      BasemapStore.instance = BasemapStore(root: () async => temp);
      final m = TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(const MethodChannel('takt/ski_fence'),
          (c) async {
        calls.add(c);
        return switch (c.method) {
          'armed' => armed,
          'set' => setAnswer,
          'takeTap' => taps.isEmpty ? null : taps.removeAt(0),
          _ => null,
        };
      });
      m.setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'),
          (c) async => switch (c.method) {
                'checkPermission' || 'requestPermission' => permission,
                'isLocationServiceEnabled' => true,
                'getLocationAccuracy' => 1,
                _ => null,
              });
      SkiRemind.debugNotifications = () async => notifications;
    });

    tearDown(() async {
      SkiRemind.debugNotifications = null;
      bookletIsolates = true;
      await LocalDb.close();
      LocalDb.dbName = db;
      BasemapStore.instance = BasemapStore();
      await temp.delete(recursive: true);
    });

    test('B1: ab Werk aus; ein geladenes Gebiet meldet nichts an', () async {
      expect(SkiRemind.on, isFalse);
      await BookletStore.install(_resort([_lift('a', 0, 0)]));
      await BookletStore.idle;
      expect(calls, isEmpty);
    });

    test('B1: einschalten meldet die Talstationen an, ausschalten ab',
        () async {
      await BookletStore.install(_resort([_lift('a', 0, 0)], name: 'Nord'));
      expect(await SkiRemind.turnOn(), isNull);
      expect(SkiRemind.on, isTrue);
      final sent = stationsOf(calls.singleWhere((c) => c.method == 'set'));
      expect((sent.single as Map)['name'], 'Nord');
      expect((sent.single as Map)['lat'], isA<double>());

      calls.clear();
      await SkiRemind.turnOff();
      expect(SkiRemind.on, isFalse);
      expect(names(), ['clear']);
    });

    test('B1: neues Gebiet, neue Karte und Entfernen ziehen nach; sonst wird '
        'nicht neu angemeldet', () async {
      await BookletStore.install(_resort([_lift('a', 0, 0)]));
      await SkiRemind.turnOn();
      armed = true;
      calls.clear();
      expect(await SkiRemind.sync(), isNull);
      expect(names(), isNot(contains('set')));

      await BookletStore.install(
          _resort([_lift('b', 9000, 0)], id: 'way/2', name: 'Süd'));
      expect(stationsOf(calls.lastWhere((c) => c.method == 'set')),
          hasLength(2));

      calls.clear();
      await BookletStore.remove('way/2');
      expect(stationsOf(calls.lastWhere((c) => c.method == 'set')),
          hasLength(1));

      // Android hat die Orte vergessen (Neustart, Standort aus).
      calls.clear();
      armed = false;
      await SkiRemind.sync();
      expect(names(), contains('set'));
    });

    test('B1: der Tipp auf die Nachricht bleibt, bis ihn jemand einlöst, und '
        'zählt dann einmal', () async {
      expect(await SkiRemind.tapped(), isNull);
      expect(SkiRemind.claimTap(), isFalse);
      taps.add('start');
      // Beim Hochfahren baut sich der Startbildschirm neu auf: Der erste
      // fragt, verschwindet, und der zweite muss ihn noch sehen.
      expect(await SkiRemind.tapped(), 'start');
      expect(await SkiRemind.tapped(), 'start');
      expect(SkiRemind.claimTap(), isTrue);
      expect(SkiRemind.claimTap(), isFalse);
      expect(await SkiRemind.tapped(), isNull);
    });

    test('B1: ohne „Immer", ohne Nachrichten oder bei Absage sagt Takt, woran '
        'es hängt', () async {
      await BookletStore.install(_resort([_lift('a', 0, 0)]));
      permission = 2; // nur während der Nutzung
      expect(await SkiRemind.turnOn(), RemindIssue.permission);
      expect(names(), ['askAlways']);

      permission = 3;
      notifications = false;
      expect(await SkiRemind.sync(), RemindIssue.notifications);

      notifications = true;
      armed = false;
      setAnswer = false;
      expect(await SkiRemind.sync(), RemindIssue.refused);
      setAnswer = true;
      expect(await SkiRemind.sync(), isNull);
    });
  });
}
