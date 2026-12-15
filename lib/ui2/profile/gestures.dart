// What a double-tap on the band does.
//
// The engine for this shipped a long time ago — the event decode, the recency
// and debounce guards, the persisted mapping, the native channel — and then the
// screen that sets it died with the old `lib/ui` tree. So the mapping sat on its
// `none` default with nothing able to change it: a feature that ran on every
// live event and could never do anything. This is the missing half.
//
// The list is not a fixed menu. It is whatever THIS phone said it can actually
// do — `GestureSettings.supported`, seeded from `DeviceActions.capabilities()`.
// An action drawn here and then silently doing nothing is worse than one that
// was never offered: iOS cannot touch system volume or a third-party player, and
// only Android has the Tasker broadcast, so on an iPhone those are simply not in
// the list. When native answers with nothing at all, the phone actions are
// absent AND SAY SO, rather than leaving a gap to guess at.

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../gestures/device_action.dart';
import '../../l10n/app_localizations.dart';
import '../../platform/device_actions.dart';
import '../../state/app_state.dart';
import '../ui2.dart';
import 'profile.dart';

class BandGestures extends StatefulWidget {
  const BandGestures({super.key});

  @override
  State<BandGestures> createState() => _BandGesturesState();
}

class _BandGesturesState extends State<BandGestures> {
  bool _ringing = false;

  @override
  void initState() {
    super.initState();
    _refreshRinging();
  }

  Future<void> _refreshRinging() async {
    final active = await DeviceActions.isRinging();
    if (mounted && active != _ringing) setState(() => _ringing = active);
  }

  Future<void> _pick(AppState app, DeviceAction next) async {
    final prev = app.gestureSettings.doubleTap;
    if ((prev == DeviceAction.ringPhone || _ringing) &&
        next != DeviceAction.ringPhone) {
      await DeviceActions.stopRing();
      if (mounted) setState(() => _ringing = false);
    }
    app.resetPendingDoubleTap();
    await app.gestureSettings.setDoubleTap(next);
    // Solange der Nutzer den Auslöser nicht manuell umgestellt hat, folgt der
    // Default konsistent der Aktion (2× bei Handy suchen, sonst 1×).
    app.gestureSettings.syncDefaultConfirmForAction();
  }

  Future<void> _testAction(DeviceAction action) async {
    if (action == DeviceAction.ringPhone && _ringing) {
      await DeviceActions.stopRing();
    } else {
      await DeviceActions.perform(action.id);
    }
    await _refreshRinging();
  }

  Future<void> _stopRing() async {
    await DeviceActions.stopRing();
    await _refreshRinging();
  }

  @override
  Widget build(BuildContext c) {
    // `gestureSettings` is a ChangeNotifier the dispatcher reads live, so the
    // screen listens to the same object rather than keeping its own copy —
    // picking an action has to move the thing the band is about to consult.
    final app = c.read<AppState>();
    final g = app.gestureSettings;
    return ListenableBuilder(
      listenable: Listenable.merge([
        g,
        app.lastDoubleTapAt,
        app.awaitingSecondDoubleTap,
      ]),
      builder: (c, _) => BandGesturesView(
        chosen: g.doubleTap,
        supported: g.supported,
        onPick: (a) => _pick(app, a),
        showLiveTest: true,
        requireDoubleConfirm: g.requireDoubleConfirm,
        onToggleConfirm: (v) {
          app.resetPendingDoubleTap();
          unawaited(g.setRequireDoubleConfirm(v));
        },
        awaitingSecondTap: g.requireDoubleConfirm &&
            g.doubleTap != DeviceAction.none &&
            app.awaitingSecondDoubleTap.value,
        isRinging: _ringing,
        lastTapAt: app.lastDoubleTapAt.value,
        onTestAction: g.doubleTap.isNative
            ? () => _testAction(g.doubleTap)
            : null,
        onStopRing: (_ringing || g.doubleTap == DeviceAction.ringPhone)
            ? _stopRing
            : null,
      ),
    );
  }
}

class BandGesturesView extends StatelessWidget {
  final DeviceAction chosen;

  /// What this phone can do. Always contains [DeviceAction.none].
  final Set<DeviceAction> supported;

  final ValueChanged<DeviceAction>? onPick;

  /// TAKT: Optionales Live-Feedback, 2×-Fehlalarm-Schutz und Test-Buttons.
  final bool showLiveTest;
  final bool requireDoubleConfirm;
  final ValueChanged<bool>? onToggleConfirm;
  final bool awaitingSecondTap;
  final bool isRinging;
  final DateTime? lastTapAt;
  final VoidCallback? onTestAction;
  final VoidCallback? onStopRing;

