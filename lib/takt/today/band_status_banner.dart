// Hinweis-Banner ganz oben auf Heute, wenn das gekoppelte Band nicht verbunden
// ist — insbesondere sofort bei ausgeschaltetem Bluetooth (inkl. 1-Tap
// Einschalten auf Android) und nach kurzer Kulanzzeit bei allgemeiner Trennung.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../ui2/profile/devices.dart' show MyDevices;
import '../../ui2/screens/home_screen.dart' show go;
import '../../ui2/ui2.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';

/// Wartezeit bei eingeschaltetem Bluetooth, bevor „Band nicht verbunden“
/// erscheint — verhindert kurzes Aufblitzen beim normalen Verbindungsaufbau.
const Duration kBandDisconnectGrace = Duration(seconds: 4);

enum BandBannerKind {
  none,
  bluetoothOff,
  permissionDenied,
  disconnected,
  firmwareLocked,
}

/// Reine Entscheidungslogik für Tests und Darstellung.
///
/// [showFirmwareLock] ist auf dem Heute-Homescreen standardmäßig `false`,
/// damit der 50.43-Hinweis dort nicht dauerhaft Platz wegnimmt — er wird statt
/// dessen in den Einstellungen gezeigt.
BandBannerKind bandBannerKindOf({
  required bool isPaired,
  required bool isConnected,
  required bool syncing,
  required BluetoothAdapterState adapterState,
  required bool graceElapsed,
  bool firmwareDataLocked = false,
  bool showFirmwareLock = false,
}) {
  if (!isPaired) return BandBannerKind.none;
  if (adapterState == BluetoothAdapterState.off ||
      adapterState == BluetoothAdapterState.turningOff) {
    return BandBannerKind.bluetoothOff;
  }
  if (adapterState == BluetoothAdapterState.unauthorized) {
    return BandBannerKind.permissionDenied;
  }
  if (isConnected) {
    return (firmwareDataLocked && showFirmwareLock)
        ? BandBannerKind.firmwareLocked
        : BandBannerKind.none;
  }
  if (syncing) return BandBannerKind.none;
  return graceElapsed ? BandBannerKind.disconnected : BandBannerKind.none;
}

/// Live-Banner für den Heute-Screen: beobachtet Bluetooth-Adapter & AppState.
class TaktBandStatusBanner extends StatefulWidget {
  const TaktBandStatusBanner({
    super.key,
    this.adapterStream,
    this.showFirmwareLock = false,
  });

  /// In Tests austauschbar, sonst `FlutterBluePlus.adapterState`.
  final Stream<BluetoothAdapterState>? adapterStream;

  /// Ob die 50.43-Sperre an dieser Stelle als Banner angezeigt werden soll.
  final bool showFirmwareLock;

  @override
  State<TaktBandStatusBanner> createState() => _TaktBandStatusBannerState();
}

class _TaktBandStatusBannerState extends State<TaktBandStatusBanner> {
  StreamSubscription<BluetoothAdapterState>? _sub;
  BluetoothAdapterState _adapter = BluetoothAdapterState.unknown;
  Timer? _graceTimer;
  bool _graceElapsed = false;
  bool _busy = false;
  bool _wasBluetoothOff = false;

  @override
  void initState() {
    super.initState();
    try {
      final stream = widget.adapterStream ?? FlutterBluePlus.adapterState;
      _sub = stream.listen(
        (state) {
          if (!mounted) return;
          final turnedOnNow =
              _wasBluetoothOff && state == BluetoothAdapterState.on;
          _wasBluetoothOff = state == BluetoothAdapterState.off ||
              state == BluetoothAdapterState.turningOff;
          setState(() => _adapter = state);
          if (turnedOnNow) {
            final app = context.read<AppState>();
            if (app.isPaired && !app.syncingNow) {
              unawaited(app.syncNow().catchError((Object _) {}));
            }
          }
        },
        onError: (Object _) {},
      );
    } catch (_) {
      // Ohne native BLE-Umgebung (z. B. Host-Tests) still bei unknown bleiben.
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _graceTimer?.cancel();
    super.dispose();
  }

  void _syncGraceTimer({
    required bool isPaired,
    required bool isConnected,
    required bool syncing,
  }) {
    final shouldWait = isPaired &&
        !isConnected &&
        !syncing &&
        _adapter != BluetoothAdapterState.off &&
        _adapter != BluetoothAdapterState.turningOff &&
        _adapter != BluetoothAdapterState.unauthorized;
    if (!shouldWait) {
      _graceTimer?.cancel();
      _graceTimer = null;
      _graceElapsed = false;
      return;
    }
    if (_graceElapsed || _graceTimer != null) return;
    _graceTimer = Timer(kBandDisconnectGrace, () {
      _graceTimer = null;
      if (mounted) setState(() => _graceElapsed = true);
    });
  }

  Future<void> _handleAction(BandBannerKind kind) async {
    if (_busy) return;
    if (kind == BandBannerKind.permissionDenied) {
      go(context, const MyDevices());
      return;
    }
    setState(() => _busy = true);
    try {
      if (kind == BandBannerKind.bluetoothOff) {
        if (Platform.isAndroid) {
          try {
            await FlutterBluePlus.turnOn();
          } catch (_) {
            if (mounted) go(context, const MyDevices());
          }
        } else {
          if (mounted) go(context, const MyDevices());
        }
        return;
      }
      if (kind == BandBannerKind.disconnected) {
        final app = context.read<AppState>();
        await app.syncNow().timeout(const Duration(seconds: 30));
      }
    } catch (_) {
      // Wenn Verbinden nicht sofort klappt, bleibt der Hinweis einfach stehen.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final paired = c.select<AppState, bool>((a) => a.isPaired);
    final connected = c.select<AppState, bool>((a) => a.isConnected);
    final syncing = c.select<AppState, bool>((a) => a.syncingNow);
    final fwLocked = c.select<AppState, bool>((a) => a.device.firmwareDataLocked);
    _syncGraceTimer(isPaired: paired, isConnected: connected, syncing: syncing);

    final kind = bandBannerKindOf(
      isPaired: paired,
      isConnected: connected,
      syncing: syncing,
      adapterState: _adapter,
      graceElapsed: _graceElapsed,
      firmwareDataLocked: fwLocked,
      showFirmwareLock: widget.showFirmwareLock,
    );
    if (kind == BandBannerKind.none) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: S.x3),
      child: TaktBandStatusView(
        kind: kind,
        busy: _busy,
        onAction: kind == BandBannerKind.firmwareLocked
            ? null
            : () => _handleAction(kind),
        onOpenDevices: () => go(c, const MyDevices()),
      ),
    );
  }
}

