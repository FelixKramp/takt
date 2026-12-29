// Feature 22 – Skigebiet suchen und laden (A1). Ins Netz geht es erst nach
// einem Tipp auf „Suchen", „In der Nähe" oder „Laden".

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../gps/gps_source.dart';
import '../../../ui2/grammar.dart' show BigButton, Pressable, StatusCard;
import '../../../ui2/theme.dart';
import '../../pult_tokens.dart';
import 'basemap_store.dart';
import 'booklet_models.dart';
import 'booklet_store.dart';
import 'booklet_text.dart';
import 'booklet_widgets.dart';
import 'osm_resort_client.dart';

/// Was das Blatt von außen braucht. In Tests ersetzt.
class ResortSearchBackend {
  const ResortSearchBackend();

  OsmResortClient client() => OsmResortClient();
  Future<GeoPt?> lastSkiPlace() => BookletStore.lastSkiPlace();
  Future<Set<String>> loadedIds() async =>
      {for (final r in await BookletStore.resortList()) r.id};
  Future<void> install(SkiResort r) => BookletStore.install(r);

  /// Grobe Position, `null` ohne Freigabe.
  Future<GeoPt?> here() async {
    if (await GpsSource.ensurePermission() != GpsPermissionStatus.granted) {
      return null;
    }
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return (lat: p.latitude, lng: p.longitude);
    } catch (_) {
      return null;
    }
  }
}

/// Öffnet die Suche und liefert die Kennung des geladenen Gebiets, auch wenn
/// das Blatt danach einfach weggewischt wird.
Future<String?> openResortSearch(BuildContext c,
    {ResortSearchBackend backend = const ResortSearchBackend()}) async {
  String? loaded;
  await showBookletSheet<void>(
      c,
      TaktResortSearchSheet(
          backend: backend, onLoaded: (id) => loaded = id));
  return loaded;
}

enum _Busy { search, load, match }

class TaktResortSearchSheet extends StatefulWidget {
  const TaktResortSearchSheet(
      {super.key,
      this.backend = const ResortSearchBackend(),
      this.onLoaded});
  final ResortSearchBackend backend;
  final ValueChanged<String>? onLoaded;

  @override
  State<TaktResortSearchSheet> createState() => _TaktResortSearchSheetState();
}

class _TaktResortSearchSheetState extends State<TaktResortSearchSheet> {
  late final _client = widget.backend.client();
  final _name = TextEditingController();

  GeoPt? _last;
  Set<String> _loaded = const {};
  List<ResortHit>? _hits;
  _Busy? _busy;
  String? _loadingId;
  ResortLoadError? _error;
  bool _noLocation = false, _failed = false;
  Future<void> Function()? _retry;

