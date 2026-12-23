// Feature 20: Live-Puls für den Startbildschirm „Pult".
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/takt/pult_pulse.dart';
import 'package:openstrap_edge/takt/today/pulse_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class App extends AppState {
  App() : super.forTesting();
  bool pairedNow = true;
  @override
  bool get isPaired => pairedNow;
}

final now = DateTime(2026, 12, 23, 14, 22);

void main() {
  late App app;
  late List<Map<String, Object?>> sent;
  late PultPulse pulse;
  var clock = now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clock = now;
    app = App()..initialized = true;
    app.device.connection = 'connected';
    sent = [];
    pulse = PultPulse(app, sent.add, now: () => clock);
  });
  tearDown(() => pulse.watch(false));

  void beat(int bpm) {
    app.device.liveHr = bpm;
    app.device.liveHrAt = DateTime.now().millisecondsSinceEpoch;
    app.notifyListeners();
  }

  test('L1: Live-Wert mit Zeitpunkt, ohne Grund', () async {
    beat(58);
    await pulse.watch(true);
    expect(sent, hasLength(1));
    expect(sent.single['bpm'], 58);
    expect(sent.single['at'], app.device.liveHrAt);
    expect(sent.single['live'], true);
    expect(sent.single['reason'], isNull);
  });

  test('L1: jeder neue Wert geht sofort raus, derselbe nicht zweimal', () async {
    beat(58);
    await pulse.watch(true);
    app.notifyListeners();
    app.notifyListeners();
    expect(sent, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    beat(59);
    expect(sent.map((m) => m['bpm']), [58, 59]);
  });

  test('L2: ohne Live-Puls der letzte Wert mit Grund', () async {
    app.device.liveHr = 61;
    app.device.liveHrAt = now.subtract(const Duration(minutes: 3)).millisecondsSinceEpoch;
    app.device.connection = 'disconnected';
    await pulse.watch(true);
    expect(sent.single['live'], false);
    expect(sent.single['bpm'], 61);
    expect(sent.single['at'], app.device.liveHrAt);
    expect(sent.single['reason'], 'notConnected');
  });

  test('L2: nach einem Neustart zählt der gespeicherte letzte Wert', () async {
    final at = now.subtract(const Duration(hours: 1));
    SharedPreferences.setMockInitialValues({kLastPulseKey: LastPulse(64, at).encode()});
    app.device.connection = 'disconnected';
    await pulse.watch(true);
    expect(sent.single['bpm'], 64);
    expect(sent.single['at'], at.millisecondsSinceEpoch);
  });

  test('L2: noch nie ein Puls: keine erfundene Zahl', () async {
    app.pairedNow = false;
    app.device.connection = 'disconnected';
    await pulse.watch(true);
    expect(sent.single['bpm'], isNull);
    expect(sent.single['at'], isNull);
    expect(sent.single['reason'], 'notPaired');
  });

  test('L3: ohne Zuhörer geht nichts raus, beim Wiederkommen gleich der Stand', () async {
    beat(58);
    expect(sent, isEmpty);
    await pulse.watch(true);
    await pulse.watch(false);
    beat(60);
    expect(sent, hasLength(1));
    await pulse.watch(true);
    expect(sent.last['bpm'], 60);
  });

  test('L3: ein zweites Anmelden schickt den Stand noch einmal', () async {
    beat(58);
    await pulse.watch(true);
    await pulse.watch(true);
    expect(sent, hasLength(2));
  });

  test('L2: solange Takt noch startet, wird nichts behauptet', () async {
    app.initialized = false;
    await pulse.watch(true);
    expect(sent, isEmpty);
    app.initialized = true;
    app.notifyListeners();
    expect(sent.single['reason'], 'noLiveHr');
  });

  test('L2: der letzte Live-Wert wird höchstens einmal je Minute gemerkt', () async {
    beat(58);
    await pulse.watch(true);
    beat(59);
    await Future<void>.delayed(Duration.zero);
    final prefs = await SharedPreferences.getInstance();
    expect(LastPulse.decode(prefs.getString(kLastPulseKey))?.bpm, 58);
    clock = now.add(const Duration(seconds: 61));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    beat(60);
    await Future<void>.delayed(Duration.zero);
    expect(LastPulse.decode(prefs.getString(kLastPulseKey))?.bpm, 60);
  });
}
