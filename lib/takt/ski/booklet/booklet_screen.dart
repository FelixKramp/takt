// Feature 22 – Pisten-Sammelheft: Gebiet, Saison, Übersicht mit Karte,
// Pisten- und Lifte-Liste (A1, A4–A6, A9).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart'
    show BigButton, NavBar, Pressable, StatusCard, SubTabs, Surface, confirmRemove;
import '../../../ui2/theme.dart';
import '../../look.dart';
import '../../pult_tokens.dart';
import '../remind/remind_row.dart';
import '../season/season_screen.dart' show SkiSeasonRow;
import 'basemap_bar.dart';
import 'basemap_layer.dart' show BasemapBuilder;
import 'basemap_store.dart';
import 'booklet_map.dart';
import 'booklet_models.dart';
import 'booklet_search.dart';
import 'booklet_store.dart';
import 'booklet_text.dart';
import 'booklet_widgets.dart';
import 'osm_resort_client.dart';

/// Öffnet das Sammelheft, auf Wunsch gleich bei einem Gebiet.
Future<void> openBooklet(BuildContext c, {String? resortId}) =>
    Navigator.of(c).push(MaterialPageRoute<void>(
        builder: (_) => TaktSkiBookletScreen(resortId: resortId)));

class TaktSkiBookletScreen extends StatefulWidget {
  const TaktSkiBookletScreen({
    super.key,
    this.resortId,
    this.backend = const ResortSearchBackend(),
  });

  final String? resortId;
  final ResortSearchBackend backend;

  @override
  State<TaktSkiBookletScreen> createState() => _TaktSkiBookletScreenState();
}

class _TaktSkiBookletScreenState extends State<TaktSkiBookletScreen> {
  List<({String id, String name})>? _list;
  late String? _id = widget.resortId;
  ValueNotifier<BookletData>? _data;
  bool _failed = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    BookletStore.revision.addListener(_reload);
    unawaited(_load());
  }

  @override
  void dispose() {
    BookletStore.revision.removeListener(_reload);
    _data?.dispose();
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final run = ++_run;
    try {
      final list = await BookletStore.resortList();
      final id = list.any((r) => r.id == _id) ? _id : list.firstOrNull?.id;
      final data =
          id == null ? null : await BookletStore.data(id, old: _data?.value);
      if (!mounted || run != _run) return;
      setState(() {
        _failed = false;
        _list = list;
        _id = data?.resort.id;
        if (data == null) {
          _data = null;
        } else if (_data == null) {
          _data = ValueNotifier(data);
        } else {
          _data!.value = data;
        }
      });
    } catch (_) {
      if (mounted && run == _run) setState(() => _failed = true);
    }
  }

  Future<void> _add() async {
    final id = await openResortSearch(context, backend: widget.backend);
    if (id == null || !mounted) return;
    _id = id;
    await _load();
  }

  Future<void> _pick() async {
    final list = _list ?? const [];
    final id = await showBookletSheet<String>(
        context, _ResortPicker(list: list, current: _id));
    if (!mounted || id == null) return;
    if (id.isEmpty) return _add();
    _id = id;
    await _load();
  }

  Future<void> _update(SkiResort r) async {
    final client = widget.backend.client();
    try {
      await widget.backend.install(await client.download(r.hit));
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c), data = _data;
    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: Builder(builder: (_) => NavBar(t.booklet)),
              ),
              Expanded(
                child: _failed
                    ? _Padded(StatusCard(t.failed, t.failedWhy,
                        fix: t.again, onFix: _reload))
                    : _list == null
                        ? const SizedBox()
                        : data == null
                            ? _empty(p, t)
                            : BookletView(
                                key: ValueKey(data.value.resort.id),
                                data: data,
                                onPick: _pick,
                                onToggle: (i, s) => BookletStore.toggle(
                                    data.value.resort, i, s),
                                onRematch: () => BookletStore.matchAll(
                                    resortId: data.value.resort.id),
                                onUpdate: () => _update(data.value.resort),
                                onRemove: () =>
                                    BookletStore.remove(data.value.resort.id),
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(P p, BookletText t) => ListView(
        padding: const EdgeInsets.all(S.x4),
        children: [
          Icon(LucideIcons.mountainSnow,
              size: 40, color: Pult.orangeFor(p.dark)),
          const SizedBox(height: S.x4),
          Text(t.emptyTitle, style: F.t1.copyWith(color: p.ink)),
          const SizedBox(height: S.x3),
          Text(t.emptyWhy,
              style: F.body.copyWith(color: p.ink2, height: 1.5)),
          const SizedBox(height: S.x6),
          BigButton(t.findTitle,
              key: const ValueKey('booklet-add-first'),
              icon: LucideIcons.plus,
              onTap: _add),
          const SizedBox(height: S.x6),
          const SkiSeasonRow(),
        ],
      );
}

class _Padded extends StatelessWidget {
  const _Padded(this.child);
  final Widget child;
  @override
  Widget build(BuildContext c) => ListView(
      padding: const EdgeInsets.all(S.x4), children: [child]);
}

/// Gebiet wechseln. Leere Kennung heißt: ein weiteres laden.
class _ResortPicker extends StatelessWidget {
  const _ResortPicker({required this.list, required this.current});
  final List<({String id, String name})> list;
  final String? current;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c);
    return BookletSheetFrame(children: [
      for (final r in list)
        Pressable(
          key: ValueKey('booklet-pick-${r.id}'),
          onTap: () => Navigator.of(c).pop(r.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(children: [
              Expanded(
                child: line(
                    r.name,
                    F.head.copyWith(
                        color: r.id == current
                            ? p.on(Pult.orange)
                            : p.ink)),
              ),
              if (r.id == current)
                Icon(LucideIcons.check, size: 18, color: p.on(Pult.orange)),
            ]),
          ),
        ),
      const SizedBox(height: S.x3),
      BigButton(t.addResort,
          key: const ValueKey('booklet-add'),
          icon: LucideIcons.plus,
          soft: true,
          onTap: () => Navigator.of(c).pop('')),
    ]);
  }
}

