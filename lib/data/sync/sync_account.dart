import 'package:supabase_flutter/supabase_flutter.dart';
import 'server_migrations.dart';

/// Only the session operations needed by Settings.
final class SyncAccount {
  const SyncAccount(this._client);
  final SupabaseClient _client;
  bool get connected => _client.auth.currentUser != null;
  Stream<void> get changes => _client.auth.onAuthStateChange.map<void>((_) {});
  Future<void> disconnect() => _client.auth.signOut();
  Future<ServerMigrationStatus?> migrations() => readServerMigrations(_client);
  Future<void> connect({
    required String email,
    required String password,
  }) async {
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
    } on AuthException catch (error) {
      throw FormatException(error.message);
    }
  }
}
