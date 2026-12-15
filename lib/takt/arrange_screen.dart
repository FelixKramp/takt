// TAKT 18.11.: Gemeinsamer Anordnen-Bildschirm für Heute und Schlaf.
// Abschnitte an der Griffleiste ziehen, jede Änderung wird sofort gespeichert.
// Optional (readHidden / saveHidden) lassen sich Abschnitte auch ausblenden.

import 'package:flutter/material.dart';

import '../ui2/ui2.dart';
import 'header.dart';
import 'look.dart';
import 'pult_tokens.dart';

class TaktArrangeScreen<T> extends StatefulWidget {
  const TaktArrangeScreen({
    super.key,
    required this.title,
    required this.hint,
    required this.resetLabel,
    required this.read,
    required this.save,
    required this.reset,
    required this.defaults,
    required this.label,
    required this.id,
    this.readHidden,
    this.saveHidden,
    this.keyPrefix = 'takt-arrange',
  });

  final String title, hint, resetLabel, keyPrefix;
  final List<T> Function() read;
  final void Function(List<T>) save;
  final VoidCallback reset;
  final List<T> defaults;
  final String Function(T) label;
  final String Function(T) id;
  final Set<T> Function()? readHidden;
  final void Function(Set<T>)? saveHidden;

  @override
  State<TaktArrangeScreen<T>> createState() => _TaktArrangeScreenState<T>();
}

class _TaktArrangeScreenState<T> extends State<TaktArrangeScreen<T>> {
  late List<T> _order = List.of(widget.read());
  late Set<T> _hidden = Set.of(widget.readHidden?.call() ?? const {});

  void _move(int from, int to) {
    setState(() {
      // ReorderableListView zählt `to` vor dem Entfernen.
      if (to > from) to--;
      final s = _order.removeAt(from);
      _order.insert(to, s);
    });
    widget.save(_order);
  }

  void _toggleVisible(T item, bool visible) {
    setState(() {
      if (visible) {
        _hidden.remove(item);
      } else {
        _hidden.add(item);
      }
    });
    widget.saveHidden?.call(Set.unmodifiable(_hidden));
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final w = widget;
    final canHide = w.readHidden != null && w.saveHidden != null;
    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: TaktHeader(
                  w.title,
                  back: true,
                  trailing: TextButton(
                    key: ValueKey('${w.keyPrefix}-reset'),
                    onPressed: () {
                      w.reset();
                      setState(() {
                        _order = List.of(w.defaults);
                        _hidden = {};
                      });
                    },
                    child: Text(w.resetLabel, style: F.cap.copyWith(color: p.ink2)),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x3),
                child: Text(w.hint, style: F.cap.copyWith(color: p.ink2)),
              ),
              Expanded(
                child: ReorderableListView(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x8),
                  onReorder: _move,
                  children: [
                    for (var i = 0; i < _order.length; i++)
                      Padding(
                        key: ValueKey('${w.keyPrefix}-${w.id(_order[i])}'),
                        padding: const EdgeInsets.only(bottom: S.x2),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: S.x4,
                            vertical: canHide ? S.x2 : S.x4,
                          ),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: R.rSm,
                            border: Border(
                              top: BorderSide(color: p.line),
                              left: BorderSide(color: p.line),
                              right: BorderSide(color: p.line),
                              bottom: BorderSide(color: p.line, width: 3),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: ReorderableDragStartListener(
                                  index: i,
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      vertical: canHide ? S.x2 : 0,
                                    ),
                                    child: Text(
                                      w.label(_order[i]),
                                      style: F.body.copyWith(
                                        color: _hidden.contains(_order[i]) ? p.ink3 : p.ink,
                                        decoration: _hidden.contains(_order[i])
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (canHide) ...[
                                Switch.adaptive(
                                  key: ValueKey('${w.keyPrefix}-toggle-${w.id(_order[i])}'),
                                  value: !_hidden.contains(_order[i]),
                                  activeTrackColor: Pult.orange,
                                  onChanged: (v) => _toggleVisible(_order[i], v),
                                ),
                                const SizedBox(width: S.x2),
                              ],
                              ReorderableDragStartListener(
                                index: i,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: S.x1),
                                  child: Icon(Icons.drag_handle, color: p.ink3),
                                ),
                              ),
                            ],
                          ),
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
