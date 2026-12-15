// Feature 17: Kompakte Takt-Pult-Karte für den Live-Wiederholungszähler in
// `LiveStrength` (R7, R9, R11, W7–W11).
//
// - Hört per eigenem ValueListenableBuilder (trotz `bodyFollowsClock: false`),
// - Jede angezeigte Zahl liegt im `StripeDodge` (W11),
// - 1-Tipp-Trageort-Umschalter `Handgelenk | Oberarm` (W10),
// - Keine rohen Farben außerhalb `theme.dart` / `Pult`.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../ui2/grammar.dart' show Pressable, Surface;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'exercise_motion_profile.dart';
import 'rep_bridge.dart';

class TaktRepLiveCard extends StatefulWidget {
  const TaktRepLiveCard({
    super.key,
    required this.bridge,
    required this.currentReps,
    this.onAcceptSuggestion,
    this.exerciseLabelOf,
  });

  final LiveRepBridge bridge;
  final int currentReps;
  final void Function(String exerciseKey)? onAcceptSuggestion;
  final String Function(String exerciseKey)? exerciseLabelOf;

  @override
  State<TaktRepLiveCard> createState() => _TaktRepLiveCardState();
}

class _TaktRepLiveCardState extends State<TaktRepLiveCard> {
  bool _showTools = false;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LiveRepSnapshot>(
      valueListenable: widget.bridge.listenable,
      builder: (context, snap, _) => _buildCard(context, snap),
    );
  }

  Widget _buildCard(BuildContext context, LiveRepSnapshot snap) {
    final p = P.of(context);
    final de = Localizations.localeOf(context).languageCode == 'de';
    final (badgeText, tone, ink) = _statusPresentation(snap.status, p, de);
    final isBlocked = snap.status == RepLiveStatus.bluetoothOff ||
        snap.status == RepLiveStatus.disconnected ||
        snap.status == RepLiveStatus.radioFallback ||
        snap.status == RepLiveStatus.lowRate;

    return Surface(
      key: const ValueKey('takt-rep-live-card'),
      pad: const EdgeInsets.all(S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Zeile 1: Titel + Status-Pille + Ein/Aus-Schalter (320 px & 2.0x sicher)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: S.x2,
                  runSpacing: S.x1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.activity,
                          size: 16,
                          color: snap.enabled ? ink : p.ink3,
                        ),
                        const SizedBox(width: S.x1 + 2),
                        Flexible(
                          child: Text(
                            de ? 'Live-Zähler' : 'Live counter',
                            style: F.cap.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      key: const ValueKey('takt-rep-status-badge'),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: p.wash(tone, strength: 0.9),
                        borderRadius: R.rPill,
                        border: Border.all(color: tone.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        badgeText,
                        style: F.over.copyWith(color: ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: S.x1),
              Switch.adaptive(
                key: const ValueKey('takt-rep-enable-switch'),
                value: snap.enabled,
                activeTrackColor: Pult.orange,
                onChanged: widget.bridge.setEnabled,
              ),
            ],
          ),

          if (snap.enabled) ...[
            const SizedBox(height: S.x2),

            // Zeile 2: 1-Tipp-Trageort-Umschalter (Handgelenk | Oberarm)
            _WearLocationToggle(
              selected: snap.wearLocation,
              de: de,
              onChanged: widget.bridge.setWearLocation,
            ),

            const SizedBox(height: S.x3),

            // Zeile 3: Hauptanzeige (ehrlicher Block-Hinweis ODER große Rep-Zahl)
            if (isBlocked)
              _HonestIssueBanner(
                status: snap.status,
                achievedHz: snap.achievedHz,
                de: de,
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StripeDodge(
                          line: true,
                          child: Text(
                            snap.status == RepLiveStatus.setReady
                                ? (de
                                    ? 'Übernommen — ±1 zum Korrigieren'
                                    : 'Filled in — ±1 to adjust')
                                : (snap.status == RepLiveStatus.counting
                                    ? (de
                                        ? 'Satz läuft — 3,5 s Ruhe beendet'
                                        : 'Set active — 3.5 s rest finishes')
                                    : (de
                                        ? 'Starte den Satz — zählt ab Rep 1 mit'
                                        : 'Start lifting — counts from rep 1')),
                            style: F.cap.copyWith(color: p.ink2),
                          ),
                        ),
                        const SizedBox(height: 6),
                        // Dezente Signal-Aktivitätsleiste
                        ClipRRect(
                          borderRadius: R.rPill,
                          child: LinearProgressIndicator(
                            key: const ValueKey('takt-rep-activity-bar'),
                            value: snap.activityLevel,
                            minHeight: 5,
                            backgroundColor: p.track,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              snap.status == RepLiveStatus.counting
                                  ? p.on(C.green)
                                  : Pult.orangeFor(p.dark),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: S.x3),
                  StripeDodge(
                    line: true,
                    align: 1,
                    child: Text(
                      snap.reps > 0 ? '${snap.reps}' : '—',
                      key: const ValueKey('takt-rep-count-value'),
                      style: Pult.digits(
                        34,
                        snap.reps > 0 ? ink : p.ink3,
                      ),
                    ),
                  ),
                ],
              ),

            // Optionaler Auto-Log-Countdown (W8)
            if (snap.autoLogSecondsLeft != null) ...[
              const SizedBox(height: S.x2 + 2),
              Container(
                key: const ValueKey('takt-rep-autolog-bar'),
                padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
                decoration: BoxDecoration(
                  color: p.wash(C.green, strength: 0.9),
                  borderRadius: R.rSm,
                  border: Border.all(color: p.on(C.green).withValues(alpha: 0.35)),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: S.x2,
                  runSpacing: S.x1,
                  children: [
                    StripeDodge(
                      line: true,
                      child: Text(
                        de
                            ? 'Speichert automatisch in ${snap.autoLogSecondsLeft} s …'
                            : 'Auto-logging in ${snap.autoLogSecondsLeft} s …',
                        style: F.cap.copyWith(
                          color: p.on(C.green),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Pressable(
                      key: const ValueKey('takt-rep-autolog-cancel'),
                      onTap: widget.bridge.cancelAutoLog,
                      child: Text(
                        de ? 'Abbrechen' : 'Cancel',
                        style: F.cap.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Trageort-spezifischer Hinweis bei lowSignal (z. B. Oberarm + Curls, W10)
            if (!isBlocked && snap.motionProfile.isLowSignal) ...[
              const SizedBox(height: S.x2),
              Container(
                key: const ValueKey('takt-rep-low-signal-hint'),
                padding: const EdgeInsets.symmetric(horizontal: S.x2 + 2, vertical: S.x2),
                decoration: BoxDecoration(
                  color: p.bg,
                  borderRadius: R.rSm,
                  border: Border.all(color: p.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.info, size: 14, color: p.ink2),
                    const SizedBox(width: S.x2),
                    Expanded(
                      child: Text(
                        snap.motionProfile.lowSignalHint(de: de) ??
                            (de
                                ? 'Geringe Bewegung an diesem Trageort — manuell zählen empfohlen.'
                                : 'Low motion at this wear location — manual counting recommended.'),
                        style: F.cap.copyWith(color: p.ink2),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Stufe 2: Lokaler Übungsvorschlag (nur bei klarer Konfidenz, R15)
            if (snap.suggestedExercise != null) ...[
              const SizedBox(height: S.x2),
              _ExerciseSuggestionBar(
                exerciseKey: snap.suggestedExercise!.exerciseKey,
                label: widget.exerciseLabelOf?.call(snap.suggestedExercise!.exerciseKey) ??
                    snap.suggestedExercise!.exerciseKey,
                de: de,
                onAccept: () {
                  final k = snap.suggestedExercise!.exerciseKey;
                  widget.bridge.dismissSuggestion();
                  widget.onAcceptSuggestion?.call(k);
                },
                onDismiss: widget.bridge.dismissSuggestion,
              ),
            ],

            // Kompakte Optionen-Zeile (Auto-Log + Stufe-0-Diagnose einklappbar)
            const SizedBox(height: S.x2),
            Pressable(
              key: const ValueKey('takt-rep-tools-toggle'),
              onTap: () => setState(() => _showTools = !_showTools),
              child: Row(
                children: [
                  Expanded(
                    child: StripeDodge(
                      line: true,
                      child: Text(
                        _footerSummary(snap, de),
                        style: F.over.copyWith(color: p.ink3),
                      ),
                    ),
                  ),
                  Icon(
                    _showTools ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 14,
                    color: p.ink3,
                  ),
                ],
              ),
            ),

            if (_showTools) ...[
              const SizedBox(height: S.x2),
              Divider(color: p.line, height: 1),
              const SizedBox(height: S.x2),
              Row(
                children: [
                  Expanded(
                    child: StripeDodge(
                      line: true,
                      child: Text(
                        de
                            ? 'Automatisch speichern (5 s Countdown)'
                            : 'Auto-log set (5 s countdown)',
                        style: F.cap.copyWith(color: p.ink2),
                      ),
                    ),
                  ),
                  Switch.adaptive(
                    key: const ValueKey('takt-rep-autolog-switch'),
                    value: snap.autoLog,
                    activeTrackColor: Pult.orange,
                    onChanged: widget.bridge.setAutoLog,
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      de ? 'Band-Vibration bei Satzende' : 'Band buzz at set end',
                      style: F.cap.copyWith(color: p.ink2),
                    ),
                  ),
                  Switch.adaptive(
                    key: const ValueKey('takt-rep-buzz-switch'),
                    value: snap.bandBuzz,
                    activeTrackColor: Pult.orange,
                    onChanged: widget.bridge.setBandBuzz,
                  ),
                ],
              ),
              if (snap.learnedTemplateCount > 0) ...[
                const SizedBox(height: S.x1),
                Pressable(
                  key: const ValueKey('takt-rep-clear-templates'),
                  onTap: () => widget.bridge.clearLearnedTemplates(),
                  child: StripeDodge(
                    line: true,
                    child: Text(
                      de
                          ? 'Gelernte Übungsmuster löschen (${snap.learnedTemplateCount})'
                          : 'Delete learned exercise patterns (${snap.learnedTemplateCount})',
                      style: F.cap.copyWith(
                        color: p.on(C.red),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: S.x2),
              // Stufe-0-Diagnose-Mitschnitt (standardmäßig aus, explizit startbar, W0)
              Wrap(
                spacing: S.x2,
                runSpacing: S.x1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Pressable(
                    key: const ValueKey('takt-rep-rec-toggle'),
                    onTap: () {
                      if (snap.recording) {
                        widget.bridge.stopRecording(trueReps: widget.currentReps);
                      } else {
                        widget.bridge.startRecording();
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: snap.recording ? p.wash(C.red) : p.bg,
                        borderRadius: R.rSm,
                        border: Border.all(
                          color: snap.recording
                              ? p.on(C.red).withValues(alpha: 0.5)
                              : p.line,
                        ),
                      ),
                      child: StripeDodge(
                        line: true,
                        child: Text(
                          snap.recording
                              ? (de
                                  ? 'Aufnahme stoppen (${snap.recordedFrames})'
                                  : 'Stop capture (${snap.recordedFrames})')
                              : (de ? 'Test-Satz aufnehmen' : 'Record test set'),
                          style: F.cap.copyWith(
                            color: snap.recording ? p.on(C.red) : p.ink2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (snap.hasRecording && !snap.recording) ...[
                    Pressable(
                      key: const ValueKey('takt-rep-rec-share'),
                      onTap: () => widget.bridge.shareRecording(
                        trueReps: widget.currentReps,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: R.rSm,
                          border: Border.all(color: p.line),
                        ),
                        child: Text(
                          de ? 'Teilen' : 'Share',
                          style: F.cap.copyWith(
                            color: Pult.orangeFor(p.dark),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    Pressable(
                      key: const ValueKey('takt-rep-rec-clear'),
                      onTap: widget.bridge.clearRecording,
                      child: Text(
                        de ? 'Löschen' : 'Delete',
                        style: F.cap.copyWith(color: p.ink3),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  String _footerSummary(LiveRepSnapshot snap, bool de) {
    final parts = <String>[];
    if (snap.achievedHz != null) {
      parts.add('${snap.achievedHz!.round()} Hz');
    }
    if (snap.hasGyro) {
      parts.add(de ? '6-Achsen' : '6-axis');
    }
    if (snap.autoLog) {
      parts.add(de ? 'Auto-Log an' : 'Auto-log on');
    }
    if (parts.isEmpty) {
      return de ? 'Optionen & Test-Aufnahme' : 'Options & test capture';
    }
    return parts.join(' · ');
  }

  (String, Color, Color) _statusPresentation(
    RepLiveStatus status,
    P p,
    bool de,
  ) =>
      switch (status) {
        RepLiveStatus.disabled => (de ? 'Aus' : 'Off', p.ink3, p.ink2),
        RepLiveStatus.bluetoothOff => (de ? 'Bluetooth aus' : 'Bluetooth off', C.red, p.on(C.red)),
        RepLiveStatus.disconnected => (de ? 'Kein Band' : 'No band', C.orange, Pult.orangeFor(p.dark)),
        RepLiveStatus.radioFallback => (de ? 'Funk schwach' : 'Weak radio', C.orange, Pult.orangeFor(p.dark)),
        RepLiveStatus.lowRate => (de ? 'Zu langsam' : 'Too slow', C.orange, Pult.orangeFor(p.dark)),
        RepLiveStatus.paused => (de ? 'Pausiert' : 'Paused', p.ink3, p.ink2),
        RepLiveStatus.resting => (de ? 'Pause' : 'Resting', C.teal, p.on(C.teal)),
        RepLiveStatus.ready => (de ? 'Bereit' : 'Ready', C.teal, p.on(C.teal)),
        RepLiveStatus.warming => (de ? 'Erkennt …' : 'Detecting …', C.orange, Pult.orangeFor(p.dark)),
        RepLiveStatus.counting => (de ? 'Zählt' : 'Counting', C.green, p.on(C.green)),
        RepLiveStatus.setReady => (de ? 'Satz erkannt' : 'Set detected', C.green, p.on(C.green)),
        RepLiveStatus.noSignal => (de ? 'Kein Signal' : 'No signal', p.ink3, p.ink2),
      };
}

class _WearLocationToggle extends StatelessWidget {
  const _WearLocationToggle({
    required this.selected,
    required this.de,
    required this.onChanged,
  });

  final RepWearLocation selected;
  final bool de;
  final ValueChanged<RepWearLocation> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    Widget pill(RepWearLocation loc, String label, Key key) {
      final active = selected == loc;
      return Expanded(
        child: Pressable(
          key: key,
          onTap: () => onChanged(loc),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: S.x2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? p.wash(C.orange, strength: 0.9) : p.bg,
              borderRadius: R.rSm,
              border: Border.all(
                color: active ? Pult.orange.withValues(alpha: 0.55) : p.line,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: F.cap.copyWith(
                color: active ? Pult.orangeFor(p.dark) : p.ink2,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        pill(
          RepWearLocation.wrist,
          de ? 'Handgelenk' : 'Wrist',
          const ValueKey('takt-rep-wear-wrist'),
        ),
        const SizedBox(width: S.x2),
        pill(
          RepWearLocation.bicep,
          de ? 'Oberarm' : 'Upper arm',
          const ValueKey('takt-rep-wear-bicep'),
        ),
      ],
    );
  }
}

class _HonestIssueBanner extends StatelessWidget {
  const _HonestIssueBanner({
    required this.status,
    required this.achievedHz,
    required this.de,
  });

  final RepLiveStatus status;
  final double? achievedHz;
  final bool de;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final msg = switch (status) {
      RepLiveStatus.bluetoothOff => de
          ? 'Bluetooth ist aus — Zähler pausiert. Du kannst Sätze weiterhin manuell eintragen.'
          : 'Bluetooth is off — counter paused. You can still log sets manually.',
      RepLiveStatus.disconnected => de
          ? 'Band nicht verbunden — Zähler wartet. Manuelles Eintragen geht jederzeit.'
          : 'Band not connected — counter waiting. Manual logging always works.',
      RepLiveStatus.radioFallback => de
          ? 'Funkverbindung schwach — nur Puls aktiv. Bitte Sätze manuell zählen.'
          : 'Weak radio link — heart rate only. Please log sets manually.',
      RepLiveStatus.lowRate => de
          ? 'Signal zu langsam (${achievedHz == null ? '< 25' : achievedHz!.round()} Hz, mind. 25 Hz) — Zähler pausiert ehrlich.'
          : 'Signal too slow (${achievedHz == null ? '< 25' : achievedHz!.round()} Hz, needs 25 Hz) — counter paused.',
      _ => '',
    };

    return Container(
      key: const ValueKey('takt-rep-issue-banner'),
      padding: const EdgeInsets.all(S.x2 + 2),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: R.rSm,
        border: Border.all(color: p.line),
      ),
      child: StripeDodge(
        line: true,
        child: Text(msg, style: F.cap.copyWith(color: p.ink2)),
      ),
    );
  }
}

class _ExerciseSuggestionBar extends StatelessWidget {
  const _ExerciseSuggestionBar({
    required this.exerciseKey,
    required this.label,
    required this.de,
    required this.onAccept,
    required this.onDismiss,
  });

  final String exerciseKey;
  final String label;
  final bool de;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    return Container(
      key: const ValueKey('takt-rep-suggestion-bar'),
      padding: const EdgeInsets.symmetric(horizontal: S.x2 + 2, vertical: S.x2),
      decoration: BoxDecoration(
        color: p.wash(C.purple, strength: 0.8),
        borderRadius: R.rSm,
        border: Border.all(color: p.on(C.purple).withValues(alpha: 0.35)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: S.x2,
        runSpacing: S.x1,
        children: [
          StripeDodge(
            line: true,
            child: Text(
              de ? 'Sieht aus wie $label' : 'Looks like $label',
              style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Pressable(
                key: const ValueKey('takt-rep-suggestion-accept'),
                onTap: onAccept,
                child: Text(
                  de ? 'Wechseln' : 'Switch',
                  style: F.cap.copyWith(
                    color: p.on(C.purple),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: S.x2),
              Pressable(
                key: const ValueKey('takt-rep-suggestion-dismiss'),
                onTap: onDismiss,
                child: Icon(LucideIcons.x, size: 14, color: p.ink3),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
