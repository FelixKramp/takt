// Alle Aktivitäten des Tages an einem Ort.
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/decimal_text.dart' show displayFixed;
import '../../state/clock_format.dart' show formatClockOf;
import '../../ui2/activity/catalogue.dart';
import '../../ui2/ui2.dart';
import '../now.dart';
import '../pult_tokens.dart';
import '../takt_text.dart';
import 'activity_items.dart';
import 'auto_confirm.dart';
import 'minute_tick.dart';
import '../stripe/stripe.dart';

String _duration(int? min) {
  if (min == null) return '';
  return min < 60 ? '$min min' : '${min ~/ 60}:${(min % 60).toString().padLeft(2, '0')} h';
}

class ActivityList extends StatefulWidget {
  const ActivityList({
    super.key,
    required this.items,
    this.isPastDay = false,
    this.busyId,
    this.lastData,
    this.syncing = false,
    this.deriving = false,
    this.now,
    this.onOpen,
    this.onConfirmNow,
    this.onDiscard,
    this.onLog,
    this.onStart,
  });

  final List<ActivityItem> items;
  final bool isPastDay;

  /// ID der Aktivität, die gerade geöffnet oder verarbeitet wird (zeigt einen
  /// schmalen orangefarbenen Fortschrittsbalken unten in der Kachel).
  final String? busyId;

  /// Stand der zuletzt empfangenen Banddaten (für den Belastungs-Ladebalken
  /// noch offener Erkennungen).
  final DateTime? lastData;
  final bool syncing;
  final bool deriving;

  /// Optionaler fester Zeitstempel für Tests. Null nutzt live `taktNow()` mit
  /// 30-Sekunden-Tick.
  final DateTime? now;
  final void Function(ActivityItem)? onOpen;

  /// Bestätigt eine offene Erkennung sofort, sodass die Belastung direkt
  /// berechnet wird (ohne die 30-Minuten-Nachlaufzeit abzuwarten).
  final void Function(ActivityItem)? onConfirmNow;
  final void Function(ActivityItem)? onDiscard;
  final VoidCallback? onLog;

  /// Startet ein Live-Training. Null: kein Knopf (vergangener Tag oder es
  /// läuft schon eins).
  final VoidCallback? onStart;

  @override
  State<ActivityList> createState() => _ActivityListState();
}

class _ActivityListState extends State<ActivityList> {
  bool _expanded = false;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = TaktText.of(c);
    final v = visibleActivities(widget.items, expanded: _expanded);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t.activities, style: F.t2.copyWith(color: p.ink)),
      const SizedBox(height: S.x1),
      if (widget.items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x3),
          child: Text(
            widget.isPastDay ? t.noActivitiesPastDay : t.noActivities,
            style: F.body.copyWith(color: p.ink2),
          ),
        ),
      for (final item in v.shown)
        TaktActivityCard(
          item: item,
          busy: widget.busyId == item.id,
          lastData: widget.lastData,
          syncing: widget.syncing,
          deriving: widget.deriving,
          now: widget.now,
          onOpen: widget.onOpen == null ? null : () => widget.onOpen!(item),
          onConfirmNow: item.suggestion != null &&
                  item.strain == null &&
                  !widget.syncing &&
                  widget.busyId == null &&
                  widget.onConfirmNow != null
              ? () => widget.onConfirmNow!(item)
              : null,
          onDiscard: item.detected &&
                  widget.busyId != item.id &&
                  widget.onDiscard != null
              ? () => widget.onDiscard!(item)
              : null,
        ),
      if (v.hidden > 0)
        Pressable(
          onTap: () => setState(() => _expanded = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: StripeDodge(
              line: true,
              child: Text(t.showAll(v.hidden), style: F.body.copyWith(color: p.ink)),
            ),
          ),
        ),
      const SizedBox(height: S.x3),
      // Gerätetest 14.11.: Der große Start-Knopf war zu wuchtig. Jetzt zwei
      // gleich große, flache Tasten nebeneinander, ohne Farbe: Starten links
      // (Play), Nachtragen rechts (Plus). Gleiche Form wie die Pult-Karten.
      Row(children: [
        if (!widget.isPastDay && widget.onStart != null) ...[
          Expanded(
            child: _WorkoutKey(
              boxKey: const ValueKey('takt-start-workout'),
              icon: LucideIcons.play,
              label: t.startWorkout,
              onTap: widget.onStart,
              strong: true,
            ),
          ),
          const SizedBox(width: S.x2),
        ],
        Expanded(
          child: _WorkoutKey(
            boxKey: const ValueKey('takt-log-workout'),
            icon: LucideIcons.plus,
            label: t.logWorkout,
            onTap: widget.onLog,
          ),
        ),
      ]),
    ]);
  }
}

