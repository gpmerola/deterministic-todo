import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/calendar_visit_code.dart';
import 'package:deterministic_todo/ui/views/agenda_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sigla con tipo e minuti all inizio', () {
    expect(calendarVisitCode("Follow-up 15'"), 'FU 15');
    expect(calendarVisitCode("Follow-up urgente 15'"), 'FU 15 urg');
    expect(calendarVisitCode("Follow-up 30' · (PLE)"), 'FU 30 · (PLE)');
    expect(calendarVisitCode("Prima visita (adulto) 60'"), 'PV 60');
    expect(calendarVisitCode("Prima visita (minore) 90'"), 'PV 90 C&A');
    expect(calendarVisitCode("Annullata · Follow-up 15'"), 'FU 15');
  });

  test('ADHD e ASD (build 427)', () {
    expect(
      calendarVisitCode("ADHD Assessment (Adult) 75' · (PLE)"),
      'ADHD 75 · (PLE)',
    );
    expect(
      calendarVisitCode("ADHD Assessment (Child & Adolescent) 75'"),
      'ADHD 75 C&A',
    );
    expect(
      calendarVisitCode("ADHD Diagnostic Feedback 30'"),
      'ADHD 30 feedback',
    );
    expect(
      calendarVisitCode("ASD Assessments 60' · 3rd Appointment · OLD"),
      'ASD 60 · 3rd Appointment · OLD',
    );
  });

  test('gli altri titoli non si toccano', () {
    for (final title in [
      "ADHD assessment report 30'",
      "ADHD seminar 60'",
      'ASD assessment',
      'Prima visita',
      'Prima visita dentista',
      "Prima visita dentista 30'",
      'Follow-up con Anna',
      "In attesa · Follow-up 15'",
      'Riunione',
    ]) {
      expect(calendarVisitCode(title), isNull, reason: title);
    }
  });

  testWidgets('nella griglia la sigla, per TalkBack il titolo intero', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 50,
            child: AgendaChip(
              twoLines: true,
              color: Colors.green,
              entry: AgendaEntry(
                instanceId: 'a',
                calendarIds: const ['c'],
                title: "Follow-up 15'",
                start: DateTime(2026, 12, 30, 10),
                end: DateTime(2026, 12, 30, 10, 15),
                allDay: false,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('FU 15'), findsOneWidget);
    expect(find.bySemanticsLabel("Follow-up 15'"), findsOneWidget);
  });
}
