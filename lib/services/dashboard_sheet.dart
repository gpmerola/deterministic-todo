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
  offline('Foglio non aggiornato. Controlla la rete e riprova.'),
  uncertain('Google non ha confermato. Riprova: non scrive due volte.');

  const DashboardFailure(this.message);
  final String message;
}

final class DashboardException implements Exception {
  const DashboardException(this.failure);
  final DashboardFailure failure;
  @override
  String toString() => failure.message;
}

/// What one tap changed, to put it back.
final class DashboardChange {
  const DashboardChange._(this.id, this._row, this._before, this._after);

  factory DashboardChange.fromJson(Map<String, dynamic> json) =>
      DashboardChange._(
        json['id'] as String,
        DashboardRow(
          sheetId: json['sheet'] as String,
          action: json['action'] as String,
        ),
        (json['before'] as Map).cast<String, Object>(),
        (json['after'] as Map).cast<String, Object>(),
      );

  final String id;
  final DashboardRow _row;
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
  };

  /// Cell values by column name.
  final Map<String, Object> _before, _after;
}

/// Updates one row of DASHBOARD AZIONI, only from a tap of the user
/// (docs/architecture/EMAIL_TASKS.md). It can change «Stato», «Data
/// controllo» and «Ultima verifica» of an existing row of «Aperte»; it cannot
/// add or delete rows, nor write in any other sheet. The AI has no part here.
final class DashboardSheet {
  DashboardSheet({required this.accessToken, http.Client? client})
    : _client = client ?? http.Client();

  final Future<String?> Function() accessToken;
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

  /// «Già fatto». Null when the sheet already says so.
  /// [onChange] keeps the old values before anything is written.
  Future<DashboardChange?> done(
    DashboardRow row, {
    String? note,
    Future<void> Function(DashboardChange change)? onChange,
  }) {
    final words = (note ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return _change(
      row,
      {_state: words.isEmpty ? doneState : '$doneState; $words'},
      already: (cells) =>
          '${cells[_state]}'.toLowerCase().startsWith(doneState),
      onChange: onChange,
    );
  }

  /// «Rimanda». Null when the sheet already has that day.
  Future<DashboardChange?> postpone(
    DashboardRow row,
    CivilDate day, {
    Future<void> Function(DashboardChange change)? onChange,
  }) => _change(
    row,
    {_date: serial(day)},
    already: (cells) => cells[_date] == serial(day),
    onChange: onChange,
  );

  Future<DashboardChange?> _change(
    DashboardRow row,
    Map<String, Object> values, {
    required bool Function(Map<String, Object> cells) already,
    Future<void> Function(DashboardChange change)? onChange,
  }) async {
    final (token, columns, rows) = await _open(row);
    final named = [
      for (final found in rows)
        if (row.matches('${found.$2[_action]}')) found,
    ];
    if (named.length == 1 && already(named.single.$2)) return null;
    final date = row.date;
    final same = [
      for (final found in named)
        if (date == null || found.$2[_date] == serial(date)) found,
    ];
    if (same.length != 1) {
      throw const DashboardException(DashboardFailure.changed);
    }
    final (number, cells) = same.single;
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
    await _write(token, row, columns, number, after);
    return change;
  }

  /// Puts the old values back, unless someone changed them since. Repeating
  /// it after an uncertain answer finds them already there.
  Future<void> undo(DashboardChange change) async {
    final (token, columns, rows) = await _open(change._row);
    List<(int, Map<String, Object>)> having(Map<String, Object> values) => [
      for (final found in rows)
        if (change._row.matches('${found.$2[_action]}') &&
            values.entries.every((e) => found.$2[e.key] == e.value))
          found,
    ];
    final same = having(change._after);
    if (same.isEmpty && having(change._before).length == 1) return;
    if (same.length != 1) {
      throw const DashboardException(DashboardFailure.changed);
    }
    await _write(token, change._row, columns, same.single.$1, change._before);
  }

  String _url(DashboardRow row, String rest) =>
      'https://sheets.googleapis.com/v4/spreadsheets/${row.sheetId}$rest';

  Future<(String, Map<String, int>, List<(int, Map<String, Object>)>)> _open(
    DashboardRow row,
  ) async {
    final token = await accessToken();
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

    final [about, content] = await Future.wait([
      read('?fields=properties.title'),
      read('/values/Aperte!A1:I1000?valueRenderOption=UNFORMATTED_VALUE'),
    ]);
    if (!'${(about['properties'] as Map?)?['title']}'.startsWith(_title)) {
      throw const DashboardException(DashboardFailure.otherSheet);
    }
    final table = (content['values'] as List? ?? const []).cast<List>();
    final header = [
      for (final cell in table.firstOrNull ?? const [])
        '$cell'.trim().toLowerCase(),
    ];
    final columns = {
      for (final name in const [_date, _action, _state, _checked])
        name: header.indexOf(name),
    };
    if (columns.values.any((at) => at < 0)) {
      throw const DashboardException(DashboardFailure.changed);
    }
    return (
      token,
      columns,
      [
        for (final (index, cells) in table.indexed.skip(1))
          (
            index + 1,
            {
              for (final MapEntry(:key, :value) in columns.entries)
                key: value < cells.length ? (cells[value] as Object) : '',
            },
          ),
      ],
    );
  }

  Future<void> _write(
    String token,
    DashboardRow row,
    Map<String, int> columns,
    int number,
    Map<String, Object> values,
  ) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(_url(row, '/values:batchUpdate')),
            headers: _headers(token),
            body: jsonEncode({
              // RAW: words are never read as a formula.
              'valueInputOption': 'RAW',
              'data': [
                for (final MapEntry(:key, :value) in values.entries)
                  {
                    'range':
                        'Aperte!${String.fromCharCode(65 + columns[key]!)}$number',
                    'values': [
                      [value],
                    ],
                  },
              ],
            }),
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
