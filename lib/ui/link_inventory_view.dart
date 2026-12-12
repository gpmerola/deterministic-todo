import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/task_repository.dart';
import '../domain/link_inventory.dart';
import '../domain/link_syntax.dart';
import '../domain/text_fold.dart';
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

  Future<void> _edit(List<LinkOccurrence> queue, {bool guided = false}) async {
    if (running) return;
    running = true;
    FocusScope.of(context).unfocus();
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
        var skipped = false;
        final result = await showDialog<({String url, String label})>(
          context: context,
          builder: (dialog) => TaskLinkDialog(
            progress: guided
                ? '${link.service} · ${index + 1} di ${queue.length}'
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
        if (result == null) return;
        final text = link.replace(result.url, result.label);
        if (text == current.text) continue;
        final changed = await widget.repository.replaceLink(
          link,
          result.url,
          result.label,
        );
        if (!mounted) return;
        if (!changed) {
          _error('Il testo è cambiato. Riapri il link.');
          return;
        }
        current = LinkSource(
          current.id,
          current.field,
          text,
          current.field == LinkField.notes ? current.title : text,
          current.project,
          current.completed,
        );
      }
    } on Object {
      if (mounted) _error('Salvataggio non riuscito. Riprova.');
    } finally {
      running = false;
    }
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
            SwitchListTile(
              dense: true,
              title: const Text('Includi attività completate'),
              value: includeCompleted,
              onChanged: (value) => setState(() => includeCompleted = value),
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
    final overview = service == null && query.isEmpty;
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
                  itemCount: overview ? groups.length : matches.length,
                  itemBuilder: (context, index) {
                    if (!overview) return _row(matches[index]);
                    final group = groups[index];
                    return ListTile(
                      title: Text(group),
                      subtitle: LinearProgressIndicator(
                        value: counts[group]! / matches.length,
                      ),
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
    final before = text.substring(
      (link.start - 45).clamp(0, link.start),
      link.start,
    );
    final after = text.substring(
      link.end,
      (link.end + 45).clamp(link.end, text.length),
    );
    return '${link.start > 45 ? '…' : ''}$before〔${link.label ?? link.service}〕$after${link.end + 45 < text.length ? '…' : ''}'
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Widget _row(LinkOccurrence link) {
    final source = link.source;
    final contextText = [
      link.service,
      if (source.project.isNotEmpty) markdownToPlainText(source.project),
      source.field.caption,
      if (source.completed) 'Completata',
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
          if (source.field == LinkField.notes &&
              (link.start > 0 || link.end < source.text.length))
            Text(_excerpt(link), maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            [if (link.label != null) link.label!, link.url].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
      trailing: const Icon(
        Icons.edit_outlined,
        semanticLabel: 'Sostituisci link',
      ),
      onTap: () => _edit([link]),
    );
  }
}
