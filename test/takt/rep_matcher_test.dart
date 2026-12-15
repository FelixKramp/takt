import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/reps/exercise_motion_profile.dart';
import 'package:openstrap_edge/takt/reps/rep_counter.dart';
import 'package:openstrap_edge/takt/reps/rep_matcher.dart';
import 'package:openstrap_edge/takt/reps/rep_template.dart';

CompletedRepSet _mockSet({
  required int reps,
  required double repSec,
  required double dynScale,
  required double tiltScale,
  required double vertScale,
  required double gyroScale,
  required RepWearLocation wear,
  double harmonic2 = 0.0,
  double phaseShift = 0.0,
}) {
  const hz = 25;
  final total = (reps * repSec * hz).round();
  final sig = <double>[];
  final dyn = <double>[];
  final tilt = <double>[];
  final vert = <double>[];
  final gyro = <double>[];

  for (var i = 0; i < total; i++) {
    final p = 2.0 * math.pi * (i / (repSec * hz)) + phaseShift;
    final wave = math.sin(p) + harmonic2 * math.sin(2.0 * p);
    sig.add(wave * (0.4 + tiltScale + dynScale));
    dyn.add((dynScale * math.sin(p)).abs());
    tilt.add((tiltScale * (0.5 - 0.5 * math.cos(p))).abs());
    vert.add((vertScale * math.sin(p)).abs());
    gyro.add((gyroScale * math.cos(p)).abs());
  }

  return CompletedRepSet(
    reps: reps,
    durationMs: (reps * repSec * 1000).round(),
    wearLocation: wear,
    hasGyro: gyroScale > 0,
    signalSamples: sig,
    dynSamples: dyn,
    tiltSamples: tilt,
    vertSamples: vert,
    gyroSamples: gyro,
  );
}

