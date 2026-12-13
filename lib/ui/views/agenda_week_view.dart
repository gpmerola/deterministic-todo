import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart';

import '../../domain/agenda.dart';
import '../../domain/calendar_visit_groups.dart';
import '../../domain/clock.dart';
import '../../domain/task.dart';
import '../../features/semble/semble.dart';
import '../../services/agenda_marks.dart';
import '../app_style.dart';
import 'agenda_chip.dart';
import 'agenda_colors.dart';
import 'agenda_day_view.dart';
import 'agenda_event_label.dart';
import 'agenda_now_tick.dart';
import 'agenda_page_cache.dart';
import 'agenda_page_frame.dart';
import 'agenda_weeks_view.dart' show mondayOf;
import 'calendar_visit_group.dart';

/// Day columns with hours to scale, like Google Calendar's week view: free
/// slots are visible at a glance. Seven days from Monday, or [dayCount] = 3
/// from today (wider columns: titles and times readable on a phone). Swipe
/// sideways for the previous or next page; each page reads the provider
/// when built.
class AgendaWeekView extends StatefulWidget {
  const AgendaWeekView({
    this.dayCount = 7,
    required this.today,
    required this.revision,
    required this.loadDays,
    required this.peekDays,
    required this.colors,
    required this.onOpenDay,
    required this.onOpen,
    this.onLongPress,
    this.onCreate,
    this.controller,
    this.onPeriodChanged,
    this.now,
    super.key,
  });

  /// Quick actions on long press; null: none.
  final Future<void> Function(AgendaEntry entry)? onLongPress;

  /// 7 (week from Monday) or 3 (from today).
  final int dayCount;
  final CivilDate today;
  final int revision;
  final AgendaDaysLoader loadDays;
  final AgendaDaysPeek peekDays;
  final Map<String, Color?> colors;
  final ValueChanged<CivilDate> onOpenDay;
  final Future<void> Function(AgendaEntry entry) onOpen;

  /// Null where events are read-only (the web mirror).
  final AgendaCreateAt? onCreate;
  final PageController? controller;
  final ValueChanged<CivilDate>? onPeriodChanged;
  final DateTime Function()? now;

  static const weeksBack = 130;
  static const weeksAhead = 400;
  static const hourHeight = 48.0;

  @override
  State<AgendaWeekView> createState() => _AgendaWeekViewState();
}

class _AgendaWeekViewState extends State<AgendaWeekView> {
  /// Starts on the current week when no controller is given.
  late final PageController _ownController = PageController(
    initialPage: AgendaWeekView.weeksBack,
  );
  final _cache = AgendaPageCache<List<AgendaDay>>();

