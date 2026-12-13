import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/editor_drafts.dart';
import '../data/task_repository.dart';
import '../domain/link_inventory.dart';
import '../domain/link_syntax.dart';
import '../domain/text_fold.dart';
import 'app_undo.dart';
import 'task_link_dialog.dart';

class LinkInventoryView extends StatefulWidget {
  const LinkInventoryView(this.repository, {super.key});
  final TaskRepository repository;

  @override
  State<LinkInventoryView> createState() => _LinkInventoryViewState();
}

class _LinkInventoryViewState extends State<LinkInventoryView> {
  late final links = widget.repository.watchLinks();
  final search = TextEditingController();
  String? service;
  bool includeCompleted = true;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  bool running = false;
  static const draftId = 'link-inventory';
  late final drafts = EditorDrafts(widget.repository.db);
  Map<String, dynamic>? checkpoint;
  @override
  void initState() {
    super.initState();
    _loadCheckpoint();
  }

  Future<void> _loadCheckpoint() async {
    try {
      final saved = await drafts.read(draftId);
      if (saved != null &&
          (saved['offset'] is! int ||
              saved['query'] is! String ||
              saved['cursor'] is! String ||
              saved['completed'] is! bool ||
              (saved['service'] != null && saved['service'] is! String))) {
        throw const FormatException();
      }
      if (mounted && !running) setState(() => checkpoint = saved);
    } on Object {
      if (mounted) _error('Ripresa non disponibile.');
    }
  }

  String _identity(LinkOccurrence l) => sha256
      .convert(
        utf8.encode(
          jsonEncode([l.source.id, l.source.field.name, l.start, l.url]),
        ),
      )
      .toString();
  Future<void> _resume(List<LinkOccurrence> all) async {
    final saved = checkpoint!;
    final query = foldForSearch(saved['query'] as String);
    final queue = all
        .where(
          (l) =>
              (saved['completed'] == true || !l.source.completed) &&
              (saved['service'] == null || l.service == saved['service']) &&
              l.searchText.contains(query),
        )
        .toList();
    final index = queue.indexWhere((l) => _identity(l) == saved['cursor']);
    if (index < 0) {
      _error(
        'Il link è cambiato. Riavvia la sostituzione dai risultati aggiornati.',
      );
      return;
    }
    setState(() {
      service = saved['service'] as String?;
      includeCompleted = saved['completed'] == true;
      search.text = saved['query'] as String;
    });
    await _edit(
      queue.sublist(index),
      guided: true,
      offset: saved['offset'] as int,
    );
  }

