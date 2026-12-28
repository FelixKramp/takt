// Feature 22 – Saison, Fortschritt, Handkorrektur, Bestzeit (A4, A5, A7, A9).
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';

import 'support/booklet_fixture.dart';

ResortPiste _p(String id, PisteDifficulty d) => ResortPiste(
      id: id,
      ref: id,
      name: 'Piste $id',
      difficulty: d,
      lengthM: 1000,
      lines: [
        lineOf([(0, 1000), (0, 0)]),
      ],
      paths: const [
        [0],
      ],
    );

final _resort = SkiResort(
  id: 'way/1',
  name: 'Testberg',
  box: const GeoBox(47.2, 13.3, 47.4, 13.5),
  isArea: true,
  pistes: [
    _p('a', PisteDifficulty.blue),
    _p('b', PisteDifficulty.red),
    _p('c', PisteDifficulty.red),
  ],
  lifts: [
    ResortLift(
      id: 'l1',
      name: 'Bahn',
      liftKind: LiftKind.gondola,
      lengthM: 900,
      lines: [
        lineOf([(0, 0), (0, 900)]),
      ],
    ),
  ],
  updatedMs: 0,
);

int _ms(int y, int m, int d, [int h = 10]) =>
    DateTime(y, m, d, h).millisecondsSinceEpoch;

BookletCheckin _c(String id, int ts,
        {String session = 's1', int? ms, double? v, int run = 1}) =>
    BookletCheckin(
      kind: BookletKind.piste,
      itemId: id,
      sessionId: session,
      runIndex: run,
      tsMs: ts,
      durationMs: ms,
      maxSpeedMps: v,
    );

BookletOverride _o(String id, OverrideState s, int ts, [int year = 2026]) =>
    BookletOverride(
      kind: BookletKind.piste,
      itemId: id,
      season: SkiSeason(year),
      state: s,
      updatedMs: ts,
    );

