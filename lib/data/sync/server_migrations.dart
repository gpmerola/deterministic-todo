import 'package:supabase_flutter/supabase_flutter.dart';

import 'expected_server_migrations.g.dart';

/// What the server says about `supabase/migrations`, compared with the list
/// this build was compiled with. Names and hashes only: no user data.
final class ServerMigrationStatus {
  const ServerMigrationStatus({
    required this.registryInstalled,
    this.registered = 0,
    this.missing = const [],
    this.different = const [],
  });

  /// False until migration 202612060002 is applied: nothing can be checked.
  final bool registryInstalled;

  /// Rows the server returned.
  final int registered;

  /// Expected by this build and not registered on the server.
  final List<String> missing;

  /// Registered with another content hash.
  final List<String> different;

  bool get ok => registryInstalled && missing.isEmpty && different.isEmpty;

  String get label {
    if (!registryInstalled) {
      return 'Registro non installato: impossibile verificare';
    }
    final parts = <String>[
      if (missing.isNotEmpty)
        missing.length == 1
            ? 'Manca 1 aggiornamento: ${shortMigrationName(missing.single)}'
            : 'Mancano ${missing.length} aggiornamenti: '
                  '${missing.map(shortMigrationName).join(', ')}',
      if (different.isNotEmpty)
        different.length == 1
            ? '1 con contenuto diverso: '
                  '${shortMigrationName(different.single)}'
            : '${different.length} con contenuto diverso',
    ];
    return parts.isEmpty
        ? 'Aggiornate ($registered migrazioni)'
        : parts.join(' · ');
  }
}

/// `202612060001_todo_cloud_backup_tiers.sql` → `202612060001`.
String shortMigrationName(String name) => name.split('_').first;

/// Pure comparison, in the order of [expected].
ServerMigrationStatus compareServerMigrations(
  Iterable<Map<String, Object?>> rows, {
  Map<String, String> expected = expectedServerMigrations,
}) {
  final server = <String, String>{
    for (final row in rows)
      if (row['name'] case final String name)
        if (row['sha256'] case final String hash) name: hash,
  };
  return ServerMigrationStatus(
    registryInstalled: true,
    registered: server.length,
    missing: [
      for (final name in expected.keys)
        if (!server.containsKey(name)) name,
    ],
    different: [
      for (final MapEntry(key: name, value: hash) in expected.entries)
        if (server[name] case final String found when found != hash) name,
    ],
  );
}

/// One small read, started only when Salute dati is opened. Null when the
/// server could not be reached: nothing is shown rather than a guess.
Future<ServerMigrationStatus?> readServerMigrations(
  SupabaseClient client,
) async {
  if (client.auth.currentSession == null) return null;
  try {
    final rows = await client.rpc<List<dynamic>>('list_schema_migrations_v1');
    return compareServerMigrations(rows.cast<Map<String, Object?>>());
  } on PostgrestException catch (error) {
    // PostgREST "function not found" or PostgreSQL "undefined function".
    if (error.code == 'PGRST202' || error.code == '42883') {
      return const ServerMigrationStatus(registryInstalled: false);
    }
    return null;
  } on Object {
    return null;
  }
}
