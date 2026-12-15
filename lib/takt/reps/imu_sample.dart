// Feature 17: 6-Achsen-IMU-Adapter über bestehende openstrap_protocol-Decoder.
//
// Keine Änderungen an openstrap_protocol: nutzt parseGen5ImuBuffer (WHOOP 5.0
// v21), decodeR10Imu (WHOOP 4.0 R10) und frameAccel (WHOOP 4.0 0x33).
// Enthält zusätzlich:
// - Roh-Header-Diagnose (auch wenn parseGen5ImuBuffer wegen countB == 0 null liefert),
// - direkten countA-Accel-Fallback für den Fall countB == 0 auf Gen5,
// - Gen4-Deduplizierung (bevorzugt 0x2B R10 mit Gyro; ignoriert dann 0x33),
// - automatische Gyro-Aktivitätsprüfung und reale Hz-Ratenmessung.

import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:openstrap_protocol/openstrap_protocol.dart' as proto;

/// Quelle eines dekodierten Live-IMU-Pakets.
enum TaktImuSource {
  gen5V21,
  gen5AccelFallback,
  gen4R10,
  gen4Stream33,
}

/// Roh-Header-Diagnose für Phase-0-Mitschnitte (auch wenn der Decoder `null`
/// liefert, etwa bei `countB == 0` auf Gen5).
class RawImuHeaderDiag {
  const RawImuHeaderDiag({
    required this.pktType,
    required this.byteLength,
    required this.recByte,
    this.countA,
    this.countB,
  });

  final int pktType;
  final int byteLength;
  final int recByte;
  final int? countA;
  final int? countB;

  Map<String, Object?> toJson() => {
        'pkt': pktType,
        'len': byteLength,
        'rec': recByte,
        if (countA != null) 'count_a': countA,
        if (countB != null) 'count_b': countB,
      };
}

/// Normiertes 6-Achsen-IMU-Paket in physikalischen Einheiten (`g` und `deg/s`).
class TaktImu6Frame {
  const TaktImu6Frame({
    required this.tsSec,
    required this.arrivedMs,
    required this.source,
    required this.ax,
    required this.ay,
    required this.az,
    this.gx,
    this.gy,
    this.gz,
    required this.hasLiveGyro,
    required this.diag,
  });

  final int tsSec;
  final int arrivedMs;
  final TaktImuSource source;

  /// Beschleunigung in g (alle drei Achsen gleich lang).
  final List<double> ax;
  final List<double> ay;
  final List<double> az;

  /// Winkelgeschwindigkeit in deg/s, null wenn nicht vorhanden oder inaktiv.
  final List<double>? gx;
  final List<double>? gy;
  final List<double>? gz;

  /// True, wenn das Paket echte, nicht-konstante Gyro-Werte enthält.
  final bool hasLiveGyro;

  final RawImuHeaderDiag diag;

  int get sampleCount => ax.length;
}

/// Ergebnis eines Roh-Frame-Dekodierversuchs: enthält immer [diag] (sofern
/// gültiges Hex), auch wenn [frame] null ist (z. B. kein IMU-Record).
class TaktImuDecodeResult {
  const TaktImuDecodeResult({this.frame, this.diag});

  final TaktImu6Frame? frame;
  final RawImuHeaderDiag? diag;
}

const double _kGen4AccelDivisor = 4096.0;
const int _kV21CountAOffset = 16;
const int _kV21AxStart = 20;
const int _kV21CountBOffset = 622;
const int _kV21MaxSamples = 100;

/// Prüft, ob die Gyro-Kanäle reale Bewegung statt konstanter Nullen liefern.
bool hasValidGyroSignal(List<double> gx, List<double> gy, List<double> gz) {
  final n = math.min(gx.length, math.min(gy.length, gz.length));
  if (n < 2) return false;
  var minVal = double.infinity;
  var maxVal = double.negativeInfinity;
  var maxAbs = 0.0;
  for (var i = 0; i < n; i++) {
    final x = gx[i];
    final y = gy[i];
    final z = gz[i];
    if (!x.isFinite || !y.isFinite || !z.isFinite) return false;
    final a = x.abs() + y.abs() + z.abs();
    if (a > maxAbs) maxAbs = a;
    if (x < minVal) minVal = x;
    if (x > maxVal) maxVal = x;
    if (y < minVal) minVal = y;
    if (y > maxVal) maxVal = y;
    if (z < minVal) minVal = z;
    if (z > maxVal) maxVal = z;
  }
  // Echter MEMS-Gyro hat selbst in Ruhe leichtes Rauschen (> 0,05 deg/s);
  // komplett konstante Werte oder reine Nullen fallen hier durch.
  return maxAbs > 0.25 && (maxVal - minVal) > 0.10;
}

