// Feature 25, B1 – Schalter für die Erinnerung im Skigebiet, im Sammelheft.
// Vor dem Einschalten steht, warum Takt den Standort „immer" braucht.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart' show BigButton, Pressable, Surface;
import '../../../ui2/theme.dart';
import '../../pult_tokens.dart';
import '../booklet/booklet_widgets.dart';
import 'ski_remind.dart';

/// Was die Zeile braucht, in Tests austauschbar.
class RemindBackend {
  const RemindBackend();
  bool get supported => SkiRemind.supported;
  bool get on => SkiRemind.on;
  Future<RemindIssue?> turnOn() => SkiRemind.turnOn();
  Future<void> turnOff() => SkiRemind.turnOff();
  Future<RemindIssue?> check() => SkiRemind.sync();
  Future<void> fix(RemindIssue i) => SkiRemind.fix(i);
}

class SkiRemindRow extends StatefulWidget {
  const SkiRemindRow({super.key, this.backend = const RemindBackend()});
  final RemindBackend backend;

  @override
  State<SkiRemindRow> createState() => _SkiRemindRowState();
}

class _SkiRemindRowState extends State<SkiRemindRow>
    with WidgetsBindingObserver {
  late bool _on = widget.backend.on;
  RemindIssue? _issue;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Zurück aus den Einstellungen: Was behoben ist, läuft ab sofort.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    if (!_on || _busy) return;
    final i = await widget.backend.check();
    if (mounted && !_busy) setState(() => _issue = i);
  }

  Future<void> _toggle() async {
    if (_busy) return;
    if (!_on && await showBookletSheet<bool>(context, const _Why()) != true) {
      return;
    }
    if (!mounted) return;
    final on = !_on;
    setState(() {
      _busy = true;
      _on = on;
      _issue = null;
    });
    RemindIssue? i;
    if (on) {
      i = await widget.backend.turnOn();
    } else {
      await widget.backend.turnOff();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _issue = i;
    });
  }

  Future<void> _fix(RemindIssue i) async {
    await widget.backend.fix(i);
    await _check();
  }

  @override
  Widget build(BuildContext c) {
    if (!widget.backend.supported) return const SizedBox.shrink();
    final p = P.of(c), t = _Text.of(c), issue = _issue;
    return Surface(
      pad: const EdgeInsets.symmetric(horizontal: S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          toggled: _on,
          child: Pressable(
            key: const ValueKey('ski-remind'),
            onTap: () => unawaited(_toggle()),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x3),
              child: Row(children: [
                Icon(LucideIcons.bellRing,
                    size: 20, color: Pult.orangeFor(p.dark)),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.title, style: F.body.copyWith(color: p.ink)),
                      Text(t.sub, style: F.over.copyWith(color: p.ink3)),
                    ],
                  ),
                ),
                const SizedBox(width: S.x3),
                _Switch(_on),
              ]),
            ),
          ),
        ),
        if (issue != null) ...[
          Divider(color: p.line, height: 1),
          Padding(
            key: ValueKey('ski-remind-issue-${issue.name}'),
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(LucideIcons.triangleAlert,
                  size: 17, color: Pult.orangeFor(p.dark)),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.issue(issue),
                        style: F.over.copyWith(color: p.ink2)),
                    Pressable(
                      key: const ValueKey('ski-remind-fix'),
                      onTap: () => unawaited(_fix(issue)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: S.x2),
                        child: Text(t.fix(issue),
                            style: F.body
                                .copyWith(color: Pult.orangeFor(p.dark))),
                      ),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ],
      ]),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch(this.on);
  final bool on;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return AnimatedContainer(
      duration: motion(c, Motion.base),
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: on ? Pult.orangeFor(p.dark) : p.track, borderRadius: R.rPill),
      child: AnimatedAlign(
        duration: motion(c, Motion.base),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 20,
          height: 20,
          decoration:
              BoxDecoration(color: p.inkOnFill, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// Erklärung vor der Frage nach dem Standort.
class _Why extends StatelessWidget {
  const _Why();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = _Text.of(c);
    final body = F.body.copyWith(color: p.ink2, height: 1.5);
    return BookletSheetFrame(children: [
      Text(t.title, style: F.t2.copyWith(color: p.ink)),
      const SizedBox(height: S.x3),
      Text(t.why, style: body),
      const SizedBox(height: S.x3),
      Text(t.always, style: body),
      const SizedBox(height: S.x3),
      Text(t.privacy, style: body),
      const SizedBox(height: S.x5),
      BigButton(t.go,
          key: const ValueKey('ski-remind-go'),
          onTap: () => Navigator.of(c).pop(true)),
      const SizedBox(height: S.x2),
      BigButton(t.no,
          key: const ValueKey('ski-remind-no'),
          soft: true,
          onTap: () => Navigator.of(c).pop(false)),
    ]);
  }
}

class _Text {
  const _Text(this.de);
  final bool de;
  static _Text of(BuildContext c) =>
      _Text(Localizations.localeOf(c).languageCode == 'de');

  String _(String german, String english) => de ? german : english;

  String get title => _('Im Skigebiet erinnern', 'Remind me at the ski area');
  String get sub => _('Einmal am Tag, mit Knopf zum Starten',
      'Once a day, with a button to start');
  String get why => _(
      'Bleibst du ein paar Minuten an einer Talstation deiner geladenen '
          'Gebiete, schickt Takt dir eine Nachricht. Höchstens einmal am Tag '
          'und nicht, wenn schon aufgezeichnet wird.',
      'If you stay a few minutes at the bottom of a lift in one of your loaded '
          'ski areas, Takt sends you a notification. Once a day at most, and '
          'never while you are already recording.');
  String get always => _(
      'Dafür muss der Standort auf „Immer zulassen“ stehen. Android fragt dich '
          'gleich danach. Zum Aufzeichnen braucht Takt das nicht.',
      'For this, location has to be set to “Allow all the time”. Android will '
          'ask you next. Recording does not need it.');
  String get privacy => _(
      'Android achtet selbst auf die Stationen. Takt speichert deinen Ort dafür '
          'nicht und schickt ihn nirgendwohin.',
      'Android watches the stations itself. Takt does not store your location '
          'for this and never sends it anywhere.');
  String get go => _('Weiter', 'Continue');
  String get no => _('Lieber nicht', 'Not now');

  String issue(RemindIssue i) => switch (i) {
        RemindIssue.locationOff => _(
            'Der Standort am Handy ist aus. So kommt keine Erinnerung.',
            'Location is off on this phone, so no reminder can come.'),
        RemindIssue.permission => _(
            'Der Standort steht nicht auf „Immer zulassen“ und „Genau“. So '
                'kommt keine Erinnerung.',
            'Location is not set to “Allow all the time” and “Precise”, so no '
                'reminder can come.'),
        RemindIssue.notifications => _('Takt darf keine Nachrichten schicken.',
            'Takt is not allowed to send notifications.'),
        RemindIssue.refused => _(
            'Android hat die Erinnerung nicht angenommen.',
            'Android did not accept the reminder.'),
      };

  String fix(RemindIssue i) => i == RemindIssue.refused
      ? _('Nochmal', 'Try again')
      : _('Ändern', 'Change');
}
