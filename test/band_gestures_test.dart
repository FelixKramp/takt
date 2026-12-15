// THE DOUBLE-TAP PICKER — and the one action that made it worth building.
//
// The whole gesture engine shipped without this screen, so the mapping could
// never leave `none`. Two things it may not get wrong:
//   * it offers ONLY what this phone reported it can do. An action drawn and
//     then silently doing nothing is worse than one never offered;
//   * when native answers with nothing, the phone actions are absent AND the
//     screen says why, rather than leaving a gap to guess at.
//
// Rendered, not read: this project has paid three times for layout faults that
// inspecting a widget tree does not find.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/gestures/device_action.dart';
import 'package:openstrap_edge/gestures/gesture_dispatcher.dart';
import 'package:openstrap_edge/gestures/gesture_settings.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/profile/gestures.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What `GestureSettings.bootstrap` builds on a phone whose native side
/// answered: `none`, every in-app action, and the reported native ones.
Set<DeviceAction> _supported(Set<DeviceAction> native) => {
      DeviceAction.none,
      ...DeviceAction.values.where((a) => a.isInApp),
      ...native,
    };

Future<void> _pump(
  WidgetTester t, {
  required Set<DeviceAction> supported,
  DeviceAction chosen = DeviceAction.none,
  ValueChanged<DeviceAction>? onPick,
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  t.view.physicalSize = Size(390 * 3, 2400 * 3 * scale);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        theme: buildTheme(brightness),
        home: BandGesturesView(
          chosen: chosen,
          supported: supported,
          onPick: onPick,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  group('the picker renders', () {
    testWidgets('an iPhone is offered ring and torch, never volume or Tasker',
        (t) async {
      await _pump(t,
          supported:
              _supported({DeviceAction.ringPhone, DeviceAction.torch}));

      expect(layoutFaults, isEmpty);
      expect(find.text('Ring my phone'), findsOneWidget);
      expect(find.text('Flashlight'), findsOneWidget);
      expect(find.text('Log water'), findsOneWidget);
      expect(find.text('Do nothing'), findsOneWidget);
      // Not offerable on iOS, so not drawn.
      expect(find.text('Volume up'), findsNothing);
      expect(find.text('Broadcast to Tasker'), findsNothing);
      expect(find.text('Play / pause music'), findsNothing);
    });

    testWidgets('an Android phone gets the full native list', (t) async {
      await _pump(t,
          supported: _supported({
            DeviceAction.mediaPlayPause,
            DeviceAction.mediaNext,
            DeviceAction.mediaPrev,
            DeviceAction.volumeUp,
            DeviceAction.volumeDown,
            DeviceAction.ringPhone,
            DeviceAction.torch,
            DeviceAction.broadcastToTasker,
          }));

      expect(layoutFaults, isEmpty);
      for (final label in const [
        'Play / pause music',
        'Volume up',
        'Ring my phone',
        'Broadcast to Tasker',
        'Log water',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // No "why is this missing" note when nothing is missing.
      expect(find.textContaining('could not reach the system'), findsNothing);
    });

    testWidgets('native unreachable: the in-app actions stand, and the '
        'missing ones state their reason', (t) async {
      // capabilities() returned {} — the honest answer is not a bare gap.
      await _pump(t, supported: _supported({}));

      expect(layoutFaults, isEmpty);
      expect(find.text('Ring my phone'), findsNothing);
      expect(find.text('Flashlight'), findsNothing);
      // In-app actions act on our own data, so they are unaffected.
      expect(find.text('Log water'), findsOneWidget);
      expect(find.text('Mark a moment'), findsOneWidget);
      expect(find.textContaining('could not reach the system'), findsOneWidget);
      // Absence explains itself; it is never a bare dash.
      expect(find.text('—'), findsNothing);
    });

    testWidgets('a tap reports the action it is drawn next to', (t) async {
      DeviceAction? picked;
      await _pump(t,
          supported: _supported({DeviceAction.ringPhone}),
          onPick: (a) => picked = a);

      await t.tap(find.text('Log water'));
      await t.pumpAndSettle();
      expect(picked, DeviceAction.logWater);

      await t.tap(find.text('Ring my phone'));
      await t.pumpAndSettle();
      expect(picked, DeviceAction.ringPhone);
    });

    testWidgets('nothing overflows at 3.1x, in either theme', (t) async {
      for (final b in Brightness.values) {
        await _pump(t,
            supported: _supported({DeviceAction.ringPhone, DeviceAction.torch}),
            chosen: DeviceAction.logWater,
            scale: 3.1,
            brightness: b);
        expect(layoutFaults, isEmpty, reason: '$b');
      }
    });
  });

  group('log water dispatches', () {
    GestureDispatcher build(DeviceAction mapped, {required void Function() water,
        void Function()? moment}) {
      final s = GestureSettings()..doubleTap = mapped;
      return GestureDispatcher(
        settings: s,
        onLogWater: () async => water(),
        onMarkMoment: () async => moment?.call(),
      );
    }

    int now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

    test('a live double-tap mapped to water calls the water handler', () {
      var n = 0;
      build(DeviceAction.logWater, water: () => n++).onEvent(14, now(), '');
      expect(n, 1);
    });

    test('the 2 s debounce still owns the second tap', () {
      var n = 0;
      final d = build(DeviceAction.logWater, water: () => n++);
      d.onEvent(14, now(), '');
      d.onEvent(14, now(), '');
      expect(n, 1, reason: 'one physical tap can arrive twice from the band');
    });

    test('a tap drained from flash is too old to pour a glass', () {
      var n = 0;
      build(DeviceAction.logWater, water: () => n++)
          .onEvent(14, now() - 3600, '');
      expect(n, 0);
    });

    test('water is in-app, so it is offerable with no native at all', () {
      expect(DeviceAction.logWater.isInApp, isTrue);
      expect(DeviceAction.logWater.isNative, isFalse);
      // Persisted. Changing it orphans everyone who already picked it.
      expect(DeviceAction.logWater.id, 'log_water');
      expect(DeviceActionX.fromId('log_water'), DeviceAction.logWater);
    });

    test('TAKT: lastDoubleTapAt tracks live taps (even for none) and ignores stale taps', () {
      final s = GestureSettings()..doubleTap = DeviceAction.none;
      final d = GestureDispatcher(settings: s);
      addTearDown(d.dispose);

      d.onEvent(14, now() - 3600, '');
      expect(d.lastDoubleTapAt.value, isNull);

      d.onEvent(14, now(), '');
      expect(d.lastDoubleTapAt.value, isNotNull);
    });

    testWidgets('TAKT: live test card renders cleanly at 3.1x and triggers test/stop callbacks', (t) async {
      var tested = 0;
      var stopped = 0;
      t.view.physicalSize = Size(390 * 3, 2400 * 3 * 3.1);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);

      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3.1)),
          child: MaterialApp(
            locale: const Locale('de'),
            theme: buildTheme(Brightness.dark),
            home: BandGesturesView(
              chosen: DeviceAction.ringPhone,
              supported: _supported({DeviceAction.ringPhone, DeviceAction.torch}),
              showLiveTest: true,
              lastTapAt: DateTime(2026, 12, 5, 21, 58, 11),
              onTestAction: () => tested++,
              onStopRing: () => stopped++,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(layoutFaults, isEmpty);
      expect(find.byKey(const ValueKey('takt-gesture-test-card')), findsOneWidget);
      expect(find.textContaining('21:58:11'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('takt-gesture-test-btn')));
      await t.tap(find.byKey(const ValueKey('takt-gesture-stop-ring-btn')));
      expect(tested, 1);
      expect(stopped, 1);
    });
  });

  group('TAKT: 2x double-tap false-trigger guard', () {
    test('requires two double-taps within 0.4–4.5 s and blocks bumps, echoes & 3rd follow-up', () {
      var fakeNow = DateTime(2026, 12, 8, 12, 0, 0);
      GestureDispatcher.now = () => fakeNow;
      addTearDown(() => GestureDispatcher.now = DateTime.now);

      var fires = 0;
      final s = GestureSettings()
        ..doubleTap = DeviceAction.logWater
        ..requireDoubleConfirm = true;
      final d = GestureDispatcher(
        settings: s,
        onLogWater: () async => fires++,
      );
      addTearDown(d.dispose);

      void tap() => d.onEvent(14, fakeNow.millisecondsSinceEpoch ~/ 1000, '');

      // 1. Single accidental bike bump -> arms 1/2, does NOT fire.
      tap();
      expect(fires, 0);
      expect(d.awaitingSecondTap.value, isTrue);

      // 2. Duplicate BLE echo 250 ms later -> ignored, still armed.
      fakeNow = fakeNow.add(const Duration(milliseconds: 250));
      tap();
      expect(fires, 0);
      expect(d.awaitingSecondTap.value, isTrue);

      // 3. Intentional 2nd double-tap 1000 ms after 1st -> fires once, disarms.
      fakeNow = fakeNow.add(const Duration(milliseconds: 750));
      tap();
      expect(fires, 1);
      expect(d.awaitingSecondTap.value, isFalse);

      // 4. Accidental 3rd follow-up 1500 ms later (within 3 s cooldown) -> ignored.
      fakeNow = fakeNow.add(const Duration(milliseconds: 1500));
      tap();
      expect(fires, 1);
      expect(d.awaitingSecondTap.value, isFalse);

      // 5. After 3 s cooldown -> fresh 1/2 arms without firing.
      fakeNow = fakeNow.add(const Duration(milliseconds: 2000));
      tap();
      expect(fires, 1);
      expect(d.awaitingSecondTap.value, isTrue);

      // 6. Wait > 4.5 s -> expired, next tap re-arms 1/2 without firing.
      fakeNow = fakeNow.add(const Duration(milliseconds: 5000));
      tap();
      expect(fires, 1);
      expect(d.awaitingSecondTap.value, isTrue);

      // 7. Follow-up 900 ms later -> fires 2nd time.
      fakeNow = fakeNow.add(const Duration(milliseconds: 900));
      tap();
      expect(fires, 2);
      expect(d.awaitingSecondTap.value, isFalse);
    });

    test('changing action between taps re-arms instead of firing new action; resetPendingConfirm disarms', () async {
      SharedPreferences.setMockInitialValues({});
      var fakeNow = DateTime(2026, 12, 8, 12, 10, 0);
      GestureDispatcher.now = () => fakeNow;
      addTearDown(() => GestureDispatcher.now = DateTime.now);

      var waterFires = 0;
      var momentFires = 0;
      final s = GestureSettings()
        ..doubleTap = DeviceAction.logWater
        ..requireDoubleConfirm = true;
      final d = GestureDispatcher(
        settings: s,
        onLogWater: () async => waterFires++,
        onMarkMoment: () async => momentFires++,
      );
      addTearDown(d.dispose);

      d.onEvent(14, fakeNow.millisecondsSinceEpoch ~/ 1000, '');
      expect(d.awaitingSecondTap.value, isTrue);

      // Switching action without resetting: tap 2 must NOT confirm the new action on 1 tap.
      await s.setDoubleTap(DeviceAction.markMoment);
      fakeNow = fakeNow.add(const Duration(milliseconds: 1000));
      d.onEvent(14, fakeNow.millisecondsSinceEpoch ~/ 1000, '');
      expect(waterFires, 0);
      expect(momentFires, 0);
      expect(d.awaitingSecondTap.value, isTrue);

      // Explicit reset clears the armed state immediately.
      d.resetPendingConfirm();
      expect(d.awaitingSecondTap.value, isFalse);

      // Disabling 2x confirm lets the next single double-tap fire normally.
      await s.setRequireDoubleConfirm(false);
      fakeNow = fakeNow.add(const Duration(milliseconds: 1000));
      d.onEvent(14, fakeNow.millisecondsSinceEpoch ~/ 1000, '');
      expect(momentFires, 1);
      expect(d.awaitingSecondTap.value, isFalse);
    });

    test('bootstrap defaults requireDoubleConfirm=true for ring_phone and respects explicit override', () async {
      const ch = MethodChannel('openstrap/device_actions');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'capabilities') return ['ring_phone', 'torch'];
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, null));

      // Existing ring_phone without explicit confirm preference -> defaults true.
      SharedPreferences.setMockInitialValues({'gesture_double_tap': 'ring_phone'});
      final s1 = GestureSettings();
      await s1.bootstrap();
      expect(s1.doubleTap, DeviceAction.ringPhone);
      expect(s1.requireDoubleConfirm, isTrue);
      expect(s1.hasExplicitConfirmChoice, isFalse);

      // Explicit toggle to false persists across a fresh bootstrap.
      await s1.setRequireDoubleConfirm(false);
      expect(s1.hasExplicitConfirmChoice, isTrue);
      final s2 = GestureSettings();
      await s2.bootstrap();
      expect(s2.requireDoubleConfirm, isFalse);
      expect(s2.hasExplicitConfirmChoice, isTrue);

      // Non-ring action without explicit confirm preference -> defaults false.
      SharedPreferences.setMockInitialValues({'gesture_double_tap': 'log_water'});
      final s3 = GestureSettings();
      await s3.bootstrap();
      expect(s3.requireDoubleConfirm, isFalse);
      expect(s3.hasExplicitConfirmChoice, isFalse);

      // syncDefaultConfirmForAction follows action without making choice explicit.
      await s3.setDoubleTap(DeviceAction.ringPhone);
      s3.syncDefaultConfirmForAction();
      expect(s3.requireDoubleConfirm, isTrue);
      expect(s3.hasExplicitConfirmChoice, isFalse);

      await s3.setDoubleTap(DeviceAction.torch);
      s3.syncDefaultConfirmForAction();
      expect(s3.requireDoubleConfirm, isFalse);
      expect(s3.hasExplicitConfirmChoice, isFalse);

      // Once user explicitly picks 2x, switching away keeps 2x intact.
      await s3.setRequireDoubleConfirm(true);
      await s3.setDoubleTap(DeviceAction.logWater);
      s3.syncDefaultConfirmForAction();
      expect(s3.requireDoubleConfirm, isTrue);
      expect(s3.hasExplicitConfirmChoice, isTrue);

      // Unsupported ring_phone fallback in bootstrap resets requireDoubleConfirm to false.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'capabilities') return <String>[];
        return null;
      });
      SharedPreferences.setMockInitialValues({'gesture_double_tap': 'ring_phone'});
      final s4 = GestureSettings();
      await s4.bootstrap();
      expect(s4.doubleTap, DeviceAction.none);
      expect(s4.requireDoubleConfirm, isFalse);
      expect(s4.hasExplicitConfirmChoice, isFalse);
    });

    test('exact boundaries (399/400 ms, 4500/4501 ms, 2999/3000 ms) & backward clock jump', () {
      var fakeNow = DateTime(2026, 12, 8, 13, 0, 0);
      GestureDispatcher.now = () => fakeNow;
      addTearDown(() => GestureDispatcher.now = DateTime.now);

      var fires = 0;
      final s = GestureSettings()
        ..doubleTap = DeviceAction.logWater
        ..requireDoubleConfirm = true;
      final d = GestureDispatcher(
        settings: s,
        onLogWater: () async => fires++,
      );
      addTearDown(d.dispose);

      void tap() => d.onEvent(14, fakeNow.millisecondsSinceEpoch ~/ 1000, '');

      // 399 ms is ignored; 400 ms confirms.
      tap();
      fakeNow = fakeNow.add(const Duration(milliseconds: 399));
      tap();
      expect(fires, 0);
      fakeNow = fakeNow.add(const Duration(milliseconds: 1));
      tap();
      expect(fires, 1);

      // 2999 ms post-fire cooldown drops tap; 3000 ms arms fresh 1/2.
      fakeNow = fakeNow.add(const Duration(milliseconds: 2999));
      tap();
      expect(d.awaitingSecondTap.value, isFalse);
      fakeNow = fakeNow.add(const Duration(milliseconds: 1));
      tap();
      expect(d.awaitingSecondTap.value, isTrue);

      // 4500 ms confirms; 4501 ms expires and re-arms instead of firing.
      fakeNow = fakeNow.add(const Duration(milliseconds: 4500));
      tap();
      expect(fires, 2);

      // Backward wall-clock jump during cooldown must not lock out future taps.
      fakeNow = fakeNow.subtract(const Duration(seconds: 60));
      tap();
      expect(d.awaitingSecondTap.value, isTrue);

      // Backward clock jump while armed re-arms cleanly without firing.
      fakeNow = fakeNow.subtract(const Duration(seconds: 5));
      tap();
      expect(fires, 2);
      expect(d.awaitingSecondTap.value, isTrue);

      // 4501 ms expires and re-arms without firing.
      fakeNow = fakeNow.add(const Duration(milliseconds: 4501));
      tap();
      expect(fires, 2);
      expect(d.awaitingSecondTap.value, isTrue);
    });

    testWidgets('4.5 s reset timer automatically clears awaitingSecondTap', (t) async {
      final s = GestureSettings()
        ..doubleTap = DeviceAction.logWater
        ..requireDoubleConfirm = true;
      final d = GestureDispatcher(
        settings: s,
        onLogWater: () async {},
      );
      addTearDown(d.dispose);

      d.onEvent(14, DateTime.now().millisecondsSinceEpoch ~/ 1000, '');
      expect(d.awaitingSecondTap.value, isTrue);

      await t.pump(const Duration(milliseconds: 4400));
      expect(d.awaitingSecondTap.value, isTrue);

      await t.pump(const Duration(milliseconds: 200));
      expect(d.awaitingSecondTap.value, isFalse);
    });

    testWidgets('trigger mode switcher & 1/2 awaiting state render cleanly at 3.1x (DE & EN)', (t) async {
      bool? lastChoice;
      t.view.physicalSize = Size(390 * 3, 2800 * 3 * 3.1);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);

      for (final locale in const [Locale('de'), Locale('en')]) {
        for (final b in Brightness.values) {
          await t.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(3.1)),
              child: MaterialApp(
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: buildTheme(b),
                home: BandGesturesView(
                  chosen: DeviceAction.ringPhone,
                  supported: _supported({DeviceAction.ringPhone, DeviceAction.torch}),
                  showLiveTest: true,
                  requireDoubleConfirm: true,
                  awaitingSecondTap: true,
                  onToggleConfirm: (v) => lastChoice = v,
                ),
              ),
            ),
          );
          await t.pumpAndSettle();

          expect(layoutFaults, isEmpty, reason: '$locale $b');
          expect(
            find.textContaining(locale.languageCode == 'de' ? '1/2 erkannt' : '1/2 received'),
            findsOneWidget,
          );
        }
      }

      await t.tap(find.byKey(const ValueKey('takt-trigger-single')));
      expect(lastChoice, isFalse);
      await t.tap(find.byKey(const ValueKey('takt-trigger-double')));
      expect(lastChoice, isTrue);
    });
  });
}

/// Layout faults are reported as caught exceptions, not failed matchers — a
/// negative margin asserting on every build still leaves a findable tree.
List<Object> get layoutFaults {
  final out = <Object>[];
  while (true) {
    final e = TestWidgetsFlutterBinding.instance.takeException();
    if (e == null) break;
    out.add(e as Object);
  }
  return out;
}
