// Feature 23: Kartenbild für Widget-Tests, mit echten Dateien in einem
// Wegwerf-Ordner und einem Anbieter, der nur mitschreibt.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_layer.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_tiles.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';

/// 8×8 Pixel, einfarbig grau.
final Uint8List greyJpeg = base64Decode(
    '/9j/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAA'
    'A6ABAAMAAAABAAEAAKACAAQAAAABAAAACKADAAQAAAABAAAACAAAAAD/7QA4UGhvdG9zaG9wIDMu'
    'MAA4QklNBAQAAAAAAAA4QklNBCUAAAAAABDUHYzZjwCyBOmACZjs+EJ+/8AAEQgACAAIAwEiAAIR'
    'AQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAAB'
    'fQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5'
    'OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeo'
    'qaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMB'
    'AQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYS'
    'QVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNU'
    'VVZXWFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5'
    'usLDxMXGx8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMAAgICAgICAwICAwUDAwMF'
    'BgUFBQUGCAYGBgYGCAoICAgICAgKCgoKCgoKCgwMDAwMDA4ODg4ODw8PDw8PDw8PD//bAEMBAgIC'
    'BAQEBwQEBxALCQsQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ'
    'EBAQEP/dAAQAAf/aAAwDAQACEQMRAD8A9AooooA//9k=');

class FakeBasemap {
  FakeBasemap() {
    BasemapImages.instance = BasemapImages();
    BasemapStore.instance = store = BasemapStore(
      root: () async => dir,
      retryDelay: Duration.zero,
      client: () => MockClient((r) async {
        asked.add(r.url);
        return offline
            ? throw const SocketException('weg')
            : http.Response.bytes(greyJpeg, 200);
      }),
    );
    addTearDown(() {
      BasemapStore.instance = BasemapStore();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  }

  final dir = Directory.systemTemp.createTempSync('takt_karte_ui');
  final asked = <Uri>[];
  bool offline = false;
  late final BasemapStore store;

  /// Legt die Karte für [r] bereit, als wäre sie früher geladen worden.
  Future<void> load(WidgetTester t, SkiResort r,
      {Uint8List Function(TileId t)? image}) async {
    await t.runAsync(() async {
      final f = Directory('${dir.path}/${r.id.replaceAll('/', '_')}')
        ..createSync(recursive: true);
      for (final x in basemapPlan(r)) {
        File('${f.path}/${x.z}_${x.x}_${x.y}.jpg')
            .writeAsBytesSync(image?.call(x) ?? greyJpeg);
      }
      await store.ready();
    });
  }

  /// Wartet, bis das Laden von [r] zu Ende ist.
  Future<void> finish(WidgetTester t, SkiResort r) =>
      until(t, () => !store.statusOf(r)!.running);

  /// Wartet auf [done], auch wenn der Rechner gerade viel zu tun hat.
  static Future<void> until(WidgetTester t, bool Function() done) async {
    final clock = Stopwatch()..start();
    while (!done() && clock.elapsed < const Duration(seconds: 20)) {
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pump();
    }
    await settle(t, rounds: 4);
  }

  /// Lässt echte Dateizugriffe und das Entpacken der Bilder durch.
  static Future<void> settle(WidgetTester t, {int rounds = 12}) async {
    for (var i = 0; i < rounds; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 20));
    }
  }
}

Future<Uint8List> solidPng(Color c) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawColor(c, BlendMode.src);
  final img = await rec.endRecording().toImage(64, 64);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!
      .buffer
      .asUint8List();
}
