import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../domain/task.dart';
import '../display_dates.dart';

/// Day-by-day timeline from [start], [days] at a time, empty days included.
/// [tasks] are already filtered by SQL to the same window.
class UpcomingTaskList extends StatefulWidget {
  static const maxDays = 180;
  final bool loaded;
  const UpcomingTaskList({
    required this.tasks,
    this.controller,
    required this.today,
    required this.start,
    required this.days,
    required this.onLoadMore,
    required this.tileBuilder,
    this.onAddOnDay,
    this.loaded = true,
    this.listKey,
    super.key,
  });

  /// Keys the scrollable: a new key restarts from the top, the same key
  /// restores the position after returning from a task.
  final Key? listKey;
  final ScrollController? controller;
  final List<Task> tasks;
  final CivilDate today;
  final CivilDate start;
  final int days;
  final VoidCallback onLoadMore;
  final Widget Function(Task task) tileBuilder;

  /// Tapping a day heading creates a task already planned on that day.
  final ValueChanged<CivilDate>? onAddOnDay;

  @override
  State<UpcomingTaskList> createState() => _UpcomingTaskListState();
}

class _UpcomingTaskListState extends State<UpcomingTaskList> {
  bool requested = false;
  List<Task> previous = const [];
  @override
  void didUpdateWidget(UpcomingTaskList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.start != oldWidget.start ||
        widget.listKey != oldWidget.listKey) {
      previous = const [];
    } else if (oldWidget.loaded) {
      previous = oldWidget.tasks;
    }
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.start, today = widget.today, days = widget.days;
    final tasks = widget.loaded ? widget.tasks : previous;
    final grouped = <String, List<Task>>{};
    for (final task in tasks) {
      grouped.putIfAbsent(task.showDate!, () => []).add(task);
    }
    // UTC midnights measure civil days without losing a day across DST.
    int offset(CivilDate date) => DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    final limit = (offset(CivilDate(today.year + 10, 12, 31)) + 1).clamp(
      0,
      UpcomingTaskList.maxDays,
    );
    final visible = days.clamp(0, limit);
    final indices =
        grouped.keys
            .map((d) => offset(CivilDate.parse(d)))
            .where((i) => i >= 0 && i < visible)
            .toList()
          ..sort();
    final rows = <(int, int)>[];
    var next = 0;
    for (final i in indices) {
      if (i > next) rows.add((next, i - next));
      rows.add((i, 1));
      next = i + 1;
    }
    if (next < visible) rows.add((next, visible - next));
    return NotificationListener<ScrollNotification>(
      onNotification: (event) {
        if (event.depth != 0) return false;
        if (event is ScrollStartNotification) requested = false;
        final forward =
            event is ScrollUpdateNotification && (event.scrollDelta ?? 0) > 0 ||
            event is OverscrollNotification && event.overscroll > 0;
        if (forward &&
            !requested &&
            widget.loaded &&
            days < limit &&
            event.metrics.extentAfter <= 40) {
          requested = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                widget.loaded &&
                widget.start == start &&
                widget.days == days) {
              widget.onLoadMore();
            }
          });
          WidgetsBinding.instance.ensureVisualUpdate();
        }
        return false;
      },
      child: ListView.builder(
        controller: widget.controller,
        physics: const AlwaysScrollableScrollPhysics(),
        key: widget.listKey,
        // Room for the + button over the last row (UI review, build 218).
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: rows.length + (days >= limit ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == rows.length) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Per vedere altre date usa «Vai a data».',
                textAlign: TextAlign.center,
              ),
            );
          }
          final (first, count) = rows[index];
          final date = start.addDays(first);
          if (count > 1) {
            final end = date.addDays(count - 1);
            // One year at the end when both days share it: "3 gen → 4 gen
            // 2027"; none within the current year.
            final first = shortDayLabel(
              date,
              today: date.year == end.year ? end : today,
            );
            return ExpansionTile(
              key: PageStorageKey('gap-$date-$end'),
              dense: true,
              minTileHeight: 34,
              title: Text(
                '$first → ${shortDayLabel(end, today: today)}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              children: [
                Builder(
                  builder: (_) => Column(
                    children: [
                      for (var i = 0; i < count; i++)
                        ListTile(
                          dense: true,
                          title: Text(upcomingDayLabel(date.addDays(i), today)),
                          onTap: widget.onAddOnDay == null
                              ? null
                              : () => widget.onAddOnDay!(date.addDays(i)),
                        ),
                    ],
                  ),
                ),
              ],
            );
          }
          final dateTasks = grouped[date.toString()] ?? const <Task>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                key: ValueKey('upcoming-day-$date'),
                onTap: widget.onAddOnDay == null
                    ? null
                    : () => widget.onAddOnDay!(date),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 5),
                  child: Text(
                    upcomingDayLabel(date, today),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              for (final task in dateTasks) widget.tileBuilder(task),
              const Divider(height: 1),
            ],
          );
        },
      ),
    );
  }
}

/// "Domani · lunedì 30 novembre", "Dopodomani · …", then "Mercoledì 2
/// dicembre" (build 350): the next two days read at a glance.
/// The year appears only outside the current one (build 380).
String upcomingDayLabel(CivilDate date, CivilDate today) {
  final day = longDayLabel(date, today: today);
  final lower = day[0].toLowerCase() + day.substring(1);
  if (date == today.addDays(1)) return 'Domani · $lower';
  if (date == today.addDays(2)) return 'Dopodomani · $lower';
  return day;
}

/// "Vai a data": jumps the timeline to a chosen future day.
class UpcomingDateJump extends StatelessWidget {
  const UpcomingDateJump({
    required this.today,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final CivilDate today;
  final CivilDate? selected;
  final ValueChanged<CivilDate> onSelected;

  /// An icon in the app bar since build 351: the list gains a row. With a
  /// chosen day the icon is filled and the tooltip names the day; the
  /// headings below already show where the list starts.
  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('jump-to-future-date'),
    tooltip: selected == null
        ? 'Vai a data'
        : 'Dal ${shortDayLabel(selected!, today: today)}',
    isSelected: selected != null,
    onPressed: () => _pick(context),
    icon: const Icon(Icons.calendar_month_outlined),
    selectedIcon: const Icon(Icons.calendar_month),
  );

  Future<void> _pick(BuildContext context) async {
    final tomorrow = today.addDays(1).asLocalDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: selected?.asLocalDate ?? tomorrow,
      firstDate: tomorrow,
      lastDate: DateTime(today.year + 10, 12, 31),
      helpText: 'Vai rapidamente a una data',
    );
    if (picked != null) onSelected(CivilDate.fromDateTime(picked));
  }
}