/// Reine Darstellung des Verbindungs-Hinweises, direkt testbar.
class TaktBandStatusView extends StatelessWidget {
  const TaktBandStatusView({
    super.key,
    required this.kind,
    this.busy = false,
    this.onAction,
    this.onOpenDevices,
  });

  final BandBannerKind kind;
  final bool busy;
  final VoidCallback? onAction;
  final VoidCallback? onOpenDevices;

  @override
  Widget build(BuildContext c) {
    if (kind == BandBannerKind.none) return const SizedBox.shrink();
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final urgent = kind == BandBannerKind.bluetoothOff ||
        kind == BandBannerKind.permissionDenied ||
        kind == BandBannerKind.firmwareLocked;
    final accent = urgent ? p.on(Pult.orange) : p.ink2;

    final (icon, title, subtitle, actionLabel) = switch (kind) {
      BandBannerKind.bluetoothOff => (
          LucideIcons.bluetoothOff,
          de ? 'Bluetooth ist aus' : 'Bluetooth is off',
          de
              ? 'Band nicht verbunden — neue Trainings und Daten werden erst geladen, wenn Bluetooth an ist.'
              : 'Band disconnected — new workouts and data sync once Bluetooth is on.',
          busy
              ? (de ? 'Startet…' : 'Turning on…')
              : (de ? 'Einschalten' : 'Turn on'),
        ),
      BandBannerKind.permissionDenied => (
          LucideIcons.bluetoothOff,
          de ? 'Bluetooth-Berechtigung fehlt' : 'Bluetooth permission missing',
          de
              ? 'Ohne Berechtigung kann sich dein Band nicht verbinden.'
              : 'Your band cannot connect without Bluetooth permission.',
          de ? 'Prüfen' : 'Check',
        ),
      BandBannerKind.disconnected => (
          LucideIcons.bluetoothSearching,
          de ? 'Band nicht verbunden' : 'Band not connected',
          de
              ? 'Neue Trainings und Werte erscheinen erst nach der Verbindung.'
              : 'New workouts and metrics appear once connected.',
          busy
              ? (de ? 'Verbindet…' : 'Connecting…')
              : (de ? 'Verbinden' : 'Connect'),
        ),
      BandBannerKind.firmwareLocked => (
          LucideIcons.lock,
          de
              ? 'Firmware 50.43 · Basis-Modus aktiv'
              : 'Firmware 50.43 · basic mode active',
          de
              ? 'Takt zeichnet Puls & Herzschläge live über den offenen Kanal auf (HRV, Schlaf, Belastung). Offline-Speicher ohne Handy bleibt gesperrt.'
              : 'Takt records live heart rate and beats over the open channel (HRV, sleep, strain). Offline strap history without your phone remains locked.',
          '',
        ),
      BandBannerKind.none => (LucideIcons.bluetooth, '', '', ''),
    };

    return Container(
      key: ValueKey('takt-band-banner-${kind.name}'),
      decoration: BoxDecoration(
        color: urgent ? p.wash(C.orange, strength: 0.7) : p.card,
        borderRadius: R.rMd,
        border: Border.all(
          color: urgent ? Pult.orange.withValues(alpha: 0.5) : p.line,
        ),
      ),
      child: Pressable(
        onTap: onAction ?? onOpenDevices,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: urgent
                      ? Pult.orange.withValues(alpha: 0.16)
                      : p.card2,
                  borderRadius: R.rSm,
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (onAction == null || actionLabel.isEmpty)
                      StripeDodge(
                        line: true,
                        child: Text(
                          title,
                          style: F.body.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    else
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: S.x2,
                        runSpacing: S.x1,
                        children: [
                          Text(
                            title,
                            style: F.body.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Container(
                            key: const ValueKey('takt-band-banner-action'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: urgent ? p.fill(Pult.orange) : p.bg,
                              borderRadius: R.rPill,
                              border: urgent
                                  ? null
                                  : Border.all(color: p.line),
                            ),
                            child: Text(
                              actionLabel,
                              style: F.over.copyWith(
                                color: urgent ? p.inkOnFill : p.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 4),
                    StripeDodge(
                      line: true,
                      child: Text(
                        subtitle,
                        style: F.cap.copyWith(color: p.ink2, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
