// TAKT (Feature 18): Optionale Claude-API-Key-Verwaltung in den Einstellungen.
// Standardweg bleibt kostenlos die Claude-App; der Key bleibt lokal verschlüsselt.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../ui2/grammar.dart' show BigButton, Pressable, Surface;
import '../../ui2/theme.dart';
import '../header.dart';
import '../look.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'claude_api_client.dart';

class TaktClaudeApiKeyScreen extends StatefulWidget {
  const TaktClaudeApiKeyScreen({super.key, this.store});
  final ClaudeApiKeyStore? store;

  @override
  State<TaktClaudeApiKeyScreen> createState() => _TaktClaudeApiKeyScreenState();
}

class _TaktClaudeApiKeyScreenState extends State<TaktClaudeApiKeyScreen> {
  final _ctrl = TextEditingController();
  String? _storedMasked;
  bool _obscure = true;
  String? _feedback;

  ClaudeApiKeyStore get _store => widget.store ?? ClaudeApiKeyStore();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final key = await _store.readKey();
    if (!mounted) return;
    setState(() {
      _storedMasked = key == null ? null : ClaudeApiKeyStore.maskKey(key);
    });
  }

  Future<void> _save() async {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _feedback = 'Bitte einen Key einfügen oder oben löschen.');
      return;
    }
    try {
      await _store.saveKey(raw);
      if (!mounted) return;
      _ctrl.clear();
      await _load();
      if (!mounted) return;
      setState(() => _feedback = 'API-Key lokal verschlüsselt gespeichert.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _feedback = 'Speichern fehlgeschlagen. Bitte nochmal versuchen.');
    }
  }

  Future<void> _delete() async {
    try {
      await _store.saveKey(null);
      if (!mounted) return;
      _ctrl.clear();
      await _load();
      if (!mounted) return;
      setState(() => _feedback = 'API-Key entfernt — Takt nutzt wieder nur die Claude-App.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _feedback = 'Löschen fehlgeschlagen. Bitte nochmal versuchen.');
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = Pult.orangeFor(p.dark);

    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: const TaktHeader('Claude API-Key', back: true),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x10),
                  children: [
                    Surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          StripeDodge(
                            line: true,
                            child: Text(
                              'Optional für direkte Plan-Erstellung',
                              style: F.body.copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: S.x2),
                          StripeDodge(
                            line: true,
                            child: Text(
                              'Standardmäßig öffnet Takt kostenlos deine Claude-App. Wenn du hier deinen eigenen Anthropic-API-Key hinterlegst, kann Takt Trainingspläne direkt in der App parsen und erzeugen. Der Key bleibt lokal verschlüsselt auf deinem Handy.',
                              style: F.cap.copyWith(color: p.ink2, height: 1.45),
                            ),
                          ),
                          const SizedBox(height: S.x3),
                          Row(
                            children: [
                              Icon(
                                _storedMasked != null
                                    ? LucideIcons.lock
                                    : LucideIcons.keyRound,
                                size: 15,
                                color: _storedMasked != null
                                    ? p.on(C.green)
                                    : p.ink3,
                              ),
                              const SizedBox(width: S.x2),
                              Expanded(
                                child: StripeDodge(
                                  line: true,
                                  child: Text(
                                    _storedMasked != null
                                        ? 'Gespeichert: $_storedMasked'
                                        : 'Kein Key gespeichert (Claude-App-Modus)',
                                    style: F.cap.copyWith(
                                      color: _storedMasked != null
                                          ? p.on(C.green)
                                          : p.ink3,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: S.x4),
                          TextField(
                            key: const ValueKey('takt-claude-api-key-field'),
                            controller: _ctrl,
                            obscureText: _obscure,
                            autocorrect: false,
                            enableSuggestions: false,
                            style: F.body.copyWith(color: p.ink),
                            decoration: InputDecoration(
                              hintText: 'sk-ant-api03-…',
                              hintStyle: F.cap.copyWith(color: p.ink3),
                              filled: true,
                              fillColor: p.card2,
                              border: OutlineInputBorder(
                                borderRadius: R.rSm,
                                borderSide: BorderSide(color: p.line),
                              ),
                              suffixIcon: Pressable(
                                semanticLabel: _obscure
                                    ? 'API-Key anzeigen'
                                    : 'API-Key verbergen',
                                onTap: () => setState(() => _obscure = !_obscure),
                                child: Icon(
                                  _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                                  size: 18,
                                  color: p.ink2,
                                ),
                              ),
                            ),
                          ),
                          if (_feedback != null) ...[
                            const SizedBox(height: S.x3),
                            StripeDodge(
                              line: true,
                              child: Text(
                                _feedback!,
                                style: F.cap.copyWith(color: accent),
                              ),
                            ),
                          ],
                          const SizedBox(height: S.x4),
                          BigButton(
                            'API-Key speichern',
                            icon: LucideIcons.check,
                            color: C.orange,
                            onTap: _save,
                          ),
                          if (_storedMasked != null) ...[
                            const SizedBox(height: S.x2),
                            Pressable(
                              key: const ValueKey('takt-claude-api-key-delete'),
                              onTap: _delete,
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: S.x2),
                                  child: StripeDodge(
                                    line: true,
                                    child: Text(
                                      'Key löschen',
                                      style: F.cap.copyWith(
                                        color: p.on(C.red),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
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
