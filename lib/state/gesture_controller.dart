import 'package:flutter/foundation.dart' show ValueListenable;

import '../gestures/gesture_dispatcher.dart';
import '../gestures/gesture_settings.dart';

/// Owns the double-tap dispatcher. AppState still stores the band event and
/// handles the alarm before handing the event here.
class GestureController {
  GestureController({
    required GestureSettings settings,
    required void Function(String line) log,
    required Future<void> Function() onMarkMoment,
    required Future<void> Function() onWorkoutToggle,
    required Future<void> Function() onLogWater,
  }) : _dispatcher = GestureDispatcher(
          settings: settings,
          log: log,
          onMarkMoment: onMarkMoment,
          onWorkoutToggle: onWorkoutToggle,
          onLogWater: onLogWater,
        );

  /// Built with the controller, as AppState built it in its constructor.
  final GestureDispatcher _dispatcher;

  /// TAKT: Letzter erkannter Live-Doppeltip-Zeitstempel vom Band.
  ValueListenable<DateTime?> get lastDoubleTapAt => _dispatcher.lastDoubleTapAt;

  /// TAKT: Ob im 2×-Doppeltippen-Modus gerade auf den zweiten Tap gewartet wird.
  ValueListenable<bool> get awaitingSecondTap => _dispatcher.awaitingSecondTap;

  /// TAKT: Bricht einen laufenden 1/2-Wartezustand explizit ab.
  void resetPendingConfirm() => _dispatcher.resetPendingConfirm();

  void onEvent(int id, int ts, String hex) {
    _dispatcher.onEvent(id, ts, hex);
  }

  void dispose() => _dispatcher.dispose();
}