/// Extrahiert Roh-Header-Metadaten aus einem Live-Paket (`0x2B` oder `0x33`).
RawImuHeaderDiag? inspectRawImuHeader(int pt, Uint8List bytes) {
  if (bytes.length < 2) return null;
  int? countA;
  int? countB;
  if (pt == 0x2B && bytes.length == proto.kGen5V21InnerLen) {
    final view = bytes.buffer.asByteData(bytes.offsetInBytes, bytes.lengthInBytes);
    countA = view.getUint16(_kV21CountAOffset, Endian.little);
    countB = view.getUint16(_kV21CountBOffset, Endian.little);
  }
  return RawImuHeaderDiag(
    pktType: bytes[0],
    byteLength: bytes.length,
    recByte: bytes[1],
    countA: countA,
    countB: countB,
  );
}

/// Dekodiert ein einzelnes rohes Live-Paket (`pt`, `hex`) ohne Stream-Zustand.
TaktImuDecodeResult decodeTaktImu6Frame(int pt, String hex, int arrivedMs) {
  if (pt != 0x2B && pt != 0x33) return const TaktImuDecodeResult();
  Uint8List bytes;
  try {
    bytes = proto.hexToBytes(hex);
  } catch (_) {
    return const TaktImuDecodeResult();
  }
  final diag = inspectRawImuHeader(pt, bytes);
  if (diag == null) return const TaktImuDecodeResult();

  if (pt == 0x2B) {
    // 1. WHOOP 5.0 (Gen5) v21 6-Achsen-Puffer
    final gen5 = proto.parseGen5ImuBuffer(bytes);
    if (gen5 != null) {
      final hasGyro = hasValidGyroSignal(
        gen5.gyroXdps,
        gen5.gyroYdps,
        gen5.gyroZdps,
      );
      return TaktImuDecodeResult(
        diag: diag,
        frame: TaktImu6Frame(
          tsSec: gen5.unix,
          arrivedMs: arrivedMs,
          source: TaktImuSource.gen5V21,
          ax: gen5.accelXg,
          ay: gen5.accelYg,
          az: gen5.accelZg,
          gx: hasGyro ? gen5.gyroXdps : null,
          gy: hasGyro ? gen5.gyroYdps : null,
          gz: hasGyro ? gen5.gyroZdps : null,
          hasLiveGyro: hasGyro,
          diag: diag,
        ),
      );
    }

    // 2. Gen5-Fallback für den Fall countB == 0 (parseGen5ImuBuffer verlangt
    // countB >= 1; wir lesen dann nur den gültigen countA-Accel-Block in g).
    if (bytes.length == proto.kGen5V21InnerLen &&
        diag.countA != null &&
        diag.countA! >= 1 &&
        diag.countA! <= _kV21MaxSamples &&
        diag.countB == 0) {
      final view = bytes.buffer.asByteData(bytes.offsetInBytes, bytes.lengthInBytes);
      final countA = diag.countA!;
      List<double> axis(int start) => [
            for (var i = 0; i < countA; i++)
              view.getInt16(start + 2 * i, Endian.little) * proto.kGen5AccelScaleG,
          ];
      final unix = bytes.length >= 11 ? view.getUint32(7, Endian.little) : 0;
      return TaktImuDecodeResult(
        diag: diag,
        frame: TaktImu6Frame(
          tsSec: unix,
          arrivedMs: arrivedMs,
          source: TaktImuSource.gen5AccelFallback,
          ax: axis(_kV21AxStart),
          ay: axis(_kV21AxStart + 200),
          az: axis(_kV21AxStart + 400),
          hasLiveGyro: false,
          diag: diag,
        ),
      );
    }

    // 3. WHOOP 4.0 (Gen4) Live-R10 (0x2B, rec 0x0A, 100 Hz 6-Achsen)
    final r10 = proto.decodeR10Imu(hex);
    if (r10 != null) {
      final hasGyro = hasValidGyroSignal(r10.gyroX, r10.gyroY, r10.gyroZ);
      return TaktImuDecodeResult(
        diag: diag,
        frame: TaktImu6Frame(
          tsSec: r10.ts,
          arrivedMs: arrivedMs,
          source: TaktImuSource.gen4R10,
          ax: r10.accelX,
          ay: r10.accelY,
          az: r10.accelZ,
          gx: hasGyro ? r10.gyroX : null,
          gy: hasGyro ? r10.gyroY : null,
          gz: hasGyro ? r10.gyroZ : null,
          hasLiveGyro: hasGyro,
          diag: diag,
        ),
      );
    }
    return TaktImuDecodeResult(diag: diag);
  }

  // 4. WHOOP 4.0 (Gen4) 0x33 Live-IMU (3-Achsen Roh-LSB ÷ 4096 → g)
  final f = proto.frameAccel(hex);
  if (f != null && f.xs != null && f.ys != null && f.zs != null) {
    final n = math.min(f.xs!.length, math.min(f.ys!.length, f.zs!.length));
    if (n > 0) {
      return TaktImuDecodeResult(
        diag: diag,
        frame: TaktImu6Frame(
          tsSec: f.ts,
          arrivedMs: arrivedMs,
          source: TaktImuSource.gen4Stream33,
          ax: [for (var i = 0; i < n; i++) f.xs![i] / _kGen4AccelDivisor],
          ay: [for (var i = 0; i < n; i++) f.ys![i] / _kGen4AccelDivisor],
          az: [for (var i = 0; i < n; i++) f.zs![i] / _kGen4AccelDivisor],
          hasLiveGyro: false,
          diag: diag,
        ),
      );
    }
  }
  return TaktImuDecodeResult(diag: diag);
}

