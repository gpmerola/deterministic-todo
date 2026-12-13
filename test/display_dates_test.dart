import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/display_dates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  final today = CivilDate.parse('2026-12-12');

  test('etichette relative senza anno corrente (build 380)', () {
    expect(relativeDayLabel(today, today: today), 'Oggi');
    expect(
      relativeDayLabel(CivilDate.parse('2026-12-13'), today: today),
      'Domani',
    );
    expect(
      relativeDayLabel(CivilDate.parse('2026-12-11'), today: today),
      'Ieri',
    );
    expect(
      relativeDayLabel(CivilDate.parse('2026-12-17'), today: today),
      'Giovedì',
    );
    expect(
      relativeDayLabel(CivilDate.parse('2026-12-24'), today: today),
      'Gio 24 dic',
    );
    expect(
      relativeDayLabel(CivilDate.parse('2027-01-21'), today: today),
      'Gio 21 gen 2027',
    );
    expect(longDayLabel(today, today: today), 'Sabato 12 dicembre');
    expect(
      shortDayLabel(CivilDate.parse('2025-11-02'), today: today),
      '2 nov 2025',
    );
    expect(monthLabel(today, today: today), 'Dicembre');
    expect(
      monthLabel(CivilDate.parse('2027-01-01'), today: today),
      'Gennaio 2027',
    );
  });

  test('da quanto aspetta un’attività arretrata', () {
    expect(overdueDayLabel(today, today: today), isNull);
    expect(
      overdueDayLabel(CivilDate.parse('2026-12-11'), today: today),
      'Ieri',
    );
    expect(
      overdueDayLabel(CivilDate.parse('2026-12-05'), today: today),
      '7 giorni fa',
    );
    expect(
      overdueDayLabel(CivilDate.parse('2026-11-21'), today: today),
      'dal 21 nov',
    );
  });

  test('orari e momenti passati', () {
    final at = DateTime(2026, 12, 3, 9, 5, 7);
    expect(clockLabel(at), '09:05');
    expect(clockSecondsLabel(at), '09:05:07');
    expect(momentLabel(at, today: today), '3 dic, 09:05');
    expect(
      momentLabel(DateTime(2025, 12, 3, 9, 5), today: today),
      '3 dic 2025, 09:05',
    );
  });
}
