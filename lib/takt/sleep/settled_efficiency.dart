// TAKT 17.11.: Schlafeffizienz ab dem ersten richtigen Schlafblock.
//
// Das Schlaffenster beginnt, sobald Felix still liegt. Oft folgt darauf kurzes
// Wegdösen, wieder Wachliegen und erst dann der eigentliche Schlaf. OpenStraps
// Effizienz zählt dieses Einschlafen voll als Wachzeit gegen die Nacht
// (Nacht auf 17.11.: 87 %). Takt rechnet sie erst ab dem ersten Schlafblock
// von mindestens [kSettledSleepSec] ohne Unterbrechung. Kurzes Dösen davor
// zählt weiter zur Schlafdauer, nur nicht in die Effizienz.
//
// Wachphasen danach (Aufwachen in der Nacht, Liegenbleiben am Morgen) zählen
// wie bisher. Ungemessene Sekunden zählen in keinem Teil.

const int kSettledSleepSec = 10 * 60;

bool _asleep(String s) => s == 'light' || s == 'deep' || s == 'rem' || s == 'nrem';

/// Effizienz in Prozent ab dem ersten Schlafblock von mindestens [minRunSec]
/// Sekunden bis zum Ende des Fensters. [stages] sind Sekunden-Etiketten
/// ('wake', 'light', 'deep', 'rem', 'nrem', 'unobserved'). Null, wenn es keinen
/// solchen Block gibt; dann gilt die Effizienz von OpenStrap.
double? settledEfficiencyPct(List<String> stages, {int minRunSec = kSettledSleepSec}) {
  var start = -1, run = 0;
  for (var i = 0; i < stages.length; i++) {
    if (_asleep(stages[i])) {
      run++;
      if (run >= minRunSec) {
        start = i - run + 1;
        break;
      }
    } else {
      run = 0;
    }
  }
  if (start < 0) return null;
  var asleep = 0, observed = 0;
  for (var i = start; i < stages.length; i++) {
    final s = stages[i];
    if (s == 'unobserved') continue;
    observed++;
    if (_asleep(s)) asleep++;
  }
  return observed == 0 ? null : 100.0 * asleep / observed;
}
