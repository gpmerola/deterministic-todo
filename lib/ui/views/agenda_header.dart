import 'package:flutter/material.dart';

import '../../services/agenda_service.dart';

/// Single toolbar for all calendar grids. Alerts never squeeze the month.
class AgendaHeader extends StatelessWidget {
  const AgendaHeader({
    required this.loading,
    required this.mode,
    this.filtered = false,
    required this.onMode,
    required this.onChoose,
    this.onSearch,
    this.onSettings,
    this.onCreate,
    this.failures = 0,
    this.onFailures,
    this.onBackup,
    this.backupPending = false,
    required this.period,
    required this.periodDetails,
    required this.onPickDate,
    this.warning,
    this.onPrevious,
    this.onNext,
    this.onToday,
    super.key,
  });

  /// Previous and next period and back to today (build 390): arrows beside
  /// the month on the Web and wide screens, where pages cannot be swiped.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onToday;

  /// Supabase backup of Todo's own Agenda data (phone only).
  final VoidCallback? onBackup;
  final String period;
  final String periodDetails;
  final VoidCallback onPickDate;
  final String? warning;

  /// The account holds a backup this phone has not restored yet.
  final bool backupPending;

  /// Web changes the phone could not apply.
  final int failures;
  final VoidCallback? onFailures;
  final VoidCallback? onCreate;
  final bool loading;
  final AgendaViewMode mode;
  final bool filtered;
  final ValueChanged<AgendaViewMode> onMode;

  /// Calendars and filters; null while no calendar is known.
  final VoidCallback? onChoose;
  final VoidCallback? onSearch;
  final VoidCallback? onSettings;

  static const _modes = {
    // One distinct shape per view (three looked alike, build 219).
    AgendaViewMode.threeDays: (Icons.view_column_outlined, '3 giorni', '3 gg'),
    AgendaViewMode.week: (Icons.calendar_view_week, 'Settimana', 'Sett.'),
    AgendaViewMode.twoWeeks: (
      Icons.date_range_outlined,
      '2 settimane',
      '2 sett.',
    ),
    AgendaViewMode.fourWeeks: (
      Icons.calendar_view_month,
      '4 settimane',
      '4 sett.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 365;
    // Header icons: 36 px squares on narrow phones.
    Widget button({
      Key? key,
      required String tooltip,
      required VoidCallback? onPressed,
      required Widget icon,
    }) => IconButton(
      key: key,
      constraints: narrow
          ? const BoxConstraints.tightFor(width: 36, height: 36)
          : null,
      style: narrow
          ? IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          : null,
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: icon,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 36,
          child: Row(
            children: [
              PopupMenuButton<AgendaViewMode>(
                key: const ValueKey('agenda-mode'),
                tooltip: 'Vista: ${_modes[mode]!.$2}',
                initialValue: mode,
                onSelected: onMode,
                // Word plus arrow: the bare grid icon did not say it opens views.
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: narrow ? 3 : 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: narrow ? 46 : 72),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _modes[mode]!.$3,
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down, size: 18),
                    ],
                  ),
                ),
                itemBuilder: (_) => [
                  for (final entry in _modes.entries)
                    PopupMenuItem(
                      key: ValueKey('agenda-mode-${entry.key.name}'),
                      value: entry.key,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(entry.value.$1),
                        title: Text(entry.value.$2),
                      ),
                    ),
                ],
              ),
              if (onPrevious != null)
                button(
                  key: const ValueKey('agenda-previous'),
                  tooltip: 'Periodo precedente (←)',
                  onPressed: onPrevious,
                  icon: const Icon(Icons.chevron_left),
                ),
              Expanded(
                child: Tooltip(
                  message: periodDetails,
                  child: InkWell(
                    key: const ValueKey('agenda-pick-date'),
                    onTap: onPickDate,
                    child: SizedBox(
                      height: 36,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            period,
                            key: const ValueKey('agenda-period'),
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (onNext != null)
                button(
                  key: const ValueKey('agenda-next'),
                  tooltip: 'Periodo successivo (→)',
                  onPressed: onNext,
                  icon: const Icon(Icons.chevron_right),
                ),
              if (onToday != null)
                Tooltip(
                  message: 'Torna a oggi (T)',
                  child: TextButton(
                    key: const ValueKey('agenda-today'),
                    onPressed: onToday,
                    child: const Text('Oggi'),
                  ),
                ),
              if (onCreate != null)
                button(
                  key: const ValueKey('agenda-new-event'),
                  tooltip: 'Nuovo evento',
                  onPressed: onCreate,
                  icon: Icon(Icons.add, color: theme.colorScheme.primary),
                ),
              if (onSettings != null)
                button(
                  key: const ValueKey('agenda-settings'),
                  tooltip: 'Impostazioni',
                  onPressed: onSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
              // Build 380: search and filters as direct icons, the "Altro"
              // menu held only these two. The filter icon is filled and
              // coloured while something is hidden.
              if (onSearch != null)
                button(
                  key: const ValueKey('agenda-search'),
                  tooltip: 'Cerca',
                  onPressed: onSearch,
                  icon: const Icon(Icons.search_rounded),
                ),
              if (onChoose != null)
                button(
                  key: const ValueKey('agenda-choose-calendars'),
                  tooltip: filtered
                      ? 'Calendari e filtri · qualcosa è nascosto'
                      : 'Calendari e filtri',
                  onPressed: onChoose,
                  icon: Icon(
                    filtered ? Icons.filter_alt : Icons.filter_alt_outlined,
                    color: filtered ? theme.colorScheme.primary : null,
                  ),
                ),
            ],
          ),
        ),
        if (loading)
          const LinearProgressIndicator(
            key: ValueKey('agenda-loading'),
            minHeight: 2,
          ),
        if (warning != null ||
            failures > 0 ||
            (backupPending && onBackup != null))
          Row(
            children: [
              Expanded(
                child: warning == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          warning!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
              ),
              if (failures > 0)
                button(
                  key: const ValueKey('agenda-failures'),
                  tooltip: 'Modifiche non applicate dal telefono',
                  onPressed: onFailures,
                  icon: Badge.count(
                    count: failures,
                    child: Icon(
                      Icons.sync_problem,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              if (backupPending && onBackup != null)
                button(
                  key: const ValueKey('agenda-backup-pending'),
                  tooltip: 'Backup del Calendario da ripristinare',
                  onPressed: onBackup,
                  icon: Badge(
                    child: Icon(
                      Icons.cloud_download_outlined,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