void main() {
  test('A5: Skisaison läuft vom 1. Oktober bis 30. September', () {
    expect(SkiSeason.of(DateTime(2026, 9, 30)).label, '2025/26');
    expect(SkiSeason.of(DateTime(2026, 10, 1)).label, '2026/27');
    expect(SkiSeason.of(DateTime(2099, 12, 1)).label, '2099/00');
    expect(SkiSeason.parse('2026/27'), const SkiSeason(2026));
    expect(SkiSeason.parse('quatsch'), isNull);
  });

  test('A5: Fortschritt je Saison und über alle Zeiten', () {
    final checkins = [
      _c('a', _ms(2026, 12, 27), v: 14),
      _c('a', _ms(2026, 2, 1), session: 's0', v: 20),
      _c('b', _ms(2026, 2, 1), session: 's0'),
    ];
    final now = ResortProgress.build(
        resort: _resort,
        checkins: checkins,
        overrides: const [],
        season: const SkiSeason(2026));
    expect((now.pistes.done, now.pistes.total), (1, 3));
    expect(now.of(_resort.pistes[0]).bestSpeedMps, 14);
    expect(now.byDifficulty[PisteDifficulty.red]!.done, 0);
    expect(now.byDifficulty[PisteDifficulty.red]!.total, 2);

    final all = ResortProgress.build(
        resort: _resort, checkins: checkins, overrides: const []);
    expect(all.pistes.done, 2);
    expect(all.of(_resort.pistes[0]).rides, hasLength(2));
    expect(all.of(_resort.pistes[0]).bestSpeedMps, 20);
    expect(all.of(_resort.pistes[0]).lastMs, _ms(2026, 12, 27));
  });

  test('A4: Haken von Hand zählt, ohne Tempo oder Zeit zu erfinden', () {
    final p = ResortProgress.build(
        resort: _resort,
        checkins: const [],
        overrides: [_o('c', OverrideState.checked, _ms(2026, 12, 27))],
        season: const SkiSeason(2026));
    final i = p.of(_resort.pistes[2]);
    expect(i.done, isTrue);
    expect(i.manual, isTrue);
    expect(i.rides, isEmpty);
    expect(i.bestSpeedMps, isNull);
    expect(i.best, isNull);
    expect(i.lastMs, _ms(2026, 12, 27));
  });

  test('A4: Ausgeblendeter Treffer bleibt weg, spätere echte Fahrt zählt', () {
    final ride = _c('a', _ms(2026, 12, 27, 10), ms: 60000);
    final off = [_o('a', OverrideState.dismissed, _ms(2026, 12, 27, 18))];
    final hidden = ResortProgress.build(
        resort: _resort,
        checkins: [ride],
        overrides: off,
        season: const SkiSeason(2026));
    expect(hidden.of(_resort.pistes[0]).done, isFalse);
    expect(hidden.of(_resort.pistes[0]).hiddenRides, 1);
    expect(hidden.of(_resort.pistes[0]).best, isNull);

    final later = ResortProgress.build(
        resort: _resort,
        checkins: [ride, _c('a', _ms(2026, 12, 29), session: 's2')],
        overrides: off,
        season: const SkiSeason(2026));
    expect(later.of(_resort.pistes[0]).rides.single.sessionId, 's2');
  });

  test('A9: Bestzeit ist die schnellste Fahrt, bei Gleichstand die frühere', () {
    final p = ResortProgress.build(
        resort: _resort,
        checkins: [
          _c('a', _ms(2026, 12, 25), session: 's1', ms: 95000),
          _c('a', _ms(2026, 12, 26), session: 's2', ms: 88400),
          _c('a', _ms(2026, 12, 27), session: 's3', ms: 87800),
          _c('a', _ms(2026, 12, 28), session: 's4'),
        ],
        overrides: const []);
    final i = p.of(_resort.pistes[0]);
    expect(i.timed, hasLength(3));
    expect(i.best!.sessionId, 's2', reason: 'beide zeigen 1:28');
    expect(i.best!.durationSec, 88);
  });

  group('A7/A9: Beitrag eines Skitags', () {
    List<SessionEntry> day(String id, List<BookletCheckin> c,
            [List<BookletOverride> o = const []]) =>
        sessionEntries(
            resort: _resort, sessionId: id, checkins: c, overrides: o);

    test('A7: neu nur beim ersten Mal in der Saison', () {
      final c = [
        _c('a', _ms(2026, 2, 1), session: 's0'),
        _c('a', _ms(2026, 12, 26), session: 's1'),
        _c('a', _ms(2026, 12, 27), session: 's2'),
        _c('b', _ms(2026, 12, 27, 11), session: 's2'),
      ];
      expect(day('s1', c).single.isNew, isTrue);
      expect(day('s2', c).map((e) => (e.item.id, e.isNew)),
          [('a', false), ('b', true)]);
    });

    test('A9: neue Bestzeit erst ab der zweiten gestoppten Fahrt', () {
      final c = [
        _c('a', _ms(2026, 12, 26), session: 's1', ms: 95000),
        _c('a', _ms(2026, 12, 27), session: 's2', ms: 91000),
        _c('a', _ms(2026, 12, 28), session: 's3', ms: 91300),
      ];
      expect(day('s1', c).single.newBest, isNull);
      expect(day('s2', c).single.newBest!.durationSec, 91);
      expect(day('s3', c).single.newBest, isNull,
          reason: 'gleiche angezeigte Zeit ist keine neue Bestzeit');
    });

    test('A9: zweite Fahrt am selben Tag kann die neue Bestzeit sein', () {
      final c = [
        _c('a', _ms(2026, 12, 26, 10), ms: 95000, run: 1),
        _c('a', _ms(2026, 12, 26, 11), ms: 90000, run: 2),
      ];
      expect(day('s1', c).single.newBest!.runIndex, 2);
      expect(day('s1', c).single.rides, hasLength(2));
    });

    test('A4: ausgeblendete Treffer tauchen auch am Skitag nicht auf', () {
      final c = [_c('a', _ms(2026, 12, 26), ms: 95000)];
      final o = [_o('a', OverrideState.dismissed, _ms(2026, 12, 27))];
      expect(day('s1', c, o), isEmpty);
    });
  });
}
