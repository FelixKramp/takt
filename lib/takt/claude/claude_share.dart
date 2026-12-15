// Feature 16: den Text an die Claude-App geben. Takt spricht nie selbst mit
// Claude und kennt keine Zugangsdaten.

import 'dart:convert';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

const String kClaudePackage = 'com.anthropic.claude';

Future<bool> _openClaude(String text) async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  final intent = AndroidIntent(
    action: 'android.intent.action.SEND',
    type: 'text/plain',
    package: kClaudePackage,
    arguments: {'android.intent.extra.TEXT': text},
  );
  // Erst prüfen: Findet das Plugin die App nicht, verwirft launch() das Ziel
  // und reicht den Text an irgendeine Standard-App weiter.
  if (await intent.canResolveActivity() != true) return false;
  await intent.launch();
  return true;
}

Future<void> _openSheet(String text, Rect? origin) async {
  await Share.share(text, sharePositionOrigin: origin);
}

Future<bool> _shareFile(String text, String name, Rect? origin) async {
  final r = await Share.shareXFiles(
    [XFile.fromData(utf8.encode(text), mimeType: 'text/plain', name: name)],
    fileNameOverrides: [name],
    sharePositionOrigin: origin,
  );
  return r.status != ShareResultStatus.dismissed;
}

/// Teilt die Woche als Datei, zum Beispiel nach Google Drive. False: abgebrochen.
/// In Tests austauschbar.
Future<bool> Function(String text, String name, Rect? origin) weekSharer = _shareFile;

/// In Tests austauschbar.
Future<bool> Function(String text) claudeOpener = _openClaude;
Future<void> Function(String text, Rect? origin) claudeFallback = _openSheet;

/// Öffnet Claude mit dem Text, ohne die App das Teilen-Menü.
Future<void> shareWithClaude(String text, {Rect? origin}) async {
  var opened = false;
  try {
    opened = await claudeOpener(text);
  } catch (e) {
    debugPrint('[claude] open: $e');
  }
  if (!opened) await claudeFallback(text, origin);
}
