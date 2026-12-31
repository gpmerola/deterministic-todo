import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../domain/agenda.dart';
import '../../../domain/clock.dart';
import '../../../services/agenda_reminders.dart';
import '../../../services/agenda_service.dart';
import '../domain/semble_bookings.dart';
import '../domain/semble_cancellations.dart';
import '../semble_flag.dart';
import 'semble_settings.dart';

/// Notifies a Semble visit cancelled too late to be refunded (build 428).
/// Compares the visits of the phone's Semble calendar with those of the
/// previous background run; no Semble call. Ids and times only are kept,
/// and the notification never carries the title.
class SembleCancellations {
  SembleCancellations(this.service, {SembleSettings? settings})
    : settings = settings ?? SembleSettings();

  final AgendaService service;
  final SembleSettings settings;

  /// Visits remembered, and how far a moved visit is looked for.
  static const days = 28;
  static const searchDays = 180;

  Future<void> check({DateTime Function() now = AppClock.now}) async {
    if (!sembleEnabled) return;
    try {
      final config = await settings.read();
      if (!config.enabled || !await settings.cancellationAlerts()) return;
      if (await service.access() != AgendaAccess.granted) return;
      final calendars = [
        for (final calendar in await service.calendars())
          if (isSembleCalendar(calendar)) calendar.id,
      ];
      if (calendars.isEmpty) return;
      final at = now();
      final oldest = at.subtract(sembleCancellationGrace);
      final present = <SembleSeenVisit>[
        for (final event in await service.events(
          DateTime(at.year, at.month, at.day - 1),
          DateTime(at.year, at.month, at.day + searchDays),
          calendars,
        ))
          if (!event.allDay &&
              !event.canceled &&
              !isSembleAdminTitle(event.title))
            (id: event.instanceId, start: event.start, end: event.end),
      ];
      final previous = await settings.seenVisits();
      if (previous != null) {
        final late = sembleLateCancellations(
          seen: previous.visits,
          seenAt: previous.at,
          present: present,
          now: at,
        );
        // Suspect calendar: keep the old list and compare again later.
        if (late == null) return;
        if (late.isNotEmpty) {
          await AgendaReminders.channel.invokeMethod<int>(
            'notifySembleCancellations',
            {'events': sembleCancellationPlan(late)},
          );
        }
      }
      // Only after the notification: a failure is tried again.
      final until = DateTime(at.year, at.month, at.day + days);
      await settings.saveSeenVisits([
        for (final visit in present)
          if (visit.start.isAfter(oldest) && visit.start.isBefore(until)) visit,
      ], at);
    } catch (_) {
      // Never logged: provider errors can carry calendar details.
    }
  }
}

/// Opaque id, times and certainty: nothing else crosses the channel.
/// `end` is a day after the visit's own (`visitEnd`): the native ledger
/// drops ids past it, and a last-minute cancellation is noticed late.
List<Map<String, Object>> sembleCancellationPlan(
  Iterable<SembleLateCancellation> late,
) => [
  for (final (:visit, :certain) in late)
    {
      'id': sha256
          .convert(
            utf8.encode(
              'semble-cancelled|${visit.id}|'
              '${visit.start.millisecondsSinceEpoch}',
            ),
          )
          .toString(),
      'start': visit.start.millisecondsSinceEpoch,
      'visitEnd': visit.end.millisecondsSinceEpoch,
      'end': visit.end.add(const Duration(days: 1)).millisecondsSinceEpoch,
      'certain': certain,
    },
];
