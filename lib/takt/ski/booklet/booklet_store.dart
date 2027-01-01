// Feature 22 – Sammelheft auf dem Handy speichern und abgleichen.
//
// Einzige Stelle mit Datenbankzugriff für das Sammelheft. Alles, was schreibt,
// läuft nacheinander: Ein Abgleich nach dem Skitag und einer aus dem Heft
// kommen sich so nie in die Quere.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../../../data/db.dart';
import '../../../gps/route_models.dart';
import '../../../sync/reset_gate.dart';
import '../edit/ski_edits.dart';
import '../remind/ski_remind.dart';
import '../ski_models.dart';
import 'basemap_store.dart';
import 'booklet_models.dart';
import 'off_main.dart';
import 'piste_matcher.dart' as matcher;

const _kResorts = 'takt_ski_resorts';
const _kCheckins = 'takt_ski_checkins';
const _kOverrides = 'takt_ski_booklet_overrides';

/// So lange holt ein zweiter Tipp entfernte Handhaken in ihre Saison zurück.
const int _kUndoMs = 60 * 60 * 1000;

/// Was ein Skitag zu einem Gebiet beigetragen hat (A7).
class SkiDayInResort {
  const SkiDayInResort(this.resort, this.entries);
  final SkiResort resort;
  final List<SessionEntry> entries;
}

/// Ein Gebiet samt allem, was der Screen für jeden Zeitraum braucht.
class BookletData {
  const BookletData(this.resort, this.checkins, this.overrides);
  final SkiResort resort;
  final List<BookletCheckin> checkins;
  final List<BookletOverride> overrides;

  ResortProgress progress(SkiSeason? season) => ResortProgress.build(
        resort: resort,
        checkins: checkins,
        overrides: overrides,
        season: season,
      );

  /// Saisons mit Einträgen, neueste zuerst.
  List<SkiSeason> get seasons => {
        for (final c in checkins) c.season,
        for (final o in overrides)
          if (o.state == OverrideState.checked) o.season,
      }.toList()
        ..sort((a, b) => b.compareTo(a));
}

typedef _Session = ({String id, int fromMs, int toMs});

abstract final class BookletStore {
  /// Zählt bei jeder Änderung hoch, damit offene Screens neu laden.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static Future<void> _tail = Future.value();

