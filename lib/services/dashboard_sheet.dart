import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/ai_proposal.dart';
import '../domain/clock.dart';
import '../domain/task.dart';

enum DashboardFailure {
  noAccess('Accesso a Fogli Google non concesso.'),
  apiOff('Va attivata «Google Sheets API» nel progetto Google Cloud.'),
  otherSheet('Il collegamento non porta a DASHBOARD AZIONI: non ho scritto.'),
  changed('La riga è cambiata o non c\'è più: apri il foglio e controlla.'),
  offline('Senza rete: il foglio si aggiorna appena torna.'),
  uncertain('Google non ha confermato: riprovo da solo.'),
  restored('Il foglio cambiava mentre scrivevo: riprovo da solo.'),
  check(
    'Il foglio cambiava mentre scrivevo: apri la cronologia delle versioni '
    'e controlla che non manchi una riga.',
  );

  const DashboardFailure(this.message);
  final String message;

  /// Trying again later can work, and cannot write twice.
  bool get passes => switch (this) {
    noAccess || apiOff || offline || uncertain || restored => true,
    otherSheet || changed || check => false,
  };
}

final class DashboardException implements Exception {
  const DashboardException(this.failure);
  final DashboardFailure failure;
  @override
  String toString() => failure.message;
}

/// What one tap changed, to put it back.
final class DashboardChange {
  const DashboardChange._(
    this.id,
    this._row,
    this._before,
    this._after, [
    this._moved,
  ]);

  factory DashboardChange.fromJson(Map<String, dynamic> json) =>
      DashboardChange._(
        json['id'] as String,
        DashboardRow(
          sheetId: json['sheet'] as String,
          action: json['action'] as String,
        ),
        (json['before'] as Map).cast<String, Object>(),
        (json['after'] as Map).cast<String, Object>(),
        switch (json['moved']) {
          final Map<String, dynamic> moved => (
            at: moved['at'] as int,
            open: (moved['open'] as List).cast<Object>(),
            closed: (moved['closed'] as List).cast<Object>(),
          ),
          _ => null,
        },
      );

  final String id;
  final DashboardRow _row;
  DashboardRow get row => _row;
  String get action => _row.action;

  /// The new day of «Rimanda»; null for «Già fatto».
  CivilDate? get postponedTo {
    final day = _after[DashboardSheet._date];
    return day is int
        ? CivilDate.fromDateTime(DateTime.utc(1899, 12, 30 + day))
        : null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'sheet': _row.sheetId,
    'action': _row.action,
    'before': _before,
    'after': _after,
    if (_moved case final moved?)
      'moved': {'at': moved.at, 'open': moved.open, 'closed': moved.closed},
  };

  /// Cell values by column name.
  final Map<String, Object> _before, _after;

  /// A row moved to «Chiuse»: where it was, as it was, and as it is there.
  final ({int at, List<Object> open, List<Object> closed})? _moved;
}

/// Updates one row of DASHBOARD AZIONI, only from a tap of the user
/// (docs/architecture/EMAIL_TASKS.md). It can change «Data
/// controllo» and «Ultima verifica» of an existing row of «Aperte», or move
/// that row to «Chiuse» and back; it writes in no other sheet. The AI has no part here.
final class DashboardSheet {
  DashboardSheet({required this.accessToken, http.Client? client})
    : _client = client ?? http.Client();

  /// With `ask` false Google's consent page never opens.
  final Future<String?> Function({required bool ask}) accessToken;

  /// True only while a tap of the user is being served.
  bool ask = true;
  final http.Client _client;

  static const timeout = Duration(seconds: 20);
  static const _title = 'DASHBOARD AZIONI';
  static const _date = 'data controllo';
  static const _action = 'azione o attesa';
  static const _state = 'stato';
  static const _checked = 'ultima verifica';
  static const doneState = 'completato';

