// Feature 16: sonntags an das Teilen der Woche erinnern. Ein Blatt auf Heute,
// keine Benachrichtigung. Höchstens zweimal am Tag (vormittags, ab 16 Uhr) und
// nicht mehr, sobald die Woche geteilt ist.

import 'package:flutter/material.dart';

import '../../state/prefs.dart';
import '../../ui2/ui2.dart';
import '../look.dart';
import '../stripe/stripe.dart';
import 'claude_report.dart' show reportDate;
import 'claude_screen.dart' show ClaudeText;

const int kWeekPromptFromHour = 10, kWeekPromptSecondHour = 16, kWeekPromptUntilHour = 18;

class WeekPrompt {
  WeekPrompt._();

  static const String enabledKey = 'takt.claude.week.prompt';
  static const String sharedKey = 'takt.claude.week.shared';
  static const String askedKey = 'takt.claude.week.asked';

  /// Erst nach [load] in main.dart aktiv, damit das Blatt in Tests anderer
  /// Screens nicht sonntags auftaucht.
  static bool _ready = false;
  static void load() => _ready = true;

  @visibleForTesting
  static void unload() => _ready = false;

  static bool get enabled => Prefs.getBool(enabledKey, true);
  static void setEnabled(bool on) => Prefs.setBool(enabledKey, on);

  static String _slot(DateTime now) =>
      '${reportDate(now)}:${now.hour < kWeekPromptSecondHour ? 1 : 2}';

  /// Ist das Blatt jetzt dran?
  static bool due(DateTime now) =>
      _ready &&
      enabled &&
      now.weekday == DateTime.sunday &&
      now.hour >= kWeekPromptFromHour &&
      now.hour < kWeekPromptUntilHour &&
      Prefs.getString(sharedKey, '') != reportDate(now) &&
      Prefs.getString(askedKey, '') != _slot(now);

  static void markAsked(DateTime now) => Prefs.setString(askedKey, _slot(now));
  static void markShared(DateTime now) => Prefs.setString(sharedKey, reportDate(now));
}

/// Zeigt das Blatt. [onShare] teilt die Woche.
Future<void> showWeekPrompt(BuildContext context, {required Future<void> Function() onShare}) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) {
        final t = ClaudeText.of(sheet);
        return TaktLook(
          child: Builder(builder: (c) {
            final p = P.of(c);
            return Container(
              key: const ValueKey('takt-week-prompt'),
              decoration: BoxDecoration(
                color: p.bg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(S.x4)),
                border: Border(top: BorderSide(color: p.line)),
              ),
              padding: const EdgeInsets.fromLTRB(S.x4, S.x5, S.x4, S.x4),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(t.promptTitle, style: F.t2.copyWith(color: p.ink)),
                      const SizedBox(height: S.x2),
                      StripeDodge(
                        line: true,
                        child: Text(t.weekNote, style: F.body.copyWith(color: p.ink2)),
                      ),
                      const SizedBox(height: S.x5),
                      BigButton(
                        t.promptShare,
                        key: const ValueKey('takt-week-share'),
                        onTap: () async {
                          Navigator.of(sheet).pop();
                          await onShare();
                        },
                      ),
                      const SizedBox(height: S.x2),
                      BigButton(
                        t.promptLater,
                        key: const ValueKey('takt-week-later'),
                        soft: true,
                        onTap: () => Navigator.of(sheet).pop(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
