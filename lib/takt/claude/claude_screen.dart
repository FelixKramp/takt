// Feature 16: „Mit Claude auswerten“. Zeitraum und Frage wählen, den ganzen
// Text sehen, dann an Claude geben. Ohne Tipp auf den Knopf verlässt nichts
// das Handy.

import 'package:flutter/material.dart';

import '../../ui2/activity/catalogue.dart' show activityByName;
import '../../ui2/activity/share.dart' show shareOrigin;
import '../../ui2/screens/home_screen.dart' show repoOf;
import '../../ui2/ui2.dart';
import '../header.dart';
import '../look.dart';
import '../now.dart';
import '../stripe/stripe.dart';
import 'claude_report.dart';
import 'claude_share.dart';
import 'week_prompt.dart';

class ClaudeText {
  const ClaudeText(this.de);
  final bool de;

  static ClaudeText of(BuildContext c) =>
      ClaudeText(Localizations.localeOf(c).languageCode == 'de');

  String get title => de ? 'mit Claude auswerten' : 'ask Claude';
  String get button => de ? 'Mit Claude auswerten' : 'Ask Claude';
  String get range => de ? 'Zeitraum' : 'Period';
  String days(int n) => de ? '$n Tage' : '$n days';
  String get question => de ? 'Frage' : 'Question';
  String get questionHint => de ? 'Deine eigene Frage' : 'Your own question';
  String get preview => de ? 'Das geht an Claude' : 'What Claude receives';
  String get note => de
      ? 'Takt gibt genau diesen Text an die Claude-App. Journal und private Trainings sind nie dabei.'
      : 'Takt hands exactly this text to the Claude app. Journal and private workouts are never included.';
  String get empty =>
      de ? 'In diesem Zeitraum gibt es keine Werte.' : 'There are no values in this period.';
  String get failed =>
      de ? 'Die Werte ließen sich nicht lesen.' : 'The values could not be read.';
  String get shareFailed => de ? 'Teilen ging nicht.' : 'Sharing failed.';
  String get send => de ? 'An Claude geben' : 'Hand to Claude';
  String get rowSub => de
      ? 'Deine Werte mit Claude besprechen, Woche für den Rückblick teilen'
      : 'Discuss your values with Claude, share the week for the review';
  String get promptRow => de ? 'Sonntags an die Woche erinnern' : 'Remind me of the week on Sundays';
  String get promptRowSub => de
      ? 'Ein Blatt auf Heute, bis die Woche geteilt ist'
      : 'A sheet on Today until the week is shared';
  String get promptTitle => de ? 'Woche für den Rückblick teilen?' : 'Share the week for the review?';
  String get promptShare => de ? 'Jetzt teilen' : 'Share now';
  String get promptLater => de ? 'Später' : 'Later';
  String get week => de ? 'Woche für den Rückblick teilen' : 'Share week for the review';
  String get weekNote => de
      ? 'Sonntags vor 18 Uhr in Google Drive sichern. Der Wochenrückblick liest dort die letzten 7 Tage.'
      : 'Save to Google Drive on Sundays before 6 pm. The weekly review reads the last 7 days there.';

  /// Kurzname auf dem Knopf, darunter die Frage selbst.
  List<(String, String)> get presets => de
      ? const [
          ('Überblick', 'Was fällt dir an meinen Werten auf, und was würdest du als Nächstes ändern?'),
          ('Training', 'Wie belastet bin ich gerade, und wie hart sollte ich morgen trainieren?'),
          ('Schlaf', 'Wie gut schlafe ich, und was hängt bei mir mit schlechten Nächten zusammen?'),
          (
            'Körperalter',
            'Wie entwickelt sich mein Körperalter (7 Tage vs. 30 Tage), wo war ich diese Woche schwächer, und welche konkreten Alltagstipps helfen (z. B. Ruhepuls, Schritte, Schlaf)?',
          ),
        ]
      : const [
          ('Overview', 'What stands out in my values, and what would you change next?'),
          ('Training', 'How loaded am I right now, and how hard should I train tomorrow?'),
          ('Sleep', 'How well do I sleep, and what goes along with my bad nights?'),
          (
            'Body age',
            'How is my body age trending (7d vs 30d), where did I slip this week, and what concrete everyday tips help (e.g. resting HR, steps, sleep)?',
          ),
        ];
}