  const BandGesturesView({
    super.key,
    required this.chosen,
    required this.supported,
    this.onPick,
    this.showLiveTest = false,
    this.requireDoubleConfirm = false,
    this.onToggleConfirm,
    this.awaitingSecondTap = false,
    this.isRinging = false,
    this.lastTapAt,
    this.onTestAction,
    this.onStopRing,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    // Enum order, filtered to this phone: nothing first (it is the default and
    // the way back out), then the in-app actions, then whatever the OS offered.
    final offered = [
      DeviceAction.none,
      ...DeviceAction.values.where((a) => a.isInApp && supported.contains(a)),
      ...DeviceAction.values.where((a) => a.isNative && supported.contains(a)),
    ];
    final noPhoneActions = !offered.any((a) => a.isNative);

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(l?.gesturesNavTitle ?? 'Double-tap'),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                Section(
                  l?.gesturesSectionTitle ?? 'Tap the band twice',
                  Surface(
                    child: Text(
                      l?.gesturesSectionBody ??
                          'Works only while the app is connected. A tap the band saved while your phone was away is ignored, so it never fires hours late.',
                      style: F.body.copyWith(color: p.ink2, height: 1.4),
                    ),
                  ),
                ),
                if (onToggleConfirm != null) ...[
                  _TriggerModeCard(
                    requireDoubleConfirm: requireDoubleConfirm,
                    onSelect: onToggleConfirm!,
                  ),
                ],
                settingsGroup(c, l?.gesturesItDoesTitle ?? 'It does', [
                  for (final a in offered)
                    _ActionRow(
                      action: a,
                      selected: a == chosen,
                      onTap: onPick == null ? null : () => onPick!(a),
                    ),
                ]),
                if (showLiveTest || onTestAction != null || lastTapAt != null) ...[
                  const SizedBox(height: S.x4),
                  _LiveTestCard(
                    chosen: chosen,
                    requireDoubleConfirm: requireDoubleConfirm,
                    awaitingSecondTap: awaitingSecondTap,
                    isRinging: isRinging,
                    lastTapAt: lastTapAt,
                    onTest: onTestAction,
                    onStopRing: onStopRing,
                  ),
                ],
                if (noPhoneActions) ...[
                  const SizedBox(height: S.x5),
                  Section(
                    l?.gesturesNoPhoneActionsTitle ?? 'Nothing on the phone?',
                    Surface(
                      child: Text(
                        l?.gesturesNoPhoneActionsBody ??
                            'Ring my phone and flashlight are missing because the app could not reach the system to ask what’s allowed. Reopen the app and come back.',
                        style: F.body.copyWith(color: p.ink2, height: 1.4),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// TAKT: Auswahl zwischen 1× Doppeltippen und 2× Doppeltippen (Fehlalarm-Schutz).
class _TriggerModeCard extends StatelessWidget {
  const _TriggerModeCard({
    required this.requireDoubleConfirm,
    required this.onSelect,
  });

  final bool requireDoubleConfirm;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext c) {
    final isDe = Localizations.localeOf(c).languageCode == 'de';
    return settingsGroup(c, isDe ? 'Auslöser' : 'Trigger', [
      _TriggerOptionRow(
        key: const ValueKey('takt-trigger-single'),
        title: isDe ? '1× Doppeltippen' : 'Single double-tap',
        subtitle: isDe
            ? 'Schnell, kann beim Radfahren über Bodenwellen versehentlich auslösen.'
            : 'Fast, but bumps while cycling can trigger it accidentally.',
        selected: !requireDoubleConfirm,
        onTap: () => onSelect(false),
      ),
      _TriggerOptionRow(
        key: const ValueKey('takt-trigger-double'),
        title: isDe
            ? '2× Doppeltippen (Fehlalarm-Schutz)'
            : '2× double-tap (false-trigger guard)',
        subtitle: isDe
            ? 'Zweimal kurz hintereinander doppeltippen (klopf-klopf … klopf-klopf, innerhalb 4,5 s). Empfohlen für Handy suchen.'
            : 'Double-tap twice within 4.5 s (tap-tap … tap-tap). Recommended for Ring my phone.',
        selected: requireDoubleConfirm,
        onTap: () => onSelect(true),
      ),
    ]);
  }
}

class _TriggerOptionRow extends StatelessWidget {
  const _TriggerOptionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$title. $subtitle'
          '${selected ? (l?.settingsSelectedSuffix ?? ' Selected.') : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: F.body.copyWith(
                    color: selected ? p.on(C.indigo) : p.ink,
                    fontWeight: selected ? FontWeight.w600 : null,
                  ),
                ),
                Text(subtitle, style: F.over.copyWith(color: p.ink3)),
              ],
            ),
          ),
          const SizedBox(width: S.x2),
          Icon(
            selected ? LucideIcons.check : LucideIcons.circle,
            size: 17,
            color: selected ? p.on(C.indigo) : p.line,
          ),
        ]),
      ),
    );
  }
}

/// TAKT: Live-Test-Karte (zeigt sofort an, ob das Band das Doppeltippen
/// geschickt hat, und erlaubt 1-Tipp-Test/Stopp für „Handy suchen“ & Co.).
class _LiveTestCard extends StatelessWidget {
  const _LiveTestCard({
    required this.chosen,
    required this.requireDoubleConfirm,
    required this.awaitingSecondTap,
    required this.isRinging,
    required this.lastTapAt,
    required this.onTest,
    required this.onStopRing,
  });

