import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/clock.dart';
import '../../../domain/task.dart';
import '../../../ui/confirm_dialog.dart';
import '../../../ui/display_dates.dart';
import '../domain/semble_availability.dart' show SembleRule;
import '../domain/semble_time.dart' show londonWallClock;
import '../services/semble_service.dart';
import 'agenda_semble_layer.dart';

/// Semble API key and user id for the Calendar's availability layer
/// (build 285). Read-only: the app never changes anything in Semble.
class SembleSettingsView extends StatefulWidget {
  const SembleSettingsView({
    required this.settings,
    required this.layer,
    this.client,
    this.hideAdmin,
    this.setHideAdmin,
    DateTime Function()? now,
    super.key,
  }) : now = now ?? AppClock.now;

  final SembleSettings settings;
  final SembleLayer layer;
  final SembleClient? client;
  final DateTime Function() now;

  /// «Repeat prescription» and «Document fee» kept out of the Calendar
  /// (build 369): a Calendar filter flag shared with the other devices,
  /// read and written by the caller. No switch without them.
  final Future<bool> Function()? hideAdmin;
  final Future<void> Function(bool hide)? setHideAdmin;

  @override
  State<SembleSettingsView> createState() => _SembleSettingsViewState();
}

class _SembleSettingsViewState extends State<SembleSettingsView> {
  final keyInput = TextEditingController();
  final userInput = TextEditingController();
  final nameInput = TextEditingController();
  final roomInput = TextEditingController();
  final icalInput = TextEditingController();

  /// Where the key is kept: the Android Keystore, or this browser only
  /// (build 326); it is never synced with the account.
  static String get _thisDevice =>
      kIsWeb ? 'questo browser' : 'questo telefono';
  late final SembleClient client = widget.client ?? SembleClient();
  SembleConfig? config;
  bool busy = false;
  bool obscured = true;
  bool alerts = true;
  bool cancellations = true;
  bool? hideAdmin;
  String? status;

  /// The iCal link is saved (build 312); the link itself is not shown.
  bool hasLink = false;

  /// Blocks created from Todo and not yet over (build 317).
  List<SembleTodoBlock> blocks = const [];

