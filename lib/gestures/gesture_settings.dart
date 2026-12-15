// gesture_settings.dart — the persisted band-gesture → action mapping, plus the
// per-platform set of supported actions. Same persistence pattern as ThemeController
// (SharedPreferences) and same ChangeNotifier shape so the settings UI rebuilds and
// the dispatcher reads a live value.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform/device_actions.dart';
import 'device_action.dart';

class GestureSettings extends ChangeNotifier {
  static const _kDoubleTap = 'gesture_double_tap';
  static const _kRequireDoubleConfirm = 'gesture_double_tap_confirm';

  /// What a double-tap currently does. Defaults to nothing — opt-in, so we never
  /// surprise a user (or pay the iOS bg keep-alive cost) until they pick an action.
  DeviceAction doubleTap = DeviceAction.none;

  /// TAKT: Fehlalarm-Schutz (z. B. beim Radfahren über Bodenwellen): erfordert
  /// zwei Doppeltip-Events kurz hintereinander (0,4–4,5 s Abstand), weil die
  /// WHOOP-Firmware nur `EventId.doubleTap` (14) und keine Einzel-/Dreifachtaps sendet.
  bool requireDoubleConfirm = false;
  bool _hasExplicitConfirmChoice = false;
  bool _disposed = false;
  bool get hasExplicitConfirmChoice => _hasExplicitConfirmChoice;

  /// Actions offerable on THIS platform: `none` always, plus whatever native says
  /// it can do. Until bootstrap() runs we only know `none`.
  Set<DeviceAction> supported = {DeviceAction.none};

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Load the saved mapping and query native capabilities. Call once at startup.
  Future<void> bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    doubleTap = DeviceActionX.fromId(prefs.getString(_kDoubleTap)) ?? DeviceAction.none;

    final caps = await DeviceActions.capabilities();
    if (_disposed) return;
    supported = {
      DeviceAction.none,
      // In-app actions act on our own app, so they're offerable everywhere.
      ...DeviceAction.values.where((a) => a.isInApp),
      // Native actions: only what this platform reported it can do.
      ...caps.map(DeviceActionX.fromId).whereType<DeviceAction>(),
    };

    // If a previously-chosen action isn't supported here (e.g. settings synced from
    // an Android backup onto an iPhone), fall back to none rather than silently
    // mapping to something unsupported.
    if (!supported.contains(doubleTap)) {
      doubleTap = DeviceAction.none;
      await prefs.setString(_kDoubleTap, doubleTap.id);
      if (_disposed) return;
    }

    if (prefs.containsKey(_kRequireDoubleConfirm)) {
      _hasExplicitConfirmChoice = true;
      requireDoubleConfirm = prefs.getBool(_kRequireDoubleConfirm) ?? false;
    } else {
      _hasExplicitConfirmChoice = false;
      requireDoubleConfirm = doubleTap == DeviceAction.ringPhone;
    }
    notifyListeners();
  }

  Future<void> setDoubleTap(DeviceAction action) async {
    if (_disposed || action == doubleTap) return;
    doubleTap = action;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDoubleTap, doubleTap.id);
    if (!_disposed) notifyListeners();
  }

  /// TAKT: Passt den Default (2× bei `ring_phone`, sonst 1×) an die gewählte
  /// Aktion an, solange der Nutzer den Auslöser nicht selbst umgestellt hat.
  void syncDefaultConfirmForAction() {
    if (_disposed || _hasExplicitConfirmChoice) return;
    final next = doubleTap == DeviceAction.ringPhone;
    if (next == requireDoubleConfirm) return;
    requireDoubleConfirm = next;
    notifyListeners();
  }

  Future<void> setRequireDoubleConfirm(bool value) async {
    if (_disposed) return;
    _hasExplicitConfirmChoice = true;
    final changed = value != requireDoubleConfirm;
    requireDoubleConfirm = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kRequireDoubleConfirm, requireDoubleConfirm);
    if (!_disposed && changed) notifyListeners();
  }

  /// True once the user has mapped a real-time action — callers can use this to
  /// decide whether the iOS background BLE keep-alive is worth enabling.
  bool get hasActiveMapping => doubleTap != DeviceAction.none;
}