  final DeviceAction chosen;
  final bool requireDoubleConfirm;
  final bool awaitingSecondTap;
  final bool isRinging;
  final DateTime? lastTapAt;
  final VoidCallback? onTest;
  final VoidCallback? onStopRing;

  static String _clock(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}:'
      '${dt.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final isDe = Localizations.localeOf(c).languageCode == 'de';
    final statusText = awaitingSecondTap
        ? (isDe
            ? '1/2 erkannt — jetzt innerhalb von 4,5 s nochmal doppeltippen!'
            : '1/2 received — double-tap once more within 4.5 s!')
        : (lastTapAt != null
            ? (isDe
                ? 'Letztes Doppeltippen vom Band erkannt um ${_clock(lastTapAt!)}.'
                : 'Last band double-tap received at ${_clock(lastTapAt!)}.')
            : (requireDoubleConfirm
                ? (isDe
                    ? 'Klopf zweimal kurz hintereinander doppelt (klopf-klopf … klopf-klopf) — hier siehst du live Schritt 1/2 und 2/2.'
                    : 'Double-tap twice in a row (tap-tap … tap-tap) — you will see 1/2 and 2/2 live here.')
                : (isDe
                    ? 'Klopf zweimal kräftig aufs Band — sobald das Event ankommt, erscheint hier die Uhrzeit.'
                    : 'Tap the band twice firmly — when the event arrives, the time appears here.')));
    final statusColor = awaitingSecondTap
        ? p.on(C.orange)
        : (lastTapAt != null ? p.on(C.green) : p.ink2);
    return Surface(
      key: const ValueKey('takt-gesture-test-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isDe
                ? (chosen == DeviceAction.ringPhone
                    ? 'Live-Test & Find-My-Alarm'
                    : 'Live-Test')
                : 'Live test',
            style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: S.x1),
          Text(
            statusText,
            style: F.cap.copyWith(
              color: statusColor,
              fontWeight: awaitingSecondTap ? FontWeight.w600 : null,
              height: 1.4,
            ),
          ),
          if (chosen == DeviceAction.ringPhone) ...[
            const SizedBox(height: S.x1),
            Text(
              isDe
                  ? 'Spielt über den Alarm-Kanal (durchbricht Lautlos & Vibrieren) und zeigt einen Stopp-Button auf dem Sperrbildschirm.'
                  : 'Plays on the alarm channel (bypasses silent/vibrate) with a lock-screen stop button.',
              style: F.over.copyWith(color: p.ink3, height: 1.4),
            ),
          ],
          if (onTest != null || onStopRing != null) ...[
            const SizedBox(height: S.x3),
            Wrap(
              spacing: S.x2,
              runSpacing: S.x2,
              children: [
                if (onTest != null && !(chosen == DeviceAction.ringPhone && isRinging))
                  Pressable(
                    key: const ValueKey('takt-gesture-test-btn'),
                    onTap: onTest,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.x3,
                        vertical: S.x2,
                      ),
                      decoration: BoxDecoration(
                        color: p.wash(C.indigo),
                        borderRadius: R.rSm,
                        border: Border.all(color: p.on(C.indigo)),
                      ),
                      child: Text(
                        isDe ? 'Jetzt testen' : 'Test now',
                        style: F.cap.copyWith(
                          color: p.on(C.indigo),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                if (onStopRing != null)
                  Pressable(
                    key: const ValueKey('takt-gesture-stop-ring-btn'),
                    onTap: onStopRing,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.x3,
                        vertical: S.x2,
                      ),
                      decoration: BoxDecoration(
                        color: p.wash(C.red),
                        borderRadius: R.rSm,
                        border: Border.all(color: p.on(C.red)),
                      ),
                      child: Text(
                        isDe ? 'Alarm stoppen' : 'Stop alarm',
                        style: F.cap.copyWith(
                          color: p.on(C.red),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One choice. Label, what it does, and a tick when it is the live mapping.
class _ActionRow extends StatelessWidget {
  final DeviceAction action;
  final bool selected;
  final VoidCallback? onTap;

  const _ActionRow({required this.action, required this.selected, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '${action.localizedLabel(c)}. ${action.localizedBlurb(c)}'
          '${selected ? (l?.settingsSelectedSuffix ?? ' Selected.') : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          // THE ROW RULE (see SetRow): exactly one flexible child, so every
          // tick in the list lands on the same right edge. Two would split the
          // width by ratio instead.
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(action.localizedLabel(c),
                  style: F.body.copyWith(
                      color: selected ? p.on(C.indigo) : p.ink,
                      fontWeight: selected ? FontWeight.w600 : null)),
              Text(action.localizedBlurb(c),
                  style: F.over.copyWith(color: p.ink3)),
            ]),
          ),
          const SizedBox(width: S.x2),
          Icon(selected ? LucideIcons.check : LucideIcons.circle,
              size: 17, color: selected ? p.on(C.indigo) : p.line),
        ]),
      ),
    );
  }
}
