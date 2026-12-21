import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const databaseInBrowser = false;

/// How long a connection waits for another one's write to finish. The
/// background Calendar job opens the same file in its own engine: without a
/// wait, starting the app during that write failed at once with
/// «database is locked».
const databaseBusyTimeout = Duration(seconds: 5);

/// Runs before Drift's first statement, so migrations wait too.
DatabaseSetup get configureNativeConnection =>
    (raw) => raw.execute(
      'PRAGMA busy_timeout = ${databaseBusyTimeout.inMilliseconds}',
    );

QueryExecutor openDatabaseConnection() => LazyDatabase(() async {
  final directory = await getApplicationSupportDirectory();
  final file = File(p.join(directory.path, 'deterministic_todo.sqlite'));
  return NativeDatabase.createInBackground(
    file,
    setup: configureNativeConnection,
  );
});