void main() {
  group('Feature 17 (Stufe 2): Lokale Fingerabdrücke & Klassifikator', () {
    test('W13: Extraktion erst ab 4 Reps und DB-Roundtrip bewahrt wear_location', () {
      final tooShort = _mockSet(
        reps: 3,
        repSec: 2.0,
        dynScale: 0.25,
        tiltScale: 0.8,
        vertScale: 0.15,
        gyroScale: 0.6,
        wear: RepWearLocation.bicep,
      );
      expect(
        extractRepTemplate(
          tooShort,
          exerciseKey: 'push_ups',
          profileKind: MotionProfileKind.strongMove,
        ),
        isNull,
      );

      final valid = _mockSet(
        reps: 10,
        repSec: 2.0,
        dynScale: 0.25,
        tiltScale: 0.8,
        vertScale: 0.15,
        gyroScale: 0.6,
        wear: RepWearLocation.bicep,
      );
      final tpl = extractRepTemplate(
        valid,
        exerciseKey: 'push_ups',
        profileKind: MotionProfileKind.strongMove,
        nowMs: 123456,
      );
      expect(tpl, isNotNull);
      expect(tpl!.cycle.length, kTemplateCycleLength);
      expect(tpl.features.length, 8);

      final restored = RepMotionTemplate.fromDbRow(tpl.toDbRow());
      expect(restored, isNotNull);
      expect(restored!.exerciseKey, 'push_ups');
      expect(restored.wearLocation, RepWearLocation.bicep);
      expect(restored.reps, 10);
      expect(restored.hasGyro, isTrue);
    });

    test('W14: Erkennt 3 unterschiedliche Oberkörper-Übungen am Oberarm, trennt wrist/bicep, rät nicht bei unbekannter Übung', () {
      final library = <RepMotionTemplate>[];

      // 3 Sätze Liegestütze (hoher Tilt, moderates Dyn, langsameres Tempo)
      for (var i = 0; i < 3; i++) {
        library.add(extractRepTemplate(
          _mockSet(
            reps: 10 + i,
            repSec: 2.1 + i * 0.08,
            dynScale: 0.18,
            tiltScale: 0.95,
            vertScale: 0.18,
            gyroScale: 0.85,
            wear: RepWearLocation.bicep,
            harmonic2: 0.1,
          ),
          exerciseKey: 'push_ups',
          profileKind: MotionProfileKind.strongMove,
        )!);
      }

      // 3 Sätze Kniebeugen (dominantes Vertikal-Signal, kaum Tilt)
      for (var i = 0; i < 3; i++) {
        library.add(extractRepTemplate(
          _mockSet(
            reps: 8 + i,
            repSec: 2.6 + i * 0.1,
            dynScale: 0.40,
            tiltScale: 0.12,
            vertScale: 0.55,
            gyroScale: 0.10,
            wear: RepWearLocation.bicep,
            harmonic2: -0.2,
          ),
          exerciseKey: 'barbell_squat',
          profileKind: MotionProfileKind.bodyVertical,
        )!);
      }

      // 3 Sätze Rudern (hohes Dyn, mittlerer Tilt, schneller Zug)
      for (var i = 0; i < 3; i++) {
        library.add(extractRepTemplate(
          _mockSet(
            reps: 12,
            repSec: 1.5 + i * 0.05,
            dynScale: 0.55,
            tiltScale: 0.45,
            vertScale: 0.10,
            gyroScale: 0.50,
            wear: RepWearLocation.bicep,
            harmonic2: 0.35,
          ),
          exerciseKey: 'barbell_row',
          profileKind: MotionProfileKind.strongMove,
        )!);
      }

      // Query 1: Neuer Liegestütz-Satz mit Phasenversatz -> erkannt als push_ups
      final qPush = extractRepTemplate(
        _mockSet(
          reps: 11,
          repSec: 2.2,
          dynScale: 0.19,
          tiltScale: 0.92,
          vertScale: 0.17,
          gyroScale: 0.80,
          wear: RepWearLocation.bicep,
          harmonic2: 0.1,
          phaseShift: 1.4,
        ),
        exerciseKey: 'unknown',
        profileKind: MotionProfileKind.strongMove,
      )!;
      final mPush = matchLearnedExercise(query: qPush, templates: library);
      expect(mPush, isNotNull);
      expect(mPush!.exerciseKey, 'push_ups');
      expect(mPush.confidence, greaterThan(0.3));

      // Query 2: Neuer Kniebeugen-Satz -> erkannt als barbell_squat
      final qSquat = extractRepTemplate(
        _mockSet(
          reps: 9,
          repSec: 2.7,
          dynScale: 0.38,
          tiltScale: 0.14,
          vertScale: 0.52,
          gyroScale: 0.12,
          wear: RepWearLocation.bicep,
          harmonic2: -0.2,
        ),
        exerciseKey: 'unknown',
        profileKind: MotionProfileKind.bodyVertical,
      )!;
      final mSquat = matchLearnedExercise(query: qSquat, templates: library);
      expect(mSquat?.exerciseKey, 'barbell_squat');

      // Query 3: Neuer Ruder-Satz -> erkannt als barbell_row
      final qRow = extractRepTemplate(
        _mockSet(
          reps: 10,
          repSec: 1.55,
          dynScale: 0.53,
          tiltScale: 0.47,
          vertScale: 0.11,
          gyroScale: 0.48,
          wear: RepWearLocation.bicep,
          harmonic2: 0.35,
        ),
        exerciseKey: 'unknown',
        profileKind: MotionProfileKind.strongMove,
      )!;
      final mRow = matchLearnedExercise(query: qRow, templates: library);
      expect(mRow?.exerciseKey, 'barbell_row');

      // Query 4: Derselbe Liegestütz-Satz aber mit wearLocation=wrist -> KEIN Match
      // (strikte Trageort-Trennung!)
      final qWrongWear = extractRepTemplate(
        _mockSet(
          reps: 10,
          repSec: 2.2,
          dynScale: 0.19,
          tiltScale: 0.92,
          vertScale: 0.17,
          gyroScale: 0.80,
          wear: RepWearLocation.wrist,
        ),
        exerciseKey: 'unknown',
        profileKind: MotionProfileKind.tiltOnly,
      )!;
      expect(matchLearnedExercise(query: qWrongWear, templates: library), isNull);

      // Query 5: Völlig unbekannte Übung (extrem anderes Bewegungsmuster) -> null
      final qAlien = extractRepTemplate(
        _mockSet(
          reps: 6,
          repSec: 5.5,
          dynScale: 1.40,
          tiltScale: 1.80,
          vertScale: 1.20,
          gyroScale: 2.40,
          wear: RepWearLocation.bicep,
        ),
        exerciseKey: 'unknown',
        profileKind: MotionProfileKind.strongMove,
      )!;
      expect(matchLearnedExercise(query: qAlien, templates: library), isNull);
    });
  });
}
