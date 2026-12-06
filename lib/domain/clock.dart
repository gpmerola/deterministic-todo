/// The app's only source of the current time.
///
/// Every other file reads the time through [AppClock.now] or
/// [AppClock.nowUtc], or receives a `DateTime Function()` that defaults to
/// them; `tools/check_clock.py` (part of `make check`) rejects a direct
/// `DateTime.now` anywhere else in `lib/`. Tests replace [source] to pin
/// daylight saving changes, leap days and time zones.
abstract final class AppClock {
  /// The system clock unless a test replaced it. Each isolate has its own.
  static DateTime Function() source = _system;

  static DateTime _system() => DateTime.now(); // clock: the single source.

  /// Local time, like `DateTime.now()`.
  static DateTime now() => source();

  /// The same instant in UTC.
  static DateTime nowUtc() => source().toUtc();

  /// Back to the system clock.
  static void reset() => source = _system;
}
