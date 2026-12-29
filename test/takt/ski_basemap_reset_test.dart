// Feature 23, B1: „Alle Daten löschen" nimmt auch das Kartenbild mit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_store.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('B1: „Alle Daten löschen" entfernt die Karten vom Handy', () async {
    final temp = await Directory.systemTemp.createTemp('takt_karte_reset');
    final paths = PathProviderPlatform.instance, db = LocalDb.dbName;
    PathProviderPlatform.instance = _Paths(temp.path);
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    await LocalDb.close();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = '${temp.path}/reset.db';
    BasemapStore.instance = BasemapStore();
    final app = AppState.forTesting();
    addTearDown(() async {
      app.dispose();
      await LocalDb.close();
      LocalDb.dbName = db;
      PathProviderPlatform.instance = paths;
      BasemapStore.instance = BasemapStore();
      await temp.delete(recursive: true);
    });
    // Dort, wo die App sie wirklich ablegt.
    final tile = File('${temp.path}/takt_basemap/way_1/12_2200_1436.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    await LocalDb.instance;

    await app.resetAllData();
    expect(tile.existsSync(), isFalse);
    expect(tile.parent.existsSync(), isFalse);
  });
}
