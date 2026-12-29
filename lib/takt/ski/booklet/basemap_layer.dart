// Feature 23 – Zeichnet das Kartenbild unter die Linien (B3).
//
// Liest nur Dateien, die schon auf dem Handy liegen. Fehlt eine feine Kachel,
// steht dort der passende Ausschnitt der nächstgröberen. Im dunklen Design
// werden dieselben Kacheln beim Zeichnen umgefärbt.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../ui2/theme.dart';
import 'basemap_store.dart';
import 'basemap_tiles.dart';

/// Stil „Nacht": Helligkeit umgekehrt, Farbton zurückgedreht, damit Wald grün
/// und Wasser blau bleibt, dann etwas matter. Entspricht in CSS
/// `invert(1) hue-rotate(180deg) saturate(.55) brightness(.86) contrast(.86)`.
const _night = ColorFilter.matrix(<double>[
  .1626, -.8197, -.0825, 0, 206.4, //
  -.2442, -.4129, -.0825, 0, 206.4, //
  -.2442, -.8197, .3242, 0, 206.4, //
  0, 0, 0, 1, 0,
]);

/// So breit soll eine Kachel ungefähr stehen, dann sind Namen gut lesbar.
const double _kTileWidth = 220;

/// Entpackte Kacheln, die zuletzt gebrauchten bleiben im Speicher.
class BasemapImages extends ChangeNotifier {
  /// In Tests ersetzt.
  static BasemapImages instance = BasemapImages();

  static const _keep = 40, _parallel = 3;

  final _images = <String, ui.Image>{};
  final _wanted = <String>{}, _busy = <String>{}, _broken = <String>{};
  int _room = _keep;

  ui.Image? of(String path) {
    final img = _images.remove(path);
    if (img != null) _images[path] = img;
    return img;
  }

  /// Fordert [paths] an. [room]: So viele braucht eine Ansicht auf einmal.
  void want(Iterable<String> paths, int room) {
    _room = math.max(_keep, room * 2);
    for (final p in paths) {
      if (!_broken.contains(p) && !_busy.contains(p)) _wanted.add(p);
    }
    _next();
  }

  void _next() {
    while (_busy.length < _parallel && _wanted.isNotEmpty) {
      // Das zuletzt Gewünschte ist das, was gerade zu sehen ist.
      final path = _wanted.last;
      _wanted.remove(path);
      if (_images.containsKey(path)) continue;
      _busy.add(path);
      unawaited(_decode(path));
    }
  }

  Future<void> _decode(String path) async {
    try {
      final codec = await ui.instantiateImageCodecFromBuffer(
          await ui.ImmutableBuffer.fromFilePath(path));
      _images[path] = (await codec.getNextFrame()).image;
      codec.dispose();
      while (_images.length > _room) {
        _images.remove(_images.keys.first)!.dispose();
      }
    } catch (_) {
      // Gerade entfernt ist nicht kaputt: Die Kachel kann wiederkommen.
      if (File(path).existsSync()) _broken.add(path);
    }
    _busy.remove(path);
    notifyListeners();
    _next();
  }
}

class BasemapLayer extends StatelessWidget {
  const BasemapLayer({super.key, required this.frame, this.zoom});

  final MercatorFrame frame;

  /// Verschiebung und Vergrößerung der Ansicht darüber.
  final TransformationController? zoom;

  @override
  Widget build(BuildContext c) => CustomPaint(
        size: frame.size,
        painter: _BasemapPainter(
            frame, zoom, BasemapStore.instance, P.of(c).dark),
      );
}

class _BasemapPainter extends CustomPainter {
  _BasemapPainter(this.frame, this.zoom, this.store, this.dark)
      : super(
            repaint:
                Listenable.merge([zoom, store, BasemapImages.instance]));

  final MercatorFrame frame;
  final TransformationController? zoom;
  final BasemapStore store;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final images = BasemapImages.instance, all = Offset.zero & size;
    final m = zoom?.value, s = m?.getMaxScaleOnAxis() ?? 1;
    final view = m == null
        ? all
        : MatrixUtils.transformRect(Matrix4.inverted(m), all).intersect(all);
    if (view.isEmpty) return;
    canvas.clipRect(all);
    final z = (math.log(frame.scale * s / _kTileWidth) / math.ln2)
        .round()
        .clamp(kBasemapMinZoom, kBasemapMaxZoom);
    final paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.medium
      ..colorFilter = dark ? _night : null;
    final missing = <String>[];
    var count = 0;
    for (final t in frame.tilesFor(view, z)) {
      count++;
      var asked = false;
      for (var a = t;; a = (z: a.z - 1, x: a.x >> 1, y: a.y >> 1)) {
        final path = store.pathOf(a);
        final img = path == null ? null : images.of(path);
        if (img != null) {
          final d = t.z - a.z, cell = img.width / (1 << d);
          canvas.drawImageRect(
            img,
            Rect.fromLTWH((t.x - (a.x << d)) * cell, (t.y - (a.y << d)) * cell,
                cell, cell),
            // Hauchdünn überlappend, sonst blitzen Nähte durch.
            frame.rectOf(t).inflate(.3 / s),
            paint,
          );
          break;
        }
        if (path != null && !asked) {
          asked = true;
          missing.add(path);
        }
        if (a.z == kBasemapMinZoom) break;
      }
    }
    if (missing.isNotEmpty) images.want(missing, count);
  }

  @override
  bool shouldRepaint(_BasemapPainter o) =>
      o.frame != frame || o.dark != dark || o.store != store;
}

/// Pflichtnennung der Quelle, liegt auf jeder Karte.
class BasemapCredit extends StatelessWidget {
  const BasemapCredit({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      margin: const EdgeInsets.all(S.x1),
      padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: 1),
      decoration: BoxDecoration(
          color: p.card.withValues(alpha: .82), borderRadius: R.rSm),
      child: Text('Datenquelle: basemap.at',
          textScaler: TextScaler.noScaling,
          style: F.over.copyWith(color: p.ink2)),
    );
  }
}

/// Baut neu, sobald sich am Kartenbild etwas ändert, und schaut beim ersten
/// Mal nach, was schon geladen ist.
class BasemapBuilder extends StatefulWidget {
  const BasemapBuilder({super.key, required this.builder});
  final Widget Function(BuildContext c, BasemapStore store) builder;

  @override
  State<BasemapBuilder> createState() => _BasemapBuilderState();
}

class _BasemapBuilderState extends State<BasemapBuilder> {
  @override
  void initState() {
    super.initState();
    unawaited(BasemapStore.instance.ready());
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
        listenable: BasemapStore.instance,
        builder: (c, _) => widget.builder(c, BasemapStore.instance),
      );
}
