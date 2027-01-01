// Feature 25, B1 – Schalter im Sammelheft und der Start aus der Nachricht.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/remind/remind_row.dart';
import 'package:openstrap_edge/takt/ski/remind/ski_remind.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/setup.dart';

import 'support/shot.dart';

class _Fake extends RemindBackend {
  _Fake({this.on = false, this.issue, this.supported = true});
  @override
  bool on;
  @override
  final bool supported;
  RemindIssue? issue;
  final did = <String>[];

  @override
  Future<RemindIssue?> turnOn() async {
    did.add('on');
    on = true;
    return issue;
  }

  @override
  Future<void> turnOff() async {
    did.add('off');
    on = false;
  }

  @override
  Future<RemindIssue?> check() async => issue;

  @override
  Future<void> fix(RemindIssue i) async {
    did.add('fix ${i.name}');
    issue = null;
  }
}

Widget _app(Widget child, {double scale = 1, String lang = 'de'}) =>
    MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: w!),
      home: child,
    );

Widget _row(_Fake b, {double scale = 1, String lang = 'de'}) => _app(
    TaktLook(
        child: Scaffold(
            body: SingleChildScrollView(child: SkiRemindRow(backend: b)))),
    scale: scale,
    lang: lang);

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  setUpAll(() async {
    if (shotsOn) await loadRealFonts();
  });

  testWidgets('B1: einschalten erklärt erst, warum der Standort „immer" nötig '
      'ist; „Lieber nicht" ändert nichts', (t) async {
    final b = _Fake();
    await t.pumpWidget(_row(b));
    await t.tap(_key('ski-remind'));
    await t.pumpAndSettle();
    expect(find.textContaining('Immer zulassen'), findsOneWidget);
    expect(find.textContaining('schickt ihn nirgendwohin'), findsOneWidget);
    await shot(t, _key('ski-remind-go'), 'ski_remind_why');
    await t.tap(_key('ski-remind-no'));
    await t.pumpAndSettle();
    expect(b.did, isEmpty);

    await t.tap(_key('ski-remind'));
    await t.pumpAndSettle();
    await t.tap(_key('ski-remind-go'));
    await t.pumpAndSettle();
    expect(b.did, ['on']);
    expect(_key('ski-remind-fix'), findsNothing);

    await t.tap(_key('ski-remind'));
    await t.pumpAndSettle();
    expect(b.did, ['on', 'off']);
  });

  testWidgets('B1: fehlt etwas, steht es da, mit Knopf; behoben verschwindet '
      'es', (t) async {
    final b = _Fake(on: true, issue: RemindIssue.permission);
    await t.pumpWidget(_row(b));
    await t.pumpAndSettle();
    expect(_key('ski-remind-issue-permission'), findsOneWidget);
    await shot(t, _key('ski-remind'), 'ski_remind_issue');
    await t.tap(_key('ski-remind-fix'));
    await t.pumpAndSettle();
    expect(b.did, ['fix permission']);
    expect(_key('ski-remind-issue-permission'), findsNothing);
  });

  testWidgets('B1: ohne Android gibt es keine Zeile', (t) async {
    await t.pumpWidget(_row(_Fake(supported: false)));
    expect(_key('ski-remind'), findsNothing);
  });

  for (final lang in ['de', 'en']) {
    testWidgets('B1: nichts läuft über bei 320 px und großer Schrift ($lang)',
        (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      for (final i in RemindIssue.values) {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(
            _row(_Fake(on: true, issue: i), scale: 2, lang: lang));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: i.name);
      }
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(_row(_Fake(), scale: 2, lang: lang));
      await t.tap(_key('ski-remind'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  group('Start aus der Nachricht', () {
    final ski = allActivities.firstWhere((a) => a.typeKey == 'skiing');
    Future<List<String>> open(WidgetTester t, {required bool auto}) async {
      final started = <String>[];
      await t.pumpWidget(_app(TaktLook(
        child: ActivitySetup(
          ski,
          autoStart: auto,
          host: ActivityHost(onStart: (a) async {
            started.add(a.typeKey);
            return true;
          }),
        ),
      )));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      return started;
    }

    testWidgets('B1: der Knopf zeichnet sofort auf, genau einmal', (t) async {
      expect(await open(t, auto: true), ['skiing']);
      expect(find.byType(ActivitySetup), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('B1: ohne Knopf bleibt der Start beim Nutzer', (t) async {
      expect(await open(t, auto: false), isEmpty);
      expect(find.byType(ActivitySetup), findsOneWidget);
    });
  });
}
