import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/reps/exercise_motion_profile.dart';
import 'package:openstrap_edge/takt/reps/imu_sample.dart';
import 'package:openstrap_edge/takt/reps/rep_counter.dart';

/// Rotiert einen 3D-Vektor um beliebige Euler-Winkel (orientierungsunabhängig).
(double, double, double) _rotate(
  double x,
  double y,
  double z,
  double rx,
  double ry,
  double rz,
) {
  // X-Rotation
  final y1 = y * math.cos(rx) - z * math.sin(rx);
  final z1 = y * math.sin(rx) + z * math.cos(rx);
  // Y-Rotation
  final x2 = x * math.cos(ry) + z1 * math.sin(ry);
  final z2 = -x * math.sin(ry) + z1 * math.cos(ry);
  // Z-Rotation
  final x3 = x2 * math.cos(rz) - y1 * math.sin(rz);
  final y3 = x2 * math.sin(rz) + y1 * math.cos(rz);
  return (x3, y3, z2);
}

/// Erzeugt 1-Sekunden-Pakete (100 Samples @ 100 Hz) für einen kompletten Satz
/// inkl. Vorlauf-Ruhe und Nachlauf-Ruhe (für automatisches Satzende).
List<TaktImu6Frame> _synthesizeSet({
  required int reps,
  required double repSec,
  required double tiltDeg,
  required double linAccelG,
  bool includeGyro = true,
  double rotX = 0.0,
  double rotY = 0.0,
  double rotZ = 0.0,
  double preRestSec = 2.0,
  double postRestSec = 5.0,
}) {
  final totalSec = (preRestSec + reps * repSec + postRestSec).ceil();
  final frames = <TaktImu6Frame>[];
  final tiltRad = tiltDeg * math.pi / 180.0;
  final omega = 2.0 * math.pi / repSec;

  for (var sec = 0; sec < totalSec; sec++) {
    final ax = <double>[];
    final ay = <double>[];
    final az = <double>[];
    final gx = <double>[];
    final gy = <double>[];
    final gz = <double>[];

    for (var s = 0; s < 100; s++) {
      final t = sec + s / 100.0;
      double angle = 0.0;
      double angVelDps = 0.0;
      double lin = 0.0;

      if (t >= preRestSec && t < preRestSec + reps * repSec) {
        final localT = t - preRestSec;
        final phase = omega * localT;
        // Glatte zyklische Bewegung: 0 → tiltRad → 0 pro Rep
        angle = 0.5 * tiltRad * (1.0 - math.cos(phase));
        angVelDps = (0.5 * tiltRad * omega * math.sin(phase)) * (180.0 / math.pi);
        lin = linAccelG * math.sin(phase);
      }

      // Schwerkraft dreht um X-Achse um `angle`, Linearbeschleunigung in Z
      final bx = 0.0;
      final by = math.sin(angle);
      final bz = math.cos(angle) + lin;

      final (rx, ry, rz) = _rotate(bx, by, bz, rotX, rotY, rotZ);
      ax.add(rx);
      ay.add(ry);
      az.add(rz);

      if (includeGyro) {
        final (rgx, rgy, rgz) = _rotate(angVelDps, 0.0, 0.0, rotX, rotY, rotZ);
        gx.add(rgx);
        gy.add(rgy);
        gz.add(rgz);
      }
    }

    frames.add(TaktImu6Frame(
      tsSec: 1765000000 + sec,
      arrivedMs: (sec + 1) * 1000,
      source: TaktImuSource.gen5V21,
      ax: ax,
      ay: ay,
      az: az,
      gx: includeGyro ? gx : null,
      gy: includeGyro ? gy : null,
      gz: includeGyro ? gz : null,
      hasLiveGyro: includeGyro,
      diag: const RawImuHeaderDiag(
        pktType: 0x2B,
        byteLength: 1232,
        recByte: 21,
        countA: 100,
        countB: 100,
      ),
    ));
  }
  return frames;
}

/// Erzeugt 15 Sekunden typisches Gehen (~110 Schritte/Min = 1,83 Hz scharfe |a|-Peaks).
List<TaktImu6Frame> _synthesizeWalking({int seconds = 15, double spm = 110.0}) {
  final frames = <TaktImu6Frame>[];
  final freq = spm / 60.0;
  for (var sec = 0; sec < seconds; sec++) {
    final ax = <double>[];
    final ay = <double>[];
    final az = <double>[];
    for (var s = 0; s < 100; s++) {
      final t = sec + s / 100.0;
      // Scharfe Schritt-Spitzen in |a| (~0,45 g), nur winzige Kippung (~4°)
      final stepPulse = 0.45 * math.sin(2.0 * math.pi * freq * t);
      final tinyTilt = 0.06 * math.sin(math.pi * freq * t);
      ax.add(tinyTilt);
      ay.add(0.10 * math.cos(2.0 * math.pi * freq * t));
      az.add(1.0 + stepPulse);
    }
    frames.add(TaktImu6Frame(
      tsSec: 1765000000 + sec,
      arrivedMs: (sec + 1) * 1000,
      source: TaktImuSource.gen5V21,
      ax: ax,
      ay: ay,
      az: az,
      hasLiveGyro: false,
      diag: const RawImuHeaderDiag(pktType: 0x2B, byteLength: 1232, recByte: 21),
    ));
  }
  return frames;
}

