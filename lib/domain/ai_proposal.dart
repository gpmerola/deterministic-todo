/// What the assistant proposes and the user accepts, changes or refuses.
/// A proposal is a task with status [TaskStatus.proposed]: it lives only in
/// the «Proposte» section. See docs/architecture/EMAIL_TASKS.md.
library;

import 'email_draft.dart';
import 'task.dart';

bool isProposal(String status) => status == TaskStatus.proposed.name;

/// Lines the script writes in the notes (`create_` in
/// tools/email-tasks/Code.js).
const proposedEventPrefix = 'Appuntamento: ';
const memoryTextPrefix = 'Nuovo testo: ';
const memoryOldPrefix = 'Al posto di: ';
const _hidden = [
  'Da: ',
  'Second Brain: ',
  proposedEventPrefix,
  memoryTextPrefix,
  memoryOldPrefix,
];

/// The words of a proposal worth reading at a glance.
String proposalSummary(String? notes) => (notes ?? '')
    .split('\n')
    .map((line) => line.trim())
    .where(
      (line) =>
          line.isNotEmpty &&
          line != emailDraftReadyNote &&
          !line.startsWith('[') &&
          !_hidden.any(line.startsWith),
    )
    .join(' ');

String? _line(String? notes, String prefix) => (notes ?? '')
    .split('\n')
    .where((line) => line.startsWith(prefix))
    .map((line) => line.substring(prefix.length).trim())
    .where((line) => line.isNotEmpty)
    .firstOrNull;

/// An appointment named in an email, in the phone's local time.
final class ProposedEvent {
  const ProposedEvent({
    required this.start,
    required this.end,
    required this.title,
    this.location,
  });

  final DateTime start, end;
  final String title;
  final String? location;

  static final _pattern = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})-(\d{2}):(\d{2}) · ([^·]+)(?: · (.+))?$',
  );

  /// Null when there is none, or the line is not exactly as written.
  static ProposedEvent? of(String? notes) {
    final match = _pattern.firstMatch(_line(notes, proposedEventPrefix) ?? '');
    if (match == null) return null;
    final [y, mo, d, h, mi, eh, em] = [
      for (var i = 1; i <= 7; i++) int.parse(match[i]!),
    ];
    final start = DateTime(y, mo, d, h, mi);
    final end = DateTime(y, mo, d, eh, em);
    // DateTime rolls impossible values over: 31 February is not a date.
    if (start.month != mo || start.day != d || h > 23 || eh > 23) return null;
    if (mi > 59 || em > 59 || !end.isAfter(start)) return null;
    return ProposedEvent(
      start: start,
      end: end,
      title: match[8]!.trim(),
      location: match[9]?.trim(),
    );
  }
}

/// A fact to write in a document of the Second Brain. The app never writes
/// there: accepting copies the text and opens the document.
final class MemoryUpdate {
  const MemoryUpdate({required this.text, this.replaces, this.document});

  final String text;
  final String? replaces;
  final Uri? document;

  static final _link = RegExp(
    r'\[Apri documento\]\((https://drive\.google\.com/open\?id=[\w-]+)\)',
  );

  static MemoryUpdate? of(String? notes) {
    final text = _line(notes, memoryTextPrefix);
    if (text == null) return null;
    final link = _link.firstMatch(notes!)?[1];
    return MemoryUpdate(
      text: text,
      replaces: _line(notes, memoryOldPrefix),
      document: link == null ? null : Uri.parse(link),
    );
  }
}
