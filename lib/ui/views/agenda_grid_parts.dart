import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/agenda.dart';
import '../../domain/task.dart';
import '../../features/semble/semble.dart';
import '../app_style.dart';
import 'agenda_colors.dart';
import 'agenda_now_tick.dart';

/// Pieces shared by the hour grids of the Day view and of Week / 3 days:
/// creating on free time, block placement, folded hours and the now line.

typedef AgendaSpan = ({int start, int end});

/// [minute] of [date] as a local time.
DateTime agendaAt(CivilDate date, int minute) =>
    DateTime(date.year, date.month, date.day, minute ~/ 60, minute % 60);

/// Press-and-drag on free time (build 221): pressed minute, current span
/// and, in the week, the column it started in.
class AgendaDragCreate {
  CivilDate? date;
  int? _pressed;
  AgendaSpan? span;

  void start(int minute, [CivilDate? on]) {
    date = on;
    _pressed = minute;
    span = dragSpan(minute, minute + 60);
  }

  void move(int minute) => span = dragSpan(_pressed!, minute);

  Widget preview(
    Key key,
    TimelineScale scale, {
    required double left,
    required double right,
  }) {
    final range = span!;
    return Positioned(
      key: key,
      top: scale.y(range.start),
      height: scale.y(range.end) - scale.y(range.start),
      left: left,
      right: right,
      child: AgendaDragGhost(span: range),
    );
  }

  /// The span dragged so far, clearing the drag.
  AgendaSpan? take() {
    final taken = span;
    date = null;
    _pressed = null;
    span = null;
    return taken;
  }
}

/// Free time under the blocks: a tap gives the half hour touched, like
/// Google Calendar; hold and drag gives a span. [update] is the owner's
/// setState, so the ghost follows the finger.
Widget agendaFreeTime({
  required Key key,
  required TimelineScale scale,
  required AgendaDragCreate drag,
  required void Function(VoidCallback change) update,
  required void Function(int minute) onTap,
  required void Function(AgendaSpan span) onDragged,
  CivilDate? date,
}) {
  int minuteOf(Offset position) => scale.minuteAt(position.dy);
  return Positioned.fill(
    child: GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => onTap(
        (minuteOf(details.localPosition) ~/ 30 * 30).clamp(0, 23 * 60 + 30),
      ),
      onLongPressStart: (details) =>
          update(() => drag.start(minuteOf(details.localPosition), date)),
      onLongPressMoveUpdate: (details) =>
          update(() => drag.move(minuteOf(details.localPosition))),
      onLongPressEnd: (_) {
        AgendaSpan? span;
        update(() => span = drag.take());
        if (span case final dragged?) onDragged(dragged);
      },
      onLongPressCancel: () => update(drag.take),
    ),
  );
}

/// [block] in its slot: [left] is where the lanes start, [gap] the space
/// left between neighbouring blocks.
Positioned agendaBlockBox({
  required TimelineBlock block,
  required TimelineScale scale,
  required double width,
  required double left,
  required double gap,
  required Widget child,
  Key? key,
}) {
  final slot = timelineSlot(block, width);
  final top = scale.y(block.startMinute);
  return Positioned(
    key: key,
    top: top + gap / 2,
    height: scale.y(block.endMinute) - top - gap,
    left: left + slot.left,
    width: slot.width - gap,
    child: child,
  );
}

/// A folded night hour: a faint band.
Widget agendaFoldedHour(
  BuildContext context,
  TimelineScale scale,
  int hour, {
  double left = 0,
}) => Positioned(
  top: scale.y(hour * 60),
  left: left,
  right: 0,
  height: scale.hourHeights[hour],
  child: IgnorePointer(
    child: ColoredBox(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.03),
    ),
  ),
);

/// Today's column: events already over under a light veil and the red
/// line of now, both redrawn by one minute tick (build 380).
Widget agendaNowLayer({
  required DateTime Function() now,
  required List<TimelineBlock> blocks,
  required TimelineScale scale,
  required String keyPrefix,
  required Positioned Function(TimelineBlock block, Key key, Widget child)
  place,
  required BorderRadius radius,
  double lineLeft = 0,
}) => AgendaNowTick(
  now: now,
  builder: (context, now) {
    final scheme = Theme.of(context).colorScheme;
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            if (!MediaQuery.highContrastOf(context))
              for (final block in blocks)
                if (!block.entry.end.isAfter(now))
                  place(
                    block,
                    ValueKey('$keyPrefix-ended-${block.entry.instanceId}'),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        color: scheme.surface.withValues(
                          alpha: scheme.brightness == Brightness.dark
                              ? 0.18
                              : 0.45,
                        ),
                      ),
                    ),
                  ),
            Positioned(
              key: ValueKey('$keyPrefix-now'),
              top: scale.y(now.hour * 60 + now.minute) - 4,
              left: lineLeft,
              right: 0,
              child: IgnorePointer(
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: scheme.error,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Expanded(child: Container(height: 2, color: scheme.error)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  },
);

/// The span being dragged out for a new event, with its times.
class AgendaDragGhost extends StatelessWidget {
  const AgendaDragGhost({required this.span, super.key});

  final AgendaSpan span;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String time(int minute) =>
        '${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')}';
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.25),
          border: Border.all(color: scheme.primary, width: 1.5),
          borderRadius: AppRadius.block,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 4, 0),
          child: Text(
            '${time(span.start)}–${time(span.end)}',
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// Cancelled bookings are still displayed but do not clash.
({Set<String> clashing, Set<String> inSemble}) agendaWarnings(
  CivilDate day,
  List<AgendaEntry> entries,
) => (
  clashing: agendaOverlaps(
    entries.where((entry) => !entry.isSembleCancelled).toList(),
  ).keys.toSet(),
  inSemble: SembleLayer.shared.overlapsFor(day, entries),
);

typedef AgendaBlockStyle = ({Color fill, bool outlined, Color onColor});

AgendaBlockStyle agendaBlockStyle(
  AgendaEntry entry,
  Color fill,
  ColorScheme scheme,
) {
  final cancelled = entry.isSembleCancelled;
  final outlined = entry.unanswered || cancelled;
  final onColor = cancelled
      ? scheme.onSurfaceVariant
      : outlined
      ? scheme.onSurface
      : agendaOnFill(fill);
  return (fill: fill, outlined: outlined, onColor: onColor);
}

/// Day and week share gestures and border precedence. The compact week
/// uses the original calendar colour for its accent, before tinting.
Widget agendaTimedEvent({
  required AgendaEntry entry,
  required ColorScheme scheme,
  required AgendaBlockStyle style,
  required Color accent,
  required bool clash,
  required bool inSemble,
  required bool compact,
  required Future<void> Function(AgendaEntry) onTap,
  required Future<void> Function(AgendaEntry)? onLongPress,
  required Widget child,
}) {
  final (:fill, :outlined, onColor: _) = style;
  final warningWidth = compact ? 1.5 : 2.0;
  return Material(
    color: outlined ? scheme.surface : fill,
    shape: RoundedRectangleBorder(
      borderRadius: compact ? AppRadius.chip : AppRadius.block,
      side: clash
          ? BorderSide(color: scheme.error, width: warningWidth)
          : inSemble
          ? BorderSide(
              color: SemblePalette.overlap(scheme),
              width: warningWidth,
            )
          : outlined
          ? BorderSide(color: fill, width: 1.5)
          : BorderSide(color: agendaAccentText(accent, scheme), width: 0.8),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => unawaited(onTap(entry)),
      onLongPress: onLongPress == null
          ? null
          : () => unawaited(onLongPress(entry)),
      child: child,
    ),
  );
}
