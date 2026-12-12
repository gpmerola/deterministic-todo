import 'link_syntax.dart';
import 'text_fold.dart';

/// Additional search terms for services whose name differs from their URL.
List<String> serviceUrlTerms(String query) =>
    switch (foldForSearch(query.trim())) {
      'gpt' || 'chatgpt' || 'chat gpt' => ['chat.openai.com', 'chatgpt.com'],
      'gemini' => ['bard.google.com', 'g.co/gemini/'],
      'google doc' || 'google docs' => ['docs.google.com/document/'],
      'google sheets' => ['docs.google.com/spreadsheets/'],
      'google slides' => ['docs.google.com/presentation/'],
      'google forms' => ['docs.google.com/forms/'],
      'google drive' => ['drive.google.com'],
      'amazon' => ['amzn.to/', 'amzn.eu/', 'a.co/'],
      _ => const [],
    };

String linkService(Uri uri) {
  final host = linkHost(uri);
  bool within(String domain) => host == domain || host.endsWith('.$domain');
  if (within('chatgpt.com') || host == 'chat.openai.com') return 'ChatGPT';
  if (within('claude.ai') || host == 'claude.com') return 'Claude';
  if (host == 'gemini.google.com' ||
      host == 'bard.google.com' ||
      (host == 'g.co' && uri.path.startsWith('/gemini/'))) {
    return 'Gemini';
  }
  if (host == 'docs.google.com') {
    return switch (uri.path.split('/').elementAtOrNull(1)) {
      'document' => 'Google Docs',
      'spreadsheets' => 'Google Sheets',
      'presentation' => 'Google Slides',
      'forms' => 'Google Forms',
      _ => host,
    };
  }
  if (host == 'drive.google.com') return 'Google Drive';
  if (host == 'amzn.to' ||
      host == 'amzn.eu' ||
      host == 'a.co' ||
      _amazon.hasMatch(host)) {
    return 'Amazon';
  }
  return host;
}

final _amazon = RegExp(
  r'(^|\.)amazon\.(com|it|co\.uk|de|fr|es|ca|com\.au|co\.jp|in|nl|se|pl|com\.br|com\.mx|ae|sg|sa|com\.tr|be|ie)$',
);

enum LinkField {
  title('Titolo'),
  notes('Note'),
  project('Progetto'),
  section('Sezione');

  const LinkField(this.caption);
  final String caption;
}

class LinkSource {
  const LinkSource(
    this.id,
    this.field,
    this.text,
    this.title,
    this.project,
    this.completed,
  );
  final String id, text, title, project;
  final LinkField field;
  final bool completed;

  Iterable<LinkOccurrence> links() sync* {
    var offset = 0;
    for (final match in markdownLinkPattern.allMatches(text)) {
      yield* _plain(offset, match.start);
      final uri = Uri.tryParse(match[2]!);
      if (uri != null && uri.host.isNotEmpty) {
        yield LinkOccurrence(
          this,
          match.start,
          match.end,
          match[2]!,
          match[1],
          linkService(uri),
        );
      }
      offset = match.end;
    }
    yield* _plain(offset, text.length);
  }

  Iterable<LinkOccurrence> _plain(int from, int to) sync* {
    for (final match in plainLinkPattern.allMatches(text.substring(from, to))) {
      var raw = match[0]!.replaceFirst(_trailing, '');
      while (raw.endsWith(')') &&
          ')'.allMatches(raw).length > '('.allMatches(raw).length) {
        raw = raw.substring(0, raw.length - 1);
      }
      final uri = Uri.tryParse(normalizeWebUrl(raw));
      if (uri == null || uri.host.isEmpty) continue;
      final start = from + match.start;
      yield LinkOccurrence(
        this,
        start,
        start + raw.length,
        raw,
        null,
        linkService(uri),
      );
    }
  }
}

final _trailing = RegExp(r'[.,;:!?\]]+$');

class LinkOccurrence {
  LinkOccurrence(
    this.source,
    this.start,
    this.end,
    this.url,
    this.label,
    this.service,
  );
  final LinkSource source;
  final int start, end;
  final String url, service;
  final String? label;

  late final searchText = foldForSearch(
    [service, url, label ?? '', source.title, source.project].join(' '),
  );

  String replace(String address, String name) {
    final replacement = name.isEmpty && label == null
        ? address
        : '[${name.isEmpty ? friendlyLinkLabel(address) : name}]($address)';
    return source.text.replaceRange(start, end, replacement);
  }
}