void main() {
  group('Feature 17: RepCounter DSP & Zustandsmaschine', () {
    test('W3: 10 Standard-Reps bei 4 Band-Rotationen -> exakt 10 inkl. Rückrechnung Rep 1-2', () {
      const rotations = [
        (0.0, 0.0, 0.0),
        (0.0, 0.0, math.pi / 2),
        (math.pi, 0.0, 0.0),
        (0.7, 1.1, 2.3),
      ];
      for (final (rx, ry, rz) in rotations) {
        final profile = motionProfileFor('bench_press', RepWearLocation.bicep);
        final counter = RepCounter(profile: profile);
        final frames = _synthesizeSet(
          reps: 10,
          repSec: 2.0,
          tiltDeg: 55.0,
          linAccelG: 0.35,
          rotX: rx,
          rotY: ry,
          rotZ: rz,
        );
        for (final f in frames) {
          counter.ingestFrame(f, achievedHz: 100.0);
        }
        expect(counter.phase, RepCounterPhase.setReady);
        expect(counter.reps, 10, reason: 'Rotation ($rx, $ry, $rz)');
      }
    });

    test('W4: Liegestütze am Oberarm (strongMove) -> 12 Reps mit 6-Achsen & 3-Achsen-Fallback', () {
      for (final gyro in [true, false]) {
        final profile = motionProfileFor('push_ups', RepWearLocation.bicep);
        expect(profile.kind, MotionProfileKind.strongMove);
        final counter = RepCounter(profile: profile);
        final frames = _synthesizeSet(
          reps: 12,
          repSec: 2.0,
          tiltDeg: 75.0,
          linAccelG: 0.25,
          includeGyro: gyro,
        );
        for (final f in frames) {
          counter.ingestFrame(f, achievedHz: 100.0);
        }
        expect(counter.phase, RepCounterPhase.setReady);
        expect(counter.reps, 12, reason: 'Bicep push-ups (gyro=$gyro)');
      }
    });

    test('W4: Liegestütze am Handgelenk (tiltOnly, 0.15 g + 20°) -> 12 Reps (±1) mit 6- & 3-Achsen', () {
      for (final gyro in [true, false]) {
        final profile = motionProfileFor('push_ups', RepWearLocation.wrist);
        expect(profile.kind, MotionProfileKind.tiltOnly);
        final counter = RepCounter(profile: profile);
        final frames = _synthesizeSet(
          reps: 12,
          repSec: 2.0,
          tiltDeg: 20.0,
          linAccelG: 0.15,
          includeGyro: gyro,
        );
        for (final f in frames) {
          counter.ingestFrame(f, achievedHz: 100.0);
        }
        expect(counter.phase, RepCounterPhase.setReady);
        expect(counter.reps, inInclusiveRange(11, 13), reason: 'Wrist push-ups (gyro=$gyro)');
      }
    });

    test('W5: Langsame Reps (4,5 s) und schnelle Reps (1,0 s) korrekt, kurzes Zittern ignoriert', () {
      final profile = motionProfileFor('shoulder_press', RepWearLocation.bicep);

      // Langsam (4,5 s/Rep, 6 Reps)
      final slow = RepCounter(profile: profile);
      for (final f in _synthesizeSet(
        reps: 6,
        repSec: 4.5,
        tiltDeg: 65.0,
        linAccelG: 0.12,
        postRestSec: 5.5,
      )) {
        slow.ingestFrame(f, achievedHz: 100.0);
      }
      expect(slow.phase, RepCounterPhase.setReady);
      expect(slow.reps, inInclusiveRange(5, 7));

      // Schnell (1,0 s/Rep, 10 Reps)
      final fast = RepCounter(profile: profile);
      for (final f in _synthesizeSet(
        reps: 10,
        repSec: 1.0,
        tiltDeg: 50.0,
        linAccelG: 0.45,
      )) {
        fast.ingestFrame(f, achievedHz: 100.0);
      }
      expect(fast.phase, RepCounterPhase.setReady);
      expect(fast.reps, inInclusiveRange(9, 11));

      // Sehr kurzes Zittern (0,3 s Zyklen) -> ignoriert
      final jitter = RepCounter(profile: profile);
      for (final f in _synthesizeSet(
        reps: 12,
        repSec: 0.3,
        tiltDeg: 10.0,
        linAccelG: 0.30,
      )) {
        jitter.ingestFrame(f, achievedHz: 100.0);
      }
      expect(jitter.reps, 0);
    });

    test('W6: 30 s Ruhe, einzelnes Hantel-Anheben und 110-SPM-Gehen -> 0 Sätze / 0 Reps', () {
      final profile = motionProfileFor('bench_press', RepWearLocation.bicep);

      // 30 s Ruhe
      final rest = RepCounter(profile: profile);
      for (final f in _synthesizeSet(
        reps: 0,
        repSec: 2.0,
        tiltDeg: 0.0,
        linAccelG: 0.0,
        preRestSec: 30.0,
        postRestSec: 0.0,
      )) {
        rest.ingestFrame(f, achievedHz: 100.0);
      }
      expect(rest.reps, 0);
      expect(rest.phase, RepCounterPhase.idle);

      // Einzelne Bewegung (Hantel aufnehmen = 1 Zyklus)
      final pickup = RepCounter(profile: profile);
      for (final f in _synthesizeSet(
        reps: 1,
        repSec: 2.0,
        tiltDeg: 55.0,
        linAccelG: 0.35,
      )) {
        pickup.ingestFrame(f, achievedHz: 100.0);
      }
      expect(pickup.reps, 0);

      // 110-SPM-Gehen
      final walk = RepCounter(profile: profile);
      for (final f in _synthesizeWalking(seconds: 15, spm: 110.0)) {
        walk.ingestFrame(f, achievedHz: 100.0);
      }
      expect(walk.reps, 0);
      expect(walk.phase, isNot(RepCounterPhase.setReady));
    });

    test('W9: Gemessene IMU-Rate < 25 Hz setzt Status ehrlich auf lowRate ohne Reps', () {
      final counter = RepCounter(
        profile: motionProfileFor('bench_press', RepWearLocation.bicep),
      );
      final frames = _synthesizeSet(
        reps: 8,
        repSec: 2.0,
        tiltDeg: 60.0,
        linAccelG: 0.35,
      );
      for (final f in frames) {
        counter.ingestFrame(f, achievedHz: 15.0);
      }
      expect(counter.phase, RepCounterPhase.lowRate);
      expect(counter.reps, 0);
    });

    test('W10: 2D-Bewegungsprofil hängt sauber von Übung × Trageort ab', () {
      expect(
        motionProfileFor('push_ups', RepWearLocation.bicep).kind,
        MotionProfileKind.strongMove,
      );
      expect(
        motionProfileFor('push_ups', RepWearLocation.wrist).kind,
        MotionProfileKind.tiltOnly,
      );
      expect(
        motionProfileFor('bicep_curls', RepWearLocation.wrist).kind,
        MotionProfileKind.strongMove,
      );
      final bicepCurls = motionProfileFor('bicep_curls', RepWearLocation.bicep);
      expect(bicepCurls.kind, MotionProfileKind.lowSignal);
      expect(bicepCurls.lowSignalHint(de: true), contains('Oberarm'));

      expect(
        motionProfileFor('leg_press', RepWearLocation.bicep).kind,
        MotionProfileKind.lowSignal,
      );
      expect(
        motionProfileFor('leg_press', RepWearLocation.wrist).kind,
        MotionProfileKind.lowSignal,
      );
      expect(
        motionProfileFor('barbell_squat', RepWearLocation.bicep).kind,
        MotionProfileKind.bodyVertical,
      );
    });

    test('W13: Mehrfachsatz bewahrt korrekte Satzdauer (kein Mitrechnen der Vorlauf-Pause)', () {
      final counter = RepCounter(
        profile: motionProfileFor('push_ups', RepWearLocation.bicep),
      );
      // Satz 1: 6 Reps @ 2 s
      for (final f in _synthesizeSet(
        reps: 6,
        repSec: 2.0,
        tiltDeg: 75.0,
        linAccelG: 0.25,
      )) {
        counter.ingestFrame(f, achievedHz: 100.0);
      }
      expect(counter.phase, RepCounterPhase.setReady);
      expect(counter.lastCompletedSet!.durationMs, inInclusiveRange(8000, 16000));

      // 30 s Satzpause, dann Satz 2: 6 Reps @ 2 s
      counter.acknowledgeSet();
      for (final f in _synthesizeSet(
        reps: 6,
        repSec: 2.0,
        tiltDeg: 75.0,
        linAccelG: 0.25,
        preRestSec: 30.0,
      )) {
        counter.ingestFrame(f, achievedHz: 100.0);
      }
      expect(counter.phase, RepCounterPhase.setReady);
      // Dauer muss ~12 s sein, nicht ~55 s ab Workout-Start!
      expect(counter.lastCompletedSet!.durationMs, inInclusiveRange(8000, 16000));
    });
  });
}
