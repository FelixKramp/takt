// Feature 25, A6 – Knopf „Skitag aus Datei übernehmen" samt Meldungen.
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart' show BigButton, StatusCard, confirmRemove;
import '../../../ui2/screens/log_workout.dart' show bumpInsights;
import '../../../ui2/theme.dart';
import '../season/open_day.dart';
import '../season/season_text.dart';
import 'gpx_import.dart';
import 'gpx_read.dart';

/// Woher die Datei kommt und wohin sie geht, in Tests ersetzt.
class GpxImportBackend {
  const GpxImportBackend();

  /// Alle Dateien: Android kennt den Typ GPX nicht und blendet sie sonst aus.
  Future<String?> pick() async =>
      (await FilePicker.platform.pickFiles())?.files.firstOrNull?.path;

  Future<GpxOutcome> import(String path, {bool keepBoth = false}) =>
      importGpx(path, keepBoth: keepBoth);

  /// Android legt zum Lesen eine Kopie an. Die räumt Takt gleich wieder weg.
  Future<void> cleanUp() async {
    try {
      await FilePicker.platform.clearTemporaryFiles();
    } catch (_) {
      // Dann räumt Android den Zwischenspeicher irgendwann selbst.
    }
  }

  Future<void> open(BuildContext c, String sessionId) =>
      openSkiDay(c, sessionId);
}

class SkiImportButton extends StatefulWidget {
  const SkiImportButton(
      {super.key, this.onDone, this.backend = const GpxImportBackend()});

  /// Ein neuer Skitag ist da.
  final VoidCallback? onDone;
  final GpxImportBackend backend;

  @override
  State<SkiImportButton> createState() => _SkiImportButtonState();
}

class _SkiImportButtonState extends State<SkiImportButton> {
  bool _busy = false, _showedSnack = false;
  GpxProblem? _problem;
  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    if (_showedSnack) _messenger?.hideCurrentSnackBar();
    super.dispose();
  }

  Future<void> _run() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final t = SkiDayText.of(context);
    final messenger = _messenger ?? ScaffoldMessenger.maybeOf(context);
    void say(String text, String id) {
      _showedSnack = true;
      messenger
        ?..clearSnackBars()
        ..showSnackBar(SnackBar(
          persist: false,
          duration: const Duration(seconds: 4),
          content: Text(text),
          action: SnackBarAction(
            label: t.view,
            onPressed: () {
              if (mounted) unawaited(widget.backend.open(context, id));
            },
          ),
        ));
    }
    try {
      final path = await widget.backend.pick();
      if (path == null) return;
      var out = await widget.backend.import(path);
      if (out is GpxOverlap && mounted) {
        final both = await confirmRemove(
          context,
          title: t.overlapTitle,
          body: t.overlapWhy(t.t.time(out.startMs), t.t.time(out.endMs)),
          remove: t.keepBoth,
          keep: t.cancel,
        );
        if (!both) return;
        out = await widget.backend.import(path, keepBoth: true);
      }
      switch (out) {
        case GpxImported(:final sessionId, :final day):
          if (mounted) bumpInsights(context);
          say(t.imported(t.day(day.startMs, year: true), day.runs, day.lifts),
              sessionId);
          widget.onDone?.call();
        case GpxKnown(:final sessionId, :final startMs):
          say(t.known(t.day(startMs, year: true)), sessionId);
        case GpxFailed(:final problem):
          if (mounted) setState(() => _problem = problem);
        case GpxOverlap():
          break;
      }
    } catch (_) {
      if (mounted) setState(() => _problem = GpxProblem.broken);
    } finally {
      unawaited(widget.backend.cleanUp());
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BigButton(
          _busy ? t.importing : t.import,
          key: const ValueKey('ski-import'),
          icon: LucideIcons.fileDown,
          soft: true,
          busy: _busy,
          onTap: _busy ? null : _run,
        ),
        const SizedBox(height: S.x2),
        if (_problem case final x?)
          StatusCard(t.nothingChanged, t.problem(x),
              key: const ValueKey('ski-import-problem'),
              icon: LucideIcons.fileX)
        else
          Text(t.importWhy, style: F.over.copyWith(color: p.ink3, height: 1.4)),
      ],
    );
  }
}