  @override
  void initState() {
    super.initState();
    final initial = (widget.controller ?? _ownController).initialPage;
    _cache.focus(initial);
    _cache.addListener(_onPagesChanged);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _prepareNeighbours(initial),
    );
  }

  /// Preparation steps still to run, one per timer tick.
  final _steps = <VoidCallback>[];
  Timer? _stepTimer;

  /// While the page rests, lays out the text of the previous and next week
  /// one day at a time, from data already in memory: no provider read,
  /// nothing drawn. The swipe then finds the paragraphs ready (build 365).
  /// A step waits while a frame or an animation is pending, without
  /// polling faster than every 100 ms; a new resting page restarts.
  void _prepareNeighbours(int page) {
    _steps
      ..clear()
      ..addAll([
        for (final neighbour in [page + 1, page - 1])
          if (neighbour >= 0 &&
              neighbour < AgendaWeekView.weeksBack + AgendaWeekView.weeksAhead)
            () => _preparePage(neighbour),
      ]);
    _schedule(const Duration(milliseconds: 100));
  }

  void _schedule(Duration delay) {
    _stepTimer?.cancel();
    _stepTimer = _steps.isEmpty ? null : Timer(delay, _step);
  }

  void _step() {
    if (!mounted) return;
    final scheduler = SchedulerBinding.instance;
    if (scheduler.transientCallbackCount > 0 || scheduler.hasScheduledFrame) {
      _schedule(const Duration(milliseconds: 100));
      return;
    }
    _steps.removeAt(0)();
    _schedule(Duration.zero);
  }

  void _preparePage(int page) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final monday = _mondayOf(page);
    final days = _cache.read(
      page,
      () => widget.peekDays(monday, widget.dayCount),
    );
    if (days == null || days.isEmpty) return;
    final plan = WeekPagePlan(days, monday, widget.dayCount);
    final text = AgendaLabelText.forMaterial(context);
    final scheme = Theme.of(context).colorScheme;
    final width = box.size.width;
    final colors = widget.colors;
    _steps.insertAll(0, [
      for (final date in plan.dates)
        () => plan.prepareDay(date, width, text, colors, scheme),
    ]);
  }

  void _onPagesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _stepTimer?.cancel();
    _cache.dispose();
    _ownController.dispose();
    super.dispose();
  }

  CivilDate _mondayOf(int page) => widget.dayCount == 7
      ? mondayOf(widget.today).addDays((page - AgendaWeekView.weeksBack) * 7)
      : widget.today.addDays(
          (page - AgendaWeekView.weeksBack) * widget.dayCount,
        );

  @override
  void didUpdateWidget(covariant AgendaWeekView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.today != widget.today ||
        oldWidget.dayCount != widget.dayCount) {
      _cache.invalidate(clear: true);
    } else if (oldWidget.revision != widget.revision) {
      _cache.invalidate();
    }
  }

  Future<void> _fetch(int page) => _cache.load(
    page,
    () => widget.loadDays(_mondayOf(page), widget.dayCount),
  );

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollEndNotification>(
        onNotification: (notification) {
          final controller = widget.controller ?? _ownController;
          if (notification.depth == 0 && controller.hasClients) {
            _prepareNeighbours(controller.page!.round());
          }
          return false;
        },
        child: _pages(),
      );

  Widget _pages() => PageView.builder(
    onPageChanged: (index) {
      _cache.focus(index);
      widget.onPeriodChanged?.call(_mondayOf(index));
    },
    key: const PageStorageKey('agenda-week'),
    controller: widget.controller ?? _ownController,
    itemCount: AgendaWeekView.weeksBack + AgendaWeekView.weeksAhead,
    itemBuilder: (context, page) {
      final monday = _mondayOf(page);
      final days = _cache.read(
        page,
        () => widget.peekDays(monday, widget.dayCount),
      );
      if (_cache.needsLoad(page)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_fetch(page));
        });
      }
      return AgendaPageFrame(
        failed: _cache.failed(page),
        loading: _cache.loading(page),
        onRetry: () => unawaited(
          _cache.retry(
            page,
            () => widget.loadDays(_mondayOf(page), widget.dayCount),
          ),
        ),
        child: AgendaWeekPage(
          key: ValueKey('agenda-week-$monday'),
          monday: monday,
          dayCount: widget.dayCount,
          today: widget.today,
          days: days ?? const [],
          colors: widget.colors,
          onOpenDay: widget.onOpenDay,
          onOpen: widget.onOpen,
          onLongPress: widget.onLongPress,
          onCreate: widget.onCreate,
          now: widget.now ?? AppClock.now,
        ),
      );
    },
  );
}

/// Days, groups, blocks and hour scale of one week page: pure, shared by
/// the page and by the preparation of its neighbours (build 365).
class WeekPagePlan {
  WeekPagePlan(List<AgendaDay> days, CivilDate monday, int dayCount)
    : byDate = {for (final day in days) day.date: day},
      dates = [for (var i = 0; i < dayCount; i++) monday.addDays(i)] {
    for (final date in dates) {
      final items = calendarVisitItems(byDate[date]?.entries ?? const [], date);
      itemsByDate[date] = items;
      blocksByDate[date] = layoutDayTimeline(
        items.map((item) => item.timelineEntry).toList(),
        date,
        minMinutes: 25,
      );
    }
    scale = TimelineScale.forBlocks(
      blocksByDate.values.expand((blocks) => blocks),
      hourHeight: AgendaWeekView.hourHeight,
    );
  }

