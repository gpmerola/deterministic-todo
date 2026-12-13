import 'link_syntax.dart';
import 'text_fold.dart';

/// A web service known by name. The one list the link inventory and the
/// task search share (build 380): a service added here is grouped under its
/// name in "Link per servizio" and found by its name in the search.
class WebService {
  const WebService(
    this.name, {
    required this.matches,
    this.aliases = const [],
    this.urlTerms = const [],
  });

  final String name;

  /// What a user types for it, folded: "chat gpt" for ChatGPT.
  final List<String> aliases;

  /// Fragments of its URLs the search adds when the name itself does not
  /// appear in them.
  final List<String> urlTerms;

  /// Whether [uri], whose host is [host], belongs to this service.
  final bool Function(Uri uri, String host) matches;
}

bool _within(String host, String domain) =>
    host == domain || host.endsWith('.$domain');

final knownWebServices = <WebService>[
  WebService(
    'ChatGPT',
    aliases: const ['gpt', 'chatgpt', 'chat gpt'],
    urlTerms: const ['chat.openai.com', 'chatgpt.com'],
    matches: (_, host) =>
        _within(host, 'chatgpt.com') || host == 'chat.openai.com',
  ),
  WebService(
    'Claude',
    matches: (_, host) => _within(host, 'claude.ai') || host == 'claude.com',
  ),
  WebService(
    'Gemini',
    aliases: const ['gemini'],
    urlTerms: const ['bard.google.com', 'g.co/gemini/'],
    matches: (uri, host) =>
        host == 'gemini.google.com' ||
        host == 'bard.google.com' ||
        (host == 'g.co' && uri.path.startsWith('/gemini/')),
  ),
  for (final (name, path) in const [
    ('Google Docs', 'document'),
    ('Google Sheets', 'spreadsheets'),
    ('Google Slides', 'presentation'),
    ('Google Forms', 'forms'),
  ])
    WebService(
      name,
      aliases: [foldForSearch(name), if (name == 'Google Docs') 'google doc'],
      urlTerms: ['docs.google.com/$path/'],
      matches: (uri, host) =>
          host == 'docs.google.com' &&
          uri.path.split('/').elementAtOrNull(1) == path,
    ),
  WebService(
    'Google Drive',
    aliases: const ['google drive'],
    urlTerms: const ['drive.google.com'],
    matches: (_, host) => host == 'drive.google.com',
  ),
  WebService(
    'Amazon',
    aliases: const ['amazon'],
    urlTerms: const ['amzn.to/', 'amzn.eu/', 'a.co/'],
    matches: (_, host) =>
        host == 'amzn.to' ||
        host == 'amzn.eu' ||
        host == 'a.co' ||
        _amazon.hasMatch(host),
  ),
];

/// Additional search terms for services whose name differs from their URL.
List<String> serviceUrlTerms(String query) {
  final folded = foldForSearch(query.trim());
  for (final service in knownWebServices) {
    if (service.aliases.contains(folded)) return service.urlTerms;
  }
  return const [];
}

/// The service a link belongs to: a known name, or else its host.
String linkService(Uri uri) {
  final host = linkHost(uri);
  for (final service in knownWebServices) {
    if (service.matches(uri, host)) return service.name;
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

/// [links] grouped by address, in order of first appearance. Each group keeps
/// the inventory order, so links of one text stay consecutive and in textual
/// order, as a replacement run needs.
List<List<LinkOccurrence>> groupSameUrl(List<LinkOccurrence> links) {
  final groups = <String, List<LinkOccurrence>>{};
  for (final link in links) {
    groups.putIfAbsent(normalizeWebUrl(link.url), () => []).add(link);
  }
  return groups.values.toList();
}