typedef ReportLoader = Future<ReportData> Function(int count, String Function(String) nameOf);

/// Der Bericht mit der Datenbank der App, in Tests über [load].
Future<ReportData> fetchReport(BuildContext context, int count, {ReportLoader? load}) async {
  String nameOf(String type) =>
      context.mounted ? activityByName(type)?.displayName(context) ?? type : type;
  if (load != null) return load(count, nameOf);
  final repo = repoOf(context);
  if (repo == null) return const ReportData(days: [], workouts: []);
  return loadReport(repo, now: taktNow(), count: count, nameOf: nameOf);
}

/// Teilt die letzten 7 Tage als Datei. Ein geschlossenes Teilen-Menü zählt
/// nicht als geteilt.
Future<void> shareWeek(BuildContext context, {ReportLoader? load}) async {
  final t = ClaudeText.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final origin = shareOrigin(context);
  try {
    final d = await fetchReport(context, 7, load: load);
    if (d.isEmpty) {
      messenger?.showSnackBar(SnackBar(content: Text(t.empty)));
      return;
    }
    if (await weekSharer(buildWeekFile(d, de: t.de), weekFileName(d), origin)) {
      WeekPrompt.markShared(taktNow());
    }
  } catch (e) {
    debugPrint('[claude] week: $e');
    messenger?.showSnackBar(SnackBar(content: Text(t.shareFailed)));
  }
}

class TaktClaudeScreen extends StatefulWidget {
  const TaktClaudeScreen({super.key, this.load, this.initialPreset = 0});

  /// In Tests austauschbar, sonst [loadReport] mit der Datenbank der App.
  final ReportLoader? load;

  /// Welcher Frage-Preset beim Öffnen vorausgewählt ist (0 = Überblick, 3 = Körperalter).
  final int initialPreset;

  @override
  State<TaktClaudeScreen> createState() => _TaktClaudeScreenState();
}