  final Map<CivilDate, AgendaDay> byDate;
  final List<CivilDate> dates;
  final itemsByDate = <CivilDate, List<CalendarVisitItem>>{};
  final blocksByDate = <CivilDate, List<TimelineBlock>>{};
  late final TimelineScale scale;

  /// Hour labels on the left of every page.
  static const gutter = 36.0;

  /// Padding between a block's edge and its label.
  static const labelPadding = EdgeInsets.fromLTRB(2, 1, 1, 0);

  /// Lays out the labels this page will draw at [pageWidth], one day at a
  /// time, so that building it later finds its text ready.
  void prepareDay(
    CivilDate date,
    double pageWidth,
    AgendaLabelText text,
    Map<String, Color?> colors,
    ColorScheme scheme,
  ) {
    final width = (pageWidth - gutter) / dates.length;
    if (width <= 0) return;
    final grouped = {
      for (final item in itemsByDate[date] ?? const <CalendarVisitItem>[])
        if (item.grouped) item.first.instanceId,
    };
    for (final block in blocksByDate[date] ?? const <TimelineBlock>[]) {
      if (grouped.contains(block.entry.instanceId)) continue;
      final entry = block.entry;
      final size = labelPadding.deflateSize(
        Size(
          timelineSlot(block, width).width - 1,
          scale.y(block.endMinute) - scale.y(block.startMinute) - 1,
        ),
      );
      if (size.width <= 0 || size.height <= 0) continue;
      prepareAgendaEventLabel(
        text,
        size,
        title: AgendaMarks.displayTitle(entry),
        startTime: compactTime(entry.start),
        span: weekBlockSpan(entry),
        color: weekBlockStyle(
          entry,
          colors[entry.calendarIds.first] ?? scheme.primary,
          scheme,
        ).onColor,
        cancelled: entry.isSembleCancelled,
      );
    }
  }
}

/// Start and end, shown in wide blocks (three days).
String weekBlockSpan(AgendaEntry entry) =>
    '${compactTime(entry.start)}–${compactTime(entry.end)}';

/// Fill and text colour of a week block.
({Color fill, bool outlined, Color onColor}) weekBlockStyle(
  AgendaEntry entry,
  Color color,
  ColorScheme scheme,
) {
  final fill = agendaEventFill(color, scheme);
  // Unanswered invitations: outlined, not filled, like Google Calendar;
  // cancelled Semble bookings too, faded (build 303).
  final cancelled = entry.isSembleCancelled;
  final outlined = entry.unanswered || cancelled;
  final onColor = cancelled
      ? scheme.onSurfaceVariant
      : outlined
      ? scheme.onSurface
      : agendaOnFill(fill);
  return (fill: fill, outlined: outlined, onColor: onColor);
}

class AgendaWeekPage extends StatefulWidget {
  const AgendaWeekPage({
    required this.monday,
    this.dayCount = 7,
    required this.today,
    required this.days,
    required this.colors,
    required this.onOpenDay,
    required this.onOpen,
    required this.onCreate,
    required this.now,
    this.onLongPress,
    super.key,
  });

  final Future<void> Function(AgendaEntry entry)? onLongPress;

  /// First day shown (a Monday in the week view).
  final CivilDate monday;
  final int dayCount;
  final CivilDate today;
  final List<AgendaDay> days;
  final Map<String, Color?> colors;
  final ValueChanged<CivilDate> onOpenDay;
  final Future<void> Function(AgendaEntry entry) onOpen;
  final AgendaCreateAt? onCreate;
  final DateTime Function() now;

