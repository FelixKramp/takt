// gesture_dispatcher.dart — turns a live band event into an action, with the guards
// that keep it safe. Wired ONLY into the foreground/live event path (AppState), never
// the headless drain (background_sync persists events but must not replay them).
//
// Two guards do the real work:
//  • Recency — a double-tap drained from the band's flash carries an OLD timestamp;
//    we refuse to act on anything that didn't happen in the last few seconds, so a
//    sync catch-up can't fire play/pause for a tap from this morning. (Only applies
//    when the band ts is plausible; a bogus RTC falls through to the debounce alone.)
//  • Debounce — the band can emit the event more than once per physical tap.

import 'dart:async' show Timer;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier, visibleForTesting;

import 'device_action.dart';
import 'gesture_settings.dart';
import '../platform/device_actions.dart';

class GestureDispatcher {
  final GestureSettings settings;
  final void Function(String line)? log;

  /// In-app action handlers (supplied by AppState). Native actions go to the
  /// platform channel instead.
  final Future<void> Function()? onMarkMoment;
  final Future<void> Function()? onWorkoutToggle;
  final Future<void> Function()? onLogWater;

  GestureDispatcher({
    required this.settings,
    this.log,
    this.onMarkMoment,
    this.onWorkoutToggle,
    this.onLogWater,
  });

  static const int _doubleTapEventId = 14; // EventId.doubleTap
  static const int _recencyWindowSec = 6; // older than this = a drained/historical tap
  static const int _plausibleAgeCapSec = 86400; // ignore the recency check if ts looks bogus
  static const int _debounceMs = 2000;
  // TAKT: Fehlalarm-Schutz (2× Doppeltippen):
  // - < 400 ms = doppeltes BLE-Echo / gleicher Stoß -> ignorieren
  // - 400..4500 ms = bewusste Bestätigung -> Aktion auslösen
  // - 3000 ms Sperre nach dem Auslösen -> ein 3. Nachklopfer stoppt den Alarm nicht sofort
  static const int _confirmMinGapMs = 400;
  static const int _confirmMaxGapMs = 4500;
  static const int _confirmPostFireCooldownMs = 3000;

  /// The wall clock the recency window and the debounce read. Tests only.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  int _lastFiredMs = 0;
  int _pendingConfirmAtMs = 0;
  DeviceAction? _pendingConfirmAction;
  Timer? _confirmResetTimer;
  bool _disposed = false;

  /// TAKT: Zeitstempel des letzten erkannten Live-Doppeltippens vom Band
  /// (für Live-Feedback im Doppeltippen-Einstellungsscreen).
  final ValueNotifier<DateTime?> _lastTapAt = ValueNotifier<DateTime?>(null);
  ValueListenable<DateTime?> get lastDoubleTapAt => _lastTapAt;

  /// TAKT: True, solange im 2×-Doppeltippen-Modus auf das zweite Doppeltippen
  /// gewartet wird (4,5 s Fenster).
  final ValueNotifier<bool> _awaitingSecondTap = ValueNotifier<bool>(false);
  ValueListenable<bool> get awaitingSecondTap => _awaitingSecondTap;

  void _clearPendingConfirm() {
    _confirmResetTimer?.cancel();
    _confirmResetTimer = null;
    _pendingConfirmAtMs = 0;
    _pendingConfirmAction = null;
    if (!_disposed && _awaitingSecondTap.value) {
      _awaitingSecondTap.value = false;
    }
  }

  /// TAKT: Bricht einen laufenden 1/2-Wartezustand explizit ab (z. B. wenn der
  /// Nutzer in den Einstellungen Aktion oder Auslöser wechselt).
  void resetPendingConfirm() => _clearPendingConfirm();

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _confirmResetTimer?.cancel();
    _confirmResetTimer = null;
    _lastTapAt.dispose();
    _awaitingSecondTap.dispose();
  }

  /// Feed every live event here (id, band timestamp seconds, raw hex). Cheap to call
  /// for non-gesture events — it returns immediately.
  void onEvent(int eventId, int tsEpoch, String hex) {
    if (_disposed || eventId != _doubleTapEventId) return;

    final nowDt = now();
    final nowSec = nowDt.millisecondsSinceEpoch ~/ 1000;
    final age = nowSec - tsEpoch;
    // Stale only when the ts is plausibly a real (recent-ish but past) historical
    // record. A wildly-off ts from an unset RTC is treated as "can't tell" → allow,
    // and rely on debounce + the live-only wiring.
    final action = settings.doubleTap;
    if (tsEpoch > 0 && age > _recencyWindowSec && age < _plausibleAgeCapSec) {
      if (action != DeviceAction.none) {
        log?.call('[gesture] ignoring stale double-tap (${age}s old)');
      }
      return;
    }

    // Live-Doppeltippen für die UI sichtbar machen (auch wenn Aktion == none).
    _lastTapAt.value = nowDt;

    if (action == DeviceAction.none) {
      _clearPendingConfirm();
      return;
    }

    final nowMs = nowDt.millisecondsSinceEpoch;
    if (settings.requireDoubleConfirm) {
      final sinceFire = nowMs - _lastFiredMs;
      if (_lastFiredMs > 0 &&
          sinceFire >= 0 &&
          sinceFire < _confirmPostFireCooldownMs) {
        return;
      }
      if (_pendingConfirmAtMs > 0 && _pendingConfirmAction == action) {
        final gap = nowMs - _pendingConfirmAtMs;
        if (gap >= 0 && gap < _confirmMinGapMs) {
          return; // Gleicher Stoß / BLE-Echo -> weiter auf echtes 2. Doppeltippen warten.
        }
        if (gap >= _confirmMinGapMs && gap <= _confirmMaxGapMs) {
          _clearPendingConfirm();
          _lastFiredMs = nowMs;
          log?.call('[gesture] 2x double-tap confirmed → ${action.id}');
          _executeAction(action);
          return;
        }
      }
      // 1/2 Doppeltippen scharfschalten.
      _pendingConfirmAtMs = nowMs;
      _pendingConfirmAction = action;
      _awaitingSecondTap.value = true;
      _confirmResetTimer?.cancel();
      _confirmResetTimer = Timer(
        const Duration(milliseconds: _confirmMaxGapMs),
        _clearPendingConfirm,
      );
      log?.call('[gesture] 1/2 double-tap armed for ${action.id}');
      return;
    }

    _clearPendingConfirm();
    if (nowMs - _lastFiredMs < _debounceMs) return;
    _lastFiredMs = nowMs;

    log?.call('[gesture] double-tap → ${action.id}');
    _executeAction(action);
  }

  void _executeAction(DeviceAction action) {
    if (action.isInApp) {
      switch (action) {
        case DeviceAction.markMoment:
          onMarkMoment?.call();
          break;
        case DeviceAction.workoutToggle:
          onWorkoutToggle?.call();
          break;
        case DeviceAction.logWater:
          onLogWater?.call();
          break;
        default:
          // isInApp said yes and there is no case for it — an action that is
          // offered in the picker and then does nothing, which is the exact
          // failure the picker exists to end. Say so rather than return quietly.
          log?.call('[gesture] ${action.id} is in-app with no handler');
          break;
      }
      return;
    }
    DeviceActions.perform(action.id);
  }
}
