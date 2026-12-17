import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/agenda.dart';
import '../../domain/agenda_period.dart';
import '../../domain/calendar_visit_groups.dart';
import '../../domain/task.dart';
import '../../features/semble/semble.dart';
import '../display_dates.dart';
import 'agenda_chip.dart';
import 'agenda_colors.dart';
import 'agenda_page_cache.dart';
import 'agenda_page_frame.dart';
import 'calendar_visit_group.dart';

export '../../domain/agenda_period.dart' show mondayOf;

/// Two, three or four Monday-first weeks. Each page reads only its visible range.
class AgendaWeeksView extends StatefulWidget {
  const AgendaWeeksView({
    required this.today,
    required this.revision,
    required this.loadDays,
    required this.peekDays,
    required this.colors,
    required this.onOpenDay,
    this.onCreateOnDay,
    this.weekCount = 2,
    this.onOpenEntry,
    this.controller,
    this.onPeriodChanged,
    super.key,
  });

  final Future<void> Function(AgendaEntry)? onOpenEntry;
  final int weekCount;
  int get pageDays => weekCount * 7;

  final CivilDate today;
  final int revision;
  final AgendaDaysLoader loadDays;
  final AgendaDaysPeek peekDays;
  final Map<String, Color?> colors;
  final ValueChanged<CivilDate> onOpenDay;

  /// Long press on a day: a new event on that day (build 380).
  final ValueChanged<CivilDate>? onCreateOnDay;
  final PageController? controller;
  final ValueChanged<CivilDate>? onPeriodChanged;

  static const pagesBack = 26;
  static const pagesAhead = 78;

  @override
  State<AgendaWeeksView> createState() => _AgendaWeeksViewState();
}

class _AgendaWeeksViewState extends State<AgendaWeeksView> {
  /// Starts on the current week when no controller is given.
  late final PageController _ownController = PageController(
    initialPage: AgendaWeeksView.pagesBack,
  );
  final _cache = AgendaPageCache<List<AgendaDay>>();

  @override
  void initState() {
    super.initState();
    _cache.focus((widget.controller ?? _ownController).initialPage);
    _cache.addListener(_onPagesChanged);
  }

  void _onPagesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cache.dispose();
    _ownController.dispose();
    super.dispose();
  }

  CivilDate _firstOf(int page) => mondayOf(
    widget.today,
  ).addDays((page - AgendaWeeksView.pagesBack) * widget.pageDays);

  @override
  void didUpdateWidget(covariant AgendaWeeksView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.today != widget.today ||
        oldWidget.weekCount != widget.weekCount) {
      _cache.invalidate(clear: true);
    } else if (oldWidget.revision != widget.revision) {
      _cache.invalidate();
    }
  }

  Future<void> _fetch(int page) =>
      _cache.load(page, () => widget.loadDays(_firstOf(page), widget.pageDays));

  @override
  Widget build(BuildContext context) => PageView.builder(
    onPageChanged: (index) {
      _cache.focus(index);
      widget.onPeriodChanged?.call(_firstOf(index));
    },
    key: const PageStorageKey('agenda-weeks'),
    controller: widget.controller ?? _ownController,
    // Sideways, like the week and day views (build 206).
    itemCount: AgendaWeeksView.pagesBack + AgendaWeeksView.pagesAhead,
    itemBuilder: (context, page) {
      final first = _firstOf(page);
      final days = _cache.read(
        page,
        () => widget.peekDays(first, widget.pageDays),
      );
      if (_cache.needsLoad(page)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_fetch(page));
        });
      }
      return _PullableHeight(
        child: AgendaPageFrame(
          failed: _cache.failed(page),
          loading: _cache.loading(page),
          onRetry: () => unawaited(
            _cache.retry(
              page,
              () => widget.loadDays(_firstOf(page), widget.pageDays),
            ),
          ),
          child: AgendaWeeksPage(
            onOpenEntry: widget.onOpenEntry,
            weekCount: widget.weekCount,
            first: first,
            today: widget.today,
            days: days ?? const [],
            colors: widget.colors,
            onDay: widget.onOpenDay,
            onCreateOnDay: widget.onCreateOnDay,
          ),
        ),
      );
    },
  );
}

/// The weeks grid fills the page and never scrolls; this vertical scroll of
/// exactly the page's height lets a downward drag reach the Calendar's pull
/// to refresh (build 383) without moving the grid.
class _PullableHeight extends StatelessWidget {
  const _PullableHeight({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: SizedBox(height: constraints.maxHeight, child: child),
    ),
  );
}

/// Monday-first weeks filling the available height.
class AgendaWeeksPage extends StatelessWidget {
  const AgendaWeeksPage({
    this.weekCount = 2,
    this.onOpenEntry,
    required this.first,
    required this.today,
    required this.days,
    required this.colors,
    required this.onDay,
    this.onCreateOnDay,
    this.failed = false,
    super.key,
  });

