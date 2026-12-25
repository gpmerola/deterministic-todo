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

/// A row for the REGISTRO PROVE sheet, its cells split by « | » (`proof_`).
const memoryRowPrefix = 'Riga di registro: ';

/// The page written the evening before a meeting (`brief_`).
const _themePrefix = 'Tema: ';
const _pendingPrefix = 'In sospeso: ';
const _askPrefix = 'Da chiedere: ';
const _sourcesPrefix = 'Fonti: ';
const _hidden = [
  memoryRowPrefix,
  _pendingPrefix,
  _askPrefix,
  _sourcesPrefix,
  'Da: ',
  'Second Brain: ',
  proposedEventPrefix,
  memoryTextPrefix,
  memoryOldPrefix,
];

/// Written by the script as «Scadenza indicata: 07/01/2027»; other words are
/// left in the summary.
const _deadlinePrefix = 'Scadenza indicata: ';
final _deadline = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$');

CivilDate? proposalDeadline(String? notes) {
  final match = _deadline.firstMatch(_line(notes, _deadlinePrefix) ?? '');
  if (match == null) return null;
  final [d, m, y] = [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
  final date = DateTime(y, m, d);
  return date.month == m && date.day == d ? CivilDate(y, m, d) : null;
}

/// The deadline as the email words it, when it is not a sure day.
String? proposalDeadlineWords(String? notes) =>
    proposalDeadline(notes) == null ? _line(notes, _deadlinePrefix) : null;

/// What the assistant wrote after days without an answer (`reminder_`).
bool isReminder(String? notes) =>
    (notes ?? '').startsWith('Nessuna risposta dal');

/// First what expires sooner, then the newest.
List<T> byDeadline<T>(List<T> rows, String? Function(T row) notes) {
  final keyed = [
    for (final (index, row) in rows.indexed)
      (row, proposalDeadline(notes(row))?.toString() ?? '9999', index),
  ]..sort((a, b) => a.$2 == b.$2 ? a.$3 - b.$3 : a.$2.compareTo(b.$2));
  return [for (final (row, _, _) in keyed) row];
}

/// The words of a proposal worth reading at a glance; [deadline] false
/// where it is shown apart.
String proposalSummary(String? notes, {bool deadline = true}) => (notes ?? '')
    .split('\n')
    .map((line) => line.trim())
    .where(
      (line) =>
          line.isNotEmpty &&
          line != emailDraftReadyNote &&
          line != emailBlankNote &&
          !line.startsWith('[') &&
          !_hidden.any(line.startsWith) &&
          (deadline || !line.startsWith(_deadlinePrefix)),
    )
    .map(
      (line) => line.startsWith(_themePrefix)
          ? line.substring(_themePrefix.length)
          : line,
    )
    .join(' ');

String? _line(String? notes, String prefix) =>
    _lines(notes, prefix).firstOrNull;

Iterable<String> _lines(String? notes, String prefix) => (notes ?? '')
    .split('\n')
    .where((line) => line.startsWith(prefix))
    .map((line) => line.substring(prefix.length).trim())
    .where((line) => line.isNotEmpty);

/// What to know before a meeting, to read and put away.
final class MeetingBrief {
  const MeetingBrief({
    required this.theme,
    this.pending = const [],
    this.questions = const [],
    this.sources,
  });

  final String theme;
  final List<String> pending, questions;
  final String? sources;

  static MeetingBrief? of(String? notes) {
    final theme = _line(notes, _themePrefix);
    if (theme == null || !notes!.startsWith(_themePrefix)) return null;
    return MeetingBrief(
      theme: theme,
      pending: _lines(notes, _pendingPrefix).toList(),
      questions: _lines(notes, _askPrefix).toList(),
      sources: _line(notes, _sourcesPrefix),
    );
  }
}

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

/// An open row of DASHBOARD AZIONI behind a proposal (`deadlines_` and
/// `closes_`). The sheet has no ids: the row is found again by its words, and
/// by its date when the proposal carries one.
final class DashboardRow {
  const DashboardRow({
    required this.sheetId,
    required this.action,
    this.date,
    this.outcome,
  });

  final String sheetId, action;
  final CivilDate? date;

  /// What an email says about how it ended.
  final String? outcome;

  static final _link = RegExp(
    r'^\[Apri (?:foglio|documento)\]\(https://drive\.google\.com/open\?id=([\w-]+)\)$',
    multiLine: true,
  );
  static final _since = RegExp(
    r'^(?:Attesa da controllare dal |La data era il )(\d{2}/\d{2}/\d{4})'
    r"(?:\.| e il foglio non riporta l'esito\.) (.+)$",
  );

  static DashboardRow? of(String? notes) {
    final id = _link.firstMatch(notes ?? '')?[1];
    if (id == null) return null;
    final closing = _line(notes, 'Riga: ');
    if (closing != null) {
      return DashboardRow(
        sheetId: id,
        action: closing,
        outcome: _line(notes, memoryTextPrefix),
      );
    }
    if (!notes!.contains('[Apri foglio]')) return null;
    final first = notes.split('\n').first.trim();
    if (first.isEmpty || first.startsWith('[')) return null;
    final since = _since.firstMatch(first);
    final date = since == null
        ? proposalDeadline(notes)
        : proposalDeadline('$_deadlinePrefix${since[1]}');
    // Without its date the row could be another one with the same words.
    return date == null
        ? null
        : DashboardRow(
            sheetId: id,
            action: since == null ? first : since[2]!.trim(),
            date: date,
          );
  }

  /// The script cuts long cells at 300 or 400 characters.
  bool matches(String cell) {
    final text = cell.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text == action || (action.length >= 295 && text.startsWith(action));
  }
}

/// A fact to write in a document of the Second Brain. The app never writes
/// there: accepting copies the text and opens the document.
final class MemoryUpdate {
  const MemoryUpdate({
    required this.text,
    this.replaces,
    this.document,
    this.row,
  });

  /// The words shown on the card, and copied when there is no [row].
  final String text;

  /// The cells of a sheet row, tab separated: pasted, each finds its column.
  final String? row;
  final String? replaces;
  final Uri? document;

  static final _link = RegExp(
    r'\[Apri documento\]\((https://drive\.google\.com/open\?id=[\w-]+)\)',
  );

  static MemoryUpdate? of(String? notes) {
    final cells = _line(notes, memoryRowPrefix)?.split(' | ');
    final row = cells != null && cells.length == 7 ? cells : null;
    final text = row == null ? _line(notes, memoryTextPrefix) : row[1];
    if (text == null) return null;
    final link = _link.firstMatch(notes!)?[1];
    return MemoryUpdate(
      text: text,
      row: row?.join('\t'),
      replaces: _line(notes, memoryOldPrefix),
      document: link == null ? null : Uri.parse(link),
    );
  }
}