  CivilDate get _today => CivilDate.fromDateTime(widget.now());

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    keyInput.dispose();
    userInput.dispose();
    nameInput.dispose();
    roomInput.dispose();
    icalInput.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final next = await widget.settings.read();
    final notify = await widget.settings.conflictAlerts();
    final late = await widget.settings.cancellationAlerts();
    final link = await widget.settings.icalLink();
    final admin = await widget.hideAdmin?.call();
    final now = widget.now();
    final saved = [
      for (final block in await widget.settings.todoBlocks())
        if (block.end.isAfter(now)) block,
    ];
    if (!mounted) return;
    setState(() {
      config = next;
      alerts = notify;
      cancellations = late;
      hideAdmin = admin;
      hasLink = link != null;
      blocks = saved;
      if (userInput.text.isEmpty) userInput.text = next.userId ?? '';
      if (nameInput.text.isEmpty) nameInput.text = next.doctorName ?? '';
      if (roomInput.text.isEmpty) roomInput.text = next.roomId ?? '';
    });
  }

  Future<void> _saveAndCheck() async {
    final typed = keyInput.text.trim();
    final user = userInput.text.trim();
    final hasKey = config?.maskedKey != null;
    if (typed.isEmpty && !hasKey) {
      setState(() => status = 'Incolla la chiave API di Semble.');
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(user)) {
      setState(() => status = 'Inserisci il tuo User ID Semble.');
      return;
    }
    final room = roomInput.text.trim();
    if (room.isNotEmpty && !RegExp(r'^[A-Za-z0-9]+$').hasMatch(room)) {
      setState(() => status = 'ID stanza non valido: solo lettere e numeri.');
      return;
    }
    setState(() {
      busy = true;
      status = null;
    });
    final key = typed.isEmpty ? await widget.settings.apiKey() : typed;
    try {
      await client.check(key!);
    } on SembleException catch (error) {
      if (error.failure == SembleFailure.rejected) {
        if (!mounted) return;
        setState(() {
          busy = false;
          status = 'Semble ha rifiutato la chiave: non è stata salvata.';
        });
        return;
      }
    }
    await widget.settings.save(
      key: typed.isEmpty ? null : typed,
      userId: user,
      doctorName: nameInput.text,
      roomId: roomInput.text,
    );
    keyInput.clear();
    await widget.layer.reset(today: _today);
    await _reload();
    if (!mounted) return;
    final failure = widget.layer.failure;
    setState(() {
      busy = false;
      status = failure == null
          ? 'Salvato solo su $_thisDevice. Lette ${widget.layer.ruleCount} '
                'regole di disponibilità.'
          : 'Salvato, ma la lettura non è riuscita: '
                '${SembleException(failure).message}';
    });
  }

  Future<void> _refresh() async {
    setState(() {
      busy = true;
      status = null;
    });
    await widget.layer.reset(today: _today);
    if (!mounted) return;
    final failure = widget.layer.failure;
    setState(() {
      busy = false;
      status = failure == null
          ? 'Lette ${widget.layer.ruleCount} regole.'
          : SembleException(failure).message;
    });
  }

  /// Shows only yes or no, on a week of six months ago (build 434).
  Future<void> _checkPatientCode() async {
    final key = await widget.settings.apiKey();
    if (key == null) return;
    setState(() {
      busy = true;
      status = null;
    });
    String message;
    try {
      message = switch (await client.readsPatientCode(
        key,
        _today.addDays(-182),
      )) {
        true => 'Codice paziente nelle visite passate: sì.',
        false => 'Codice paziente nelle visite passate: no.',
        null => 'Nessuna visita in quella settimana: verifica non riuscita.',
      };
    } on SembleException catch (error) {
      message = 'Codice paziente: ${error.message}';
    }
    if (mounted) {
      setState(() {
        busy = false;
        status = message;
      });
    }
  }

  /// Saves the iCal link and reads it at once (build 312).
  Future<void> _saveLink() async {
    final typed = icalInput.text.trim();
    if (sembleIcalUri(typed) == null) {
      setState(
        () => status = const SembleIcalException(
          SembleIcalFailure.invalid,
        ).message,
      );
      return;
    }
    setState(() {
      busy = true;
      status = null;
    });
    await widget.settings.saveIcalLink(typed);
    icalInput.clear();
    await _reload();
    await widget.layer.reset(today: _today);
    if (!mounted) return;
    final failure = widget.layer.icalFailure;
    setState(() {
      busy = false;
      status = switch (failure) {
        final failure? =>
          'Link salvato, ma la lettura non è riuscita: '
              '${SembleIcalException(failure).message}',
        null when widget.layer.bookingsSource == SembleBookingsSource.ical =>
          'Link salvato. Lette ${widget.layer.bookingCount} visite delle '
              'prossime 4 settimane.',
        // The key works: the link stays ready for when it stops.
        null => 'Link salvato: sarà usato se la chiave smette di funzionare.',
      };
    });
  }

  Future<void> _deleteLink() async {
    await widget.settings.deleteIcalLink();
    await _reload();
    await widget.layer.reset(today: _today);
    if (mounted) setState(() => status = 'Link iCal eliminato.');
  }

  Future<void> _setEnabled(bool enabled) async {
    await widget.settings.setEnabled(enabled);
    await widget.layer.reset(today: _today);
    await _reload();
  }

  /// One-off availabilities and blocks to list (build 323): those Semble
  /// returns, plus blocks created from Todo not yet among them.
  List<_SembleSingle> _singles() {
    final now = widget.now();
    final today = _today;
    final todoIds = {for (final block in blocks) block.id};
    final fromRules = [
      for (final rule in widget.layer.oneOffRules(today))
        _SembleSingle.fromRule(rule, fromTodo: todoIds.contains(rule.id)),
    ];
    final seen = {for (final single in fromRules) single.id};
    return [
        ...fromRules,
        for (final block in blocks)
          if (!seen.contains(block.id)) _SembleSingle.fromTodo(block),
      ].where((single) => single.end.isAfter(now)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Removes a one-off availability or block, after a confirmation (builds
  /// 317, 323).
  Future<void> _removeSingle(_SembleSingle single) async {
    final what = single.available ? 'la disponibilità' : 'il blocco';
    final confirmed = await confirmAction(
      context,
      title: 'Rimuovere $what da Semble?',
      content:
          '${single.label}: in Semble '
          '${single.available ? 'non sarai più prenotabile' : 'tornerai disponibile'}'
          ' in questo orario.',
      confirm: 'Rimuovi',
      confirmKey: const ValueKey('semble-confirm-remove'),
    );
    if (!confirmed) return;
    final key = await widget.settings.apiKey();
    if (key == null) return;
    setState(() {
      busy = true;
      status = null;
    });
    String message;
    try {
      await client.deleteUnavailability(key: key, id: single.id);
      await widget.settings.removeTodoBlock(single.id);
      message = single.available
          ? 'Disponibilità rimossa da Semble.'
          : 'Blocco rimosso da Semble.';
      await widget.layer.reset(today: _today);
    } on SembleException catch (error) {
      message =
          'Non rimosso: ${error.message} Se l\'hai già tolto in Semble, '
          'sparisce dall\'elenco alla prossima lettura.';
    }
    await _reload();
    if (mounted) {
      setState(() {
        busy = false;
        status = message;
      });
    }
  }

  /// How long a copied key stays in the clipboard (build 316).
  static const copiedKeyLifetime = Duration(minutes: 1);

  /// Copies the saved key after a confirmation (build 316), for when the
  /// user needs it elsewhere and has no other copy. The clipboard is
  /// emptied after [copiedKeyLifetime] if it still holds the key.
  Future<void> _copyKey() async {
    final confirmed = await confirmAction(
      context,
      title: 'Copiare la chiave Semble?',
      content: 'Gli appunti si svuotano tra un minuto.',
      confirm: 'Copia',
      confirmKey: const ValueKey('semble-confirm-copy'),
    );
    if (!confirmed) return;
    final key = await widget.settings.apiKey();
    if (key == null) return;
    await Clipboard.setData(ClipboardData(text: key));
    if (mounted) {
      setState(
        () =>
            status = 'Chiave copiata negli appunti: si svuotano tra un minuto.',
      );
    }
    unawaited(
      Future<void>.delayed(copiedKeyLifetime, () async {
        final now = await Clipboard.getData(Clipboard.kTextPlain);
        if (now?.text == key) {
          await Clipboard.setData(const ClipboardData(text: ''));
        }
      }),
    );
  }

  Future<void> _clear() async {
    final confirmed = await confirmAction(
      context,
      title: 'Eliminare la chiave Semble?',
      content: 'Chiave e User ID vengono cancellati da $_thisDevice.',
      confirm: 'Elimina',
      confirmKey: const ValueKey('semble-confirm-clear'),
    );
    if (!confirmed) return;
    await widget.settings.clear();
    userInput.clear();
    await widget.layer.reset(today: _today);
    await _reload();
    if (mounted) setState(() => status = 'Chiave eliminata.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = config;
    return Scaffold(
      appBar: AppBar(title: const Text('Semble')),
      body: current == null
          ? const Center(child: CircularProgressIndicator())
          : ListenableBuilder(
              listenable: widget.layer,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  // Build 306: state first, then what it does in the
                  // Calendar, then the connection, folded once it works.
                  if (current.maskedKey != null || hasLink)
                    ListTile(
                      key: const ValueKey('semble-current-key'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.key),
                      title: Text(
                        current.maskedKey != null
                            ? 'Chiave ${current.maskedKey}'
                            : 'Senza chiave: solo link iCal',
                      ),
                      subtitle: Text(_summary()),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            key: const ValueKey('semble-refresh'),
                            tooltip: 'Rileggi da Semble',
                            onPressed: busy || !(current.ready || hasLink)
                                ? null
                                : _refresh,
                            icon: const Icon(Icons.refresh),
                          ),
                          if (current.maskedKey != null)
                            IconButton(
                              key: const ValueKey('semble-copy-key'),
                              tooltip: 'Copia chiave',
                              onPressed: busy ? null : _copyKey,
                              icon: const Icon(Icons.copy),
                            ),
                          if (current.maskedKey != null)
                            IconButton(
                              key: const ValueKey('semble-clear'),
                              tooltip: 'Elimina chiave',
                              onPressed: busy ? null : _clear,
                              icon: const Icon(Icons.delete_outline),
                            ),
                        ],
                      ),
                    ),
                  if (current.maskedKey != null)
                    ListTile(
                      key: const ValueKey('semble-patient-code'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Verifica codice paziente'),
                      subtitle: Text(
                        status != null && status!.startsWith('Codice paziente')
                            ? status!
                            : 'Una lettura, risponde sì o no. Non salva nulla.',
                      ),
                      onTap: busy ? null : _checkPatientCode,
                    ),
                  if (hideAdmin case final hide?)
                    SwitchListTile(
                      key: const ValueKey('semble-hide-admin'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Nascondi ricette ripetute e document fee',
                      ),
                      subtitle: const Text(
                        'Restano nella Stima lavoro privato. Vale anche '
                        'sugli altri dispositivi.',
                      ),
                      value: hide,
                      onChanged: busy || widget.setHideAdmin == null
                          ? null
                          : (value) async {
                              await widget.setHideAdmin!(value);
                              if (mounted) setState(() => hideAdmin = value);
                            },
                    ),
                  if (current.ready || hasLink) ...[
                    _heading(theme, 'Nel Calendario'),
                    SwitchListTile(
                      key: const ValueKey('semble-enabled'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Mostra disponibilità e visite'),
                      value: current.enabled,
                      onChanged: busy ? null : _setEnabled,
                    ),
                    SwitchListTile(
                      key: const ValueKey('semble-conflict-alerts'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Avvisa per eventi in orario Semble'),
                      value: alerts,
                      onChanged: busy
                          ? null
                          : (value) async {
                              await widget.settings.setConflictAlerts(value);
                              if (mounted) setState(() => alerts = value);
                            },
                    ),
                    if (!kIsWeb)
                      SwitchListTile(
                        key: const ValueKey('semble-cancellation-alerts'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Avvisa per cancellazioni tardive'),
                        subtitle: const Text(
                          'Meno di 24 ore prima, o dopo le 14 del venerdì '
                          'per il lunedì (ora di Londra).',
                        ),
                        value: cancellations,
                        onChanged: busy
                            ? null
                            : (value) async {
                                await widget.settings.setCancellationAlerts(
                                  value,
                                );
                                if (mounted) {
                                  setState(() => cancellations = value);
                                }
                              },
                      ),
                    _legend(theme),
                    if (!widget.layer.zoneMatches)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${kIsWeb ? 'Il browser' : 'Il telefono'} non è nel '
                          'fuso $sembleZone: orari, disponibilità e '
                          'prenotazioni sono convertiti nell’ora '
                          '${kIsWeb ? 'del browser' : 'del telefono'}.',
                          key: const ValueKey('semble-zone'),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                  if (_singles() case final singles
                      when singles.isNotEmpty) ...[
                    _heading(theme, 'Disponibilità e blocchi singoli'),
                    for (final single in singles)
                      ListTile(
                        key: ValueKey('semble-block-${single.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          single.available
                              ? Icons.event_available
                              : Icons.event_busy,
                        ),
                        title: Text(single.label),
                        subtitle: Text(
                          '${single.available ? 'Disponibile' : 'Non disponibile'}'
                          '${single.fromTodo ? ' · da Todo' : ''} · '
                          'in Semble ${single.london}, ora di Londra',
                        ),
                        trailing: TextButton(
                          key: ValueKey('semble-remove-${single.id}'),
                          onPressed: busy ? null : () => _removeSingle(single),
                          child: const Text('Rimuovi'),
                        ),
                      ),
                  ],
                  ExpansionTile(
                    key: const ValueKey('semble-connection'),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    initiallyExpanded: !current.ready,
                    title: const Text('Collegamento'),
                    subtitle: const Text('User ID, cognome, stanza e chiave'),
                    children: [
                      TextField(
                        key: const ValueKey('semble-user-input'),
                        controller: userInput,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'User ID Semble',
                          helperText: 'Dal tuo profilo utente nell\'app Semble',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('semble-name-input'),
                        controller: nameInput,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Il tuo cognome in Semble',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('semble-room-input'),
                        controller: roomInput,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'ID stanza Semble (facoltativo)',
                          helperText:
                              'Serve per bloccare orari in Semble dal '
                              'Calendario',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('semble-key-input'),
                        controller: keyInput,
                        obscureText: obscured,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: current.maskedKey != null
                              ? 'Nuova chiave API (facoltativa)'
                              : 'Chiave API Semble',
                          suffixIcon: IconButton(
                            tooltip: obscured ? 'Mostra' : 'Nascondi',
                            onPressed: () =>
                                setState(() => obscured = !obscured),
                            icon: Icon(
                              obscured
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        key: const ValueKey('semble-save'),
                        onPressed: busy ? null : _saveAndCheck,
                        child: busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Verifica e salva'),
                      ),
                    ],
                  ),
                  // Not in the browser: the iCal feed's server sends no CORS
                  // headers; only the API key works there (build 326).
                  if (!kIsWeb)
                    ExpansionTile(
                      key: const ValueKey('semble-ical'),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 8),
                      initiallyExpanded:
                          !hasLink &&
                          widget.layer.failure == SembleFailure.rejected,
                      title: const Text('Riserva senza chiave'),
                      subtitle: Text(
                        hasLink
                            ? 'Link iCal salvato'
                            : 'Link iCal di Semble, per le visite',
                      ),
                      children: [
                        TextField(
                          key: const ValueKey('semble-ical-input'),
                          controller: icalInput,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: hasLink
                                ? 'Nuovo link iCal (facoltativo)'
                                : 'Link iCal (https:// o webcal://)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton(
                              key: const ValueKey('semble-ical-save'),
                              onPressed: busy ? null : _saveLink,
                              child: const Text('Salva link'),
                            ),
                            if (hasLink)
                              TextButton(
                                key: const ValueKey('semble-ical-delete'),
                                onPressed: busy ? null : _deleteLink,
                                child: const Text('Elimina link'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  if (status != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        status!,
                        key: const ValueKey('semble-status'),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _heading(ThemeData theme, String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Text(
      text,
      style: theme.textTheme.titleSmall?.copyWith(
        color: theme.colorScheme.primary,
      ),
    ),
  );

  String _summary() {
    final layer = widget.layer;
    String when(DateTime at) =>
        '${formatInstant(at, 'd MMM', yearSuffix: ' y')} alle ${clockLabel(at)}';
    final parts = <String>[
      if (layer.failure case final failure? when failure != SembleFailure.noKey)
        SembleException(failure).message,
    ];
    if (layer.first case final first? when layer.last != null) {
      final rules =
          '${layer.ruleCount} regole, dal ${shortDayLabel(first)} '
          'al ${shortDayLabel(layer.last!)}';
      final saved = layer.rulesSavedAt;
      parts.add(switch ((layer.rulesFromCache, saved)) {
        (false, final at?) => '$rules · lette alle ${clockLabel(at)}',
        (true, final at?) => '$rules · ultima lettura il ${when(at)}',
        _ => '$rules · da una lettura precedente',
      });
    }
    final count = layer.bookingCount;
    final bookingsAt = layer.bookingsSavedAt;
    switch (layer.bookingsSource) {
      case SembleBookingsSource.api when count > 0:
        parts.add('$count prenotazioni tue nelle prossime 4 settimane');
      case SembleBookingsSource.ical when bookingsAt != null:
        parts.add(
          '$count visite dal link iCal, lette alle ${clockLabel(bookingsAt)}',
        );
      case SembleBookingsSource.google:
        parts.add(
          layer.googleCalendarVisible == false
              ? 'Calendario Google «Semble» assente o nascosto: le visite '
                    'non compaiono'
              : 'visite dal calendario Google «Semble» (aggiornato ogni 30 '
                    'minuti)',
        );
      default:
    }
    if (layer.icalFailure case final failure?) {
      parts.add(SembleIcalException(failure).message);
    }
    return parts.isEmpty ? 'Non ancora letta' : parts.join(' · ');
  }

  Widget _legend(ThemeData theme) {
    final scheme = theme.colorScheme;
    Widget item(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: scheme.outlineVariant),
          ),
        ),
        const SizedBox(width: 6),
        Text(label),
      ],
    );
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        item(SemblePalette.legendAvailable(scheme), 'Prenotabile'),
        item(SemblePalette.legendOpen(scheme), 'Aperto, non prenotabile'),
        item(
          SemblePalette.legendUnavailable(scheme),
          'Non disponibile (righe)',
        ),
      ],
    );
  }
}

/// A one-off availability or block shown in Settings (build 323).
final class _SembleSingle {
  const _SembleSingle({
    required this.id,
    required this.available,
    required this.start,
    required this.end,
    required this.label,
    required this.london,
    required this.fromTodo,
  });

  factory _SembleSingle.fromRule(SembleRule rule, {required bool fromTodo}) {
    DateTime at(CivilDate day, int minute) => londonWallClock(
      DateTime.utc(day.year, day.month, day.day).add(Duration(minutes: minute)),
    ).toLocal();
    final lastDay = rule.endDate ?? rule.startDate;
    final start = at(rule.startDate, rule.startMinute);
    final end = at(lastDay, rule.endMinute);
    final dayEnd = lastDay == rule.startDate
        ? end
        : at(rule.startDate, rule.endMinute);
    final range = lastDay == rule.startDate
        ? dayOfLabel(start)
        : '${dayOfLabel(start)} – ${dayOfLabel(end)}';
    return _SembleSingle(
      id: rule.id,
      available: !rule.unavailability,
      start: start,
      end: end,
      label: '$range · ${clockLabel(start)}–${clockLabel(dayEnd)}',
      london: '${_hm(rule.startMinute)}–${_hm(rule.endMinute)}',
      fromTodo: fromTodo,
    );
  }

  factory _SembleSingle.fromTodo(SembleTodoBlock block) {
    return _SembleSingle(
      id: block.id,
      available: block.available,
      start: block.start,
      end: block.end,
      label:
          '${dayOfLabel(block.start)} · '
          '${clockLabel(block.start)}–${clockLabel(block.end)}',
      london: '${block.startTime}–${block.endTime}',
      fromTodo: true,
    );
  }

  static String _hm(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:'
      '${(minute % 60).toString().padLeft(2, '0')}';

  final String id;
  final bool available;
  final DateTime start;
  final DateTime end;
  final String label;
  final String london;
  final bool fromTodo;
}
