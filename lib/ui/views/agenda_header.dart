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
    this.onMonth,
    super.key,
  });

  /// Month-by-month navigation (build 354): -1 previous, +1 next.
  final ValueChanged<int>? onMonth;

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
    final buttonSize = narrow
        ? const BoxConstraints.tightFor(width: 36, height: 36)
        : null;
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
              if (onMonth != null) ...[
                // Swiping moves one page (days or weeks); these move a month.
                IconButton(
                  constraints: buttonSize,
                  style: narrow
                      ? IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                  padding: EdgeInsets.zero,
                  key: const ValueKey('agenda-month-previous'),
                  tooltip: 'Mese prima',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onMonth!(-1),
                  icon: const Icon(Icons.keyboard_double_arrow_left),
                ),
                IconButton(
                  constraints: buttonSize,
                  style: narrow
                      ? IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                  padding: EdgeInsets.zero,
                  key: const ValueKey('agenda-month-next'),
                  tooltip: 'Mese dopo',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onMonth!(1),
                  icon: const Icon(Icons.keyboard_double_arrow_right),
                ),
              ],
              if (onCreate != null)
                IconButton(
                  constraints: buttonSize,
                  style: narrow
                      ? IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                  padding: EdgeInsets.zero,
                  key: const ValueKey('agenda-new-event'),
                  tooltip: 'Nuovo evento',
                  visualDensity: VisualDensity.compact,
                  onPressed: onCreate,
                  icon: Icon(Icons.add, color: theme.colorScheme.primary),
                ),
              if (onSettings != null)
                IconButton(
                  constraints: buttonSize,
                  style: narrow
                      ? IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                  padding: EdgeInsets.zero,
                  key: const ValueKey('agenda-settings'),
                  tooltip: 'Impostazioni',
                  visualDensity: VisualDensity.compact,
                  onPressed: onSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
              // The calendars (build 306) live
              // here, to keep the row short.
              if (onChoose != null || onSearch != null)
                PopupMenuButton<String>(
                  key: const ValueKey('agenda-more'),
                  tooltip: 'Altro',
                  onSelected: (value) {
                    if (value == 'calendars') onChoose?.call();
                    if (value == 'search') onSearch?.call();
                  },
                  itemBuilder: (_) => [
                    if (onChoose != null)
                      PopupMenuItem(
                        key: const ValueKey('agenda-choose-calendars'),
                        value: 'calendars',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            filtered ? Icons.filter_alt : Icons.tune,
                            color: filtered ? theme.colorScheme.primary : null,
                          ),
                          title: const Text('Calendari e filtri'),
                        ),
                      ),
                    if (onSearch != null)
                      const PopupMenuItem(
                        value: 'search',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.search_rounded),
                          title: Text('Cerca'),
                        ),
                      ),
                  ],
                  child: const SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(Icons.more_vert),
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
                IconButton(
                  constraints: buttonSize,
                  style: narrow
                      ? IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                  padding: EdgeInsets.zero,
                  key: const ValueKey('agenda-failures'),
                  tooltip: 'Modifiche non applicate dal telefono',
                  visualDensity: VisualDensity.compact,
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
                IconButton(
                  constraints: buttonSize,
                  style: narrow
                      ? IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                  padding: EdgeInsets.zero,
                  key: const ValueKey('agenda-backup-pending'),
                  tooltip: 'Backup del Calendario da ripristinare',
                  visualDensity: VisualDensity.compact,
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
