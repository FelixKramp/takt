// Körperalter-Ansicht frei anordnen & Abschnitte ausblenden (wie Heute & Schlaf).
// Die Hauptzahl oben bleibt fest, alle Karten darunter lassen sich verschieben
// oder per Schalter ausblenden. Gespeichert in den Prefs.

import 'package:flutter/material.dart';

import '../../state/prefs.dart';
import '../../ui2/ui2.dart';
import '../arrange_screen.dart';
import '../takt_text.dart';

enum BodyAgeSection {
  pace,
  recent,
  radar,
  weeks,
  history,
  tips,
  factors,
  method,
}

const List<BodyAgeSection> kDefaultBodyAgeOrder = BodyAgeSection.values;

/// Ergänzt fehlende Abschnitte aus [kDefaultBodyAgeOrder]. Steht [method]
/// bereits in [order], landen neu dazugekommene Abschnitte davor statt danach
/// (Feature 19, WO8).
List<BodyAgeSection> normalizeBodyAgeOrder(List<BodyAgeSection> order) {
  final out = <BodyAgeSection>[];
  for (final s in order) {
    if (!out.contains(s)) out.add(s);
  }
  final missing = <BodyAgeSection>[
    for (final s in kDefaultBodyAgeOrder)
      if (!out.contains(s)) s,
  ];
  if (missing.isEmpty) return out;
  final methodIdx = out.indexOf(BodyAgeSection.method);
  if (methodIdx >= 0) {
    out.insertAll(methodIdx, missing);
  } else {
    out.addAll(missing);
  }
  return out;
}

class BodyAgeOrder {
  BodyAgeOrder._();

  static const String key = 'takt.body_age.order';
  static const String hiddenKey = 'takt.body_age.hidden';
  static final ValueNotifier<List<BodyAgeSection>> current =
      ValueNotifier<List<BodyAgeSection>>(kDefaultBodyAgeOrder);
  static final ValueNotifier<Set<BodyAgeSection>> hidden =
      ValueNotifier<Set<BodyAgeSection>>(const {});

  static List<BodyAgeSection> read() {
    final raw = Prefs.getString(key, '');
    if (raw.isEmpty) return kDefaultBodyAgeOrder;
    final byName = {for (final s in BodyAgeSection.values) s.name: s};
    return normalizeBodyAgeOrder([
      for (final n in raw.split(','))
        if (byName[n.trim()] != null) byName[n.trim()]!,
    ]);
  }

  static Set<BodyAgeSection> readHidden() {
    final raw = Prefs.getString(hiddenKey, '');
    if (raw.isEmpty) return const {};
    final byName = {for (final s in BodyAgeSection.values) s.name: s};
    return {
      for (final n in raw.split(','))
        if (byName[n.trim()] != null) byName[n.trim()]!,
    };
  }

  static void load() {
    current.value = read();
    hidden.value = readHidden();
  }

  static void save(List<BodyAgeSection> order) {
    final o = normalizeBodyAgeOrder(order);
    Prefs.setString(key, o.map((s) => s.name).join(','));
    current.value = o;
  }

  static void saveHidden(Set<BodyAgeSection> items) {
    final clean = Set<BodyAgeSection>.unmodifiable(items);
    Prefs.setString(hiddenKey, clean.map((s) => s.name).join(','));
    hidden.value = clean;
  }

  static void reset() {
    Prefs.setString(key, '');
    Prefs.setString(hiddenKey, '');
    current.value = kDefaultBodyAgeOrder;
    hidden.value = const {};
  }
}

String bodyAgeSectionLabel(BodyAgeSection s, bool de) => switch (s) {
      BodyAgeSection.pace => de ? 'Alterungstempo' : 'Pace of aging',
      BodyAgeSection.recent => de ? 'Letzte 7 Tage' : 'Last 7 days',
      BodyAgeSection.radar => de ? 'Faktoren-Radar' : 'Factor radar',
      BodyAgeSection.weeks => de ? 'Vier Wochen' : 'Four weeks',
      BodyAgeSection.history => de ? 'Verlauf' : 'Progress',
      BodyAgeSection.tips => de ? 'Empfehlungen' : 'Recommendations',
      BodyAgeSection.factors => de ? 'Faktoren (30 Tage)' : 'Factors (30 days)',
      BodyAgeSection.method => de ? 'Hinweis & Methode' : 'Method & note',
    };

Widget buildBodyAgeArrangeButton(BuildContext c) {
  final de = Localizations.localeOf(c).languageCode == 'de';
  final p = P.of(c);
  final label = de ? 'Körperalter anpassen' : 'Arrange body age';
  return Padding(
    padding: const EdgeInsets.only(top: S.x5),
    child: Center(
      child: Pressable(
        key: const ValueKey('takt-body-age-arrange'),
        onTap: () => Navigator.of(c).push(
          MaterialPageRoute<void>(builder: (_) => const BodyAgeArrangeScreen()),
        ),
        semanticLabel: label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
          child: Text(label, style: F.cap.copyWith(color: p.ink2)),
        ),
      ),
    ),
  );
}

class BodyAgeArrangeScreen extends StatelessWidget {
  const BodyAgeArrangeScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final t = TaktText.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    return TaktArrangeScreen<BodyAgeSection>(
      title: de ? 'Körperalter anpassen' : 'Arrange body age',
      hint: de
          ? 'Halten und ziehen für die Reihenfolge, Schalter blendet Karten aus.'
          : 'Hold and drag to reorder, switch hides cards.',
      resetLabel: t.arrangeReset,
      read: BodyAgeOrder.read,
      save: BodyAgeOrder.save,
      readHidden: BodyAgeOrder.readHidden,
      saveHidden: BodyAgeOrder.saveHidden,
      reset: BodyAgeOrder.reset,
      defaults: kDefaultBodyAgeOrder,
      label: (s) => bodyAgeSectionLabel(s, de),
      id: (s) => s.name,
      keyPrefix: 'takt-body-age-arrange',
    );
  }
}
