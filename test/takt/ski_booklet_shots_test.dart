// Feature 22 – Bildschirmfotos mit echten Schriften:
//   TAKT_SHOTS=1 flutter test test/takt/ski_booklet_shots_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_entry.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_screen.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_widgets.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'support/booklet_sample.dart';
import 'support/shot.dart';

Widget _app(Widget child, Brightness mode) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: mode, fontFamily: 'Manrope'),
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: TaktLook(
        child: Builder(
          builder: (c) => Scaffold(backgroundColor: P.of(c).bg, body: child),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    if (shotsOn) await loadRealFonts();
  });

  for (final mode in Brightness.values) {
    testWidgets('Bildschirmfotos Sammelheft ${mode.name}', (t) async {
      t.view.physicalSize = const Size(412, 1240);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = sampleData();
      await t.pumpWidget(_app(
        BookletView(
          data: ValueNotifier(d),
          now: DateTime(2026, 12, 28),
          onPick: () {},
          onToggle: (_, _) async {},
          onRematch: () async {},
          onUpdate: () async {},
          onRemove: () async {},
        ),
        mode,
      ));
      await t.pumpAndSettle();
      await shot(t, find.byType(Scaffold).first, 'booklet_uebersicht_${mode.name}');
      await t.tap(find.byKey(const ValueKey('booklet-tab-1')));
      await t.pumpAndSettle();
      await shot(t, find.byType(Scaffold).first, 'booklet_pisten_${mode.name}');
      await t.tap(find.byKey(const ValueKey('booklet-item-p1')));
      await t.pumpAndSettle();
      await shot(t, find.byType(BookletDetailSheet), 'booklet_detail_${mode.name}');

      await t.pumpWidget(_app(
        SingleChildScrollView(
          padding: const EdgeInsets.all(S.x4),
          child: TaktSkiDayCard(
            sessionId: 's20261226',
            load: (id) async => BookletDay(1, [
              SkiDayInResort(
                d.resort,
                sessionEntries(
                  resort: d.resort,
                  sessionId: id,
                  checkins: d.checkins,
                  overrides: d.overrides,
                ),
              ),
            ]),
          ),
        ),
        mode,
      ));
      await t.pumpAndSettle();
      await shot(t, find.byType(Scaffold).first, 'booklet_skitag_${mode.name}');
    });
  }
}
