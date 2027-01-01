// Feature 25, B1 – Erinnerung im Skigebiet. Ab Werk aus.
//
// Takt gibt Android die Talstationen der geladenen Gebiete. Android meldet
// sich, wenn das Handy dort ein paar Minuten bleibt, auch wenn Takt nicht
// läuft. Ob und wie oft eine Nachricht kommt, entscheidet TaktSkiFence.kt.
// Der Ort des Handys kommt hier nie an und geht nirgendwohin.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../../../notify/notification_service.dart';
import '../../../state/prefs.dart';
import '../booklet/booklet_store.dart';
import '../booklet/off_main.dart';
import 'ski_stations.dart';

/// Warum die eingeschaltete Erinnerung gerade nicht kommen kann.
enum RemindIssue { locationOff, permission, notifications, refused }

abstract final class SkiRemind {
  static const _channel = MethodChannel('takt/ski_fence');
  static const _kOn = 'takt_ski_remind';
  static const _kSent = 'takt_ski_remind_sent';

  @visibleForTesting
  static Future<bool> Function()? debugNotifications;

  static bool get supported => defaultTargetPlatform == TargetPlatform.android;

  static bool get on => Prefs.getBool(_kOn, false);

  static Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } catch (_) {
      return null;
    }
  }

  /// Fragt nach dem, was fehlt, und meldet an. Null heißt: läuft.
  static Future<RemindIssue?> turnOn() async {
    Prefs.setBool(_kOn, true);
    try {
      await (debugNotifications ?? NotificationService.instance.ensurePermission)();
      // Android fragt in zwei Schritten: erst „bei Nutzung", dann „immer".
      // Beides auf einmal lehnt es ohne Nachfrage ab, deshalb der zweite
      // Schritt von Hand. Die Antwort sieht [sync], sobald Takt wieder vorn ist.
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) {
        p = await Geolocator.requestPermission();
      }
      if (p == LocationPermission.whileInUse) await _call<void>('askAlways');
    } catch (_) {
      // Was fehlt, sagt [sync].
    }
    return sync();
  }

  static Future<void> turnOff() async {
    Prefs.setBool(_kOn, false);
    await wipe();
  }

  /// Vergisst alle Orte und nimmt eine offene Nachricht weg.
  static Future<void> wipe() => _call<void>('clear');

  /// Bringt Android auf den Stand der geladenen Gebiete. Neu angemeldet wird
  /// nur bei Änderungen: Jedes Anmelden fängt das Warten von vorn an.
  static Future<RemindIssue?> sync() async {
    if (!supported || !on) return null;
    try {
      final missing = !await Geolocator.isLocationServiceEnabled()
          ? RemindIssue.locationOff
          : await Geolocator.checkPermission() != LocationPermission.always ||
                  await Geolocator.getLocationAccuracy() ==
                      LocationAccuracyStatus.reduced
              ? RemindIssue.permission
              : null;
      if (missing != null) {
        // Android lässt die Orte dann fallen: danach neu anmelden.
        Prefs.setString(_kSent, '');
        return missing;
      }
      final want = await BookletStore.mapStamp();
      if (want != Prefs.getString(_kSent, '') ||
          await _call<bool>('armed') != true) {
        final resorts = await BookletStore.resorts();
        final stations = await offMain(() => [
              for (final s in skiStations(resorts)) s.toMap(),
            ]);
        if (await _call<bool>('set', {'stations': stations}) != true) {
          return RemindIssue.refused;
        }
        Prefs.setString(_kSent, want);
      }
      final allowed =
          await (debugNotifications ?? NotificationService.instance.hasPermission)();
      return allowed ? null : RemindIssue.notifications;
    } catch (_) {
      return RemindIssue.refused;
    }
  }

  static Future<void> fix(RemindIssue i) async {
    switch (i) {
      case RemindIssue.locationOff:
        await Geolocator.openLocationSettings();
      case RemindIssue.permission:
        await Geolocator.openAppSettings();
      case RemindIssue.notifications:
        await NotificationService.instance.openSystemSettings();
      case RemindIssue.refused:
        await sync();
    }
  }

  /// Heute wird schon aufgezeichnet: keine Erinnerung mehr.
  static Future<void> recorded() => _call<void>('done');

  static String? _tap;

  /// Was in der Nachricht angetippt wurde: `start` (Knopf), `open` (Text)
  /// oder nichts. Bleibt stehen, bis es jemand einlöst.
  static Future<String?> tapped() async =>
      _tap = await _call<String>('takeTap') ?? _tap;

  /// Löst den Tipp ein, genau einmal.
  static bool claimTap() {
    final had = _tap != null;
    _tap = null;
    return had;
  }
}
