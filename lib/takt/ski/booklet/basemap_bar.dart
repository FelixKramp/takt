// Feature 23 – „Karte laden" unter der Pistenkarte (B1, B2): Größe vorher,
// Fortschritt, anhalten, weiter laden. Ist alles da, verschwindet die Leiste.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart' show BigButton, Pressable;
import '../../../ui2/theme.dart';
import '../../pult_tokens.dart';
import 'basemap_layer.dart' show BasemapBuilder;
import 'basemap_store.dart';
import 'booklet_models.dart';
import 'booklet_text.dart';
import 'booklet_widgets.dart' show line;

class BasemapBar extends StatelessWidget {
  const BasemapBar(this.resort, {super.key});
  final SkiResort resort;

  @override
  Widget build(BuildContext c) => BasemapBuilder(builder: (c, store) {
        final s = store.statusOf(resort);
        if (s == null || s.complete) return const SizedBox.shrink();
        final p = P.of(c), t = BookletText.of(c);
        return Container(
          padding: const EdgeInsets.all(S.x4),
          decoration:
              BoxDecoration(border: Border(top: BorderSide(color: p.line))),
          child: s.running ? _progress(p, t, s, store) : _offer(p, t, s, store),
        );
      });

  Widget _offer(P p, BookletText t, BasemapStatus s, BasemapStore store) {
    final error = s.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Text(t.basemapError(error),
              key: const ValueKey('basemap-error'),
              style: F.cap.copyWith(color: p.on(C.red), height: 1.5))
        else if (s.done == 0)
          Text(t.basemapWhy, style: F.cap.copyWith(color: p.ink2, height: 1.5))
        else
          line(t.basemapCount(s.done, s.total), F.cap.copyWith(color: p.ink2)),
        const SizedBox(height: S.x3),
        BigButton(
          s.done == 0
              ? t.basemapLoad(s.missingBytes)
              : t.basemapMore(s.missingBytes),
          key: const ValueKey('basemap-load'),
          icon: LucideIcons.mountain,
          onTap: () => unawaited(store.download(resort)),
        ),
      ],
    );
  }

  Widget _progress(P p, BookletText t, BasemapStatus s, BasemapStore store) =>
      Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.basemapRunning, style: F.body.copyWith(color: p.ink)),
              line(
                  '${t.basemapCount(s.done, s.total)} · ${t.megabytes(s.bytes)}',
                  F.over.copyWith(color: p.ink3)),
              const SizedBox(height: S.x2),
              ClipRRect(
                borderRadius: R.rPill,
                child: LinearProgressIndicator(
                  value: s.total == 0 ? 0 : s.done / s.total,
                  minHeight: 6,
                  color: Pult.orangeFor(p.dark),
                  backgroundColor: p.track,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: S.x2),
        Pressable(
          key: const ValueKey('basemap-stop'),
          semanticLabel: t.basemapStop,
          onTap: () => store.stop(resort.id),
          child: Icon(LucideIcons.pause, size: 20, color: p.ink2),
        ),
      ]);
}
