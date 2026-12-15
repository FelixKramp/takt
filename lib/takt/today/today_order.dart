// TAKT 14.11.: Heute frei anordnen & Abschnitte ausblenden. Kopf und Ringe
// stehen fest oben, alles darunter steht in der Reihenfolge aus „Heute anordnen“
// und kann dort auch komplett ausgeblendet werden. Gespeichert in den Prefs.

import 'package:flutter/material.dart';

import '../../state/prefs.dart';
import '../arrange_screen.dart';
import '../takt_text.dart';

enum TodaySection {
  tonight,
  pulse,
  cards,
  water,
  caffeine,
  stress,
  watch,
  activities,
  week,
}

const List<TodaySection> kDefaultTodayOrder = TodaySection.values;

/// Gespeicherte Reihenfolge ohne Unbekanntes und Doppeltes. Was fehlt (etwa
/// ein neuer Abschnitt nach einem Update), kommt in Standardreihenfolge ans Ende.
List<TodaySection> normalizeTodayOrder(List<TodaySection> order) {
  final out = <TodaySection>[];
  for (final s in [...order, ...kDefaultTodayOrder]) {
    if (!out.contains(s)) out.add(s);
  }
  return out;
}

class TodayOrder {
  TodayOrder._();

  static const String key = 'takt.today.order';
  static const String hiddenKey = 'takt.today.hidden';
  static final ValueNotifier<List<TodaySection>> current = ValueNotifier<List<TodaySection>>(
    kDefaultTodayOrder,
  );
  static final ValueNotifier<Set<TodaySection>> hidden = ValueNotifier<Set<TodaySection>>(
    const {},
  );

  static List<TodaySection> read() {
    final raw = Prefs.getString(key, '');
    if (raw.isEmpty) return kDefaultTodayOrder;
    final byName = {for (final s in TodaySection.values) s.name: s};
    return normalizeTodayOrder([
      for (final n in raw.split(','))
        if (byName[n.trim()] != null) byName[n.trim()]!,
    ]);
  }

  static Set<TodaySection> readHidden() {
    final raw = Prefs.getString(hiddenKey, '');
    if (raw.isEmpty) return const {};
    final byName = {for (final s in TodaySection.values) s.name: s};
    return {
      for (final n in raw.split(','))
        if (byName[n.trim()] != null) byName[n.trim()]!,
    };
  }

  static void load() {
    current.value = read();
    hidden.value = readHidden();
  }

  static void save(List<TodaySection> order) {
    final o = normalizeTodayOrder(order);
    Prefs.setString(key, o.map((s) => s.name).join(','));
    current.value = o;
  }

  static void saveHidden(Set<TodaySection> items) {
    final clean = Set<TodaySection>.unmodifiable(items);
    Prefs.setString(hiddenKey, clean.map((s) => s.name).join(','));
    hidden.value = clean;
  }

  static void reset() {
    Prefs.setString(key, '');
    Prefs.setString(hiddenKey, '');
    current.value = kDefaultTodayOrder;
    hidden.value = const {};
  }
}

String todaySectionLabel(TodaySection s, TaktText t) => switch (s) {
  TodaySection.tonight => t.sectionTonight,
  TodaySection.pulse => t.sectionPulse,
  TodaySection.cards => t.sectionCards,
  TodaySection.water => t.sectionWater,
  TodaySection.caffeine => t.sectionCaffeine,
  TodaySection.stress => t.sectionStress,
  TodaySection.watch => t.sectionWatch,
  TodaySection.activities => t.sectionActivities,
  TodaySection.week => t.sectionWeek,
};

/// „Heute anordnen“: Abschnitte an der Griffleiste ziehen oder per Schalter
/// komplett ausblenden. Jede Änderung wird sofort gespeichert.
class TodayArrangeScreen extends StatelessWidget {
  const TodayArrangeScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final t = TaktText.of(c);
    return TaktArrangeScreen<TodaySection>(
      title: t.arrange,
      hint: t.arrangeHint,
      resetLabel: t.arrangeReset,
      read: TodayOrder.read,
      save: TodayOrder.save,
      readHidden: TodayOrder.readHidden,
      saveHidden: TodayOrder.saveHidden,
      reset: TodayOrder.reset,
      defaults: kDefaultTodayOrder,
      label: (s) => todaySectionLabel(s, t),
      id: (s) => s.name,
    );
  }
}
