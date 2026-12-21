/// Where the lower layers report technical events (names, counts, codes;
/// never user content). They know only this door: `DiagnosticLogService`
/// opens it at startup, and without it events are dropped.
abstract final class EventLog {
  static void Function(String event, Map<String, Object?> fields, String level)?
  sink;

  static void write(
    String event, {
    Map<String, Object?> fields = const {},
    String level = 'info',
  }) => sink?.call(event, fields, level);
}