  @override
  State<AgendaWeekPage> createState() => _AgendaWeekPageState();
}

class _AgendaWeekPageState extends State<AgendaWeekPage> {
  static const _gutter = WeekPagePlan.gutter;
  static const _hour = AgendaWeekView.hourHeight;
  ScrollController? _scroll;

  /// Press-and-drag on free time (build 221).
  CivilDate? _dragDate;
  int? _pressed;
  ({int start, int end})? _drag;

  /// Hours of the page, shared by all its columns so they line up; empty
  /// night hours are folded.
  TimelineScale scale = TimelineScale.forBlocks(const [], hourHeight: _hour);

  /// Around now in the current week, otherwise from 07:30.
  ScrollController get scroll => _scroll ??= ScrollController(
    initialScrollOffset: scale.y(
      _containsToday ? math.max(0, widget.now().hour - 1) * 60 : 7 * 60 + 30,
    ),
  );

  bool get _containsToday {
    final offset = widget.today.asLocalDate
        .difference(widget.monday.asLocalDate)
        .inDays;
    return offset >= 0 && offset < widget.dayCount;
  }

  @override
  void initState() {
    super.initState();
    // Amber edges follow the layer, e.g. one removed by hand (build 307).
    SembleLayer.shared.addListener(_sembleChanged);
  }

