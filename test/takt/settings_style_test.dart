import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/clock_format.dart';
import 'package:openstrap_edge/state/locale_controller.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/arrange_screen.dart';
import 'package:openstrap_edge/takt/header.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/settings_style.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/takt/stripe/stripe_setup.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(
  Widget child, {
  Brightness brightness = Brightness.light,
  LocaleController? locale,
  ThemeController? theme,
  double textScale = 1.0,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocaleController>.value(
        value: locale ?? LocaleController.seed('de'),
      ),
      ChangeNotifierProvider<ThemeController>.value(
        value: theme ?? ThemeController.seed(AppThemeChoice.light, brightness),
      ),
    ],
    child: MaterialApp(
      theme: buildTheme(brightness),
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)),
        child: w!,
      ),
      home: TaktLook(child: child),
    ),
  );
}

List<String> _bareDigits(WidgetTester t) {
  final bare = <String>[];
  for (final p in t.allRenderObjects.whereType<RenderParagraph>()) {
    final s = p.text.toPlainText(includeSemanticsLabels: false);
    if (!RegExp(r'\d').hasMatch(s)) continue;
    RenderObject? o = p.parent;
    var wrapped = false;
    while (o != null) {
      if (o is RenderStripeDodge) {
        wrapped = true;
        break;
      }
      o = o.parent;
    }
    if (!wrapped) bare.add(s);
  }
  return bare;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    TaktStripe.clear();
  });

  tearDown(() => TaktStripe.fraction.value = null);

  testWidgets('Profil-Start zeigt Takt-Kopfkarte, ruhige Zeilen und Auswahlblatt', (t) async {
    t.view.physicalSize = const Size(390, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final locale = LocaleController.seed('de');
    final theme = ThemeController.seed(AppThemeChoice.light, Brightness.light);
    TaktStripe.fraction.value = 0.72;

    await t.pumpWidget(_wrap(
      const ProfileHomeView(
        stats: ProfileStats(name: 'Felix', sources: 2, storageBytes: 42 * 1024 * 1024),
      ),
      locale: locale,
      theme: theme,
    ));
    await t.pumpAndSettle();

    expect(find.byType(TaktHeader), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-profile-summary')), findsOneWidget);
    expect(find.byType(TaktSetRow), findsWidgets);
    expect(_bareDigits(t), isEmpty, reason: 'alle Zahlen im Displaystreifen-Schutz');

    // Takt-Auswahlblatt für Erscheinungsbild öffnet ohne Material-Standardliste.
    await t.tap(find.text('Erscheinungsbild'));
    await t.pumpAndSettle();
    expect(find.text('Dunkel'), findsOneWidget);
    await t.tap(find.text('Dunkel'));
    await t.pumpAndSettle();
    expect(theme.choice, AppThemeChoice.dark);
  });

  testWidgets('Einstellungen zeichnen Ein/Aus-Pillen, Takt-Knöpfe und schützen Zahlen', (t) async {
    t.view.physicalSize = const Size(390, 4200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    TaktStripe.fraction.value = 0.72;

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await t.pumpWidget(_wrap(
        MoreSettingsView(
          version: '0.5.1 (42)',
          units: 'Metrisch',
          appearance: 'System',
          clockFormat: ClockFormat.h24,
          phoneSteps: true,
          zoneAlertEnabled: true,
          zoneAlertZone: 3,
          backgroundExempt: false,
          onRequestBackgroundExempt: () {},
          onReset: () {},
        ),
        brightness: brightness,
      ));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(find.byType(TaktHeader), findsOneWidget);
      expect(find.byType(TaktSetRow), findsWidgets);
      expect(find.byType(TaktStatePill), findsWidgets);
      expect(_bareDigits(t), isEmpty, reason: 'keine ungeschützte Ziffer ($brightness)');
    }
  });

  testWidgets('Einstellungen bei 320 px und Schriftfaktor 1.3 ohne Overflow', (t) async {
    t.view.physicalSize = const Size(320, 4200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(_wrap(
      const MoreSettingsView(
        version: '0.5.1 (42)',
        phoneSteps: true,
        zoneAlertEnabled: true,
        zoneAlertZone: 2,
      ),
      textScale: 1.3,
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Displaystreifen- und Anordnen-Screens nutzen TaktHeader statt AppBar', (t) async {
    t.view.physicalSize = const Size(390, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(_wrap(const StripeSetupScreen()));
    await t.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(TaktHeader), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-back')), findsOneWidget);

    await t.pumpWidget(_wrap(TaktArrangeScreen<String>(
      title: 'Anordnen',
      hint: 'Halten und ziehen.',
      resetLabel: 'Zurücksetzen',
      read: () => const ['a', 'b'],
      save: (_) {},
      reset: () {},
      defaults: const ['a', 'b'],
      label: (s) => s,
      id: (s) => s,
    )));
    await t.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(TaktHeader), findsOneWidget);
  });
}