  final Future<void> Function(AgendaEntry)? onOpenEntry;
  final int weekCount;
  final CivilDate first;
  final CivilDate today;
  final List<AgendaDay> days;
  final Map<String, Color?> colors;
  final ValueChanged<CivilDate> onDay;
  final ValueChanged<CivilDate>? onCreateOnDay;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final byDate = {for (final day in days) day.date: day};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (failed) const Text('Impossibile leggere i calendari'),
        const AgendaWeekdayHeader(),
        for (var week = 0; week < weekCount; week++)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < 7; column++)
                  Expanded(
                    child: pastAgendaDay(
                      context,
                      first.addDays(week * 7 + column).compareTo(today) < 0,
                      AgendaDayCell(
                        groupVisits: true,
                        onOpenEntry: onOpenEntry,
                        date: first.addDays(week * 7 + column),
                        today: today,
                        entries:
                            byDate[first.addDays(week * 7 + column)]?.entries ??
                            const [],
                        colors: colors,
                        onDay: onDay,
                        onCreateOnDay: onCreateOnDay,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One day of a grid (2/4 weeks or month): number, then every entry that fits
/// the cell's height, the last slot becoming "+N". [outside] dims days of
/// the neighbouring month.
class AgendaDayCell extends StatelessWidget {
  const AgendaDayCell({
    required this.date,
    required this.today,
    required this.entries,
    required this.colors,
    required this.onDay,
    this.onCreateOnDay,
    this.outside = false,
    this.groupVisits = false,
    this.onOpenEntry,
    this.semble,
    super.key,
  });

  /// Semble layer for the availability strip; defaults to
  /// [SembleLayer.shared].
  final SembleLayer? semble;

  /// Height of one single-line entry (10 px text plus spacing).
  static const chipHeight = 15.0;

  static int _shownHeights(List<double> heights, double available) {
    var used = 0.0;
    var fit = 0;
    for (final height in heights) {
      if (used + height > available) break;
      used += height;
      fit++;
    }
    if (fit == heights.length) return fit;
    while (fit > 0 && used + chipHeight > available) {
      used -= heights[--fit];
    }
    return fit;
  }

  final CivilDate date;
  final CivilDate today;
  final List<AgendaEntry> entries;
  final Map<String, Color?> colors;
  final ValueChanged<CivilDate> onDay;
  final ValueChanged<CivilDate>? onCreateOnDay;
  final bool outside;
  final bool groupVisits;
  final Future<void> Function(AgendaEntry)? onOpenEntry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isToday = date == today;
    final label = date.day == 1
        ? formatCivil(date, 'd MMM', today: today, yearSuffix: ' y')
        : '${date.day}';
    final weekend = date.asLocalDate.weekday >= DateTime.saturday;
    return InkWell(
      key: ValueKey('agenda-day-$date'),
      onTap: () => onDay(date),
      onLongPress: onCreateOnDay == null ? null : () => onCreateOnDay!(date),
      child: DecoratedBox(
        decoration: BoxDecoration(
          // Light weekend tint to find your way around the grid faster.
          color: weekend
              ? theme.colorScheme.onSurface.withValues(alpha: 0.04)
              : null,
          border: Border(
            top: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              width: 0.5,
            ),
            left: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.25),
              width: 0.5,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
          child: ListenableBuilder(
            listenable: semble ?? SembleLayer.shared,
            builder: (context, _) => LayoutBuilder(
              builder: (context, constraints) {
                // No availability bar in the grids: clutter for the user
                // (build 301); only the amber mark on events in it.
                final layer = semble ?? SembleLayer.shared;
                final inSemble = layer.overlapsFor(date, entries);
                final items = groupVisits
                    ? calendarVisitItems(entries, date)
                    : entries.map((e) => CalendarVisitItem([e])).toList();
                final shown = _shownHeights([
                  for (final item in items)
                    item.grouped
                        ? CalendarVisitGroup.height
                        : item.first.allDay || item.first.isTask
                        ? chipHeight
                        : AgendaChip.twoLineHeight,
                ], constraints.maxHeight - 19);
                final hiddenCount = items
                    .skip(shown)
                    .fold<int>(0, (sum, item) => sum + item.entries.length);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ColoredBox(
                      color: agendaDateHeaderFill(theme.colorScheme),
                      child: Center(
                        child: Container(
                          height: 17,
                          constraints: const BoxConstraints(minWidth: 17),
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          alignment: Alignment.center,
                          decoration: isToday
                              ? BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  borderRadius: BorderRadius.circular(9),
                                )
                              : null,
                          child: Text(
                            label,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10.5,
                              fontWeight: isToday ? FontWeight.w800 : null,
                              color: isToday
                                  ? theme.colorScheme.onPrimary
                                  : outside
                                  ? theme.colorScheme.onSurfaceVariant
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    for (final item in items.take(shown))
                      if (item.grouped)
                        CalendarVisitGroup(
                          item: item,
                          fill: agendaEventFill(
                            colors[item.first.calendarIds.first] ??
                                theme.colorScheme.primary,
                            theme.colorScheme,
                          ),
                          edge: agendaAccentText(
                            colors[item.first.calendarIds.first] ??
                                theme.colorScheme.primary,
                            theme.colorScheme,
                          ),
                          onOpen:
                              onOpenEntry ??
                              (_) async {
                                onDay(date);
                              },
                          // In the grids a group opens the day; the day
                          // view expands it (user request, build 300).
                          onTap: () => onDay(date),
                        )
                      else
                        AgendaChip(
                          entry: item.first,
                          twoLines: true,
                          day: date,
                          inSemble: inSemble.contains(item.first.instanceId),
                          color:
                              colors[item.first.calendarIds.first] ??
                              theme.colorScheme.primary,
                        ),
                    if (hiddenCount > 0)
                      Text(
                        '+$hiddenCount',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 9.5,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
