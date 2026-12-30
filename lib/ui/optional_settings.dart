import 'package:flutter/material.dart';

import '../features/semble/semble.dart';
import '../services/agenda_reminders.dart';
import '../services/agenda_service.dart';
import '../services/ai_settings.dart';
import 'ai_settings_view.dart';
import 'views/agenda_reminder_sheet.dart';

Widget settingsPageLink(
  BuildContext context,
  IconData icon,
  String title,
  WidgetBuilder builder, {
  Key? key,
  String? subtitle,
}) => ListTile(
  key: key,
  leading: Icon(icon),
  title: Text(title),
  subtitle: subtitle == null ? null : Text(subtitle),
  trailing: const Icon(Icons.chevron_right),
  onTap: () =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: builder)),
);

List<Widget> workSettings(
  BuildContext context,
  AgendaService Function()? agendaService,
) => [
  settingsPageLink(
    context,
    Icons.event_available_outlined,
    'Semble',
    (_) => SembleSettingsView(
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
    key: const ValueKey('settings-semble'),
  ),
];
Widget apiSettings(BuildContext context) => settingsPageLink(
  context,
  Icons.auto_awesome_outlined,
  'Chiavi API AI',
  (_) => AiSettingsView(settings: AiSettings()),
  key: const ValueKey('settings-ai'),
);

typedef CalendarSettingsSource = AgendaService Function();
Widget calendarReminders(CalendarSettingsSource source) =>
    AgendaReminderSheet(reminders: AgendaReminders(source()));
