// TAKT 18.11.: Schlaf-Tab frei anordnen, wie Heute. Der Score mit seinen drei
// Teilen steht fest oben, alles darunter in der Reihenfolge aus
// „Schlaf anordnen“. Die Reihenfolge liegt in den Prefs.

import 'package:flutter/material.dart';

import '../../state/prefs.dart';
import '../../ui2/ui2.dart';
import '../arrange_screen.dart';
import 'sleep_text.dart';

enum SleepSection {
  nights,
  need,
  regularity,
  efficiency,
  theNight,
  phases,
  versus,
  unusual,
  signals,
  links,
}

const List<SleepSection> kDefaultSleepOrder = SleepSection.values;

/// Gespeicherte Reihenfolge ohne Unbekanntes und Doppeltes. Was fehlt, kommt
/// in Standardreihenfolge ans Ende.
List<SleepSection> normalizeSleepOrder(List<SleepSection> order) {
  final out = <SleepSection>[];
  for (final s in [...order, ...kDefaultSleepOrder]) {
    if (!out.contains(s)) out.add(s);
  }
  return out;
}

class SleepOrder {
  SleepOrder._();

  static const String key = 'takt.sleep.order';
  static final ValueNotifier<List<SleepSection>> current =
      ValueNotifier<List<SleepSection>>(kDefaultSleepOrder);

  static List<SleepSection> read() {
    final raw = Prefs.getString(key, '');
    if (raw.isEmpty) return kDefaultSleepOrder;
    final byName = {for (final s in SleepSection.values) s.name: s};
    return normalizeSleepOrder([
      for (final n in raw.split(','))
        if (byName[n.trim()] != null) byName[n.trim()]!,
    ]);
  }

  static void load() => current.value = read();

  static void save(List<SleepSection> order) {
    final o = normalizeSleepOrder(order);
    Prefs.setString(key, o.map((s) => s.name).join(','));
    current.value = o;
  }

  static void reset() {
    Prefs.setString(key, '');
    current.value = kDefaultSleepOrder;
  }
}

String sleepSectionLabel(SleepSection s, SleepText t) => switch (s) {
      SleepSection.nights => t.lastSeven,
      SleepSection.need => t.durationNeed,
      SleepSection.regularity => t.regularityPart,
      SleepSection.efficiency => t.efficiencyPart,
      SleepSection.theNight => t.theNight,
      SleepSection.phases => t.phases,
      SleepSection.versus => t.versus,
      SleepSection.unusual => t.sectionUnusual,
      SleepSection.signals => t.signals,
      SleepSection.links => t.sectionLinks,
    };

/// TAKT 18.11.: Übergibt die Abschnitte aus `SleepDetail` nach unten, damit
/// `TaktSleepHead` und `SleepDetail` gemeinsam in `SleepOrder` geordnet werden.
class TaktSleepHost extends InheritedWidget {
  const TaktSleepHost({
    super.key,
    required this.sections,
    this.trailing = const [],
    required super.child,
  });

  final Map<SleepSection, List<Widget>> sections;
  final List<Widget> trailing;

  static TaktSleepHost? maybeOf(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<TaktSleepHost>();

  @override
  bool updateShouldNotify(TaktSleepHost old) =>
      sections != old.sections || trailing != old.trailing;
}

Widget buildSleepArrangeButton(BuildContext c) {
  final t = SleepText.of(c);
  final p = P.of(c);
  return Padding(
    padding: const EdgeInsets.only(top: S.x5),
    child: Center(
      child: Pressable(
        key: const ValueKey('takt-sleep-arrange'),
        onTap: () => Navigator.of(c).push(
          MaterialPageRoute<void>(builder: (_) => const SleepArrangeScreen()),
        ),
        semanticLabel: t.arrange,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
          child: Text(t.arrange, style: F.cap.copyWith(color: p.ink2)),
        ),
      ),
    ),
  );
}

/// TAKT 18.11.: Gemeinsame Darstellung der geordneten Schlaf-Abschnitte unter
/// dem Score-Kopf (Kopf-Karten + Detail-Abschnitte).
class TaktSleepOrderedColumn extends StatelessWidget {
  const TaktSleepOrderedColumn({
    super.key,
    required this.top,
    this.headSections = const {},
    this.detailSections = const {},
    this.trailing = const [],
  });

  final Widget top;
  final Map<SleepSection, List<Widget>> headSections;
  final Map<SleepSection, List<Widget>> detailSections;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext c) {
    return ValueListenableBuilder<List<SleepSection>>(
      valueListenable: SleepOrder.current,
      builder: (c, order, _) {
        final children = <Widget>[top];
        var first = true;
        for (final s in normalizeSleepOrder(order)) {
          final w = detailSections[s] ?? headSections[s];
          if (w == null || w.isEmpty) continue;
          final needsGap = s == SleepSection.nights ||
              s == SleepSection.theNight ||
              s == SleepSection.links;
          children.add(KeyedSubtree(
            key: ValueKey('takt-sleep-section-${s.name}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (needsGap) SizedBox(height: first ? S.x3 : S.x5),
                ...w,
              ],
            ),
          ));
          first = false;
        }
        children.addAll(trailing);
        children.add(buildSleepArrangeButton(c));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      },
    );
  }
}

class SleepArrangeScreen extends StatelessWidget {
  const SleepArrangeScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final t = SleepText.of(c);
    return TaktArrangeScreen<SleepSection>(
      title: t.arrange,
      hint: t.arrangeHint,
      resetLabel: t.arrangeReset,
      read: SleepOrder.read,
      save: SleepOrder.save,
      reset: SleepOrder.reset,
      defaults: kDefaultSleepOrder,
      label: (s) => sleepSectionLabel(s, t),
      id: (s) => s.name,
      keyPrefix: 'takt-sleep-arrange',
    );
  }
}