  void _sembleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SembleLayer.shared.removeListener(_sembleChanged);
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = WeekPagePlan(widget.days, widget.monday, widget.dayCount);
    final byDate = plan.byDate;
    final dates = plan.dates;
    final itemsByDate = plan.itemsByDate;
    final blocksByDate = plan.blocksByDate;
    scale = plan.scale;
    final allDay = [
      for (final date in dates)
        [
          for (final entry in byDate[date]?.entries ?? const <AgendaEntry>[])
            if (entry.allDay) entry,
        ],
    ];
    final allDayRows = math.min(
      2,
      allDay.fold(0, (rows, list) => math.max(rows, list.length)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: agendaDateHeaderFill(theme.colorScheme),
          child: Row(
            children: [
              const SizedBox(width: _gutter),
              for (final date in dates)
                Expanded(
                  child: pastAgendaDay(
                    context,
                    date.compareTo(widget.today) < 0,
                    _dayHeader(context, date),
                  ),
                ),
            ],
          ),
        ),
        if (allDayRows > 0)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(width: _gutter),
              for (var i = 0; i < dates.length; i++)
                Expanded(
                  child: pastAgendaDay(
                    context,
                    dates[i].compareTo(widget.today) < 0,
                    InkWell(
                      onTap: () => widget.onOpenDay(dates[i]),
                      child: SizedBox(
                        height: allDayRows * 18.0 + 4,
                        child: Column(
                          children: [
                            for (final entry in allDay[i].take(
                              allDay[i].length > allDayRows
                                  ? allDayRows - 1
                                  : allDayRows,
                            ))
                              AgendaChip(
                                entry: entry,
                                color:
                                    widget.colors[entry.calendarIds.first] ??
                                    theme.colorScheme.primary,
                              ),
                            if (allDay[i].length > allDayRows)
                              Text(
                                '+${allDay[i].length - allDayRows + 1}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            controller: scroll,
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context).bottom + 80,
            ),
            child: SizedBox(
              height: scale.total,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: _gutter,
                    child: Stack(
                      children: [
                        for (var hour = 1; hour < 24; hour++)
                          if (!scale.isFolded(hour) ||
                              !scale.isFolded(hour - 1))
                            Positioned(
                              top: scale.y(hour * 60) - 7,
                              right: 4,
                              child: Text(
                                hour.toString().padLeft(2, '0'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                  for (final date in dates)
                    Expanded(
                      child: pastAgendaDay(
                        context,
                        date.compareTo(widget.today) < 0,
                        _column(
                          context,
                          date,
                          byDate[date]?.entries ?? const [],
                          blocksByDate[date]!,
                          {
                            for (final item in itemsByDate[date]!)
                              if (item.grouped) item.first.instanceId: item,
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _dayHeader(BuildContext context, CivilDate date) {
    final theme = Theme.of(context);
    final isToday = date == widget.today;
    final weekday = DateFormat('EEE', 'it').format(date.asLocalDate);
    return InkWell(
      key: ValueKey('agenda-week-day-$date'),
      onTap: () => widget.onOpenDay(date),
      // Long press on the day: a new event that morning (build 380).
      onLongPress: widget.onCreate == null
          ? null
          : () => widget.onCreate!(
              DateTime(date.year, date.month, date.day, 9),
              end: DateTime(date.year, date.month, date.day, 10),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          children: [
            Text(
              weekday[0].toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: isToday
                  ? BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    )
                  : null,
              child: Text(
                '${date.day}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: isToday ? theme.colorScheme.onPrimary : null,
                  fontWeight: isToday ? FontWeight.w800 : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _column(
    BuildContext context,
    CivilDate date,
    List<AgendaEntry> entries,
    List<TimelineBlock> blocks,
    Map<String, CalendarVisitItem> groups,
  ) {
    final theme = Theme.of(context);
    final clashing = agendaOverlaps(
      entries.where((entry) => !entry.isSembleCancelled).toList(),
    ).keys.toSet();
    final inSemble = SembleLayer.shared.overlapsFor(date, entries);
    final line = theme.colorScheme.outlineVariant.withValues(alpha: 0.4);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return DecoratedBox(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: line, width: 0.5)),
          ),
          child: Stack(
            children: [
              // Tapping free time creates an event at that half hour.
              if (widget.onCreate != null)
                Positioned.fill(
                  child: GestureDetector(
                    key: ValueKey('agenda-week-free-$date'),
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      final minutes = scale.minuteAt(details.localPosition.dy);
                      final slot = (minutes ~/ 30 * 30).clamp(0, 23 * 60 + 30);
                      unawaited(
                        widget.onCreate!(
                          DateTime(
                            date.year,
                            date.month,
                            date.day,
                            slot ~/ 60,
                            slot % 60,
                          ),
                        ),
                      );
                    },
                    onLongPressStart: (details) => setState(() {
                      _dragDate = date;
                      _pressed = scale.minuteAt(details.localPosition.dy);
                      _drag = dragSpan(_pressed!, _pressed! + 60);
                    }),
                    onLongPressMoveUpdate: (details) => setState(() {
                      _drag = dragSpan(
                        _pressed!,
                        scale.minuteAt(details.localPosition.dy),
                      );
                    }),
                    onLongPressEnd: (_) {
                      final span = _drag;
                      setState(() {
                        _dragDate = null;
                        _pressed = null;
                        _drag = null;
                      });
                      if (span == null) return;
                      DateTime at(int minute) => DateTime(
                        date.year,
                        date.month,
                        date.day,
                        minute ~/ 60,
                        minute % 60,
                      );
                      unawaited(
                        widget.onCreate!(at(span.start), end: at(span.end)),
                      );
                    },
                    onLongPressCancel: () => setState(() {
                      _dragDate = null;
                      _pressed = null;
                      _drag = null;
                    }),
                  ),
                ),
              AgendaSembleBands(day: date, scale: scale, entries: entries),
              for (var hour = 0; hour < 24; hour++)
                if (scale.isFolded(hour))
                  Positioned(
                    top: scale.y(hour * 60),
                    height: scale.hourHeights[hour],
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.03,
                        ),
                      ),
                    ),
                  ),
              for (var hour = 1; hour < 24; hour++)
                Positioned(
                  top: scale.y(hour * 60),
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Container(height: 0.5, color: line),
                  ),
                ),
              for (final block in blocks)
                Positioned(
                  key: ValueKey('agenda-week-block-${block.entry.instanceId}'),
                  top: scale.y(block.startMinute) + 0.5,
                  height:
                      scale.y(block.endMinute) - scale.y(block.startMinute) - 1,
                  left: timelineSlot(block, width).left + 0.5,
                  width: timelineSlot(block, width).width - 1,
                  child: groups[block.entry.instanceId] != null
                      ? CalendarVisitGroup(
                          item: groups[block.entry.instanceId]!,
                          color:
                              widget.colors[block.entry.calendarIds.first] ??
                              theme.colorScheme.primary,
                          onOpen: widget.onOpen,
                        )
                      : _block(
                          context,
                          block.entry,
                          widget.colors[block.entry.calendarIds.first] ??
                              theme.colorScheme.primary,
                          clash: clashing.contains(block.entry.instanceId),
                          inSemble: inSemble.contains(block.entry.instanceId),
                        ),
                ),
              if (_dragDate == date && _drag != null)
                Positioned(
                  key: ValueKey('agenda-week-drag-$date'),
                  top: scale.y(_drag!.start),
                  height: scale.y(_drag!.end) - scale.y(_drag!.start),
                  left: 0.5,
                  right: 0.5,
                  child: AgendaDragGhost(span: _drag!),
                ),
              if (date == widget.today)
                AgendaNowTick(
                  now: widget.now,
                  // Events of today already over sit under a light veil
                  // (build 380), redrawn with the line by the same tick.
                  builder: (context, now) => Positioned.fill(
                    child: IgnorePointer(
                      child: Stack(
                        children: [
                          if (!MediaQuery.highContrastOf(context))
                            for (final block in blocks)
                              if (!block.entry.end.isAfter(now))
                                Positioned(
                                  key: ValueKey(
                                    'agenda-week-ended-${block.entry.instanceId}',
                                  ),
                                  top: scale.y(block.startMinute) + 0.5,
                                  height:
                                      scale.y(block.endMinute) -
                                      scale.y(block.startMinute) -
                                      1,
                                  left: timelineSlot(block, width).left + 0.5,
                                  width: timelineSlot(block, width).width - 1,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: AppRadius.chip,
                                      color: theme.colorScheme.surface
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                ),
                          Positioned(
                            key: const ValueKey('agenda-week-now'),
                            top: scale.y(now.hour * 60 + now.minute) - 4,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                  Expanded(
                                    child: Container(
                                      height: 2,
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _block(
    BuildContext context,
    AgendaEntry entry,
    Color color, {
    bool clash = false,
    bool inSemble = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final (:fill, :outlined, :onColor) = weekBlockStyle(entry, color, scheme);
    final cancelled = entry.isSembleCancelled;
    return Material(
      color: outlined ? scheme.surface : fill,
      // Overlapping another timed event: outlined in the error colour.
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.chip,
        side: clash
            ? BorderSide(color: scheme.error, width: 1.5)
            // Not a visit, inside bookable Semble time (build 300).
            : inSemble
            ? BorderSide(color: SemblePalette.overlap(scheme), width: 1.5)
            : outlined
            ? BorderSide(color: fill, width: 1.5)
            : BorderSide(color: agendaAccentText(color, scheme), width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => unawaited(widget.onOpen(entry)),
        onLongPress: widget.onLongPress == null
            ? null
            : () => unawaited(widget.onLongPress!(entry)),
        child: Padding(
          padding: WeekPagePlan.labelPadding,
          child: AgendaEventLabel(
            title: AgendaMarks.displayTitle(entry),
            startTime: compactTime(entry.start),
            // The whole span where the block is wide (3 days); the start
            // time must read at a glance (user request, build 220).
            span: weekBlockSpan(entry),
            color: onColor,
            cancelled: cancelled,
          ),
        ),
      ),
    );
  }
}
