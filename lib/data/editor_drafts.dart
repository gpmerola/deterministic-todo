import 'dart:async';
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

  /// Returning to the baseline clears any earlier autosave.
  Future<void> persist(String id, Map<String, dynamic>? changes) =>
      changes == null ? remove(id) : write(id, changes);

  Future<void> remove(String id) =>
      LocalSettings(db).remove('editor_draft:$id');
}

/// One queue per open editor. A failed write is reported to its caller
/// without poisoning later saves. Never remove a draft ahead of a write.
final class DraftQueue {
  Timer? _timer;
  Future<void> _pending = Future.value();
  Future<void> get pending => _pending;

  void cancel() => _timer?.cancel();
  void schedule(void Function() save) {
    cancel();
    _timer = Timer(const Duration(milliseconds: 300), save);
  }

  Future<void> enqueue(Future<void> Function() save) {
    final result = _pending.then((_) => save());
    _pending = result.catchError((Object _) {});
    return result;
  }
}
