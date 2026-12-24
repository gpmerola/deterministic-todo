package app.deterministic.todo.deterministic_todo

import io.flutter.embedding.engine.FlutterEngine

class MainActivity : CalendarShortcutActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!applicationContext.packageName.endsWith(".dev.validation")) {
            RunTrackerChannel.register(this, flutterEngine)
        }
        RuntimeMetricsChannel.register(this, flutterEngine)
        TodoBackupChannel.register(this, flutterEngine)
        AgendaChannel.register(this, flutterEngine)
        H96RemoteChannel.register(this, flutterEngine)
        GmailAccessChannel.register(this, flutterEngine)
    }
}
