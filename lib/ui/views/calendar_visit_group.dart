import 'package:flutter/material.dart';

import '../../domain/calendar_visit_groups.dart';
import '../display_dates.dart';

/// Three or more consecutive visits in a cell of the multi-week grids:
/// three compact lines preserve full times even in narrow seven-column
/// grids. Text only, like the other timed events there (build 395); a tap
/// opens the day, where the visits are shown one by one (build 396).
class CalendarVisitGroup extends StatelessWidget {
  const CalendarVisitGroup({
    required this.item,
    required this.edge,
    required this.onTap,
    super.key,
  });

  static const height = 39.0;
  final CalendarVisitItem item;

  /// Colour of the times, as in the grids' timed events (build 395).
  final Color edge;

  /// Opens the day of the cell (build 300).
  final VoidCallback onTap;

  static String _time(DateTime value) => clockLabel(value);

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      button: true,
      label:
          '${item.entries.length} visite, dalle ${_time(item.first.start)} '
          'alle ${_time(item.end)}. Tocca per aprire il giorno.',
      child: InkWell(
        key: ValueKey('calendar-visit-group-${item.first.instanceId}'),
        onTap: onTap,
        child: Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 1),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 180) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(8, 3, 8, 0),
                  child: Text(
                    '${_time(item.first.start)}–${_time(item.end)} · ${item.entries.length} visite',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.labelMedium?.copyWith(color: onSurface),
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
                          color: edge,
                        ),
                      ),
                      Text(
                        _time(item.end),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          color: edge,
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
                          color: onSurface,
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
