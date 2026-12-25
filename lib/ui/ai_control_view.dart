import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/ai_control.dart';
import 'app_style.dart';

/// One switch for everything that spends on AI, and what was spent.
class AiControlView extends StatefulWidget {
  const AiControlView({required this.control, super.key});
  final AiControl control;

  @override
  State<AiControlView> createState() => _AiControlViewState();
}

class _AiControlViewState extends State<AiControlView> {
  AiStatus? status;
  bool loading = true;
  bool saving = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    AiStatus? found;
    String? failure;
    try {
      found = await widget.control.read();
      if (found == null) failure = 'Manca un aggiornamento del server.';
    } on Object {
      failure = 'Stato non disponibile: controlla la rete.';
    }
    if (!mounted) return;
    setState(() {
      loading = false;
      status = found ?? status;
      problem = failure;
    });
  }

  Future<void> _set(bool enabled) async {
    setState(() {
      saving = true;
      problem = null;
    });
    String? failure;
    try {
      await widget.control.setEnabled(enabled);
    } on Object {
      failure = 'Non salvato: controlla la rete e riprova.';
    }
    // What the server holds, also when the answer was lost.
    await _load();
    if (!mounted) return;
    setState(() {
      saving = false;
      if (failure != null && status?.enabled != enabled) problem = failure;
    });
  }

  static String _money(double value, String currency, int digits) =>
      NumberFormat.currency(
        locale: 'it',
        symbol: currency == 'USD' ? r'$' : currency,
        decimalDigits: digits,
      ).format(value);

  static String _when(DateTime at) =>
      DateFormat('d MMM, HH:mm', 'it').format(at);

  Widget _amount(String title, String value, {String? detail, Key? key}) =>
      ListTile(
        key: key,
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: detail == null ? null : Text(detail),
        trailing: Text(value, style: Theme.of(context).textTheme.titleMedium),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = status;
    return Scaffold(
      appBar: AppBar(title: const Text('Funzioni AI')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppLayout.readableWidth,
                ),
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      if (current != null) ...[
                        SwitchListTile(
                          key: const ValueKey('ai-enabled'),
                          contentPadding: EdgeInsets.zero,
                          value: current.enabled,
                          onChanged: saving ? null : _set,
                          title: Text(current.enabled ? 'Accese' : 'Spente'),
                          subtitle: Text(
                            current.enabled
                                ? 'Legge le email nuove e prepara proposte e '
                                      'bozze.'
                                : 'Nessuna email letta e nessuna spesa, entro '
                                      '5 minuti. Le proposte già create '
                                      'restano. Alla riaccensione si riparte '
                                      'dalle email nuove.',
                          ),
                        ),
                        const Divider(height: 24),
                        _amount(
                          'Speso questo mese',
                          _money(current.month, 'USD', 3),
                          key: const ValueKey('ai-month'),
                        ),
                        _amount(
                          'Mese scorso',
                          _money(current.previous, 'USD', 3),
                        ),
                        if (current.balance case final balance?)
                          _amount(
                            'Credito DeepSeek rimasto',
                            _money(balance, current.currency, 2),
                            key: const ValueKey('ai-balance'),
                            detail: current.balanceAt == null
                                ? null
                                : 'Aggiornato ${_when(current.balanceAt!)}',
                          ),
                        if (current.seenAt case final seen?)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'Ultimo contatto con lo script: ${_when(seen)}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                      ],
                      if (problem case final text?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            text,
                            key: const ValueKey('ai-problem'),
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