  /// Fertig geladen, es fehlt nur noch die Frage nach dem Kartenbild.
  SkiResort? _offerMap;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    try {
      final last = await widget.backend.lastSkiPlace();
      final loaded = await widget.backend.loadedIds();
      if (mounted) {
        setState(() {
          _last = last;
          _loaded = loaded;
        });
      }
    } catch (_) {
      // Ohne letzten Skitag bleiben Name und Standort.
    }
  }

  @override
  void dispose() {
    _client.close();
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(_Busy what, Future<void> Function() job) async {
    if (_busy != null) return;
    setState(() {
      _busy = what;
      _error = null;
      _noLocation = _failed = false;
      _retry = () => _run(what, job);
    });
    try {
      await job();
    } on ResortLoadException catch (e) {
      if (mounted) setState(() => _error = e.error);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _loadingId = null;
        });
      }
    }
  }

  void _searchName() {
    final q = _name.text.trim();
    if (q.length < 3) return;
    FocusScope.of(context).unfocus();
    unawaited(_run(_Busy.search, () async {
      setState(() => _hits = null);
      final hits = await _client.searchByName(q);
      if (mounted) setState(() => _hits = hits);
    }));
  }

  void _searchNear(Future<GeoPt?> Function() where) {
    FocusScope.of(context).unfocus();
    unawaited(_run(_Busy.search, () async {
      setState(() => _hits = null);
      final p = await where();
      if (!mounted) return;
      if (p == null) {
        setState(() => _noLocation = true);
        return;
      }
      final hits = await _client.near(p);
      if (mounted) setState(() => _hits = hits);
    }));
  }

  void _load(ResortHit h) => unawaited(_run(_Busy.load, () async {
        setState(() => _loadingId = h.id);
        final r = await _client.download(h);
        if (!mounted) return;
        setState(() => _busy = _Busy.match);
        await widget.backend.install(r);
        widget.onLoaded?.call(r.id);
        await BasemapStore.instance.ready();
        if (!mounted) return;
        final map = BasemapStore.instance.statusOf(r);
        if (map == null || map.complete || map.running) {
          Navigator.of(context).pop();
        } else {
          setState(() => _offerMap = r);
        }
      }));

  List<Widget> _mapStep(P p, BookletText t, SkiResort r) => [
        line(t.basemapReady(r.name), F.t2.copyWith(color: p.ink)),
        const SizedBox(height: S.x2),
        Text(t.basemapWhy, style: F.cap.copyWith(color: p.ink2, height: 1.5)),
        const SizedBox(height: S.x5),
        BigButton(
          t.basemapLoad(BasemapStore.instance.statusOf(r)?.missingBytes ?? 0),
          key: const ValueKey('basemap-load'),
          icon: LucideIcons.mountain,
          onTap: () {
            unawaited(BasemapStore.instance.download(r));
            Navigator.of(context).pop();
          },
        ),
        const SizedBox(height: S.x3),
        BigButton(
          t.basemapSkip,
          key: const ValueKey('basemap-skip'),
          soft: true,
          onTap: () => Navigator.of(context).pop(),
        ),
      ];

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c);
    final idle = _busy == null;
    if (_offerMap case final r?) {
      return BookletSheetFrame(children: _mapStep(p, t, r));
    }
    return BookletSheetFrame(children: [
      Text(t.findTitle, style: F.t2.copyWith(color: p.ink)),
      const SizedBox(height: S.x2),
      Text(t.findWhy, style: F.cap.copyWith(color: p.ink2, height: 1.5)),
      const SizedBox(height: S.x4),
      BookletField(
        key: const ValueKey('booklet-search-name'),
        controller: _name,
        hint: t.nameHint,
        action: TextInputAction.search,
        onSubmitted: (_) => _searchName(),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: S.x3),
      BigButton(
        t.search,
        key: const ValueKey('booklet-search-go'),
        icon: LucideIcons.search,
        soft: _name.text.trim().length < 3,
        onTap: idle && _name.text.trim().length >= 3 ? _searchName : null,
      ),
      const SizedBox(height: S.x4),
      Text(t.nearby, style: F.cap.copyWith(color: p.ink2)),
      const SizedBox(height: S.x2),
      Wrap(spacing: S.x2, runSpacing: S.x2, children: [
        if (_last != null)
          _chip(p, 'booklet-near-last', LucideIcons.mountainSnow, t.lastDay,
              idle ? () => _searchNear(() async => _last) : null),
        _chip(p, 'booklet-near-here', LucideIcons.locateFixed, t.here,
            idle ? () => _searchNear(widget.backend.here) : null),
      ]),
      const SizedBox(height: S.x4),
      if (_busy != null)
        _progress(p, switch (_busy!) {
          _Busy.search => t.searching,
          _Busy.load => t.loading,
          _Busy.match => t.matching,
        })
      else if (_error != null)
        StatusCard(t.errorTitle(_error!), t.errorWhy(_error!),
            key: const ValueKey('booklet-error'),
            icon: LucideIcons.wifiOff,
            fix: t.again,
            onFix: _retry)
      else if (_failed)
        StatusCard(t.failed, t.failedWhy, fix: t.again, onFix: _retry)
      else if (_noLocation)
        StatusCard(t.noLocation, t.noLocationWhy,
            icon: LucideIcons.mapPinOff)
      else if (_hits != null && _hits!.isEmpty)
        StatusCard(t.noHits, t.noHitsWhy, icon: LucideIcons.searchX),
      if (_hits != null)
        for (final h in _hits!) _hit(p, t, h),
      const SizedBox(height: S.x4),
      Text(t.credit, style: F.over.copyWith(color: p.ink3)),
    ]);
  }

  Widget _progress(P p, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x2),
        child: Row(children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: Pult.orangeFor(p.dark)),
          ),
          const SizedBox(width: S.x3),
          Expanded(child: Text(text, style: F.body.copyWith(color: p.ink))),
        ]),
      );

  Widget _hit(P p, BookletText t, ResortHit h) {
    final has = _loaded.contains(h.id);
    return Container(
      decoration:
          BoxDecoration(border: Border(top: BorderSide(color: p.line))),
      child: Row(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(
                    h.name,
                    F.body.copyWith(
                        color: p.ink, fontWeight: FontWeight.w600)),
                if (h.distanceM != null)
                  line(t.distance(h.distanceM!),
                      F.over.copyWith(color: p.ink3)),
              ],
            ),
          ),
        ),
        const SizedBox(width: S.x2),
        TextButton(
          key: ValueKey('booklet-load-${h.id}'),
          onPressed: _busy == null ? () => _load(h) : null,
          child: Text(_loadingId == h.id
              ? '…'
              : (has ? t.update : t.load)),
        ),
      ]),
    );
  }

  Widget _chip(P p, String key, IconData icon, String text,
          VoidCallback? onTap) =>
      Pressable(
        key: ValueKey(key),
        onTap: onTap,
        child: Container(
          padding:
              const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
          decoration: BoxDecoration(
            color: p.card2,
            borderRadius: R.rSm,
            border: Border.all(color: p.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: p.ink2),
            const SizedBox(width: S.x2),
            Flexible(
                child: Text(text, style: F.cap.copyWith(color: p.ink))),
          ]),
        ),
      );
}

/// Eingabefeld im Pult-Stil.
class BookletField extends StatelessWidget {
  const BookletField({
    super.key,
    required this.controller,
    required this.hint,
    this.action,
    this.onSubmitted,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final TextInputAction? action;
  final ValueChanged<String>? onSubmitted, onChanged;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return TextField(
      controller: controller,
      textInputAction: action,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      autocorrect: false,
      style: F.body.copyWith(color: p.ink),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: F.body.copyWith(color: p.ink3),
        prefixIcon: Icon(LucideIcons.search, size: 18, color: p.ink3),
        filled: true,
        fillColor: p.card2,
        border: const OutlineInputBorder(
            borderRadius: R.rSm, borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(
            horizontal: S.x3, vertical: S.x3),
      ),
    );
  }
}