enum _Tab { overview, pistes, lifts }

enum _Filter { all, open, ridden, blue, red, black }

/// Der Inhalt für ein Gebiet, ohne Datenbank und Netz.
class BookletView extends StatefulWidget {
  const BookletView({
    super.key,
    required this.data,
    required this.onToggle,
    required this.onRematch,
    required this.onUpdate,
    required this.onRemove,
    this.onPick,
    this.now,
  });

  final ValueNotifier<BookletData> data;
  final Future<void> Function(BookletItem item, SkiSeason? season) onToggle;
  final Future<void> Function() onRematch, onUpdate, onRemove;
  final VoidCallback? onPick;
  final DateTime? now;

  @override
  State<BookletView> createState() => _BookletViewState();
}

class _BookletViewState extends State<BookletView> {
  late final SkiSeason _current = SkiSeason.of(widget.now ?? DateTime.now());
  late SkiSeason? _season = _current;
  _Tab _tab = _Tab.overview;
  _Filter _pisteFilter = _Filter.all, _liftFilter = _Filter.all;
  final _query = TextEditingController();
  BookletItem? _selected;
  String? _busy;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _toggle(BookletItem i) => unawaited(_quiet(widget.onToggle(i, _season)));

  Future<void> _quiet(Future<void> f) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final t = _text;
    try {
      await f;
    } catch (_) {
      messenger?.showSnackBar(
          SnackBar(content: Text('${t.failed}. ${t.failedWhy}')));
    }
  }

  BookletText get _text => BookletText(
      Localizations.localeOf(context).languageCode == 'de', null);

  void _open(BookletItem i) => unawaited(showBookletSheet<void>(
        context,
        BookletDetailSheet(
          data: widget.data,
          item: i,
          season: _season,
          onToggle: () => _toggle(i),
        ),
      ));

  Future<void> _job(
      String key, Future<void> Function() job, String done) async {
    if (_busy != null) return;
    setState(() => _busy = key);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final t = _text;
    String said;
    try {
      await job();
      said = done;
    } on ResortLoadException catch (e) {
      said = '${t.errorTitle(e.error)}. ${t.errorWhy(e.error)}';
    } catch (_) {
      said = '${t.failed}. ${t.failedWhy}';
    }
    messenger?.showSnackBar(SnackBar(content: Text(said)));
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _remove() async {
    final t = _text;
    final ok = await confirmRemove(
      context,
      title: t.removeTitle,
      body: t.removeWhy,
      remove: t.removeYes,
      keep: t.removeNo,
    );
    if (ok) await _quiet(widget.onRemove());
  }

  Future<void> _removeMap(SkiResort r) async {
    final t = _text;
    final ok = await confirmRemove(
      context,
      title: '${t.basemapRemove}?',
      body: t.basemapRemoveWhy,
      remove: t.removeYes,
      keep: t.removeNo,
    );
    if (ok) await _quiet(BasemapStore.instance.remove(r.id));
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder(
        valueListenable: widget.data,
        builder: (c, d, _) {
          final p = P.of(c), t = BookletText.of(c), r = d.resort;
          final g = d.progress(_season);
          final seasons = <SkiSeason?>[
            _current,
            // Die gewählte Saison bleibt stehen, auch wenn gerade ihr
            // letzter Haken verschwunden ist.
            for (final s in ({...d.seasons, ?_season}.toList()
              ..sort((a, b) => b.compareTo(a))))
              if (s != _current) s,
            null,
          ];
          return CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              sliver: SliverList.list(children: [
                Pressable(
                  key: const ValueKey('booklet-resort'),
                  onTap: widget.onPick,
                  child: Row(children: [
                    Expanded(
                        child: line(r.name, F.t2.copyWith(color: p.ink))),
                    if (widget.onPick != null)
                      Icon(LucideIcons.chevronsUpDown,
                          size: 20, color: p.ink3),
                  ]),
                ),
                SubTabs(
                  [for (final s in seasons) s?.label ?? t.allTime],
                  seasons.indexOf(_season),
                  (i) => setState(() => _season = seasons[i]),
                  key: const ValueKey('booklet-seasons'),
                  color: Pult.orange,
                ),
                const SizedBox(height: S.x3),
                _Segments(
                  [t.overview, t.pistes, t.lifts],
                  _tab.index,
                  (i) => setState(() => _tab = _Tab.values[i]),
                ),
                const SizedBox(height: S.x4),
                ...switch (_tab) {
                  _Tab.overview => _overview(p, t, r, g),
                  _Tab.pistes => [
                      BookletField(
                        key: const ValueKey('booklet-query'),
                        controller: _query,
                        hint: t.searchPiste,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: S.x2),
                      SubTabs(
                        [
                          t.all,
                          t.open,
                          t.ridden,
                          for (final x in const [
                            PisteDifficulty.blue,
                            PisteDifficulty.red,
                            PisteDifficulty.black,
                          ])
                            t.difficulty(x),
                        ],
                        _pisteFilter.index,
                        (i) =>
                            setState(() => _pisteFilter = _Filter.values[i]),
                        key: const ValueKey('booklet-piste-filter'),
                        color: Pult.orange,
                      ),
                    ],
                  _Tab.lifts => [
                      SubTabs(
                        [t.all, t.open, t.ridden],
                        _liftFilter.index,
                        (i) => setState(() => _liftFilter = _Filter.values[i]),
                        key: const ValueKey('booklet-lift-filter'),
                        color: Pult.orange,
                      ),
                    ],
                },
              ]),
            ),
            if (_tab != _Tab.overview) _rows(p, t, g),
            const SliverToBoxAdapter(child: SizedBox(height: S.x10)),
          ]);
        },
      );

  // ── Listen ───────────────────────────────────────────────────────────────

  bool _passes(BookletItem i, _Filter f, ResortProgress g) => switch (f) {
        _Filter.all => true,
        _Filter.open => !g.of(i).done,
        _Filter.ridden => g.of(i).done,
        _Filter.blue =>
          i is ResortPiste && i.difficulty == PisteDifficulty.blue,
        _Filter.red => i is ResortPiste && i.difficulty == PisteDifficulty.red,
        _Filter.black =>
          i is ResortPiste && i.difficulty == PisteDifficulty.black,
      };

  Widget _rows(P p, BookletText t, ResortProgress g) {
    final pistes = _tab == _Tab.pistes;
    final q = pistes ? _query.text.trim().toLowerCase() : '';
    final all = <BookletItem>[
      ...(pistes ? g.resort.pistes : g.resort.lifts),
    ];
    final list = [
      for (final i in all)
        if (_passes(i, pistes ? _pisteFilter : _liftFilter, g) &&
            (q.isEmpty ||
                i.name.toLowerCase().contains(q) ||
                (i is ResortPiste && i.ref.toLowerCase().startsWith(q))))
          i,
    ];
    if (list.isEmpty) {
      return SliverPadding(
        padding: const EdgeInsets.all(S.x6),
        sliver: SliverToBoxAdapter(
          child: Text(
            all.isEmpty ? t.noLifts : (q.isEmpty ? t.none : t.nothingFound),
            key: const ValueKey('booklet-none'),
            textAlign: TextAlign.center,
            style: F.body.copyWith(color: p.ink3),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: S.x4),
      sliver: SliverList.builder(
        itemCount: list.length,
        itemBuilder: (_, n) => DecoratedBox(
          decoration: BoxDecoration(
            border: n == 0 ? null : Border(top: BorderSide(color: p.line)),
          ),
          child: BookletRow(
            item: list[n],
            progress: g.of(list[n]),
            year: _season == null,
            onOpen: () => _open(list[n]),
            onTick: () => _toggle(list[n]),
          ),
        ),
      ),
    );
  }

  // ── Übersicht ────────────────────────────────────────────────────────────

  List<Widget> _overview(
      P p, BookletText t, SkiResort r, ResortProgress g) {
    return [
      BookletProgressCard(g),
      const SizedBox(height: S.x4),
      // Feature 25 (B3): alle Skitage, egal in welchem Gebiet.
      const SkiSeasonRow(),
      const SizedBox(height: S.x4),
      // Feature 25 (B1): gilt für alle geladenen Gebiete.
      const SkiRemindRow(),
      const SizedBox(height: S.x4),
      Surface(
        pad: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: S.x4),
              child: Row(children: [
                Expanded(
                    child: Text(t.mapTitle,
                        style: F.over.copyWith(color: p.ink3))),
                Pressable(
                  key: const ValueKey('booklet-map-large'),
                  semanticLabel: t.enlarge,
                  onTap: _openMap,
                  child: Icon(LucideIcons.maximize2, size: 18, color: p.ink2),
                ),
              ]),
            ),
            AspectRatio(
              aspectRatio: 1 / BookletMapLayout.aspectOf(r),
              child: BookletMap(
                key: const ValueKey('booklet-map'),
                resort: r,
                progress: g,
                selected: _selected,
                semanticLabel: '${t.mapTitle}. ${t.count(g.pistes)}',
                onSelect: (i) => setState(() => _selected = i),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: _MapFoot(
                item: _selected,
                progress: g,
                year: _season == null,
                onOpen: _open,
                onTick: _toggle,
              ),
            ),
            BasemapBar(r),
          ],
        ),
      ),
      const SizedBox(height: S.x2),
      Text(t.credit, style: F.over.copyWith(color: p.ink3)),
      const SizedBox(height: S.x5),
      Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(children: [
          _action(p, 'rematch', LucideIcons.refreshCw, t.rematch, null,
              () => _job('rematch', widget.onRematch, t.rematched)),
          Divider(color: p.line, height: 1),
          _action(p, 'update', LucideIcons.download, t.updateMap,
              t.asOf(r.updatedMs),
              () => _job('update', widget.onUpdate, t.updated)),
          Divider(color: p.line, height: 1),
          BasemapBuilder(builder: (_, store) {
            final map = store.statusOf(r);
            if (map == null || map.done == 0 || map.running) {
              return const SizedBox.shrink();
            }
            return Column(children: [
              _action(p, 'basemap-remove', LucideIcons.mapPinOff,
                  t.basemapRemove, t.basemapSize(map.bytes),
                  () => unawaited(_removeMap(r))),
              Divider(color: p.line, height: 1),
            ]);
          }),
          _action(p, 'remove', LucideIcons.trash2, t.remove, null,
              () => unawaited(_remove())),
        ]),
      ),
    ];
  }

  Widget _action(P p, String key, IconData icon, String title, String? sub,
          VoidCallback onTap) =>
      Pressable(
        key: ValueKey('booklet-$key'),
        onTap: _busy == null ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x3),
          child: Row(children: [
            _busy == key
                ? SizedBox.square(
                    dimension: 17,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Pult.orangeFor(p.dark)))
                : Icon(icon, size: 17, color: p.ink2),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: F.body.copyWith(color: p.ink)),
                  if (sub != null) line(sub, F.over.copyWith(color: p.ink3)),
                ],
              ),
            ),
          ]),
        ),
      );

  void _openMap() => unawaited(Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BookletMapScreen(
            data: widget.data,
            season: _season,
            selected: _selected,
            onToggle: _toggle,
          ),
        ),
      ));
}

