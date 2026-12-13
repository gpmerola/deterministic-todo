import 'dart:convert';

import 'local/database.dart';
import 'local_settings.dart';

/// Private local drafts. Never included in the sync outbox or backup exports.
class EditorDrafts {
  EditorDrafts(this.db);
  final AppDatabase db;

  Future<Map<String, dynamic>?> read(String id) async {
    final raw = await LocalSettings(db).read('editor_draft:$id');
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<void> write(String id, Map<String, dynamic> value) =>
      LocalSettings(db).write('editor_draft:$id', jsonEncode(value));

  Future<void> remove(String id) =>
      LocalSettings(db).remove('editor_draft:$id');
}