  Future<void> _open(String url) async {
    try {
      final uri = Uri.parse(normalizeWebUrl(url));
      if ((uri.isScheme('https') || uri.isScheme('http')) &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } on Object {
      /* The original URL can still be copied. */
    }
    if (mounted) _error('Impossibile aprire il collegamento.');
  }

  void _error(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _edit(
    List<LinkOccurrence> queue, {
    bool guided = false,
    bool sameForAll = false,
    int offset = 0,
  }) async {
    if (running) return;
    running = true;
    FocusScope.of(context).unfocus();
    // Original and final text of every field changed in this run, for undo.
    final changes = <(LinkField, String), (LinkSource, String)>{};
    ({String url, String label})? shared;
    try {
      // The inventory emits each field in textual order. Keep its exact updated
      // contents and adjust offsets only for edits made in this session.
      LinkSource? original;
      late LinkSource current;
      for (final (index, item) in queue.indexed) {
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        if (!identical(original, item.source)) {
          original = item.source;
          current = item.source;
        }
        final shift = current.text.length - item.source.text.length;
        final link = LinkOccurrence(
          current,
          item.start + shift,
          item.end + shift,
          item.url,
          item.label,
          item.service,
        );
        if (guided) {
          final saved = {
            'query': search.text.trim(),
            'service': service,
            'completed': includeCompleted,
            'cursor': _identity(link),
            'offset': offset + index,
          };
          await drafts.write(draftId, saved);
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
          checkpoint = saved;
        }
        var skipped = false;
        // Replacing everywhere keeps each link's own name unless one is given.
        final reused = shared == null
            ? null
            : (
                url: shared.url,
                label: shared.label.isEmpty ? link.label ?? '' : shared.label,
              );
        final asked =
            reused ??
            await showDialog<({String url, String label})>(
              context: context,
              builder: (dialog) => TaskLinkDialog(
                progress: guided
                    ? '${link.service} · ${offset + index + 1} di ${offset + queue.length}'
                    : null,
                details: guided
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            markdownToPlainText(current.title),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            [
                              if (current.project.isNotEmpty)
                                markdownToPlainText(current.project),
                              current.field.caption,
                              if (current.completed) 'Completata',
                            ].join(' · '),
                            style: Theme.of(dialog).textTheme.bodySmall,
                          ),
                          if (current.field == LinkField.notes)
                            Text(
                              _excerpt(link),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          TextButton.icon(
                            onPressed: () => _open(link.url),
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('Apri originale'),
                          ),
                        ],
                      )
                    : null,
                onSkip: guided
                    ? () {
                        skipped = true;
                        Navigator.pop(dialog);
                      }
                    : null,
                initialUrl: link.url,
                selectedText: link.label == friendlyLinkLabel(link.url)
                    ? null
                    : link.label,
              ),
            );
        if (!mounted) return;
        if (skipped) continue;
        if (asked == null) return;
        if (sameForAll) shared ??= asked;
        final text = link.replace(asked.url, asked.label);
        if (text == current.text) continue;
        final changed = await widget.repository.replaceLink(
          link,
          asked.url,
          asked.label,
        );
        if (!mounted) return;
        if (!changed) {
          _error('Il testo è cambiato. Riapri il link.');
          return;
        }
        final key = (current.field, current.id);
        changes[key] = (changes[key]?.$1 ?? current, text);
        current = LinkSource(
          current.id,
          current.field,
          text,
          current.field == LinkField.notes ? current.title : text,
          current.project,
          current.completed,
        );
      }
      if (guided) {
        await drafts.remove(draftId);
        checkpoint = null;
      }
    } on Object {
      if (mounted) _error('Salvataggio non riuscito. Riprova.');
      return;
    } finally {
      running = false;
      if (mounted && guided) setState(() {});
      if (mounted && changes.isNotEmpty) _offerUndo(changes.values.toList());
    }
  }

