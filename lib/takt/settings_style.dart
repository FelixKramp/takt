// Takt-Design (Pult) für Profil- und Einstellungsseiten: ruhige einfarbige
// Symbole statt bunter Kacheln, klare Ein/Aus-Schalter in Signalorange, Zahlen
// im Displaystreifen-Schutz und einheitliche Auswahlblätter.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../l10n/app_localizations.dart';
import '../ui2/grammar.dart' show Pressable, Surface;
import '../ui2/theme.dart';
import 'look.dart';
import 'pult_tokens.dart';
import 'stripe/stripe.dart';

bool _hasDigit(String s) => RegExp(r'\d').hasMatch(s);

Widget _dodgeIfDigits(String text, Widget child, {bool line = true, double align = 0}) =>
    _hasDigit(text) ? StripeDodge(line: line, align: align, child: child) : child;

/// Takt-Karte am Kopf von „Profil“: fasst Name, aktive Quellen, Band-Akku
/// und Speicher kompakt zusammen.
class TaktProfileSummaryCard extends StatelessWidget {
  const TaktProfileSummaryCard({
    super.key,
    this.name,
    this.sourcesCount,
    this.batteryPct,
    this.storageText,
    this.onTap,
  });

  final String? name;
  final int? sourcesCount;
  final double? batteryPct;
  final String? storageText;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final trimmed = (name ?? '').trim();
    final displayName = trimmed.isEmpty ? 'Takt' : trimmed;
    final meta = <String>[
      if (sourcesCount != null)
        l?.profileSourcesCount(sourcesCount!) ??
            '$sourcesCount source${sourcesCount == 1 ? '' : 's'}',
      if (batteryPct != null)
        l?.profileBandBattery(batteryPct!.round()) ?? 'Band ${batteryPct!.round()}%',
    ].join(' · ');

    return Surface(
      key: const ValueKey('takt-profile-summary'),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Pult.orangeFor(p.dark),
            ),
            child: trimmed.isEmpty
                ? const Icon(LucideIcons.user, size: 20, color: C.white)
                : ExcludeSemantics(
                    child: Text(
                      trimmed.characters.first.toUpperCase(),
                      style: F.t2.copyWith(color: C.white, fontWeight: FontWeight.w700),
                    ),
                  ),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _dodgeIfDigits(
                  displayName,
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.t2.copyWith(color: p.ink),
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  _dodgeIfDigits(
                    meta,
                    Text(meta, style: F.cap.copyWith(color: p.ink2)),
                  ),
                ],
              ],
            ),
          ),
          if (storageText != null && storageText!.isNotEmpty) ...[
            const SizedBox(width: S.x2),
            StripeDodge(
              align: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: S.x2 + 2, vertical: 5),
                decoration: BoxDecoration(
                  color: p.bg,
                  borderRadius: R.rSm,
                  border: Border.all(color: p.line),
                ),
                child: Text(
                  storageText!,
                  style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Kompakter Pult-Statusanzeiger für Ein/Aus-Einstellungen.
class TaktStatePill extends StatelessWidget {
  const TaktStatePill({super.key, required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = Pult.orangeFor(p.dark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x2 + 2, vertical: 4),
      decoration: BoxDecoration(
        color: active ? accent.withValues(alpha: 0.14) : p.bg,
        borderRadius: R.rPill,
        border: Border.all(
          color: active ? accent.withValues(alpha: 0.55) : p.line,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? accent : p.ink3,
            ),
          ),
          const SizedBox(width: S.x1 + 2),
          Text(
            label,
            style: F.cap.copyWith(
              color: active ? accent : p.ink3,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Takt-Ausführung von `SetRow`: unaufdringliches einfarbiges Symbol,
/// Pult-Schaltpillen für Ein/Aus und Displaystreifen-Schutz für alle Zahlen.
class TaktSetRow extends StatelessWidget {
  const TaktSetRow({
    super.key,
    this.icon,
    this.glyph,
    required this.title,
    this.sub = '',
    this.value = '',
    this.danger = false,
    this.chevron = true,
    this.trailing,
    this.onTap,
  });

  final IconData? icon;
  final Widget Function(Color tint)? glyph;
  final String title, sub, value;
  final bool danger, chevron;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final onWord = l?.stateOn ?? 'On';
    final offWord = l?.stateOff ?? 'Off';
    final isToggle = value.isNotEmpty && (value == onWord || value == offWord);
    final isBig = bigText(c);
    final iconInk = danger ? p.on(C.red) : p.ink2;

    Widget buildValueWidget({required bool inline}) {
      if (isToggle) {
        return TaktStatePill(label: value, active: value == onWord);
      }
      final t = Text(
        value,
        style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600),
      );
      return _hasDigit(value)
          ? StripeDodge(line: !inline, align: inline ? 1 : 0, child: t)
          : t;
    }

    return Pressable(
      onTap: onTap,
      semanticLabel: sub.isEmpty ? title : '$title. $sub',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3 + 1),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Center(
                child: glyph != null
                    ? glyph!(iconInk)
                    : Icon(icon, size: 18, color: iconInk),
              ),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _dodgeIfDigits(
                    title,
                    Text(
                      title,
                      style: F.body.copyWith(color: danger ? p.on(C.red) : p.ink),
                    ),
                  ),
                  if (value.isNotEmpty && isBig) ...[
                    const SizedBox(height: S.x1),
                    buildValueWidget(inline: false),
                  ],
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    _dodgeIfDigits(
                      sub,
                      Text(sub, style: F.over.copyWith(color: p.ink3)),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: S.x2),
              trailing!,
            ],
            if (trailing == null && value.isNotEmpty && !isBig) ...[
              const SizedBox(width: S.x2),
              buildValueWidget(inline: true),
            ],
            if (trailing == null && chevron && !danger) ...[
              const SizedBox(width: S.x2),
              Icon(LucideIcons.chevronRight, size: 17, color: p.ink3),
            ],
          ],
        ),
      ),
    );
  }
}

/// Einheitliches Takt-Auswahlblatt für Optionen wie Sprache oder Erscheinungsbild.
Future<T?> showTaktOptionSheet<T>(
  BuildContext c, {
  required String title,
  required List<T> options,
  required T selected,
  required String Function(BuildContext c, T value) labelOf,
  required Future<void> Function(T value) onPick,
}) {
  final p = P.of(c);
  final accent = Pult.orangeFor(p.dark);
  return showModalBottomSheet<T>(
    context: c,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => TaktLook(
      child: Container(
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(R.md)),
          border: Border(top: BorderSide(color: p.line, width: 1)),
        ),
        padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.ink3.withValues(alpha: 0.35),
                      borderRadius: R.rSm,
                    ),
                  ),
                ),
                const SizedBox(height: S.x3),
                Text(title, style: F.t2.copyWith(color: p.ink)),
                const SizedBox(height: S.x3),
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const SizedBox(height: S.x2),
                  Builder(builder: (itemCtx) {
                    final opt = options[i];
                    final active = opt == selected;
                    return Pressable(
                      onTap: () async {
                        await onPick(opt);
                        if (sheet.mounted) Navigator.of(sheet).pop(opt);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.x4,
                          vertical: S.x3,
                        ),
                        decoration: BoxDecoration(
                          color: active ? accent.withValues(alpha: 0.1) : p.bg,
                          borderRadius: R.rSm,
                          border: Border.all(color: active ? accent : p.line),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                labelOf(itemCtx, opt),
                                style: F.body.copyWith(
                                  color: p.ink,
                                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                                ),
                              ),
                            ),
                            if (active)
                              Icon(LucideIcons.check, size: 18, color: accent),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
