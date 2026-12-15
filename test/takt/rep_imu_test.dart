import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/reps/exercise_motion_profile.dart';
import 'package:openstrap_edge/takt/reps/imu_sample.dart';
import 'package:openstrap_edge/takt/reps/rep_recorder.dart';
import 'package:openstrap_protocol/openstrap_protocol.dart' as proto;

String _toHex(Uint8List b) =>
    [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

/// Baut ein synthetisches Gen5-v21-Paket (1232 Bytes inner, 0x2B).
String _buildGen5V21Hex({
  int countA = 100,
  int countB = 100,
  double axG = 0.0,
  double ayG = 0.0,
  double azG = 1.0,
  bool varyingGyro = true,
  int unix = 1765000000,
}) {
  final b = Uint8List(proto.kGen5V21InnerLen);
  final v = ByteData.sublistView(b);
  b[0] = 0x2B;
  b[1] = 21;
  v.setUint32(7, unix, Endian.little);
  v.setUint16(14, 100, Endian.little); // capacity A
  v.setUint16(16, countA, Endian.little);
  for (var i = 0; i < countA; i++) {
    v.setInt16(20 + 2 * i, (axG / proto.kGen5AccelScaleG).round(), Endian.little);
    v.setInt16(220 + 2 * i, (ayG / proto.kGen5AccelScaleG).round(), Endian.little);
    v.setInt16(420 + 2 * i, (azG / proto.kGen5AccelScaleG).round(), Endian.little);
  }
  v.setUint16(620, 100, Endian.little); // capacity B
  v.setUint16(622, countB, Endian.little);
  for (var i = 0; i < countB; i++) {
    final dps = varyingGyro ? (i.isEven ? 45.0 : -45.0) : 0.0;
    v.setInt16(632 + 2 * i, (dps / proto.kGen5GyroScaleDps).round(), Endian.little);
    v.setInt16(832 + 2 * i, 0, Endian.little);
    v.setInt16(1032 + 2 * i, 0, Endian.little);
  }
  return _toHex(b);
}

/// Baut ein synthetisches Gen4-R10-Paket (1288+ Bytes, 0x2B rec 0x0A).
String _buildGen4R10Hex({double azG = 1.0, bool varyingGyro = true}) {
  final b = Uint8List(1300);
  final v = ByteData.sublistView(b);
  b[0] = 0x2B;
  b[1] = 0x0A;
  v.setUint32(7, 1765000000, Endian.little);
  for (var i = 0; i < 100; i++) {
    v.setInt16(85 + 2 * i, 0, Endian.little);
    v.setInt16(285 + 2 * i, 0, Endian.little);
    v.setInt16(485 + 2 * i, (azG * 4096).round(), Endian.little);
    final dps = varyingGyro ? (i.isEven ? 30.0 : -30.0) : 0.0;
    v.setInt16(688 + 2 * i, (dps / proto.kGen5GyroScaleDps).round(), Endian.little);
  }
  return _toHex(b);
}

/// Baut ein synthetisches Gen4-0x33-Paket (84 Bytes, 10 Samples).
String _buildGen4Stream33Hex({double azG = 1.0}) {
  final b = Uint8List(84);
  final v = ByteData.sublistView(b);
  b[0] = 0x33;
  v.setUint32(4, 1765000000, Endian.little);
  for (var i = 0; i < 10; i++) {
    v.setInt16(24 + 2 * i, 0, Endian.little);
    v.setInt16(24 + 2 * (10 + i), 0, Endian.little);
    v.setInt16(24 + 2 * (20 + i), (azG * 4096).round(), Endian.little);
  }
  return _toHex(b);
}

void main() {
  group('Feature 17: IMU-Decoder, Fallbacks & Recorder', () {
    test('W0: Gen5 v21 dekodiert 6-Achsen in g und deg/s', () {
      final hex = _buildGen5V21Hex(axG: 0.25, azG: 0.95, varyingGyro: true);
      final res = decodeTaktImu6Frame(0x2B, hex, 1000);
      expect(res.frame, isNotNull);
      expect(res.frame!.source, TaktImuSource.gen5V21);
      expect(res.frame!.sampleCount, 100);
      expect(res.frame!.ax.first, closeTo(0.25, 0.005));
      expect(res.frame!.az.first, closeTo(0.95, 0.005));
      expect(res.frame!.hasLiveGyro, isTrue);
      expect(res.frame!.gx, isNotNull);
      expect(res.diag?.countA, 100);
      expect(res.diag?.countB, 100);
    });

    test('W0/R3: Gen5 v21 mit konstantem Null-Gyro degradiert auf 3-Achsen', () {
      final hex = _buildGen5V21Hex(varyingGyro: false);
      final res = decodeTaktImu6Frame(0x2B, hex, 1000);
      expect(res.frame, isNotNull);
      expect(res.frame!.source, TaktImuSource.gen5V21);
      expect(res.frame!.hasLiveGyro, isFalse);
      expect(res.frame!.gx, isNull);
    });

    test('W0/R3: Gen5 v21 mit countB == 0 nutzt direkten countA-Fallback + Header-Diag', () {
      final hex = _buildGen5V21Hex(countA: 80, countB: 0, ayG: 0.5);
      // Prüft zuerst, dass openstrap_protocol hier tatsächlich null liefert:
      expect(proto.parseGen5ImuBuffer(proto.hexToBytes(hex)), isNull);

      final res = decodeTaktImu6Frame(0x2B, hex, 1000);
      expect(res.diag?.countA, 80);
      expect(res.diag?.countB, 0);
      expect(res.frame, isNotNull);
      expect(res.frame!.source, TaktImuSource.gen5AccelFallback);
      expect(res.frame!.sampleCount, 80);
      expect(res.frame!.ay.first, closeTo(0.5, 0.005));
      expect(res.frame!.hasLiveGyro, isFalse);
    });

    test('W2/R3: Gen4 dedupliziert 0x2B R10 gegen 0x33 und skaliert 0x33 in g', () {
      final dec = TaktImuStreamDecoder();
      final s33 = _buildGen4Stream33Hex(azG: 1.0);
      final r10 = _buildGen4R10Hex(azG: 1.0);

      // Solange kein R10 kam, liefert 0x33 sauber g (÷ 4096)
      final first = dec.ingest(0x33, s33, 1000);
      expect(first.frame, isNotNull);
      expect(first.frame!.source, TaktImuSource.gen4Stream33);
      expect(first.frame!.az.first, closeTo(1.0, 0.005));

      // Sobald R10 (6-Achsen) ankommt, wird 0x33 ignoriert (keine 200-Hz-Doppelung)
      final second = dec.ingest(0x2B, r10, 2000);
      expect(second.frame, isNotNull);
      expect(second.frame!.source, TaktImuSource.gen4R10);
      expect(second.frame!.hasLiveGyro, isTrue);

      final dup33 = dec.ingest(0x33, s33, 2100);
      expect(dup33.frame, isNull);
    });

    test('R4: TaktImuStreamDecoder misst reale Hz-Rate über gleitendes Fenster', () {
      final dec = TaktImuStreamDecoder();
      final hex = _buildGen5V21Hex();
      dec.ingest(0x2B, hex, 1000);
      dec.ingest(0x2B, hex, 2000);
      dec.ingest(0x2B, hex, 3000);
      expect(dec.achievedHz, closeTo(100.0, 2.0));

      // Langsamer Stream (20 Hz -> unter 25-Hz-Schwelle)
      dec.reset();
      final smallHex = _buildGen5V21Hex(countA: 20, countB: 20);
      dec.ingest(0x2B, smallHex, 1000);
      dec.ingest(0x2B, smallHex, 2000);
      dec.ingest(0x2B, smallHex, 3000);
      expect(dec.achievedHz, closeTo(20.0, 1.5));
    });

    test('W0: TaktRepRecorder zeichnet nur bei aktivem Schalter auf und teilt JSONL', () async {
      final recorder = TaktRepRecorder();
      final hex = _buildGen5V21Hex();
      final dec = decodeTaktImu6Frame(0x2B, hex, 1000);

      // Ausgeschaltet -> nichts aufgezeichnet
      recorder.tap(dec, 1000);
      expect(recorder.hasRecording, isFalse);

      // Eingeschaltet -> zeichnet Frame + Trageort auf
      recorder.start(
        wearLocation: RepWearLocation.bicep,
        exerciseKey: 'push_ups',
        nowMs: 1000,
      );
      recorder.tap(dec, 1500);
      recorder.stop(trueReps: 12);
      expect(recorder.hasRecording, isTrue);
      expect(recorder.recordedFrames, 1);

      String? sharedText;
      String? sharedName;
      final prevSharer = repRecordingSharer;
      repRecordingSharer = (text, name, origin) async {
        sharedText = text;
        sharedName = name;
        return true;
      };
      addTearDown(() => repRecordingSharer = prevSharer);

      final ok = await recorder.share();
      expect(ok, isTrue);
      expect(sharedName, 'takt_imu_bicep_push_ups.jsonl');
      final lines = sharedText!.trim().split('\n');
      expect(lines.length, 2);
      final meta = jsonDecode(lines.first) as Map<String, dynamic>;
      expect(meta['wear_location'], 'bicep');
      expect(meta['true_reps'], 12);

      recorder.clear();
      expect(recorder.hasRecording, isFalse);
    });
  });
}
