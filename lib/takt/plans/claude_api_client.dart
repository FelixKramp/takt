// TAKT (Feature 18): Optionaler direkter Claude-API-Client mit lokal
// verschlüsseltem API-Key (`flutter_secure_storage`). Standardweg bleibt die
// kostenlose Claude-App — der Key wird nur genutzt, wenn der Nutzer ihn selbst
// in den Einstellungen hinterlegt.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const String kTaktClaudeApiKeySlot = 'takt_claude_api_key_v1';
const String kDefaultClaudeModel = 'claude-sonnet-4-5';

abstract class KeyValueSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _SecureSecretStore implements KeyValueSecretStore {
  const _SecureSecretStore();
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class ClaudeApiKeyStore {
  ClaudeApiKeyStore({KeyValueSecretStore? store})
      : _store = store ?? const _SecureSecretStore();

  final KeyValueSecretStore _store;

  Future<String?> readKey() async {
    try {
      final raw = await _store.read(kTaktClaudeApiKeySlot);
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasKey() async => (await readKey()) != null;

  Future<void> saveKey(String? apiKey) async {
    final trimmed = apiKey?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _store.delete(kTaktClaudeApiKeySlot);
    } else {
      await _store.write(kTaktClaudeApiKeySlot, trimmed);
    }
  }

  /// Maskierte Vorschau für die Einstellungen (zeigt nie den vollen Key).
  static String maskKey(String key) {
    final t = key.trim();
    if (t.length < 8) return '••••';
    if (t.length < 16) return '••••${t.substring(t.length - 4)}';
    return '${t.substring(0, 7)}…${t.substring(t.length - 4)}';
  }
}

class ClaudeApiException implements Exception {
  const ClaudeApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ClaudeApiClient {
  ClaudeApiClient({
    http.Client? client,
    this.model = kDefaultClaudeModel,
    this.timeout = const Duration(seconds: 45),
  }) : _client = client;

  final http.Client? _client;
  final String model;
  final Duration timeout;

  static final Uri _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  Future<String> generatePlanJson({
    required String apiKey,
    required String prompt,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const ClaudeApiException('Kein Claude-API-Key hinterlegt.');
    }

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    try {
      final resp = await client
          .post(
            _endpoint,
            headers: {
              'content-type': 'application/json',
              'x-api-key': trimmedKey,
              'anthropic-version': '2023-06-01',
            },
            body: jsonEncode({
              'model': model,
              'max_tokens': 4096,
              'messages': [
                {'role': 'user', 'content': prompt},
              ],
            }),
          )
          .timeout(timeout);

      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw ClaudeApiException(
          'API-Key abgelehnt (${resp.statusCode}). Bitte in den Einstellungen prüfen.',
          statusCode: resp.statusCode,
        );
      }
      if (resp.statusCode == 429) {
        throw const ClaudeApiException(
          'Claude-Limit erreicht (429). Kurz warten oder über die Claude-App teilen.',
          statusCode: 429,
        );
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw ClaudeApiException(
          'Claude-Antwort fehlgeschlagen (HTTP ${resp.statusCode}).',
          statusCode: resp.statusCode,
        );
      }

      // Explizit UTF-8 decodieren (Anthropic sendet application/json ohne
      // charset-Parameter; resp.body würde sonst Latin-1 nehmen und Umlaute
      // wie „Bankdrücken“ zerstören).
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is Map && decoded['stop_reason'] == 'max_tokens') {
        throw const ClaudeApiException(
          'Antwort wurde abgeschnitten (zu viele Tage auf einmal). Weniger Tage wählen oder Claude-App nutzen.',
        );
      }
      if (decoded is Map && decoded['content'] is List) {
        final buf = StringBuffer();
        for (final block in decoded['content'] as List) {
          if (block is Map && block['type'] == 'text' && block['text'] is String) {
            if (buf.isNotEmpty) buf.writeln();
            buf.write(block['text'] as String);
          }
        }
        final text = buf.toString().trim();
        if (text.isNotEmpty) return text;
      }
      throw const ClaudeApiException('Claude hat keinen Text zurückgegeben.');
    } on TimeoutException {
      throw const ClaudeApiException(
        'Zeitüberschreitung bei Claude (45 s). Verbindung prüfen oder Claude-App nutzen.',
      );
    } on ClaudeApiException {
      rethrow;
    } catch (_) {
      throw const ClaudeApiException(
        'Keine Verbindung zu Claude. Internet prüfen oder über die Claude-App teilen.',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }
}
