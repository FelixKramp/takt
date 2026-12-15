// Feature 17 (Stufe 0 / W0, R13): Optionaler, standardmäßig deaktivierter
// Roh-IMU-Mitschnitt einzelner Test-Sätze im JSONL-Format.
//
// Nichts wird automatisch aufgezeichnet oder hochgeladen. Erst nach explizitem
// Start zeichnet der Recorder Roh-Header-Diagnose (`len`, `pkt`, `rec`,
// `count_a`, `count_b` — auch wenn parseGen5ImuBuffer null liefert) samt
// 6-Achsen-Samples, aktivem Trageort (`bicep`/`wrist`) und manuellem Label auf.

import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';

import 'exercise_motion_profile.dart';
import 'imu_sample.dart';

/// In Tests austauschbare Export-Funktion (analog `weekSharer` in
/// `lib/takt/claude/claude_share.dart`).
Future<bool> Function(String content, String fileName, Rect? origin)
    repRecordingSharer = _defaultShareFile;

Future<bool> _defaultShareFile(
  String content,
  String fileName,
  Rect? origin,
) async {
  final res = await Share.shareXFiles(
    [XFile.fromData(utf8.encode(content), mimeType: 'application/json', name: fileName)],
    fileNameOverrides: [fileName],
    sharePositionOrigin: origin,
  );
  return res.status != ShareResultStatus.dismissed;
}

/// Ein aufgezeichneter Test-Satz (in-memory JSONL, leicht teil- & löschbar).
class RepRecordingSession {
  RepRecordingSession({
    required this.startedAtMs,
    required this.wearLocation,
    required this.exerciseKey,
    this.trueReps,
  });

  final int startedAtMs;
  final RepWearLocation wearLocation;
  final String exerciseKey;
  int? trueReps;

  final List<Map<String, Object?>> _lines = [];
  int _frameCount = 0;
  int _rawDiagCount = 0;

  static const int _kMaxLines = 300; // max ~5 Min @ 1 Hz Paketen

  int get frameCount => _frameCount;
  int get rawDiagCount => _rawDiagCount;
  bool get isEmpty => _lines.isEmpty;

  void addDecodeResult(TaktImuDecodeResult res, int arrivedMs) {
    if (_lines.length >= _kMaxLines) return;
    final diag = res.diag;
    final frame = res.frame;
    if (diag == null && frame == null) return;
    if (frame != null) {
      _frameCount++;
      _lines.add({
        't': 'imu',
        'ms': arrivedMs - startedAtMs,
        'src': frame.source.name,
        'gyro': frame.hasLiveGyro,
        'diag': frame.diag.toJson(),
        'ax': [for (final v in frame.ax) _r4(v)],
        'ay': [for (final v in frame.ay) _r4(v)],
        'az': [for (final v in frame.az) _r4(v)],
        if (frame.gx != null) 'gx': [for (final v in frame.gx!) _r2(v)],
        if (frame.gy != null) 'gy': [for (final v in frame.gy!) _r2(v)],
        if (frame.gz != null) 'gz': [for (final v in frame.gz!) _r2(v)],
      });
    } else if (diag != null) {
      _rawDiagCount++;
      _lines.add({
        't': 'raw_diag',
        'ms': arrivedMs - startedAtMs,
        'diag': diag.toJson(),
      });
    }
  }

  /// Baut eine kompakte JSONL-Datei (Zeile 1 = Header mit Label & Trageort).
  String toJsonl() {
    final buf = StringBuffer();
    buf.writeln(jsonEncode({
      't': 'meta',
      'version': 1,
      'started_ms': startedAtMs,
      'wear_location': wearLocation.storageKey,
      'exercise_key': exerciseKey,
      if (trueReps != null) 'true_reps': trueReps,
      'frames': _frameCount,
      'raw_diags': _rawDiagCount,
    }));
    for (final line in _lines) {
      buf.writeln(jsonEncode(line));
    }
    return buf.toString();
  }

  String suggestedFileName() {
    final safeEx = exerciseKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'takt_imu_${wearLocation.storageKey}_$safeEx.jsonl';
  }

  static double _r4(double v) => (v * 10000).round() / 10000.0;
  static double _r2(double v) => (v * 100).round() / 100.0;
}

/// Steuert den optionalen Diagnose-Mitschnitt (Standard: aus, 1-Tipp-Löschen).
class TaktRepRecorder {
  bool _recording = false;
  RepRecordingSession? _session;

  bool get isRecording => _recording;
  bool get hasRecording => _session != null && !_session!.isEmpty;
  int get recordedFrames => _session?.frameCount ?? 0;
  int get recordedRawDiags => _session?.rawDiagCount ?? 0;
  RepRecordingSession? get session => _session;

  void start({
    required RepWearLocation wearLocation,
    required String exerciseKey,
    int? nowMs,
  }) {
    _session = RepRecordingSession(
      startedAtMs: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      wearLocation: wearLocation,
      exerciseKey: exerciseKey,
    );
    _recording = true;
  }

  void stop({int? trueReps}) {
    _recording = false;
    if (_session != null && trueReps != null) {
      _session!.trueReps = trueReps;
    }
  }

  void tap(TaktImuDecodeResult res, int arrivedMs) {
    if (!_recording || _session == null) return;
    _session!.addDecodeResult(res, arrivedMs);
  }

  Future<bool> share({int? trueReps, Rect? origin}) async {
    final s = _session;
    if (s == null || s.isEmpty) return false;
    if (trueReps != null) s.trueReps = trueReps;
    return repRecordingSharer(s.toJsonl(), s.suggestedFileName(), origin);
  }

  void clear() {
    _recording = false;
    _session = null;
  }
}
