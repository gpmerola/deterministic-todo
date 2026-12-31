import 'dart:async';

import '../domain/agenda.dart';
import '../domain/clock.dart';
import '../domain/private_earnings.dart';
import '../domain/task.dart';
import '../features/semble/semble.dart';
import 'agenda_service.dart';

class PrivateEarningsUnavailable implements Exception {
  const PrivateEarningsUnavailable(this.message);
  final String message;
}

/// Phone-local calculation, on demand and once a month for the history
/// (`EarningsHistory`). Titles and patient details are never persisted, sent
/// over the network or included in logs.
class PrivateEarningsService {
  PrivateEarningsService(this.agenda, {this.semble, SembleClient? client})
    : sembleClient = client ?? SembleClient();
  final AgendaService agenda;

  /// When set and configured with a key and the user's name in Semble, the
  /// month's bookings are the Semble visits (build 293): "did not attend"
  /// and deleted bookings leave the totals.
  final SembleSettings? semble;
  final SembleClient sembleClient;

  static const sembleTimeout = Duration(seconds: 12);

  /// Last estimate of each month (build 425), shown at once while a new one
  /// is read. Only in memory: closing the app forgets it.
  final _last = <(int, int), PrivateEarnings>{};
  PrivateEarnings? last(DateTime month) => _last[(month.year, month.month)];

  /// [read], remembered. When Semble cannot be reached now, an earlier
  /// estimate made with its bookings is better than the calendar copies.
  Future<PrivateEarnings> load({DateTime? now}) async {
    final asOf = now ?? AppClock.now();
    final fresh = await read(asOf);
    final previous = last(asOf);
    final problem = fresh.sembleProblem;
    if (problem != null &&
        fresh.sembleVisits == null &&
        previous?.sembleVisits != null) {
      return previous!.withSembleProblem(problem);
    }
    return _last[(asOf.year, asOf.month)] = fresh;
  }

  Future<PrivateEarnings> read(DateTime asOf) async {
    if (agenda.writesViaPhone) {
      throw const PrivateEarningsUnavailable(
        'Consulta la stima su Android: la copia Web può non coprire tutto il mese.',
      );
    }
    if (await agenda.access() != AgendaAccess.granted) {
      throw const PrivateEarningsUnavailable(
        'Consenti l’accesso al Calendario per calcolare la stima.',
      );
    }
    // Asked now, awaited after the calendar: the two do not depend on each
    // other. It answers with the problem instead of failing.
    final sembleRead = _sembleBookings(asOf);
    sembleRead.ignore();
    final calendars = (await agenda.calendars())
        .where(isPrivateWorkCalendar)
        .toList();
    if (calendars.isEmpty) {
      throw const PrivateEarningsUnavailable(
        'Nessun calendario OPUK, Semble o heydoc trovato sul telefono.',
      );
    }
    final events = await agenda.events(
      DateTime(asOf.year, asOf.month),
      DateTime(asOf.year, asOf.month + 1),
      calendars.map((c) => c.id).toList(),
    );
    // Display visibility is not evidence that a service was not performed.
    // Exact duplicates use the same merging rule as the calendar itself.
    final entries = mergeAgendaEntries(
      events: events,
      calendars: calendars,
      hiddenCalendarIds: const {},
    );
    final sembleCalendars = {
      for (final calendar in calendars)
        if (isSembleCalendar(calendar)) calendar.id,
    };
    final (bookings, problem) = await sembleRead;
    // With bookings, Semble itself gives its visits (build 293); otherwise
    // the calendar copies are priced by title as before.
    final result = bookings == null
        ? estimatePrivateEarnings(entries, asOf)
        : estimateWithSembleBookings(
            calendarEntries: entries,
            bookings: bookings,
            sembleCalendarIds: sembleCalendars,
            now: asOf,
          );
    return problem == null ? result : result.withSembleProblem(problem);
  }

  /// The user's bookings of the month, or why they are missing. Nothing is
  /// stored: they live only for this calculation.
  Future<(List<SembleBooking>?, String?)> _sembleBookings(DateTime asOf) async {
    final settings = semble;
    if (settings == null) return (null, null);
    final config = await settings.read();
    if (config.maskedKey == null) return (null, null);
    final name = config.doctorName;
    if (name == null) {
      return (
        null,
        'Per DNA e cancellazioni da Semble scrivi il tuo cognome in '
            'Impostazioni → Semble.',
      );
    }
    final key = await settings.apiKey();
    if (key == null) return (null, null);
    Future<List<SembleBooking>> read({required bool history}) =>
        sembleClient.bookings(
          key: key,
          first: CivilDate(asOf.year, asOf.month, 1),
          last: CivilDate.fromDateTime(DateTime(asOf.year, asOf.month + 1, 0)),
          doctorName: name,
          history: history,
          maxPages: history ? 40 : 20,
          together: 3,
        );
    // Cancelled bookings are only for the detail: when Semble refuses them
    // the totals still come from the live ones (build 422).
    Future<(List<SembleBooking>, String?)> readMonth() async {
      try {
        return (await read(history: true), null);
      } on SembleException catch (error) {
        if (error.failure != SembleFailure.forbidden &&
            error.failure != SembleFailure.badResponse) {
          rethrow;
        }
        return (
          await read(history: false),
          'Semble non ha fornito l’elenco delle cancellate: sono comunque '
              'escluse dai totali.',
        );
      }
    }

    try {
      return await readMonth().timeout(sembleTimeout);
    } on SembleException catch (error) {
      return (null, 'Esiti Semble non letti: ${error.message}');
    } on TimeoutException {
      return (null, 'Esiti Semble non letti: Semble non ha risposto in tempo.');
    }
  }
}
