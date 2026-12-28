import 'dart:convert';

/// A reference to a Google document. Never launch a URL from storage directly.
class ProjectCard {
  const ProjectCard._(this.id);

  static const prefix = 'sb_card:project:';
  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,256}$');
  static final _path = RegExp(
    r'^/document/(?:u/\d+/)?d/([a-zA-Z0-9_-]{1,256})(?:/(?:edit|view|preview|copy)?)?$',
  );

  final String id;
  Uri get uri => Uri.https('docs.google.com', '/document/d/$id/edit');
  String encode() => jsonEncode({'doc': id});

  static ProjectCard? fromId(String id) =>
      _id.hasMatch(id) ? ProjectCard._(id) : null;

  static ProjectCard? fromLink(String link) {
    final uri = Uri.tryParse(link.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.authority != 'docs.google.com') {
      return null;
    }
    final match = _path.firstMatch(uri.path);
    return match == null ? null : ProjectCard._(match[1]!);
  }

  static ProjectCard? decode(String? value) {
    if (value == null) return null;
    try {
      if (jsonDecode(value) case {'doc': final String id}) {
        return fromId(id);
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
