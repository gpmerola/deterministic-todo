import '../data/local_settings.dart';
import '../data/sync/synced_settings.dart';
import '../domain/clock.dart';
import '../domain/earnings_history.dart';
import '../domain/private_earnings.dart';
import '../features/semble/semble.dart';
import 'private_earnings_service.dart';

/// Keeps each month's private work, for later analysis (build 430). Driven
/// only by the hourly background run: on the last evening of the month it
/// saves the estimate, from the second day of the next one it replaces it
/// with the final figures. Months missed are recovered while the estimate
/// can still read them. Counts and amounts by source only, on this phone and
/// in its backups; never a date of visit, a title or a patient.
class EarningsHistory {
  EarningsHistory(this.earnings);

  final PrivateEarningsService earnings;

  static const attemptKey = 'earnings_history_attempt';

  /// The last day, from this hour.
  static const savingHour = 18;

  /// Same months the estimate offers.
  static const pastMonths = 3;

  /// The figures of a finished month are read again from this day, when the
  /// last visits have their outcome.
  static const finalDay = 2;
  static bool _running = false;

  late final _settings = LocalSettings(earnings.agenda.database);

  /// Saved months, the newest first.
  Future<List<EarningsMonth>> months() async {
    final values = await SyncedSettings(
      earnings.agenda.database,
    ).readPrefix(earningsMonthPrefix);
    return [for (final value in values.values) ?EarningsMonth.decode(value)]
      ..sort((a, b) => b.month.compareTo(a.month));
  }

  /// [months] and, until it is saved, the current one as estimated now
  /// (build 432). Without an estimate the saved months are still there.
  Future<List<EarningsMonth>> monthsSoFar({
    DateTime Function() now = AppClock.now,
  }) async {
    final saved = await months();
    final at = now();
    final current = EarningsMonth.keyOf(at);
    if (saved.any((month) => month.month == current)) return saved;
    try {
      final result = earnings.last(at) ?? await earnings.load(now: at);
      return [_month(result, at, at), ...saved];
    } on Object {
      return saved;
    }
  }

  /// Saves at most one month, if one is due. Never throws.
  Future<void> saveIfDue({DateTime Function() now = AppClock.now}) async {
    if (!sembleEnabled || earnings.agenda.writesViaPhone || _running) return;
    _running = true;
    try {
      final at = now();
      final saved = {for (final month in await months()) month.month: month};
      final asOf = _due(at, saved);
      if (asOf == null) return;
      final last = await _settings.readInstant(attemptKey);
      // On the last evening every hourly run counts.
      final pause = asOf == at
          ? const Duration(minutes: 30)
          : const Duration(hours: 12);
      if (last != null && !last.isAfter(at) && at.difference(last) < pause) {
        return;
      }
      // Cleared by a complete save: a run cut short waits like a failed one.
      await _settings.write(attemptKey, at.toUtc().toIso8601String());
      final month = _month(await earnings.read(asOf), asOf, at);
      final old = saved[month.month];
      final worse =
          old != null &&
          ((old.complete && !month.complete) ||
              (old.groups.isNotEmpty && month.groups.isEmpty));
      if (!worse) {
        await _settings.write(
          '$earningsMonthPrefix${month.month}',
          month.encode(),
        );
        if (month.complete) await _settings.remove(attemptKey);
      }
    } on Object {
      // Tried again later. Never logged: errors can carry calendar details.
    } finally {
      _running = false;
    }
  }

  /// The moment to estimate at for the month to save now, or null.
  DateTime? _due(DateTime at, Map<String, EarningsMonth> saved) {
    final current = saved[EarningsMonth.keyOf(at)];
    final evening = DateTime(at.year, at.month + 1, 0, savingHour);
    if (!at.isBefore(evening) && !(current?.complete ?? false)) return at;
    DateTime? again;
    for (var back = 1; back <= pastMonths; back++) {
      final end = DateTime(at.year, at.month - back + 1);
      final last = end.subtract(const Duration(milliseconds: 1));
      final month = saved[EarningsMonth.keyOf(last)];
      if (month == null) return last;
      if (!month.complete || (month.provisional && at.day >= finalDay)) {
        again ??= last;
      }
    }
    return again;
  }

  static EarningsMonth _month(
    PrivateEarnings result,
    DateTime asOf,
    DateTime at,
  ) => EarningsMonth(
    month: EarningsMonth.keyOf(asOf),
    savedAt: at,
    complete: result.sembleVisits != null || result.sembleProblem == null,
    groups: result.groups,
  );
}
