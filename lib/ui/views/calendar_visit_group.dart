import 'package:flutter/material.dart';

import '../../domain/agenda.dart';
import '../../domain/calendar_visit_groups.dart';
import '../display_dates.dart';
import 'agenda_colors.dart';

/// Three compact lines preserve full times even in narrow seven-column grids.
class CalendarVisitGroup extends StatelessWidget {
  const CalendarVisitGroup({
    required this.item,
    required this.fill,
    required this.edge,
    required this.onOpen,
    this.onTap,
    super.key,
  });

  /// Replaces expanding the visits, e.g. opening the day from a cell of the
  /// multi-week grids (build 300).
  final VoidCallback? onTap;
  static const height = 39.0;
  final CalendarVisitItem item;

  /// Fill and outline of a single visit block in the same view, so a group
  /// looks exactly like the visits it replaces (user request, build 394).
  final Color fill;
  final Color edge;
  final Future<void> Function(AgendaEntry) onOpen;

  Future<void> _expand(BuildContext context) async {
    final selected = await showModalBottomSheet<AgendaEntry>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.65,
          child: Column(
            children: [
              Text(
                '${item.entries.length} visite',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              Text(longDayOfLabel(item.first.start)),
              Expanded(
                child: ListView.builder(
                  itemCount: item.entries.length,
                  itemBuilder: (_, i) {
                    final entry = item.entries[i];
                    return ListTile(
                      title: Text(entry.title),
                      subtitle: Text(
                        '${_time(entry.start)} – ${_time(entry.end)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(sheetContext, entry),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && context.mounted) await onOpen(selected);
  }

  static String _time(DateTime value) => clockLabel(value);

  @override
  Widget build(BuildContext context) {
    final onFill = agendaOnFill(fill);
    return Semantics(
      button: true,
      label:
          '${item.entries.length} visite, dalle ${_time(item.first.start)} '
          'alle ${_time(item.end)}. '
          '${onTap == null ? 'Tocca per espandere.' : 'Tocca per aprire il giorno.'}',
      child: InkWell(
        key: ValueKey('calendar-visit-group-${item.first.instanceId}'),
        onTap: onTap ?? () => _expand(context),
        child: Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 1),
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: edge, width: 0.8),
            borderRadius: BorderRadius.circular(2),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 180) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_time(item.first.start)}–${_time(item.end)} · ${item.entries.length} visite',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(
                            context,
                          ).textTheme.labelMedium?.copyWith(color: onFill),
                        ),
                      ),
                      if (onTap == null)
                        Icon(Icons.expand_more, size: 18, color: onFill),
                    ],
                  ),
                );
              }
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: constraints.maxWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${_time(item.first.start)}–',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          color: onFill,
                        ),
                      ),
                      Text(
                        _time(item.end),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          color: onFill,
                        ),
                      ),
                      Text(
                        '${item.entries.length} visite',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: onFill,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
