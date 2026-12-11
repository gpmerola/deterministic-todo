import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/private_earnings.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Build 369: Semble administration items stay out of the Calendar but are
/// still priced by the private earnings estimate.
void main() {
  const semble = AgendaCalendar(
    id: 'semble',
    name: 'Semble',
    accountName: 'synthetic@example.com',
  );
  final day = CivilDate(2026, 12, 11);
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 12, 11, hour, minute);
  AgendaSourceEvent event(String id, String title, int hour) =>
      AgendaSourceEvent(
        instanceId: id,
        calendarId: semble.id,
        title: title,
        start: at(hour),
        end: at(hour, 15),
        allDay: false,
      );

  test('titles recognised in any case and plural', () {
    for (final title in [
      'Repeat Prescription',
      'repeat prescriptions',
      'Repeat-prescription · Insurance',
      'Document Fee',
      'Document fees',
      'DOCUMENT FEE - Insurance',
    ]) {
      expect(isSembleAdminTitle(title), isTrue, reason: title);
    }
    for (final title in [
      "Follow-up 30' · Insurance",
      'Prima visita (adulto) 60\'',
      'Prescription review',
      'Fee discussion',
    ]) {
      expect(isSembleAdminTitle(title), isFalse, reason: title);
    }
  });

  test('on by default, saved and restored with the other flags', () {
    expect(AgendaService.filterFromJson(const {}).hideSembleAdmin, isTrue);
    final off = AgendaService.filterFromJson(const {
      'hide_holidays': false,
      'words': ['x'],
    }).withSembleAdmin(false);
    final back = AgendaService.filterFromJson(AgendaService.filterToJson(off));
    expect(back.hideSembleAdmin, isFalse);
    expect(back.hideHolidays, isFalse);
    expect(back.hiddenWords, ['x']);
    // Hiding one event keeps the flag.
    expect(
      back.copyWith(hiddenEvents: const []).hideSembleAdmin,
      isFalse,
    );
  });

  List<String> titles(AgendaFilter filter) => [
    for (final entry in buildAgenda(
      events: [
        event('a', "Follow-up 30' · Insurance", 9),
        event('b', 'Repeat Prescription', 10),
        event('c', 'Document fees', 11),
      ],
      calendars: const [semble],
      hiddenCalendarIds: const {},
      first: day,
      days: 1,
      filter: filter,
      // As a booking added from Semble's feed after the filter.
      adjust: (merged) => [
        ...merged,
        AgendaEntry(
          instanceId: 'semble-booking:1',
          calendarIds: [semble.id],
          title: 'Document Fee',
          start: at(12),
          end: at(12, 15),
          allDay: false,
          isOrganizer: false,
        ),
      ],
    ).single.entries)
      entry.title,
  ];

  test('hidden from calendar copies and added bookings', () {
    expect(titles(const AgendaFilter(hideSembleAdmin: true)), [
      "Follow-up 30' · Insurance",
    ]);
    expect(titles(AgendaFilter.none), hasLength(4));
  });

  test('still priced by the private earnings estimate', () {
    final entry = AgendaEntry(
      instanceId: 'p',
      calendarIds: [semble.id],
      title: 'Repeat Prescription',
      start: at(10),
      end: at(10, 15),
      allDay: false,
      isOrganizer: false,
    );
    expect(privateFeeFor(entry), PrivateFee.prescription);
  });
}