class TaktActivityCard extends StatelessWidget {
  const TaktActivityCard({
    super.key,
    required this.item,
    this.busy = false,
    this.lastData,
    this.syncing = false,
    this.deriving = false,
    this.now,
    this.onOpen,
    this.onConfirmNow,
    this.onDiscard,
  });

  final ActivityItem item;
  final bool busy;
  final DateTime? lastData;
  final bool syncing;
  final bool deriving;
  final DateTime? now;
  final VoidCallback? onOpen, onConfirmNow, onDiscard;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = TaktText.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final name = item.type == 'other'
        ? t.training
        : activityByName(item.type)?.displayName(c) ?? readableType(item.type);
    final icon = activityByName(item.type)?.icon ?? LucideIcons.activity;
    final start = DateTime.fromMillisecondsSinceEpoch(item.startTs * 1000);
    final timeStr = formatClockOf(start);
    final durStr =
        item.durationMin != null ? _duration(item.durationMin) : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: S.x2),
      child: Surface(
        onTap: onOpen,
        pad: const EdgeInsets.all(S.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Kopfzeile der Kachel: Icon, Name, Startzeit / Dauer, Verwerfen
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: p.card2,
                    borderRadius: R.rSm,
                  ),
                  child: Icon(icon, size: 18, color: Pult.orange),
                ),
                const SizedBox(width: S.x2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: S.x2,
                        runSpacing: 2,
                        children: [
                          Text(
                            name,
                            style: F.body.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (item.detected)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Pult.orange.withValues(alpha: 0.15),
                                borderRadius: R.rSm,
                              ),
                              child: Text(
                                t.detected,
                                style: F.over.copyWith(
                                  color: Pult.orange,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      StripeDodge(
                        line: true,
                        child: Text(
                          [
                            timeStr,
                            if (durStr != null) '· $durStr',
                          ].join(' '),
                          style: F.cap.copyWith(color: p.ink3),
                        ),
                      ),
                    ],
                  ),
                ),
                if (onDiscard != null)
                  Pressable(
                    onTap: onDiscard,
                    semanticLabel: t.discard(name),
                    child: SizedBox(
                      width: S.tap,
                      height: S.tap,
                      child: Icon(LucideIcons.x, size: 18, color: p.ink3),
                    ),
                  )
                else
                  Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
              ],
            ),
            const SizedBox(height: S.x3),
            // Wichtigste Kennzahlen auf einen Blick: Belastung, Ø Puls, Max Puls, (Kalorien)
            Container(
              padding: const EdgeInsets.symmetric(
                vertical: S.x2,
                horizontal: S.x2,
              ),
              decoration: BoxDecoration(
                color: p.card2,
                borderRadius: R.rSm,
              ),
              child: Row(
                children: [
                  // Belastung / Strain
                  Expanded(
                    child: _StatCell(
                      label: de ? 'BELASTUNG' : 'STRAIN',
                      value: item.strain != null
                          ? displayFixed(item.strain!, 1)
                          : '—',
                      color: Pult.orange,
                    ),
                  ),
                  Container(width: 1, height: 32, color: p.line),
                  // Durchschnittspuls
                  Expanded(
                    child: _StatCell(
                      label: de ? 'Ø PULS' : 'AVG HR',
                      value: item.avgHr != null && item.avgHr! > 0
                          ? '${item.avgHr}'
                          : '—',
                      unit: 'bpm',
                    ),
                  ),
                  Container(width: 1, height: 32, color: p.line),
                  // Maximalpuls
                  Expanded(
                    child: _StatCell(
                      label: de ? 'MAX PULS' : 'MAX HR',
                      value: item.maxHr != null && item.maxHr! > 0
                          ? '${item.maxHr}'
                          : '—',
                      unit: 'bpm',
                    ),
                  ),
                  if (item.calories != null && item.calories! > 0) ...[
                    Container(width: 1, height: 32, color: p.line),
                    Expanded(
                      child: _StatCell(
                        label: de ? 'KALORIEN' : 'CALORIES',
                        value: '${item.calories}',
                        unit: 'kcal',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (item.suggestion != null && item.strain == null) ...[
              const SizedBox(height: S.x2),
              if (now != null)
                _ActivityStrainWaitBar(
                  status: activityStrainWaitStatus(
                    endTs: item.endTs ?? item.suggestion!.endTs,
                    now: now!,
                    dataThrough: lastData,
                    syncing: syncing,
                    deriving: deriving,
                  ),
                  confirming: busy,
                  onConfirmNow: busy ? null : onConfirmNow,
                )
              else
                MinuteTick(
                  builder: (_) => _ActivityStrainWaitBar(
                    status: activityStrainWaitStatus(
                      endTs: item.endTs ?? item.suggestion!.endTs,
                      now: taktNow(),
                      dataThrough: lastData,
                      syncing: syncing,
                      deriving: deriving,
                    ),
                    confirming: busy,
                    onConfirmNow: busy ? null : onConfirmNow,
                  ),
                ),
            ] else if (busy) ...[
              const SizedBox(height: S.x2),
              ClipRRect(
                key: const ValueKey('takt-activity-progress'),
                borderRadius: R.rSm,
                child: LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: p.track,
                  valueColor: const AlwaysStoppedAnimation(Pult.orange),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Fortschrittsbalken in einer offenen Aktivitäts-Kachel, solange noch auf die
/// 30-Minuten-Nachlaufzeit, den Band-Sync oder die Belastungs-Berechnung
/// gewartet wird.
class _ActivityStrainWaitBar extends StatelessWidget {
  const _ActivityStrainWaitBar({
    required this.status,
    this.confirming = false,
    this.onConfirmNow,
  });

  final ActivityStrainWaitStatus status;
  final bool confirming;
  final VoidCallback? onConfirmNow;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final rem = status.remainingMin;
    final etaLabel = confirming
        ? (de ? 'Wird berechnet…' : 'Calculating…')
        : switch (status.phase) {
            ActivityStrainWaitPhase.waitingSettle =>
              de ? 'noch ~${rem ?? 1} Min' : '~${rem ?? 1} min left',
            ActivityStrainWaitPhase.waitingSync => status.syncing
                ? (de ? 'Band synct…' : 'Syncing band…')
                : (de ? 'Wartet auf Sync' : 'Waiting for sync'),
            ActivityStrainWaitPhase.calculating =>
              (status.syncing || status.deriving)
                  ? (de ? 'Wird berechnet…' : 'Calculating…')
                  : (de ? 'Bereit' : 'Ready'),
          };
    final hint = switch (status.phase) {
      ActivityStrainWaitPhase.waitingSettle => de
          ? '30 Min Puffer nach Ende (falls es noch weitergeht)'
          : '30 min buffer after end in case you continue',
      ActivityStrainWaitPhase.waitingSync => de
          ? '30 Min um — wartet auf Daten vom Band'
          : '30 min passed — waiting for band data',
      ActivityStrainWaitPhase.calculating =>
        (status.syncing || status.deriving)
            ? (de
                ? 'Daten da — Belastung wird gerade ermittelt'
                : 'Data ready — calculating strain now')
            : (de
                ? 'Daten da — beim nächsten Sync oder per Tippen fertig'
                : 'Data ready — updates on next sync or tap'),
    };
    final accentInk = p.on(Pult.orange);

    final titleRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: S.x2,
          height: S.x2,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Pult.orange,
          ),
        ),
        const SizedBox(width: S.x1 + 2),
        Expanded(
          child: Text(
            de ? 'Belastung wird berechnet' : 'Calculating strain',
            style: F.over.copyWith(
              color: p.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
    final etaText = Text(
      etaLabel,
      key: const ValueKey('takt-activity-strain-eta'),
      textAlign: bigText(c) ? TextAlign.start : TextAlign.end,
      style: F.over.copyWith(
        color: accentInk,
        fontWeight: FontWeight.w700,
      ),
    );

    return Container(
      key: const ValueKey('takt-activity-strain-wait'),
      padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x2),
      decoration: BoxDecoration(
        color: p.card2,
        borderRadius: R.rSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bigText(c)) ...[
            titleRow,
            const SizedBox(height: 2),
            StripeDodge(align: 0, child: etaText),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: titleRow),
                const SizedBox(width: S.x2),
                StripeDodge(align: 1, child: etaText),
              ],
            ),
          const SizedBox(height: S.x1 + 2),
          ClipRRect(
            borderRadius: R.rPill,
            child: LinearProgressIndicator(
              key: const ValueKey('takt-activity-strain-bar'),
              value: confirming ? null : status.progress,
              minHeight: 5,
              backgroundColor: p.track,
              valueColor: const AlwaysStoppedAnimation<Color>(Pult.orange),
            ),
          ),
          const SizedBox(height: S.x1 + 2),
          StripeDodge(
            line: true,
            child: Text(
              hint,
              style: F.over.copyWith(color: p.ink3),
            ),
          ),
          if (onConfirmNow != null) ...[
            const SizedBox(height: S.x2),
            Align(
              alignment: Alignment.centerLeft,
              child: Pressable(
                key: const ValueKey('takt-activity-confirm-now'),
                onTap: onConfirmNow,
                semanticLabel: de
                    ? 'Training fertig — Belastung jetzt berechnen'
                    : 'Workout finished — calculate strain now',
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.x3,
                    vertical: S.x1 + 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.wash(Pult.orange),
                    borderRadius: R.rSm,
                    border: Border.all(
                      color: accentInk.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    de ? 'Jetzt fertig' : 'Finish now',
                    style: F.over.copyWith(
                      color: accentInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    this.unit,
    this.color,
  });

  final String label;
  final String value;
  final String? unit;
  final Color? color;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final valColor = color ?? p.ink;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: F.over.copyWith(color: p.ink3, fontWeight: FontWeight.w600),
            maxLines: 1,
          ),
        ),
        const SizedBox(height: 2),
        StripeDodge(
          align: 0,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: Pult.digits(18, valColor),
                  maxLines: 1,
                ),
                if (unit != null) ...[
                  const SizedBox(width: 2),
                  Text(
                    unit!,
                    style: F.over.copyWith(color: p.ink3),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Eine flache Taste unter den Aktivitäten: Rahmen, keine Fläche, keine Farbe.
class _WorkoutKey extends StatelessWidget {
  const _WorkoutKey({
    required this.boxKey,
    required this.icon,
    required this.label,
    required this.onTap,
    this.strong = false,
  });

  final Key boxKey;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Starten: Rahmen und Schrift etwas kräftiger als Nachtragen.
  final bool strong;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = strong ? p.ink : p.ink2;
    return Pressable(
      onTap: onTap,
      child: Container(
        key: boxKey,
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x1),
        decoration: BoxDecoration(
          borderRadius: R.rSm,
          border: Border.all(color: strong ? p.ink3 : p.line, width: strong ? 1.2 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: ink),
            const SizedBox(width: S.x1 + 2),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(color: ink, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
