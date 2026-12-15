import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/ble/ble_engine.dart';
import 'package:openstrap_edge/ble/ble_state.dart' show LiveStreamOwners, desiredLiveStreams;
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/step_calibration.dart' show Wearing;
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/reps/exercise_motion_profile.dart';
import 'package:openstrap_edge/takt/reps/rep_bridge.dart';
import 'package:openstrap_edge/takt/reps/rep_controller.dart';
import 'package:openstrap_edge/takt/reps/rep_counter.dart';
import 'package:openstrap_edge/takt/reps/rep_live_card.dart';
import 'package:openstrap_edge/takt/reps/rep_matcher.dart';
import 'package:openstrap_edge/takt/reps/rep_template.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart' show LoggedSet;
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:openstrap_protocol/openstrap_protocol.dart' as proto;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Widget _wrap(Widget child, {String lang = 'de', double textScale = 1.0}) =>
    MaterialApp(
      locale: Locale(lang),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: buildTheme(Brightness.dark),
      builder: (ctx, w) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: w!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

/// Prüft, dass JEDE angezeigte Ziffer im Teilbaum von [root] unter einem
/// `StripeDodge` liegt (Feature 02 / B5 / W11).
void _assertAllDigitsDodgedIn(WidgetTester t, Finder root) {
  final rootRo = t.renderObject(root);
  final off = <String>[];
  void visit(RenderObject ro, bool dodged) {
    final nowDodged = dodged || ro is RenderStripeDodge;
    if (ro is RenderParagraph) {
      final text = ro.text.toPlainText();
      if (RegExp(r'\d').hasMatch(text) && !nowDodged) {
        off.add(text);
      }
    }
    ro.visitChildren((c) => visit(c, nowDodged));
  }

  visit(rootRo, false);
  expect(off, isEmpty, reason: 'Ziffern ohne StripeDodge in TaktRepLiveCard: $off');
}

String _toHex(Uint8List b) =>
    [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

String _gen5RepFrameHex(int sec, {double tiltDeg = 70.0, bool active = true}) {
  final b = Uint8List(proto.kGen5V21InnerLen);
  final v = ByteData.sublistView(b);
  b[0] = 0x2B;
  b[1] = 21;
  v.setUint32(7, 1765000000 + sec, Endian.little);
  v.setUint16(14, 100, Endian.little);
  v.setUint16(16, 100, Endian.little);
  v.setUint16(620, 100, Endian.little);
  v.setUint16(622, 100, Endian.little);
  final tiltRad = tiltDeg * math.pi / 180.0;
  const omega = math.pi; // 2.0 s/Rep
  for (var i = 0; i < 100; i++) {
    final t = sec + i / 100.0;
    final angle = active ? 0.5 * tiltRad * (1.0 - math.cos(omega * t)) : 0.0;
    final dps = active
        ? (0.5 * tiltRad * omega * math.sin(omega * t)) * (180.0 / math.pi)
        : 0.0;
    final ay = math.sin(angle);
    final az = math.cos(angle) + (active ? 0.25 * math.sin(omega * t) : 0.0);
    v.setInt16(20 + 2 * i, 0, Endian.little);
    v.setInt16(220 + 2 * i, (ay / proto.kGen5AccelScaleG).round(), Endian.little);
    v.setInt16(420 + 2 * i, (az / proto.kGen5AccelScaleG).round(), Endian.little);
    v.setInt16(632 + 2 * i, (dps / proto.kGen5GyroScaleDps).round(), Endian.little);
  }
  return _toHex(b);
}

class _FakeBridge implements LiveRepBridge {
  _FakeBridge(LiveRepSnapshot initial) : _notifier = ValueNotifier(initial);
  final ValueNotifier<LiveRepSnapshot> _notifier;
  VoidCallback? autoLogHandler;
  bool cancelledAutoLog = false;
  bool dismissedSuggestion = false;
  String? lastConfirmedExercise;
  int? lastConfirmedReps;
  bool paused = false;
  bool resting = false;

  void emit(LiveRepSnapshot s) => _notifier.value = s;

  @override
  ValueListenable<LiveRepSnapshot> get listenable => _notifier;

  @override
  void setEnabled(bool on) {
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: on,
      autoLog: s.autoLog,
      status: on ? RepLiveStatus.ready : RepLiveStatus.disabled,
      wearLocation: s.wearLocation,
      motionProfile: s.motionProfile,
      reps: s.reps,
      activityLevel: s.activityLevel,
      setRevision: s.setRevision,
    );
  }

  @override
  void setAutoLog(bool on) {
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: s.enabled,
      autoLog: on,
      bandBuzz: s.bandBuzz,
      learnedTemplateCount: s.learnedTemplateCount,
      status: s.status,
      wearLocation: s.wearLocation,
      motionProfile: s.motionProfile,
      reps: s.reps,
      activityLevel: s.activityLevel,
      setRevision: s.setRevision,
    );
  }

  @override
  void setBandBuzz(bool on) {
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: s.enabled,
      autoLog: s.autoLog,
      bandBuzz: on,
      learnedTemplateCount: s.learnedTemplateCount,
      status: s.status,
      wearLocation: s.wearLocation,
      motionProfile: s.motionProfile,
      reps: s.reps,
      activityLevel: s.activityLevel,
      setRevision: s.setRevision,
    );
  }

  @override
  Future<void> clearLearnedTemplates() async {
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: s.enabled,
      autoLog: s.autoLog,
      bandBuzz: s.bandBuzz,
      learnedTemplateCount: 0,
      status: s.status,
      wearLocation: s.wearLocation,
      motionProfile: s.motionProfile,
      reps: s.reps,
      activityLevel: s.activityLevel,
      setRevision: s.setRevision,
    );
  }

  @override
  void setWearLocation(RepWearLocation loc) {
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: s.enabled,
      autoLog: s.autoLog,
      bandBuzz: s.bandBuzz,
      learnedTemplateCount: s.learnedTemplateCount,
      status: s.status,
      wearLocation: loc,
      motionProfile: motionProfileFor(_exKey, loc),
      reps: 0,
      activityLevel: 0,
      setRevision: s.setRevision,
    );
  }

  String? _exKey;
  @override
  void setExercise(
    String? key, {
    String? label,
    bool preservePendingSet = false,
  }) {
    _exKey = key;
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: s.enabled,
      autoLog: s.autoLog,
      bandBuzz: s.bandBuzz,
      learnedTemplateCount: s.learnedTemplateCount,
      status: preservePendingSet ? s.status : RepLiveStatus.ready,
      wearLocation: s.wearLocation,
      motionProfile: motionProfileFor(key, s.wearLocation, exerciseLabel: label),
      reps: preservePendingSet ? s.reps : 0,
      activityLevel: s.activityLevel,
      setRevision: s.setRevision,
    );
  }

  @override
  void setPaused(bool p) => paused = p;

  @override
  void setResting(bool r) => resting = r;

  @override
  void attachAutoLogHandler(VoidCallback? onAutoLog) => autoLogHandler = onAutoLog;

  @override
  void cancelAutoLog() {
    cancelledAutoLog = true;
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: s.enabled,
      autoLog: s.autoLog,
      status: s.status,
      wearLocation: s.wearLocation,
      motionProfile: s.motionProfile,
      reps: s.reps,
      activityLevel: s.activityLevel,
      setRevision: s.setRevision,
      autoLogSecondsLeft: null,
    );
  }

  @override
  void onSetConfirmed({required String exerciseKey, required int reps}) {
    lastConfirmedExercise = exerciseKey;
    lastConfirmedReps = reps;
  }

  @override
  void dismissSuggestion() {
    dismissedSuggestion = true;
    final s = _notifier.value;
    _notifier.value = LiveRepSnapshot(
      enabled: s.enabled,
      autoLog: s.autoLog,
      status: s.status,
      wearLocation: s.wearLocation,
      motionProfile: s.motionProfile,
      reps: s.reps,
      activityLevel: s.activityLevel,
      setRevision: s.setRevision,
      suggestedExercise: null,
    );
  }

  @override
  void startRecording() {}
  @override
  void stopRecording({int? trueReps}) {}
  @override
  Future<bool> shareRecording({int? trueReps, Rect? origin}) async => true;
  @override
  void clearRecording() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await LocalDb.close();
    LocalDb.dbName = 'takt_rep_ui_test.db';
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });

  tearDownAll(() async {
    await LocalDb.close();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    Prefs.setBool('takt.reps.enabled.v1', true);
    Prefs.setBool('takt.reps.auto_log.v1', false);
    Prefs.setString('takt.reps.wear_location.v1', '');
    BleEngine.resetBandClaimForTest();
  });

  group('Feature 17: Stream-Besitz, Pedometer-Schutz & DB-Persistenz', () {
    test('W1: strengthRepTracking aktiviert 100-Hz-IMU (auch im Hintergrund) und schaltet beim Stopp aus', () {
      const ownersOn = LiveStreamOwners(
        activeWorkout: true,
        strengthRepTracking: true,
        foreground: false, // gesperrter Bildschirm in der Hosentasche
      );
      expect(
        desiredLiveStreams(ownersOn, gen5: true, standardHrFallback: false).imu,
        isTrue,
      );
      // Funk-Fallback gewinnt ehrlich (R4)
      expect(
        desiredLiveStreams(ownersOn, gen5: true, standardHrFallback: true).imu,
        isFalse,
      );

      final app = AppState.forTesting();
      addTearDown(app.dispose);
      app.startWorkout(type: 'bodyweight');
      expect(app.debugLiveOwners.strengthRepTracking, isTrue);

      // Deaktivieren schaltet Stream aus
      app.repController.setEnabled(false);
      expect(app.debugLiveOwners.strengthRepTracking, isFalse);

      // Wieder an -> aktiv, Stopp -> aus
      app.repController.setEnabled(true);
      expect(app.debugLiveOwners.strengthRepTracking, isTrue);
      app.repController.onWorkoutStopped();
      expect(app.debugLiveOwners.strengthRepTracking, isFalse);
    });

    test('W2: Krafttraining mit 100-Hz-IMU erzeugt exakt 0 Pedometer-Schritte', () {
      final app = AppState.forTesting();
      addTearDown(app.dispose);
      app.startWorkout(type: 'weight_training');
      expect(app.debugLiveOwners.strengthRepTracking, isTrue);

      // 10 s periodische Arm-Signale (die wie Schritte aussehen könnten)
      for (var sec = 0; sec < 10; sec++) {
        final mags = [
          for (var i = 0; i < 100; i++)
            1.0 + 0.45 * math.sin(2.0 * math.pi * 1.9 * (sec + i / 100.0)),
        ];
        app.debugFeedLiveAccel(mags, atMs: (sec + 1) * 1000);
      }
      expect(app.liveStrapRawSteps, 0);
    });

    test('W10: Controller vorbelegt Oberarm aus Wearing.bicep und trennt von Handgelenk', () async {
      var desired = false;
      final ctrl = TaktRepController(
        isConnected: () => true,
        isBluetoothOff: () => false,
        isRadioFallback: () => false,
        onStreamDesiredChanged: (v) => desired = v,
        readDeviceWearing: () async => Wearing.bicep,
      );
      addTearDown(ctrl.dispose);

      ctrl.onWorkoutStarted('bodyweight');
      await Future<void>.delayed(Duration.zero);
      expect(desired, isTrue);
      expect(ctrl.listenable.value.wearLocation, RepWearLocation.bicep);

      // Liegestütze am Oberarm -> strongMove (kein lowSignal)
      ctrl.setExercise('push_ups');
      expect(ctrl.listenable.value.motionProfile.kind, MotionProfileKind.strongMove);

      // Bizepscurls am Oberarm -> lowSignal-Hinweis
      ctrl.setExercise('bicep_curls');
      expect(ctrl.listenable.value.motionProfile.kind, MotionProfileKind.lowSignal);

      // 1-Tipp-Wechsel aufs Handgelenk -> sofort strongMove!
      ctrl.setWearLocation(RepWearLocation.wrist);
      expect(ctrl.listenable.value.wearLocation, RepWearLocation.wrist);
      expect(ctrl.listenable.value.motionProfile.kind, MotionProfileKind.strongMove);
    });

    test('W13: SQLite takt_rep_template speichert max. 10 pro (exercise, wear) und wipeAll leert sie', () async {
      await LocalDb.deleteAllTaktRepTemplates();
      final baseSet = CompletedRepSet(
        reps: 8,
        durationMs: 16000,
        wearLocation: RepWearLocation.bicep,
        hasGyro: true,
        signalSamples: [for (var i = 0; i < 200; i++) math.sin(i * 0.25)],
        dynSamples: List<double>.filled(200, 0.25),
        tiltSamples: List<double>.filled(200, 0.8),
        vertSamples: List<double>.filled(200, 0.15),
        gyroSamples: List<double>.filled(200, 0.6),
      );
      for (var i = 0; i < 12; i++) {
        final tpl = extractRepTemplate(
          baseSet,
          exerciseKey: 'push_ups',
          profileKind: MotionProfileKind.strongMove,
          nowMs: 1000 + i,
        )!;
        await LocalDb.saveTaktRepTemplate(tpl.toDbRow(), maxPerExercise: 10);
      }

      final rows = await LocalDb.taktRepTemplatesForWear('bicep');
      expect(rows.length, 10);
      final wristRows = await LocalDb.taktRepTemplatesForWear('wrist');
      expect(wristRows, isEmpty);

      await LocalDb.wipeAll();
      final afterWipe = await LocalDb.taktRepTemplatesForWear('bicep');
      expect(afterWipe, isEmpty);
    });
  });

  group('Feature 17: LiveStrength & TaktRepLiveCard UI (W7–W11)', () {
    testWidgets('W7/W8: Satzende füllt REPS-Stepper, ±1 schützt vor Überschreiben, Auto-Log speichert', (t) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      LiveDraft.begin(
        Activity('Bodyweight', Icons.fitness_center, C.purple, Track.sets, 4.5),
      );
      LiveDraft.current!.put('exercise_plan', ['push_ups']);
      LiveDraft.current!.put('exercise_index', 0);
      addTearDown(LiveDraft.clear);

      final bridge = _FakeBridge(LiveRepSnapshot(
        enabled: true,
        autoLog: false,
        status: RepLiveStatus.ready,
        wearLocation: RepWearLocation.bicep,
        motionProfile: motionProfileFor('push_ups', RepWearLocation.bicep),
        reps: 0,
        activityLevel: 0.1,
        setRevision: 0,
      ));
      List<LoggedSet>? savedSets;

      await t.pumpWidget(MaterialApp(
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: buildTheme(Brightness.dark),
        home: LiveStrength(
          Activity('Bodyweight', Icons.fitness_center, C.purple, Track.sets, 4.5),
          reps: bridge,
          onSets: (s) => savedSets = s,
        ),
      ));
      await t.pump();

      // Satz fertig mit 14 Reps -> REPS-Stepper übernimmt 14
      bridge.emit(LiveRepSnapshot(
        enabled: true,
        autoLog: false,
        status: RepLiveStatus.setReady,
        wearLocation: RepWearLocation.bicep,
        motionProfile: motionProfileFor('push_ups', RepWearLocation.bicep),
        reps: 14,
        activityLevel: 0.0,
        setRevision: 1,
      ));
      await t.pump();
      expect(find.text('14'), findsWidgets);

      // Manuelles +1 auf 15 -> darf beim nächsten Event nicht überschrieben werden
      // (letztes Plus-Icon im Stepper = REPS +1; erst sicherstellen dass sichtbar)
      final repsPlus = find.byIcon(LucideIcons.plus).at(2);
      await t.ensureVisible(repsPlus);
      await t.tap(repsPlus);
      await t.pump();
      expect(find.text('15'), findsOneWidget);
      expect(bridge.cancelledAutoLog, isTrue);

      bridge.emit(LiveRepSnapshot(
        enabled: true,
        autoLog: false,
        status: RepLiveStatus.setReady,
        wearLocation: RepWearLocation.bicep,
        motionProfile: motionProfileFor('push_ups', RepWearLocation.bicep),
        reps: 9,
        activityLevel: 0.0,
        setRevision: 2,
      ));
      await t.pump();
      // Bleibt auf 15 statt 9!
      expect(find.text('15'), findsOneWidget);

      // Auto-Log-Handler löst logSet aus und bestätigt den Satz an der Bridge
      bridge.autoLogHandler?.call();
      await t.pump();
      expect(savedSets, hasLength(1));
      expect(savedSets!.first.reps, 15);
      expect(bridge.lastConfirmedExercise, 'push_ups');
      expect(bridge.lastConfirmedReps, 15);
      expect(bridge.resting, isTrue);

      // Aufräumen damit kein Rest-Timer offen bleibt
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('W9/W10/W11: Alle Ziffern in StripeDodge, Status-Banner, 320 px & 2.0 Schrift (DE & EN)', (t) async {
      for (final lang in ['de', 'en']) {
        t.view.physicalSize = const Size(320, 2000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final bridge = _FakeBridge(LiveRepSnapshot(
          enabled: true,
          autoLog: true,
          bandBuzz: false,
          learnedTemplateCount: 6,
          status: RepLiveStatus.setReady,
          wearLocation: RepWearLocation.bicep,
          motionProfile: motionProfileFor('bicep_curls', RepWearLocation.bicep),
          reps: 12,
          activityLevel: 0.6,
          setRevision: 1,
          achievedHz: 98.4,
          hasGyro: true,
          autoLogSecondsLeft: 4,
          suggestedExercise: const ExerciseMatchResult(
            exerciseKey: 'push_ups',
            confidence: 0.85,
            bestDistance: 0.2,
            secondDistance: 0.9,
          ),
          recording: true,
          recordedFrames: 7,
        ));

        await t.pumpWidget(_wrap(
          TaktRepLiveCard(
            bridge: bridge,
            currentReps: 12,
            exerciseLabelOf: (k) => k == 'push_ups' ? 'Liegestütze' : k,
          ),
          lang: lang,
          textScale: 2.0,
        ));
        await t.pump();

        expect(t.takeException(), isNull, reason: 'Overflow ($lang, 320px, 2.0x)');
        expect(find.byKey(const ValueKey('takt-rep-low-signal-hint')), findsOneWidget);
        expect(find.byKey(const ValueKey('takt-rep-autolog-bar')), findsOneWidget);
        expect(find.byKey(const ValueKey('takt-rep-suggestion-bar')), findsOneWidget);

        // Tools aufklappen und ebenfalls auf StripeDodge prüfen
        await t.tap(find.byKey(const ValueKey('takt-rep-tools-toggle')));
        await t.pump();
        expect(t.takeException(), isNull);
        _assertAllDigitsDodgedIn(t, find.byKey(const ValueKey('takt-rep-live-card')));

        // Ehrliche Fehlerzustände (W9)
        for (final st in [
          RepLiveStatus.bluetoothOff,
          RepLiveStatus.disconnected,
          RepLiveStatus.radioFallback,
          RepLiveStatus.lowRate,
        ]) {
          bridge.emit(LiveRepSnapshot(
            enabled: true,
            autoLog: false,
            status: st,
            wearLocation: RepWearLocation.bicep,
            motionProfile: motionProfileFor('push_ups', RepWearLocation.bicep),
            reps: 0,
            activityLevel: 0,
            setRevision: 0,
            achievedHz: 14.0,
          ));
          await t.pump();
          expect(find.byKey(const ValueKey('takt-rep-issue-banner')), findsOneWidget);
          _assertAllDigitsDodgedIn(t, find.byKey(const ValueKey('takt-rep-live-card')));
        }
      }
    });

    test('W1/W4 End-to-End: TaktRepController zählt echten Gen5-Liegestütz-Satz am Oberarm', () async {
      final ctrl = TaktRepController(
        isConnected: () => true,
        isBluetoothOff: () => false,
        isRadioFallback: () => false,
        onStreamDesiredChanged: (_) {},
        readDeviceWearing: () async => Wearing.bicep,
        onPhoneHaptic: () {},
      );
      addTearDown(ctrl.dispose);

      ctrl.onWorkoutStarted('bodyweight');
      await Future<void>.delayed(Duration.zero);
      ctrl.setExercise('push_ups');

      // 2 s Ruhe + 10 s (5 Reps @ 2 s) + 5 s Ruhe = 17 Pakete
      for (var sec = 0; sec < 17; sec++) {
        final active = sec >= 2 && sec < 12;
        ctrl.onRawFrame(0x2B, _gen5RepFrameHex(sec, active: active), (sec + 1) * 1000);
      }

      expect(ctrl.listenable.value.status, RepLiveStatus.setReady);
      expect(ctrl.listenable.value.reps, 5);
      expect(ctrl.listenable.value.hasGyro, isTrue);
      expect(ctrl.listenable.value.achievedHz, closeTo(100.0, 5.0));
    });

    testWidgets('W7/R10: Wiederöffnen von LiveStrength nach Minimieren übernimmt offenen setReady-Stand', (t) async {
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      LiveDraft.begin(
        Activity('Bodyweight', Icons.fitness_center, C.purple, Track.sets, 4.5),
      );
      LiveDraft.current!.put('exercise_plan', ['push_ups']);
      LiveDraft.current!.put('exercise_index', 0);
      addTearDown(LiveDraft.clear);

      // Satz wurde in der Hosentasche beendet, bevor LiveStrength wieder geöffnet wird
      final bridge = _FakeBridge(LiveRepSnapshot(
        enabled: true,
        autoLog: false,
        status: RepLiveStatus.setReady,
        wearLocation: RepWearLocation.bicep,
        motionProfile: motionProfileFor('push_ups', RepWearLocation.bicep),
        reps: 16,
        activityLevel: 0.0,
        setRevision: 3,
      ));

      await t.pumpWidget(MaterialApp(
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: buildTheme(Brightness.dark),
        home: LiveStrength(
          Activity('Bodyweight', Icons.fitness_center, C.purple, Track.sets, 4.5),
          reps: bridge,
        ),
      ));
      await t.pump();
      // Sowohl Live-Karte als auch REPS-Stepper zeigen 16!
      expect(find.text('16'), findsNWidgets(2));
      await t.pumpWidget(const SizedBox());
    });
  });
}