/// Unter der Karte: der angetippte Eintrag oder ein Hinweis.
class _MapFoot extends StatelessWidget {
  const _MapFoot({
    required this.item,
    required this.progress,
    required this.year,
    required this.onOpen,
    required this.onTick,
  });

  final BookletItem? item;
  final ResortProgress progress;
  final bool year;
  final ValueChanged<BookletItem> onOpen, onTick;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), i = item;
    if (i == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x4),
        child: Text(BookletText.of(c).mapHint,
            style: F.cap.copyWith(color: p.ink3)),
      );
    }
    return BookletRow(
      item: i,
      progress: progress.of(i),
      year: year,
      onOpen: () => onOpen(i),
      onTick: () => onTick(i),
    );
  }
}

class _Segments extends StatelessWidget {
  const _Segments(this.items, this.index, this.onTap);
  final List<String> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: R.rSm,
        border: Border.all(color: p.line),
      ),
      child: Row(children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: Semantics(
              selected: i == index,
              inMutuallyExclusiveGroup: true,
              child: Pressable(
                key: ValueKey('booklet-tab-$i'),
                onTap: () => onTap(i),
                child: Container(
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(minHeight: S.tap),
                  padding: const EdgeInsets.symmetric(horizontal: S.x1),
                  decoration: BoxDecoration(
                    color: i == index ? p.ink : null,
                    borderRadius: R.rSm,
                  ),
                  child: Text(items[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.cap.copyWith(
                          color: i == index ? p.card : p.ink2,
                          fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Die Karte bildschirmfüllend, mit zwei Fingern zoombar.
class BookletMapScreen extends StatefulWidget {
  const BookletMapScreen({
    super.key,
    required this.data,
    required this.season,
    required this.onToggle,
    this.selected,
  });

  final ValueNotifier<BookletData> data;
  final SkiSeason? season;
  final BookletItem? selected;
  final ValueChanged<BookletItem> onToggle;

  @override
  State<BookletMapScreen> createState() => _BookletMapScreenState();
}

class _BookletMapScreenState extends State<BookletMapScreen> {
  late BookletItem? _selected = widget.selected;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c);
    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: ValueListenableBuilder(
            valueListenable: widget.data,
            builder: (c, d, _) {
              final g = d.progress(widget.season);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: S.x4),
                    child: NavBar(t.mapName),
                  ),
                  Expanded(
                    child: ClipRect(
                      child: BookletMap(
                        key: const ValueKey('booklet-map-zoom'),
                        resort: d.resort,
                        progress: g,
                        selected: _selected,
                        zoomable: true,
                        semanticLabel: '${t.mapTitle}. ${t.count(g.pistes)}',
                        onSelect: (i) => setState(() => _selected = i),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: S.x4),
                    decoration: BoxDecoration(
                      color: p.card,
                      border: Border(top: BorderSide(color: p.line)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _MapFoot(
                          item: _selected,
                          progress: g,
                          year: widget.season == null,
                          onOpen: (i) =>
                              unawaited(showBookletSheet<void>(
                                  c,
                                  BookletDetailSheet(
                                    data: widget.data,
                                    item: i,
                                    season: widget.season,
                                    onToggle: () => widget.onToggle(i),
                                  ))),
                          onTick: widget.onToggle,
                        ),
                        Text(t.credit, style: F.over.copyWith(color: p.ink3)),
                        const SizedBox(height: S.x2),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