class _TaktClaudeScreenState extends State<TaktClaudeScreen> {
  final _question = TextEditingController();
  int _count = 7;
  int _run = 0;
  ReportData? _data;
  bool _failed = false, _started = false, _sharing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final presets = ClaudeText.of(context).presets;
    final idx = widget.initialPreset.clamp(0, presets.length - 1);
    _question.text = presets[idx].$2;
    _read();
  }

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<ReportData> _fetch(int count) => fetchReport(context, count, load: widget.load);

  Future<void> _shareWeek() async {
    if (_sharing) return;
    _sharing = true;
    try {
      await shareWeek(context, load: widget.load);
    } finally {
      _sharing = false;
    }
  }

  Future<void> _read() async {
    final run = ++_run;
    setState(() {
      _data = null;
      _failed = false;
    });
    try {
      final d = await _fetch(_count);
      if (mounted && run == _run) setState(() => _data = d);
    } catch (e) {
      debugPrint('[claude] report: $e');
      if (mounted && run == _run) setState(() => _failed = true);
    }
  }

  Future<void> _send(String text) async {
    if (_sharing) return;
    _sharing = true;
    final t = ClaudeText.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await shareWithClaude(text, origin: shareOrigin(context));
    } catch (e) {
      debugPrint('[claude] share: $e');
      messenger?.showSnackBar(SnackBar(content: Text(t.shareFailed)));
    } finally {
      _sharing = false;
    }
  }

  Widget _chip(P p, String key, String label, bool on, VoidCallback onTap) => Pressable(
        key: ValueKey(key),
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? p.ink : p.card,
            borderRadius: R.rSm,
            border: Border.all(color: on ? p.ink : p.line),
          ),
          child: RegExp(r'\d').hasMatch(label)
              ? StripeDodge(
                  align: 0.5,
                  child: Text(label, style: F.cap.copyWith(color: on ? p.bg : p.ink)),
                )
              : Text(label,
                  textAlign: TextAlign.center,
                  style: F.cap.copyWith(color: on ? p.bg : p.ink)),
        ),
      );

  Widget _head(P p, String s) => Padding(
        padding: const EdgeInsets.only(top: S.x5, bottom: S.x2),
        child: Text(s, style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final t = ClaudeText.of(context);
    return TaktLook(
      child: Builder(builder: (c) {
        final p = P.of(c);
        final data = _data;
        final ready = data != null && !data.isEmpty;
        return Scaffold(
          backgroundColor: p.bg,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: S.x4),
                  child: TaktHeader(t.title, back: true),
                ),
                Expanded(
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _question,
                    builder: (c, q, _) {
                      final text = ready
                          ? buildClaudeReport(data: data, question: q.text, de: t.de)
                          : null;
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x8),
                        children: [
                          _head(p, t.range),
                          Row(children: [
                            for (final n in const [7, 28]) ...[
                              Expanded(
                                child: _chip(p, 'claude-days-$n', t.days(n), _count == n, () {
                                  if (_count == n) return;
                                  _count = n;
                                  _read();
                                }),
                              ),
                              if (n == 7) const SizedBox(width: S.x2),
                            ],
                          ]),
                          _head(p, t.question),
                          for (var row = 0; row < t.presets.length; row += 2) ...[
                            if (row > 0) const SizedBox(height: S.x2),
                            Row(children: [
                              for (var i = row; i < row + 2 && i < t.presets.length; i++) ...[
                                if (i > row) const SizedBox(width: S.x2),
                                Expanded(
                                  child: _chip(
                                    p,
                                    'claude-preset-$i',
                                    t.presets[i].$1,
                                    q.text == t.presets[i].$2,
                                    () => _question.text = t.presets[i].$2,
                                  ),
                                ),
                              ],
                            ]),
                          ],
                          const SizedBox(height: S.x2),
                          TextField(
                            key: const ValueKey('claude-question'),
                            controller: _question,
                            minLines: 2,
                            maxLines: 5,
                            style: F.body.copyWith(color: p.ink),
                            decoration: InputDecoration(
                              hintText: t.questionHint,
                              hintStyle: F.body.copyWith(color: p.ink3),
                              filled: true,
                              fillColor: p.card,
                              border: OutlineInputBorder(
                                borderRadius: R.rSm,
                                borderSide: BorderSide(color: p.line),
                              ),
                            ),
                          ),
                          _head(p, t.preview),
                          Container(
                            key: const ValueKey('claude-preview'),
                            padding: const EdgeInsets.all(S.x3),
                            decoration: BoxDecoration(
                              color: p.card,
                              borderRadius: R.rSm,
                              border: Border.all(color: p.line),
                            ),
                            child: text == null
                                ? Text(
                                    _failed ? t.failed : (data == null ? '…' : t.empty),
                                    style: F.cap.copyWith(color: p.ink2),
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      for (final l in text.split('\n'))
                                        l.isEmpty
                                            ? const SizedBox(height: S.x2)
                                            : Padding(
                                                padding: const EdgeInsets.only(bottom: S.x1),
                                                child: StripeDodge(
                                                  line: true,
                                                  child: Text(l,
                                                      style: F.cap.copyWith(color: p.ink2)),
                                                ),
                                              ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: S.x4),
                          Text(t.note, style: F.cap.copyWith(color: p.ink2)),
                          if (text != null) ...[
                            const SizedBox(height: S.x4),
                            BigButton(
                              t.send,
                              key: const ValueKey('claude-send'),
                              onTap: () => _send(text),
                            ),
                            const SizedBox(height: S.x5),
                            BigButton(
                              t.week,
                              key: const ValueKey('claude-week'),
                              soft: true,
                              onTap: _shareWeek,
                            ),
                            const SizedBox(height: S.x2),
                            StripeDodge(
                              line: true,
                              child: Text(t.weekNote, style: F.cap.copyWith(color: p.ink2)),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}