  /// One undo for the whole run: each field goes back to its text before the
  /// first replacement, only if nobody changed it since (build 380).
  void _offerUndo(List<(LinkSource, String)> changes) {
    final count = changes.length;
    AppUndo.show(
      context,
      message: count == 1
          ? 'Link sostituito'
          : 'Link sostituiti in $count testi',
      undo: () async {
        var failed = false;
        for (final (source, text) in changes.reversed) {
          final ok = await widget.repository.setLinkSourceText(
            source,
            expected: text,
            value: source.text,
          );
          failed |= !ok;
        }
        if (failed && mounted) {
          _error('Alcuni testi sono cambiati e non sono stati ripristinati.');
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: service == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && service != null) {
        setState(() {
          service = null;
          search.clear();
        });
      }
    },
    child: Scaffold(
      appBar: AppBar(
        leading: service == null
            ? null
            : BackButton(onPressed: () => Navigator.maybePop(context)),
        title: const Text('Link per servizio'),
        actions: [
          PopupMenuButton<bool>(
            tooltip: 'Filtri link',
            icon: Icon(
              includeCompleted ? Icons.filter_list : Icons.filter_list_alt,
            ),
            onSelected: (v) => setState(() => includeCompleted = v),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: !includeCompleted,
                checked: includeCompleted,
                child: const Text('Includi attività completate'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Servizio, URL, attività o progetto',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Cancella ricerca',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(search.clear),
                        ),
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<LinkOccurrence>>(
                stream: links,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Text('Impossibile leggere i link.'),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return _results(snapshot.requireData);
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _results(List<LinkOccurrence> all) {
    final query = foldForSearch(search.text.trim());
    final counts = <String, int>{};
    final matches = <LinkOccurrence>[];
    for (final link in all) {
      if (!includeCompleted && link.source.completed) continue;
      if (query.isNotEmpty && !link.searchText.contains(query)) continue;
      counts.update(link.service, (n) => n + 1, ifAbsent: () => 1);
      if (service == null || service == link.service) matches.add(link);
    }
    final groups = counts.keys.toList()
      ..sort((a, b) {
        final order = counts[b]!.compareTo(counts[a]!);
        return order == 0 ? a.compareTo(b) : order;
      });
    if (service != null &&
        !running &&
        !all.any(
          (l) =>
              l.service == service && (includeCompleted || !l.source.completed),
        )) {
      // The last link of this service was replaced: back to the services.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && service != null && !running) {
          setState(() => service = null);
        }
      });
    }
    final overview = service == null && query.isEmpty;
    final rows = groupSameUrl(matches);
    return Column(
      children: [
        ListTile(
          dense: true,
          title: Text(
            service ??
                (overview
                    ? groups.isEmpty
                          ? 'Servizi'
                          : (groups.length == 1
                                ? '1 servizio'
                                : '${groups.length} servizi')
                    : 'Risultati'),
          ),
          trailing: matches.isEmpty
              ? null
              : Text(
                  '${matches.length} link',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
        ),
        if (checkpoint != null)
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _resume(all),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Riprendi sostituzione'),
                ),
              ),
              IconButton(
                tooltip: 'Dimentica avanzamento',
                icon: const Icon(Icons.close),
                onPressed: () async {
                  await drafts.remove(draftId);
                  if (mounted) setState(() => checkpoint = null);
                },
              ),
            ],
          ),
        if (!overview && matches.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _edit(matches, guided: true),
              icon: const Icon(Icons.find_replace),
              label: const Text('Sostituzione guidata'),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: matches.isEmpty
              ? Center(
                  child: Text(
                    all.isEmpty
                        ? 'Nessun link web salvato'
                        : 'Nessun link con questi filtri',
                  ),
                )
              : ListView.builder(
                  key: ValueKey((service, query)),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: overview ? groups.length : rows.length,
                  itemBuilder: (context, index) {
                    if (!overview) return _row(rows[index]);
                    final group = groups[index];
                    return ListTile(
                      title: Text(group),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${counts[group]}'),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      onTap: () => setState(() => service = group),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _excerpt(LinkOccurrence link) {
    final text = link.source.text;
    final before = markdownToPlainText(
      text.substring((link.start - 45).clamp(0, link.start), link.start),
    );
    final after = markdownToPlainText(
      text.substring(link.end, (link.end + 45).clamp(link.end, text.length)),
    );
    return '${link.start > 45 ? '…' : ''}$before〔${link.label ?? link.service}〕$after${link.end + 45 < text.length ? '…' : ''}'
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Long press: the full address and, for a grouped row, every place that
  /// holds it (build 381).
  Future<void> _showUrl(List<LinkOccurrence> same) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(same.first.service),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(same.first.url),
            if (same.length > 1) ...[
              const SizedBox(height: 12),
              Text(
                'In ${same.length} punti',
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
              for (final (index, link) in same.indexed)
                ListTile(
                  key: ValueKey('link-place-$index'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    markdownToPlainText(link.source.title),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (link.source.project.isNotEmpty)
                        markdownToPlainText(link.source.project),
                      link.source.field.caption,
                      if (link.source.completed) 'Completata',
                    ].join(' · '),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Chiudi'),
        ),
      ],
    ),
  );

  /// One row per address: the same URL saved in several places shows once,
  /// with how many times, and is replaced everywhere in one go.
  Widget _row(List<LinkOccurrence> same) {
    final link = same.first;
    final source = link.source;
    final contextText = [
      link.service,
      if (same.length > 1)
        '${same.length} volte'
      else ...[
        if (source.project.isNotEmpty) markdownToPlainText(source.project),
        source.field.caption,
        if (source.completed) 'Completata',
      ],
    ].join(' · ');
    return ListTile(
      title: Text(
        markdownToPlainText(source.title),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(contextText),
          if (same.length == 1 &&
              source.field == LinkField.notes &&
              (link.start > 0 || link.end < source.text.length))
            Text(_excerpt(link), maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            link.label ??
                Uri.tryParse(normalizeWebUrl(link.url))?.host ??
                link.service,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
      trailing: IconButton(
        tooltip: same.length == 1 ? 'Sostituisci link' : 'Sostituisci ovunque',
        icon: const Icon(Icons.edit_outlined),
        onPressed: () => _edit(same, sameForAll: same.length > 1),
      ),
      onTap: () => _open(link.url),
      onLongPress: () => _showUrl(same),
    );
  }
}
