import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/sleep/settled_efficiency.dart';

List<String> seg(String s, int min) => List.filled(min * 60, s);

void main() {
  test('E1: Wachliegen und kurzes Dösen vor dem Schlaf zählen nicht gegen die Effizienz', () {
    // Wie Nacht auf 17.11.: 20 min wach, 5 min Dösen, 25 min wach, dann Schlaf
    // mit 20 min Wachphase mittendrin.
    final stages = [
      ...seg('wake', 20),
      ...seg('light', 5),
      ...seg('wake', 25),
      ...seg('light', 200),
      ...seg('wake', 20),
      ...seg('deep', 180),
    ];
    // Ab dem 200-min-Block: 380 von 400 min geschlafen.
    expect(settledEfficiencyPct(stages), closeTo(95, 0.01));
  });

  test('E2: Wachphasen in der Nacht und am Morgen zählen weiter', () {
    final stages = [...seg('light', 60), ...seg('wake', 30), ...seg('rem', 60), ...seg('wake', 30)];
    expect(settledEfficiencyPct(stages), closeTo(100 * 120 / 180, 0.01));
  });

  test('E3: Ungemessene Sekunden zählen in keinem Teil', () {
    final stages = [...seg('light', 60), ...seg('unobserved', 60), ...seg('wake', 20)];
    expect(settledEfficiencyPct(stages), closeTo(75, 0.01));
  });

  test('E4: Ohne Schlafblock von 10 min keine eigene Zahl', () {
    final stages = [for (var i = 0; i < 20; i++) ...[...seg('light', 9), ...seg('wake', 1)]];
    expect(settledEfficiencyPct(stages), isNull);
    expect(settledEfficiencyPct(const []), isNull);
  });
}
