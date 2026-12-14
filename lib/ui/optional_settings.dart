import 'package:flutter/material.dart';

import '../features/semble/semble.dart';
import '../services/agenda_reminders.dart';
import '../services/agenda_service.dart';
import '../services/ai_settings.dart';
import '../services/private_earnings_service.dart';
import 'ai_settings_view.dart';
import 'private_earnings_sheet.dart';
import 'views/agenda_reminder_sheet.dart';

List<Widget> workSettings(
  BuildContext context,
  AgendaService Function()? agendaService,
  PrivateEarningsService? earnings,
) => [
  ListTile(
    key: const ValueKey('settings-semble'),
    leading: const Icon(Icons.event_available_outlined),
    title: const Text('Semble'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SembleSettingsView(
          settings: SembleSettings(),
          layer: SembleLayer.shared,
          hideAdmin: agendaService == null
              ? null
              : () async => (await agendaService().filter()).hideSembleAdmin,
          setHideAdmin: agendaService == null
              ? null
              : (hide) async {
                  final service = agendaService();
                  await service.saveFilter(
                    (await service.filter()).withSembleAdmin(hide),
                  );
                },
        ),
      ),
    ),
  ),
  if (earnings != null)
    ListTile(
      key: const ValueKey('settings-private-earnings'),
      leading: const Icon(Icons.calculate_outlined),
      title: const Text('Stima lavoro privato'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => PrivateEarningsSheet(service: earnings),
      ),
    ),
];
Widget apiSettings(BuildContext context) => ListTile(
  key: const ValueKey('settings-ai'),
  leading: const Icon(Icons.auto_awesome_outlined),
  title: const Text('Chiavi API AI'),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AiSettingsView(settings: AiSettings()),
    ),
  ),
);

typedef CalendarSettingsSource = AgendaService Function();
Widget calendarReminders(CalendarSettingsSource source) =>
    AgendaReminderSheet(reminders: AgendaReminders(source()));
