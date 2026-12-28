import 'dart:convert';

import 'project_card.dart';

/// Title-only suggestions. No notes, fuzzy substring matches or remote lookup.
class CardIndex {
  CardIndex._(this._entries, this._until);
  static const key = 'sb_index:v1';
  final List<_Entry> _entries;
  final int _until;

  static CardIndex? decode(String? raw) {
    if (raw == null || raw.length > 16384) return null;
    try {
      final value = jsonDecode(raw);
      if (value case {
        'until': final int until,
        'cards': final List<dynamic> cards,
      }) {
        if (cards.length > 100) return null;
        final entries = <_Entry>[];
        final seen = <String>{};
        for (final item in cards) {
          if (item case {'doc': final String id, 'title': final String title}) {
            final card = ProjectCard.fromId(id);
            if (card == null || !seen.add(id) || title.length > 320) continue;
            final words = _words(title);
            if (words.isNotEmpty) entries.add(_Entry(card, title, words));
          }
        }
        return CardIndex._(entries, until);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  List<({ProjectCard card, String title})> suggest(
    String task, {
    required DateTime now,
    String? exclude,
  }) {
    if (now.millisecondsSinceEpoch >= _until) return const [];
    final words = _words(task);
    if (words.isEmpty) return const [];
    final matches = <(_Entry, int)>[];
    for (final entry in _entries) {
      if (entry.card.id == exclude) continue;
      final common = entry.words.intersection(words);
      if (common.isEmpty) continue;
      // A lone word must be specific to this card across the whole index.
      if (common.length == 1) {
        final word = common.single;
        if (word.length < 6 && !entry.acronyms.contains(word)) continue;
        if (_entries.any(
          (other) => other != entry && other.words.contains(word),
        )) {
          continue;
        }
      }
      matches.add((entry, common.length));
    }
    matches.sort((a, b) {
      final count = b.$2.compareTo(a.$2);
      if (count != 0) return count;
      final specificity = a.$1.words.length.compareTo(b.$1.words.length);
      if (specificity != 0) return specificity;
      final name = a.$1.title.compareTo(b.$1.title);
      return name != 0 ? name : a.$1.card.id.compareTo(b.$1.card.id);
    });
    return [
      for (final (entry, _) in matches.take(3))
        (card: entry.card, title: entry.title),
    ];
  }
}

class _Entry {
  _Entry(this.card, this.title, this.words);
  final ProjectCard card;
  final String title;
  final Set<String> words;
  late final acronyms = RegExp(
    r'\b[A-Z]{3,5}\b',
  ).allMatches(title).map((m) => m[0]!.toLowerCase()).toSet();
}

const _ignore = {
  'area',
  'progetto',
  'progetti',
  'entro',
  'con',
  'del',
  'dei',
  'della',
  'delle',
  'degli',
  'dello',
  'dall',
  'dalla',
  'dal',
  'per',
  'alla',
  'alle',
  'nel',
  'nella',
  'sul',
  'sulla',
  'gli',
  'che',
  'una',
  'uno',
  'tra',
  'senza',
  'anche',
  'dopo',
  'prima',
  'fine',
  'anno',
  'scadenza',
  'aggiornare',
  'controllare',
  'verificare',
  'fare',
  'inviare',
  'rispondere',
  'chiamare',
  'preparare',
  'documenti',
  'scheda',
  'revisione',
  'attivare',
  'email',
  'the',
  'and',
  'for',
  'with',
  'from',
  'com',
  'gennaio',
  'febbraio',
  'marzo',
  'aprile',
  'maggio',
  'giugno',
  'luglio',
  'agosto',
  'settembre',
  'ottobre',
  'novembre',
  'dicembre',
};

Set<String> _words(String input) {
  final text = input
      .toLowerCase()
      .replaceAll(RegExp(r'https?://\S+'), ' ')
      .replaceAll('à', 'a')
      .replaceAll(RegExp('[èé]'), 'e')
      .replaceAll('ì', 'i')
      .replaceAll('ò', 'o')
      .replaceAll('ù', 'u');
  return RegExp('[a-z][a-z0-9]{2,}')
      .allMatches(text)
      .map((m) => m[0]!)
      .where((word) => !_ignore.contains(word))
      .toSet();
}