  static Future<T> _serial<T>(Future<T> Function() job) {
    final done = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        done.complete(await job());
      } catch (e, st) {
        done.completeError(e, st);
      }
    });
    return done.future;
  }

  // ── Lesen ────────────────────────────────────────────────────────────────

  static Future<int> resortCount() async =>
      Sqflite.firstIntValue(await (await LocalDb.instance)
          .rawQuery('SELECT COUNT(*) FROM $_kResorts')) ??
      0;

  /// Kennung und Name aller Gebiete, das zuletzt befahrene zuerst.
  static Future<List<({String id, String name})>> resortList() async => [
        for (final r in await (await LocalDb.instance).rawQuery(
          'SELECT r.id, r.name, MAX(c.ts_ms) AS last FROM $_kResorts r '
          'LEFT JOIN $_kCheckins c ON c.resort_id = r.id GROUP BY r.id '
          'ORDER BY last IS NULL, last DESC, r.name COLLATE NOCASE',
        ))
          (id: r['id'] as String, name: r['name'] as String),
      ];

  /// Ändert sich mit jedem geladenen, aktualisierten oder entfernten Gebiet.
  static Future<String> mapStamp() async => [
        for (final r in await (await LocalDb.instance).query(_kResorts,
            columns: ['id', 'updated_ts'], orderBy: 'id'))
          '${r['id']}@${r['updated_ts']}',
      ].join(',');

  /// Fertig, sobald alle bisher angestoßenen Abgleiche durch sind.
  static Future<void> get idle => _tail;

  static Future<List<SkiResort>> resorts() async {
    final rows = await (await LocalDb.instance)
        .query(_kResorts, orderBy: 'name COLLATE NOCASE, id');
    return offMain(() => _decode(rows));
  }

  static Future<SkiResort?> resort(String id) async {
    final rows = await (await LocalDb.instance)
        .query(_kResorts, where: 'id = ?', whereArgs: [id]);
    return (await offMain(() => _decode(rows))).firstOrNull;
  }

  static List<SkiResort> _decode(List<Map<String, Object?>> rows) => [
        for (final r in rows)
          ?SkiResort.decode(
            id: r['id'] as String,
            name: r['name'] as String,
            boxJson: r['bbox_json'] as String,
            payloadJson: r['payload_json'] as String,
            updatedMs: (r['updated_ts'] as num).toInt(),
          ),
      ];

  /// Alles zu einem Gebiet. Hat sich die Karte seit [old] nicht geändert,
  /// wird sie nicht noch einmal ausgepackt.
  static Future<BookletData?> data(String resortId, {BookletData? old}) async {
    final keep = old?.resort.id == resortId
        ? await (await LocalDb.instance).query(_kResorts,
            columns: ['id'],
            where: 'id = ? AND updated_ts = ?',
            whereArgs: [resortId, old!.resort.updatedMs])
        : const <Object>[];
    final r = keep.isNotEmpty ? old!.resort : await resort(resortId);
    return r == null
        ? null
        : BookletData(r, await checkins(resortId), await overrides(resortId));
  }

  /// Treffer aus Skitagen. Wurde die Sportart nachträglich geändert, zählt der
  /// Tag sofort nicht mehr, auch bevor ein Abgleich aufräumt.
  static Future<List<BookletCheckin>> checkins(String resortId) async => [
        for (final r in await (await LocalDb.instance).rawQuery(
            'SELECT c.*, s.type AS sport FROM $_kCheckins c '
            'JOIN sessions s ON s.id = c.session_id '
            'WHERE c.resort_id = ? ORDER BY c.ts_ms',
            [resortId]))
          if ((_kind(r['item_kind']), isSkiSport(r['sport'] as String?))
              case (final kind?, true))
            BookletCheckin(
              kind: kind,
              itemId: r['item_id'] as String,
              sessionId: r['session_id'] as String,
              runIndex: (r['run_index'] as num).toInt(),
              tsMs: (r['ts_ms'] as num).toInt(),
              maxSpeedMps: (r['max_speed_mps'] as num?)?.toDouble(),
              durationMs: (r['duration_ms'] as num?)?.toInt(),
            ),
      ];

  static Future<List<BookletOverride>> overrides(String resortId) async => [
        for (final r in await (await LocalDb.instance)
            .query(_kOverrides, where: 'resort_id = ?', whereArgs: [resortId]))
          if ((
            _kind(r['item_kind']),
            SkiSeason.parse(r['season'] as String?),
            OverrideState.values.asNameMap()[r['state']],
          )
              case (final kind?, final season?, final state?))
            BookletOverride(
              kind: kind,
              itemId: r['item_id'] as String,
              season: season,
              state: state,
              updatedMs: (r['updated_ts'] as num).toInt(),
            ),
      ];

  static BookletKind? _kind(Object? raw) =>
      BookletKind.values.asNameMap()[raw];

  static Future<ResortProgress> progress(SkiResort r,
          {SkiSeason? season}) async =>
      BookletData(r, await checkins(r.id), await overrides(r.id))
          .progress(season);

  /// Treffer eines Skitags je Gebiet, das Gebiet mit den meisten zuerst.
  static Future<List<SkiDayInResort>> sessionDay(String sessionId) async {
    final ids = await (await LocalDb.instance).rawQuery(
      'SELECT resort_id, COUNT(*) AS n FROM $_kCheckins '
      'WHERE session_id = ? GROUP BY resort_id ORDER BY n DESC, resort_id',
      [sessionId],
    );
    final out = <SkiDayInResort>[];
    for (final row in ids) {
      final d = await data(row['resort_id'] as String);
      if (d == null) continue;
      final entries = sessionEntries(
        resort: d.resort,
        sessionId: sessionId,
        checkins: d.checkins,
        overrides: d.overrides,
      );
      if (entries.isNotEmpty) out.add(SkiDayInResort(d.resort, entries));
    }
    return out;
  }

  /// Startpunkt des letzten Skitags, für die Suche in der Nähe.
  static Future<GeoPt?> lastSkiPlace() async {
    final db = await LocalDb.instance;
    for (final s in (await _sessions(db)).reversed) {
      final p = await db.query('workout_route',
          columns: ['lat', 'lng'],
          where: 'session_id = ? AND ts_ms >= ? AND ts_ms <= ?',
          whereArgs: [s.id, s.fromMs, s.toMs],
          orderBy: 'seq',
          limit: 1);
      if (p.isEmpty) continue;
      return (
        lat: (p.first['lat'] as num).toDouble(),
        lng: (p.first['lng'] as num).toDouble(),
      );
    }
    return null;
  }

  // ── Schreiben ────────────────────────────────────────────────────────────

  /// Speichert ein geladenes oder aktualisiertes Gebiet und gleicht alle
  /// Skitage damit ab. Handkorrekturen bleiben.
  static Future<void> install(SkiResort r) => _serial(() async {
        final gate = ResetGate.generation;
        final db = await LocalDb.instance;
        final payload = await offMain(r.encodePayload);
        if (ResetGate.changedSince(gate)) return;
        await db.insert(
          _kResorts,
          {
            'id': r.id,
            'name': r.name,
            'bbox_json': jsonEncode(r.box.toJson()),
            'payload_json': payload,
            'updated_ts': r.updatedMs,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        revision.value++;
        await _match([r], await _sessions(db), gate, prune: true);
        // Feature 25 (B1): Die Erinnerung kennt ab jetzt auch dieses Gebiet.
        await SkiRemind.sync();
      });

  static Future<void> remove(String resortId) => _serial(() async {
        await (await LocalDb.instance).transaction((txn) async {
          await txn
              .delete(_kResorts, where: 'id = ?', whereArgs: [resortId]);
          for (final t in const [_kCheckins, _kOverrides]) {
            await txn.delete(t, where: 'resort_id = ?', whereArgs: [resortId]);
          }
        });
        revision.value++;
        // Feature 23: Das Kartenbild liegt in Dateien daneben.
        await BasemapStore.instance.remove(resortId);
        await SkiRemind.sync();
      });

  /// Gleicht alle Skitage mit allen Gebieten (oder nur [resortId]) ab.
  static Future<void> matchAll({String? resortId}) => _serial(() async {
        final gate = ResetGate.generation;
        final list = resortId == null
            ? await resorts()
            : [?await resort(resortId)];
        await _match(list, await _sessions(await LocalDb.instance), gate,
            prune: true);
      });

  /// Gleicht einen einzelnen Skitag ab. [silent]: ohne offene Screens zu
  /// wecken, für den, der selbst auf das Ergebnis wartet.
  static Future<void> matchSession(String sessionId, {bool silent = false}) =>
      _serial(() async {
        final gate = ResetGate.generation;
        final own = [
          for (final s in await _sessions(await LocalDb.instance))
            if (s.id == sessionId) s,
        ];
        if (own.isEmpty) return;
        await _match(await resorts(), own, gate, silent: silent);
      });

  /// Setzt ([state]) oder löscht (`null`) die Handkorrektur für eine Saison.
  static Future<void> setOverride(
    String resortId,
    BookletItem item,
    SkiSeason season,
    OverrideState? state, {
    DateTime? now,
  }) =>
      _serial(() async {
        await _writeOverride(await LocalDb.instance, resortId, item, season,
            state, (now ?? DateTime.now()).millisecondsSinceEpoch);
        revision.value++;
      });

  static Future<void> _writeOverride(
    DatabaseExecutor db,
    String resortId,
    BookletItem item,
    SkiSeason season,
    OverrideState? state,
    int nowMs,
  ) async {
    if (state == null) {
      await db.delete(
        _kOverrides,
        where: 'resort_id = ? AND item_kind = ? AND item_id = ? AND season = ?',
        whereArgs: [resortId, item.kind.name, item.id, season.label],
      );
    } else {
      await db.insert(
        _kOverrides,
        {
          'resort_id': resortId,
          'item_kind': item.kind.name,
          'item_id': item.id,
          'season': season.label,
          'state': state.name,
          'updated_ts': nowMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// Ein Tipp auf den Haken (A4). [season] `null` = „Alle Zeiten".
  ///
  /// Offen → von Hand abgehakt. Von Hand abgehakt → wieder offen. Per GPS
  /// erkannt → ausgeblendet. Ausgeblendet → die erkannten Fahrten zählen
  /// wieder. Über „Alle Zeiten" entfernte Handhaken merkt sich das Heft, damit
  /// ein zweiter Tipp kurz danach jeden in seine Saison zurückholt.
  static Future<void> toggle(
    SkiResort r,
    BookletItem item,
    SkiSeason? season, {
    DateTime? now,
  }) =>
      _serial(() async {
        final at = now ?? DateTime.now();
        final d = BookletData(r, await checkins(r.id), await overrides(r.id));
        final p = d.progress(season).of(item);
        final own = [
          for (final o in d.overrides)
            if (o.kind == item.kind &&
                o.itemId == item.id &&
                (season == null || o.season == season))
              o,
        ];
        final hit = {
          for (final c in d.checkins)
            if (c.kind == item.kind &&
                c.itemId == item.id &&
                (season == null || c.season == season))
              c.season,
        };
        final next = <SkiSeason, OverrideState?>{};
        if (p.done) {
          for (final o in own) {
            if (o.state == OverrideState.checked) {
              next[o.season] = season == null ? OverrideState.removed : null;
            }
          }
          for (final s in hit) {
            next[s] = OverrideState.dismissed;
          }
        } else {
          for (final o in own) {
            if (p.hiddenRides > 0 && hit.contains(o.season)) {
              next[o.season] = null;
            } else if (season == null &&
                o.state == OverrideState.removed &&
                at.millisecondsSinceEpoch - o.updatedMs < _kUndoMs) {
              next[o.season] = OverrideState.checked;
            }
          }
          if (next.isEmpty) {
            next[season ?? SkiSeason.of(at)] = OverrideState.checked;
          }
        }
        await (await LocalDb.instance).transaction((txn) async {
          for (final MapEntry(key: s, value: state) in next.entries) {
            await _writeOverride(
                txn, r.id, item, s, state, at.millisecondsSinceEpoch);
          }
        });
        revision.value++;
      });

  // ── Abgleich ─────────────────────────────────────────────────────────────

  /// Fertige Skitage, ältester zuerst.
  static Future<List<_Session>> _sessions(Database db) async => [
        for (final r in await db.query('sessions',
            columns: ['id', 'start_ts', 'end_ts', 'type'],
            where: "status = 'done' AND start_ts IS NOT NULL",
            orderBy: 'start_ts'))
          if (isSkiSport(r['type'] as String?))
            (
              id: r['id'] as String,
              fromMs: (r['start_ts'] as num).toInt() * 1000 - kSkiClipPadMs,
              toMs: r['end_ts'] == null
                  ? 1 << 52
                  : (r['end_ts'] as num).toInt() * 1000 + kSkiClipPadMs,
            ),
      ];

  static Future<void> _match(
    List<SkiResort> resorts,
    List<_Session> sessions,
    int gate, {
    bool prune = false,
    bool silent = false,
  }) async {
    if (resorts.isEmpty) return;
    final db = await LocalDb.instance;
    for (final s in sessions) {
      final box = await _routeBox(db, s);
      // Ohne gespeicherte Spur gibt es nichts neu zu rechnen: Was da ist,
      // bleibt stehen.
      if (box == null) continue;
      final near = [
        for (final r in resorts)
          if (r.box.grow(200).overlaps(box)) r,
      ];
      final found = near.isEmpty
          ? const <String, List<BookletCheckin>>{}
          : await _compute(s, near);
      await db.transaction((txn) async {
        if (ResetGate.changedSince(gate)) return;
        // Während der Rechnung kann die Session oder das Gebiet gelöscht
        // worden sein.
        if (!await _exists(txn, 'sessions', s.id)) return;
        for (final r in resorts) {
          if (!await _exists(txn, _kResorts, r.id)) continue;
          await txn.delete(_kCheckins,
              where: 'resort_id = ? AND session_id = ?',
              whereArgs: [r.id, s.id]);
          for (final c in found[r.id] ?? const <BookletCheckin>[]) {
            await txn.insert(
              _kCheckins,
              {
                'resort_id': r.id,
                'item_kind': c.kind.name,
                'item_id': c.itemId,
                'session_id': c.sessionId,
                'run_index': c.runIndex,
                'ts_ms': c.tsMs,
                'max_speed_mps': c.maxSpeedMps,
                'duration_ms': c.durationMs,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      });
    }
    if (prune && !ResetGate.changedSince(gate)) {
      await _prune(db, resorts, {for (final s in sessions) s.id});
    }
    if (!silent) revision.value++;
  }

  static Future<bool> _exists(
          DatabaseExecutor db, String table, String id) async =>
      (await db.query(table,
              columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1))
          .isNotEmpty;

  /// Kein Skitag mehr (Sportart geändert) oder Piste aus der Karte
  /// verschwunden: Treffer entfernen.
  static Future<void> _prune(
      Database db, List<SkiResort> resorts, Set<String> sessions) async {
    await db.transaction((txn) async {
      for (final r in resorts) {
        final items = {
          for (final p in r.pistes) (BookletKind.piste.name, p.id),
          for (final l in r.lifts) (BookletKind.lift.name, l.id),
        };
        final rows = await txn.rawQuery(
          'SELECT DISTINCT item_kind, item_id, session_id FROM $_kCheckins '
          'WHERE resort_id = ?',
          [r.id],
        );
        for (final row in rows) {
          if (sessions.contains(row['session_id']) &&
              items.contains((row['item_kind'], row['item_id']))) {
            continue;
          }
          await txn.delete(_kCheckins,
              where: 'resort_id = ? AND item_kind = ? AND item_id = ? '
                  'AND session_id = ?',
              whereArgs: [
                r.id,
                row['item_kind'],
                row['item_id'],
                row['session_id'],
              ]);
        }
      }
    });
  }

  static Future<GeoBox?> _routeBox(Database db, _Session s) async {
    final r = (await db.rawQuery(
      'SELECT MIN(lat) a, MIN(lng) b, MAX(lat) c, MAX(lng) d, COUNT(*) n '
      'FROM workout_route WHERE session_id = ? AND ts_ms >= ? AND ts_ms <= ?',
      [s.id, s.fromMs, s.toMs],
    ))
        .first;
    if ((r['n'] as num) < 2) return null;
    return GeoBox.fromJson([r['a'], r['b'], r['c'], r['d']]);
  }

  static Future<Map<String, List<BookletCheckin>>> _compute(
      _Session s, List<SkiResort> resorts) async {
    final rows = await skiRouteRows(s.id, s.fromMs, s.toMs);
    final raw = await skiExtrasRaw(s.id);
    final id = s.id;
    return offMain(() {
      final telemetry = decodeSkiExtras(raw);
      final points =
          keptPoints([for (final r in rows) RoutePoint.fromRow(r)], telemetry);
      return {
        for (final r in resorts)
          r.id: matcher.matchSession(
            resort: r,
            sessionId: id,
            points: points,
            telemetry: telemetry,
            pausesMs: telemetry?.pausesMs ?? const [],
          ),
      };
    });
  }
}
