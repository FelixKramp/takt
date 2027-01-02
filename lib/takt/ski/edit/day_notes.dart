// Feature 25 – Unter der Zeitaufteilung: woher der Skitag kommt, ob er
// korrigiert ist, und der Weg zur Zeitleiste (A6, B2).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/db.dart';
import '../../../ui2/grammar.dart' show Pressable;
import '../../../ui2/theme.dart';
import '../../pult_tokens.dart';
import '../season/season_text.dart';
import '../ski_models.dart';
import 'ski_edits.dart';
import 'timeline_screen.dart';

/// Herkunft der Session und ob es Korrekturen gibt.
typedef SkiDayOrigin = ({String source, bool edited});

Future<SkiDayOrigin> loadSkiDayOrigin(String sessionId) async => (
      source: (await LocalDb.session(sessionId))?['source'] as String? ?? '',
      edited: (await SkiEditStore.load(sessionId)).isNotEmpty,
    );

class SkiDayNotes extends StatefulWidget {
  const SkiDayNotes({
    super.key,
    required this.sessionId,
    required this.ski,
    this.onEdited,
    this.load = loadSkiDayOrigin,
    this.open = openSkiTimeline,
  });

  final String sessionId;

  /// Andere Auswertung, also womöglich neue Korrekturen.
  final SkiAnalysis ski;
  final VoidCallback? onEdited;
  final Future<SkiDayOrigin> Function(String sessionId) load;
  final Future<bool> Function(BuildContext c, String sessionId) open;

  @override
  State<SkiDayNotes> createState() => _SkiDayNotesState();
}

class _SkiDayNotesState extends State<SkiDayNotes> {
  SkiDayOrigin _origin = (source: '', edited: false);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(SkiDayNotes old) {
    super.didUpdateWidget(old);
    if (old.sessionId != widget.sessionId || !identical(old.ski, widget.ski)) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      final o = await widget.load(widget.sessionId);
      if (mounted) setState(() => _origin = o);
    } catch (_) {
      // Ohne Herkunft fehlt nur der Hinweis.
    }
  }

  Future<void> _edit() async {
    if (widget.open == openSkiTimeline) {
      await openSkiTimeline(context, widget.sessionId,
          onChanged: widget.onEdited);
    } else if (await widget.open(context, widget.sessionId)) {
      widget.onEdited?.call();
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c), from = _origin.source;
    final imported = from.startsWith(kGpxSource);
    return Padding(
      padding: const EdgeInsets.only(top: S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (imported)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x3),
              child: Row(children: [
                Icon(LucideIcons.fileDown, size: 16, color: p.ink3),
                const SizedBox(width: S.x2),
                Expanded(
                  child: Text(t.source(from.substring(kGpxSource.length)),
                      key: const ValueKey('ski-day-source'),
                      style: F.cap.copyWith(color: p.ink2)),
                ),
              ]),
            ),
          Pressable(
            key: const ValueKey('ski-day-edit'),
            onTap: () => unawaited(_edit()),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: S.x3, vertical: S.x3),
              child: Row(children: [
                Icon(LucideIcons.listTree, size: 18, color: p.ink2),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.editTimeline,
                          style: F.body.copyWith(color: p.ink)),
                      Text(_origin.edited ? t.edited : t.editWhy,
                          style: F.over.copyWith(
                              color: _origin.edited
                                  ? Pult.orangeFor(p.dark)
                                  : p.ink3)),
                    ],
                  ),
                ),
                Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
