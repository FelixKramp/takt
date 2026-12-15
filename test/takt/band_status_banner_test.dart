import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/takt/today/band_status_banner.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart';
import 'package:openstrap_edge/ui2/theme.dart';

Widget _wrap(Widget child, {double scale = 1.0}) => MaterialApp(
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: w!,
      ),
      home: Scaffold(body: TaktLook(child: Padding(padding: const EdgeInsets.all(16), child: child))),
    );

void main() {
  test('bandBannerKindOf erkennt Bluetooth aus sofort, Trennung erst nach Kulanzzeit', () {
    // Nicht gekoppelt -> nie zeigen
    expect(
      bandBannerKindOf(
        isPaired: false,
        isConnected: false,
        syncing: false,
        adapterState: BluetoothAdapterState.off,
        graceElapsed: true,
      ),
      BandBannerKind.none,
    );

    // Bluetooth aus -> sofort zeigen, auch ohne Kulanzzeit
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: false,
        syncing: false,
        adapterState: BluetoothAdapterState.off,
        graceElapsed: false,
      ),
      BandBannerKind.bluetoothOff,
    );

    // Berechtigung fehlt -> sofort zeigen
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: false,
        syncing: false,
        adapterState: BluetoothAdapterState.unauthorized,
        graceElapsed: false,
      ),
      BandBannerKind.permissionDenied,
    );

    // Bluetooth an, aber noch innerhalb der 4s-Kulanzzeit -> noch still
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: false,
        syncing: false,
        adapterState: BluetoothAdapterState.on,
        graceElapsed: false,
      ),
      BandBannerKind.none,
    );

    // Bluetooth an, Kulanzzeit abgelaufen, nicht verbunden -> Hinweis
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: false,
        syncing: false,
        adapterState: BluetoothAdapterState.on,
        graceElapsed: true,
      ),
      BandBannerKind.disconnected,
    );

    // Verbunden oder am Syncen -> kein Banner
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: true,
        syncing: false,
        adapterState: BluetoothAdapterState.on,
        graceElapsed: true,
      ),
      BandBannerKind.none,
    );
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: false,
        syncing: true,
        adapterState: BluetoothAdapterState.on,
        graceElapsed: true,
      ),
      BandBannerKind.none,
    );
  });

  testWidgets('Bluetooth-aus-Banner zeigt Meldung, Knopf reagiert und läuft bei 320 px / 200 % nicht über',
      (t) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    var tapped = 0;
    await t.pumpWidget(_wrap(
      TaktBandStatusView(
        kind: BandBannerKind.bluetoothOff,
        onAction: () => tapped++,
      ),
      scale: 2.0,
    ));
    await t.pump();

    expect(find.byKey(const ValueKey('takt-band-banner-bluetoothOff')), findsOneWidget);
    expect(find.text('Bluetooth ist aus'), findsOneWidget);
    expect(find.text('Einschalten'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('takt-band-banner-action')));
    expect(tapped, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('Band-nicht-verbunden-Banner zeigt Verbinden-Knopf', (t) async {
    var tapped = 0;
    await t.pumpWidget(_wrap(
      TaktBandStatusView(
        kind: BandBannerKind.disconnected,
        onAction: () => tapped++,
      ),
    ));
    await t.pump();

    expect(find.byKey(const ValueKey('takt-band-banner-disconnected')), findsOneWidget);
    expect(find.text('Band nicht verbunden'), findsOneWidget);
    expect(find.text('Verbinden'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('takt-band-banner-action')));
    expect(tapped, 1);
  });

  test('TAKT: bandBannerKindOf blendet firmwareLocked auf Heute aus und meldet es nur bei showFirmwareLock=true', () {
    // Auf dem Homescreen (Default showFirmwareLock=false) kein Dauer-Banner.
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: true,
        syncing: false,
        adapterState: BluetoothAdapterState.on,
        graceElapsed: false,
        firmwareDataLocked: true,
      ),
      BandBannerKind.none,
    );
    // Explizit aktiviert -> meldet firmwareLocked wenn verbunden.
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: true,
        syncing: false,
        adapterState: BluetoothAdapterState.on,
        graceElapsed: false,
        firmwareDataLocked: true,
        showFirmwareLock: true,
      ),
      BandBannerKind.firmwareLocked,
    );
    // Getrennt bleibt weiterhin disconnected.
    expect(
      bandBannerKindOf(
        isPaired: true,
        isConnected: false,
        syncing: false,
        adapterState: BluetoothAdapterState.on,
        graceElapsed: true,
        firmwareDataLocked: true,
        showFirmwareLock: true,
      ),
      BandBannerKind.disconnected,
    );
  });

  testWidgets('TAKT: MoreSettingsView zeigt 50.43-Banner nur bei firmwareDataLocked und öffnet Geräte beim Tippen',
      (t) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    // Ohne Sperre: kein Firmware-Banner in den Einstellungen.
    await t.pumpWidget(_wrap(const MoreSettingsView(firmwareDataLocked: false)));
    await t.pump();
    expect(
      find.byKey(const ValueKey('takt-band-banner-firmwareLocked')),
      findsNothing,
    );

    // Mit Sperre: Banner ganz oben sichtbar in Hell & Dunkel, Tap ruft onOpenDevices.
    for (final brightness in const [Brightness.light, Brightness.dark]) {
      var openedDevices = 0;
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(brightness),
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(textScaler: const TextScaler.linear(2.0)),
          child: w!,
        ),
        home: TaktLook(
          child: MoreSettingsView(
            firmwareDataLocked: true,
            onOpenDevices: () => openedDevices++,
          ),
        ),
      ));
      await t.pump();
      final banner = find.byKey(const ValueKey('takt-band-banner-firmwareLocked'));
      expect(banner, findsOneWidget);
      expect(find.textContaining('50.43'), findsOneWidget);
      await t.tap(banner);
      expect(openedDevices, 1);
      expect(t.takeException(), isNull, reason: '$brightness');
    }
  });

  testWidgets('TAKT: Firmware-50.43-Banner rendert sauber bei 320 px / 200 % & aktivem Streifen (DE & EN)',
      (t) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    final prev = TaktStripe.fraction.value;
    TaktStripe.fraction.value = 0.72;
    addTearDown(() {
      TaktStripe.fraction.value = prev;
      t.view.reset();
    });

    for (final brightness in const [Brightness.light, Brightness.dark]) {
      for (final locale in const [Locale('de'), Locale('en')]) {
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(brightness),
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: w!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaktLook(
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: TaktBandStatusView(kind: BandBannerKind.firmwareLocked),
                ),
              ),
            ),
          ),
        ));
        await t.pump();
        expect(find.byKey(const ValueKey('takt-band-banner-firmwareLocked')),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey('takt-band-banner-action')), findsNothing);
        final digits = find.textContaining('50.43');
        expect(digits, findsOneWidget);
        expect(
          find.ancestor(of: digits, matching: find.byType(StripeDodge)),
          findsOneWidget,
          reason: 'digits in title must be wrapped in StripeDodge ($brightness/$locale)',
        );
        expect(
          find.textContaining(
              locale.languageCode == 'de' ? 'Basis-Modus' : 'basic mode'),
          findsOneWidget,
        );
        expect(t.takeException(), isNull, reason: '$brightness/$locale');
      }
    }
  });
}