/// Sitzungs-Decoder mit Gen4-Deduplizierung (R10 vs. 0x33) und laufender
/// Hz-Ratenmessung über ein gleitendes Zeitfenster.
class TaktImuStreamDecoder {
  bool _gen4R10Seen = false;
  bool _gyroEverSeen = false;
  final Queue<({int ms, int samples})> _rateWindow = Queue();
  int _totalSamplesInWindow = 0;

  static const int _kRateWindowMs = 5000;
  static const int _kMinSpanForHzMs = 1500;

  bool get gyroSeen => _gyroEverSeen;

  /// Gemessene effektive Abtastrate in Hz, oder null solange noch weniger als
  /// 1,5 s Daten im Fenster liegen.
  double? get achievedHz {
    if (_rateWindow.length < 2) return null;
    final first = _rateWindow.first;
    final last = _rateWindow.last;
    final spanMs = last.ms - first.ms;
    if (spanMs < _kMinSpanForHzMs) return null;
    // Die Samples des ersten Pakets kamen VOR first.ms an; wir zählen die
    // Samples, die zwischen first.ms und last.ms angekommen sind.
    final delivered = _totalSamplesInWindow - first.samples;
    if (delivered <= 0) return null;
    return delivered * 1000.0 / spanMs;
  }

  /// Verarbeitet ein rohes Live-Paket. Gibt `null` als `frame` zurück, wenn das
  /// Paket kein IMU-Record ist oder auf Gen4 als `0x33`-Duplikat neben R10
  /// verworfen wird.
  TaktImuDecodeResult ingest(int pt, String hex, int arrivedMs) {
    if (pt == 0x33 && _gen4R10Seen) {
      return const TaktImuDecodeResult();
    }
    final res = decodeTaktImu6Frame(pt, hex, arrivedMs);
    final frame = res.frame;
    if (frame == null) return res;

    if (frame.source == TaktImuSource.gen4R10) {
      if (!_gen4R10Seen) {
        // Bisherige 0x33-Ratenfenster-Einträge verwerfen, damit beim Wechsel auf
        // R10 keine scheinbaren 200 Hz entstehen.
        _rateWindow.clear();
        _totalSamplesInWindow = 0;
        _gen4R10Seen = true;
      }
    }
    if (frame.hasLiveGyro) _gyroEverSeen = true;

    _recordRate(arrivedMs, frame.sampleCount);
    return res;
  }

  void _recordRate(int arrivedMs, int samples) {
    if (_rateWindow.isNotEmpty && arrivedMs < _rateWindow.last.ms) {
      // Rückwärts laufende Uhr -> Fenster sauber neu ansetzen.
      _rateWindow.clear();
      _totalSamplesInWindow = 0;
    }
    _rateWindow.addLast((ms: arrivedMs, samples: samples));
    _totalSamplesInWindow += samples;
    while (_rateWindow.length > 2 &&
        arrivedMs - _rateWindow.first.ms > _kRateWindowMs) {
      _totalSamplesInWindow -= _rateWindow.removeFirst().samples;
    }
  }

  void reset() {
    _gen4R10Seen = false;
    _gyroEverSeen = false;
    _rateWindow.clear();
    _totalSamplesInWindow = 0;
  }
}