  /// Google Sheets keeps a day as days since 30 December 1899.
  static int serial(CivilDate day) => DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(1899, 12, 30)).inDays;

  /// A day may also be plain text, «2027-01-05»: it looks the same in the
  /// sheet, and who fills the rows can leave it so.
  static bool _isDay(Object? cell, CivilDate day) =>
      cell == serial(day) || (cell is String && cell.trim() == '$day');

  static const _source = 'fonte canonica';
  static const _notes = 'note';
  static const _closedColumns = [
    'data chiusura',
    _action,
    'esito',
    'evidenza',
    _source,
    _notes,
  ];

  /// «Già fatto»: the row moves to «Chiuse», in one request that Google does
  /// whole or not at all. Null when it is already there.
  /// [onChange] keeps the old values before anything is written.
  Future<DashboardChange?> done(
    DashboardRow row, {
    String? note,
    Future<void> Function(DashboardChange change)? onChange,
    DashboardChange? previous,
  }) async {
    final book = await _open(row, closing: true);
    final closed = book.closed!;
    final at = closed.columns[_action]!;
    if (!book.rows.any((found) => row.matches('${found.$2[_action]}')) &&
        closed.table
            .skip(1)
            .any((cells) => at < cells.length && row.matches('${cells[at]}'))) {
      return null;
    }
    // An earlier try left the row in both places: another one went instead.
    if (previous?._moved case final moved?) {
      if (_find(closed.table, moved.closed) > 0) {
        throw const DashboardException(DashboardFailure.check);
      }
    }
    final (number, cells) = _only(book, row);
    final today = CivilDate.fromDateTime(AppClock.now());
    final open = book.table[number - 1];
    final values = <String, Object>{
      'data chiusura': serial(today),
      _action: cells[_action]!,
      'esito': _outcome(note),
      'evidenza': 'Riferito in Todo il $today',
      _source: cells[_source]!,
      _notes: cells[_notes]!,
    };
    final width = closed.columns.values.reduce((a, b) => a > b ? a : b) + 1;
    final line = List<Object>.filled(width, '');
    closed.columns.forEach((name, column) => line[column] = values[name]!);
    final change = DashboardChange._(
      '${AppClock.now().microsecondsSinceEpoch}',
      row,
      const {},
      const {},
      (at: number, open: open, closed: line),
    );
    await onChange?.call(change);
    await _batch(book, row, [
      {
        'appendCells': {
          'sheetId': closed.id,
          'rows': [
            _cells(line, {closed.columns['data chiusura']!}),
          ],
          'fields': _fields,
        },
      },
      _delete(book.id, number),
    ]);
    await _verify(row, book, from: 'Aperte', line: open, copy: line);
    return change;
  }

  static String _outcome(String? note) {
    final words = (note ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return words.isEmpty ? doneState : '$doneState; $words';
  }

  /// Row number of an identical line, or 0.
  static int _find(List<List<Object>> table, List<Object> line) =>
      table.indexWhere((cells) => _same(cells, line)) + 1;

  /// Google deletes by position, and has no lock: if someone moved the rows in
  /// that instant, another one went. Then it comes back and [copy] goes.
  Future<void> _verify(
    DashboardRow row,
    _Book before, {
    required String from,
    required List<Object> line,
    required List<Object> copy,
  }) async {
    final open = from == 'Aperte';
    final now = await _open(row, closing: true);
    final (old, table, other) = open
        ? (before.table, now.table, now.closed!.table)
        : (before.closed!.table, now.closed!.table, now.table);
    if (_find(table, line) == 0) return;
    final missing = [
      for (final (index, cells) in old.indexed)
        if (_length(cells) > 0 && _find(table, cells) == 0) (index + 1, cells),
    ];
    final again = _find(other, copy);
    if (missing.length != 1 || again == 0) {
      throw const DashboardException(DashboardFailure.check);
    }
    final (number, lost) = missing.single;
    final (here, there) = open
        ? (now.id, now.closed!.id)
        : (now.closed!.id, now.id);
    await _batch(now, row, [
      ..._insert(here, number.clamp(2, table.length + 1), lost, {
        if (open) ...[
          now.columns[_date]!,
          now.columns[_checked]!,
        ] else
          now.closed!.columns['data chiusura']!,
      }),
      _delete(there, again),
    ]);
    throw const DashboardException(DashboardFailure.restored);
  }

  static List<Map<String, Object>> _insert(
    int sheet,
    int number,
    List<Object> line,
    Set<int> days,
  ) => [
    {
      'insertDimension': {
        'range': _rows(sheet, number),
        // Never the look of the header.
        'inheritFromBefore': number > 2,
      },
    },
    {
      'updateCells': {
        'start': {'sheetId': sheet, 'rowIndex': number - 1, 'columnIndex': 0},
        'rows': [_cells(line, days)],
        'fields': _fields,
      },
    },
  ];

  /// Changes the words of a closed row; null when they are there already.
  Future<DashboardChange?> describe(
    DashboardChange change,
    String? note,
  ) async {
    final moved = change._moved;
    if (moved == null) return null;
    final book = await _open(change._row, closing: true);
    final closed = book.closed!;
    final at = closed.columns['esito']!;
    if (moved.closed[at] == _outcome(note)) return null;
    final line = [...moved.closed]..[at] = _outcome(note);
    final next = DashboardChange._(change.id, change._row, const {}, const {}, (
      at: moved.at,
      open: moved.open,
      closed: line,
    ));
    if (_find(closed.table, line) > 0) return next;
    final number = _find(closed.table, moved.closed);
    if (number == 0) {
      throw const DashboardException(DashboardFailure.changed);
    }
    await _post(book.token, _url(change._row, '/values:batchUpdate'), {
      // RAW: words are never read as a formula.
      'valueInputOption': 'RAW',
      'data': [
        {
          'range': 'Chiuse!${String.fromCharCode(65 + at)}$number',
          'values': [
            [line[at]],
          ],
        },
      ],
    });
    return next;
  }

  static const _fields = 'userEnteredValue,userEnteredFormat.numberFormat';

  static Map<String, Object> _cells(List<Object> line, Set<int> days) => {
    'values': [
      for (final (column, value) in line.indexed)
        {
          if (value != '')
            'userEnteredValue': {
              switch (value) {
                num() => 'numberValue',
                bool() => 'boolValue',
                _ => 'stringValue',
              }: value,
            },
          if (days.contains(column))
            'userEnteredFormat': {
              'numberFormat': {'type': 'DATE', 'pattern': 'yyyy-mm-dd'},
            },
        },
    ],
  };

  static Map<String, Object> _rows(int sheet, int number) => {
    'sheetId': sheet,
    'dimension': 'ROWS',
    'startIndex': number - 1,
    'endIndex': number,
  };

  static Map<String, Object> _delete(int sheet, int number) => {
    'deleteDimension': {'range': _rows(sheet, number)},
  };

  static bool _same(List<Object?> a, List<Object?> b) {
    String text(List<Object?> line) =>
        jsonEncode(line.toList()..length = _length(line));
    return text(a) == text(b);
  }

  /// Google leaves out the empty cells at the end of a row.
  static int _length(List<Object?> line) =>
      line.lastIndexWhere((cell) => cell != null && cell != '') + 1;

  Future<void> _reopen(DashboardChange change) async {
    final moved = change._moved!;
    final book = await _open(change._row, closing: true);
    final closed = book.closed!;
    final at = closed.columns['esito']!;
    // The words may have been added since; any other change stops it.
    final there = [
      for (final (index, cells) in closed.table.indexed.skip(1))
        if (at < cells.length && '${cells[at]}'.startsWith(doneState))
          if (_same([...cells]..[at] = moved.closed[at], moved.closed))
            (index + 1, cells),
    ];
    final back = book.table.skip(1).any((cells) => _same(cells, moved.open));
    if (there.isEmpty && back) return;
    if (there.length != 1 || back) {
      throw const DashboardException(DashboardFailure.changed);
    }
    final number = moved.at.clamp(2, book.table.length + 1);
    final (position, line) = there.single;
    await _batch(book, change._row, [
      ..._insert(book.id, number, moved.open, {
        book.columns[_date]!,
        book.columns[_checked]!,
      }),
      _delete(closed.id, position),
    ]);
    await _verify(
      change._row,
      book,
      from: 'Chiuse',
      line: line,
      copy: moved.open,
    );
  }

  Future<void> _batch(
    _Book book,
    DashboardRow row,
    List<Map<String, Object>> requests,
  ) => _post(book.token, _url(row, ':batchUpdate'), {'requests': requests});

  /// «Rimanda». Null when the sheet already has that day.
  Future<DashboardChange?> postpone(
    DashboardRow row,
    CivilDate day, {
    Future<void> Function(DashboardChange change)? onChange,
  }) => _change(
    row,
    {_date: serial(day)},
    already: (cells) => _isDay(cells[_date], day),
    onChange: onChange,
  );

  Future<DashboardChange?> _change(
    DashboardRow row,
    Map<String, Object> values, {
    required bool Function(Map<String, Object> cells) already,
    Future<void> Function(DashboardChange change)? onChange,
  }) async {
    final book = await _open(row);
    final named = [
      for (final found in book.rows)
        if (row.matches('${found.$2[_action]}')) found,
    ];
    if (named.length == 1 && already(named.single.$2)) return null;
    final (number, cells) = _only(book, row);
    final after = {
      ...values,
      _checked: serial(CivilDate.fromDateTime(AppClock.now())),
    };
    final change = DashboardChange._(
      '${AppClock.now().microsecondsSinceEpoch}',
      row,
      {for (final name in after.keys) name: cells[name]!},
      after,
    );
    await onChange?.call(change);
    await _write(book, row, number, after);
    return change;
  }

  /// The row with those words and that date, when there is exactly one.
  (int, Map<String, Object>) _only(_Book book, DashboardRow row) {
    final date = row.date;
    final same = [
      for (final found in book.rows)
        if (row.matches('${found.$2[_action]}') &&
            (date == null || _isDay(found.$2[_date], date)))
          found,
    ];
    if (same.length != 1) {
      throw const DashboardException(DashboardFailure.changed);
    }
    return same.single;
  }

  /// Puts the old values back, unless someone changed them since. Repeating
  /// it after an uncertain answer finds them already there.
  Future<void> undo(DashboardChange change) async {
    if (change._moved != null) return _reopen(change);
    final book = await _open(change._row);
    List<(int, Map<String, Object>)> having(Map<String, Object> values) => [
      for (final found in book.rows)
        if (change._row.matches('${found.$2[_action]}') &&
            values.entries.every((e) => found.$2[e.key] == e.value))
          found,
    ];
    final same = having(change._after);
    if (same.isEmpty && having(change._before).length == 1) return;
    if (same.length != 1) {
      throw const DashboardException(DashboardFailure.changed);
    }
    await _write(book, change._row, same.single.$1, change._before);
  }

  String _url(DashboardRow row, String rest) =>
      'https://sheets.googleapis.com/v4/spreadsheets/${row.sheetId}$rest';

  Future<_Book> _open(DashboardRow row, {bool closing = false}) async {
    final token = await accessToken(ask: ask);
    if (token == null) {
      throw const DashboardException(DashboardFailure.noAccess);
    }
    Future<Map<String, dynamic>> read(String rest) async {
      final http.Response response;
      try {
        response = await _client
            .get(Uri.parse(_url(row, rest)), headers: _headers(token))
            .timeout(timeout);
      } on Object {
        throw const DashboardException(DashboardFailure.offline);
      }
      _refused(response);
      if (response.statusCode != 200) {
        throw const DashboardException(DashboardFailure.offline);
      }
      return jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
    }

    const plain = 'valueRenderOption=UNFORMATTED_VALUE';
    final [about, content, ...more] = await Future.wait([
      read('?fields=properties.title,sheets.properties(sheetId,title)'),
      read('/values/Aperte!A1:I1000?$plain'),
      if (closing) read('/values/Chiuse!A1:F5000?$plain'),
    ]);
    if (!'${(about['properties'] as Map?)?['title']}'.startsWith(_title)) {
      throw const DashboardException(DashboardFailure.otherSheet);
    }
    int sheetId(String name) =>
        [
          for (final sheet in (about['sheets'] as List? ?? const []))
            if ((sheet as Map)['properties'] case {
              'title': final String title,
              'sheetId': final int id,
            } when title == name)
              id,
        ].firstOrNull ??
        (throw const DashboardException(DashboardFailure.changed));
    List<List<Object>> lines(Map<String, dynamic> found) => [
      for (final line in found['values'] as List? ?? const [])
        [for (final cell in line as List) (cell as Object?) ?? ''],
    ];
    Map<String, int> named(List<List<Object>> table, List<String> names) {
      final header = [
        for (final cell in table.firstOrNull ?? const <Object>[])
          '$cell'.trim().toLowerCase(),
      ];
      final columns = {for (final name in names) name: header.indexOf(name)};
      if (columns.values.any((at) => at < 0)) {
        throw const DashboardException(DashboardFailure.changed);
      }
      return columns;
    }

    final table = lines(content);
    final columns = named(table, [
      _date,
      _action,
      _state,
      _checked,
      if (closing) ...[_source, _notes],
    ]);
    _Closed? closed;
    if (closing) {
      final there = lines(more.single);
      closed = (
        id: sheetId('Chiuse'),
        columns: named(there, _closedColumns),
        table: there,
      );
    }
    return (
      token: token,
      id: sheetId('Aperte'),
      columns: columns,
      table: table,
      rows: [
        for (final (index, cells) in table.indexed.skip(1))
          (
            index + 1,
            {
              for (final MapEntry(:key, :value) in columns.entries)
                key: value < cells.length ? cells[value] : '',
            },
          ),
      ],
      closed: closed,
    );
  }

  /// Only days are written here. They carry their format: in a cell that held
  /// text the bare number would show, and the script would skip the row.
  Future<void> _write(
    _Book book,
    DashboardRow row,
    int number,
    Map<String, Object> values,
  ) => _batch(book, row, [
    for (final MapEntry(:key, :value) in values.entries)
      {
        'updateCells': {
          'start': {
            'sheetId': book.id,
            'rowIndex': number - 1,
            'columnIndex': book.columns[key]!,
          },
          'rows': [
            _cells([value], {0}),
          ],
          'fields': _fields,
        },
      },
  ]);

  Future<void> _post(String token, String url, Map<String, Object> body) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(url),
            headers: _headers(token),
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on Object {
      throw const DashboardException(DashboardFailure.uncertain);
    }
    _refused(response);
    if (response.statusCode != 200) {
      throw DashboardException(
        response.statusCode < 500
            ? DashboardFailure.offline
            : DashboardFailure.uncertain,
      );
    }
  }

  static void _refused(http.Response response) {
    if (response.statusCode != 401 && response.statusCode != 403) return;
    throw DashboardException(
      response.body.contains('SERVICE_DISABLED')
          ? DashboardFailure.apiOff
          : DashboardFailure.noAccess,
    );
  }

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };
}

typedef _Closed = ({
  int id,
  Map<String, int> columns,
  List<List<Object>> table,
});

/// The sheet as it was read a moment before writing. Rows count from 1.
typedef _Book = ({
  String token,
  int id,
  Map<String, int> columns,
  List<List<Object>> table,
  List<(int, Map<String, Object>)> rows,
  _Closed? closed,
});
