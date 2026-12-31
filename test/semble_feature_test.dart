import 'dart:io';

import 'package:deterministic_todo/features/semble/semble.dart';
import 'package:deterministic_todo/services/platform_runtime_native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the feature is on by default and follows the platform', () {
    expect(sembleEnabled, isTrue);
    expect(sembleAvailable, sembleSupported);
  });

  test('the public file names every symbol it lets out', () {
    final source = File('lib/features/semble/semble.dart').readAsStringSync();
    final exports = RegExp(
      r"^export '([^']+)'([^;]*);",
      multiLine: true,
    ).allMatches(source);
    expect(exports, isNotEmpty);
    for (final export in exports) {
      if (export.group(1) == 'semble_flag.dart') continue;
      expect(
        export.group(2),
        contains('show'),
        reason: '${export.group(1)} must list what it exports',
      );
    }
  });

  test('stored keys keep the names already on the phone', () {
    final source = File(
      'lib/features/semble/services/semble_settings.dart',
    ).readAsStringSync();
    for (final key in const [
      'semble_api_key',
      'semble_user_id',
      'semble_layer_enabled',
      'semble_doctor_name',
      'semble_room_id',
      'semble_rules_cache',
      'semble_conflict_alerts',
      'semble_cancellation_alerts',
      'semble_seen_visits',
      'semble_dna_enabled',
      'semble_dna_history',
      'semble_ignored_overlaps',
      'semble_ical_link',
      'semble_bookings_cache',
      'semble_todo_blocks',
      'semble_slots_cache',
      'semble_ignored:',
    ]) {
      expect(source, contains("'$key'"), reason: key);
    }
  });
}
