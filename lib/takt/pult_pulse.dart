// Feature 20: gibt den Live-Puls an den Startbildschirm „Pult" weiter.
//
// Pult hängt sich an TaktPulseService (TaktPulse.kt), solange seine Puls-Karte
// zu sehen ist. Nur dann hört diese Klasse AppState zu und schickt jeden neuen
// Wert über den Kanal. Den Bluetooth-Strom fasst sie nicht an: Sie liest, was
// ohnehin ankommt.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/app_state.dart';
import 'now.dart';
import 'today/pulse_state.dart';

class PultPulse {
  PultPulse(this._app, this._send, {DateTime Function()? now}) : _now = now ?? taktNow;

  /// Hängt sich in main.dart an den AppState der App.
  static AppState attach(AppState app) {
    if (!Platform.isAndroid) return app;
    const channel = MethodChannel('takt/pulse');
    final pulse = PultPulse(app, (m) => unawaited(channel.invokeMethod<void>('state', m)));
    channel.setMethodCallHandler((call) async {
      if (call.method == 'watch') await pulse.watch(call.arguments == true);
    });
    // Pult kann schon warten, bevor Dart lief.
    unawaited(channel.invokeMethod<bool>('watching').then(
      (w) => w == true ? pulse.watch(true) : null,
      onError: (Object e) => debugPrint('[pult] $e'),
    ));
    return app;
  }

  /// So oft wird ohne neue Meldung nachgesehen: Ein Live-Wert veraltet still.
  static const _recheck = Duration(seconds: 5);
  static const _saveEvery = Duration(minutes: 1);

  final AppState _app;
  final void Function(Map<String, Object?>) _send;
  final DateTime Function() _now;

  Timer? _timer;
  LastPulse? _last;
  DateTime? _savedAt;
  Map<String, Object?>? _sent;
  int _sentTrace = -1;

  /// Pult schaut zu (true) oder nicht mehr (false). Jedes true schickt den Stand neu.
  Future<void> watch(bool on) async {
    _timer?.cancel();
    _timer = null;
    _app.removeListener(_update);
    if (!on) return;
    _sent = null;
    _app.addListener(_update);
    final timer = _timer = Timer.periodic(_recheck, (_) => _update());
    if (_last == null) {
      final prefs = await SharedPreferences.getInstance();
      _last ??= LastPulse.decode(prefs.getString(kLastPulseKey));
    }
    if (identical(timer, _timer)) _update();
  }

  void _update() {
    if (!_app.initialized) return; // Band und letzter Stand sind noch nicht geladen
    final live = _app.liveHr;
    final liveAt = _app.liveHrAtMs;
    if (live != null && liveAt != null) {
      _remember(LastPulse(live, DateTime.fromMillisecondsSinceEpoch(liveAt)));
    } else {
      _newer(_app.device.liveHr, _app.device.liveHrAt);
    }
    final state = pulseStateOf(
      live: live,
      last: _last,
      paired: _app.isPaired,
      connected: _app.isConnected,
      firmwareLocked: _app.device.firmwareDataLocked,
      charging: _app.device.charging == true,
      wristOn: _app.device.wristOn,
    );
    final message = <String, Object?>{
      'bpm': state.bpm,
      'at': (state.at ?? (live == null ? null : _last?.at))?.millisecondsSinceEpoch,
      'live': state.kind == PulseKind.live,
      'reason': state.reason?.name,
    };
    if (_sentTrace == _app.liveHrTraceRev && mapEquals(_sent, message)) return;
    _sent = message;
    _sentTrace = _app.liveHrTraceRev;
    _send({...message, 'trace': live == null ? const <int>[] : _app.liveHrTrace()});
  }

  void _newer(int? bpm, int? atMs) {
    if (bpm == null || atMs == null) return;
    final at = DateTime.fromMillisecondsSinceEpoch(atMs);
    if (_last == null || at.isAfter(_last!.at)) _last = LastPulse(bpm, at);
  }

  void _remember(LastPulse pulse) {
    _last = pulse;
    final now = _now(), saved = _savedAt;
    if (saved != null && now.difference(saved) < _saveEvery) return;
    _savedAt = now;
    unawaited(SharedPreferences.getInstance()
        .then((p) => p.setString(kLastPulseKey, pulse.encode())));
  }
}
