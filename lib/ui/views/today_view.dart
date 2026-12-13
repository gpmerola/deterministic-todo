import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../domain/clock.dart';
import '../../domain/task.dart';
import '../../services/evening_routine.dart';

/// Today: overdue items under their own header, then today's and Inbox items.
/// [tasks] are already filtered by SQL and ordered.
class TodayTaskList extends StatefulWidget {
  const TodayTaskList({
    required this.tasks,
    this.controller,
    required this.today,
    required this.tileBuilder,
    this.database,
    super.key,
  });

  final AppDatabase? database;
  final ScrollController? controller;
  final List<Task> tasks;
  final String today;
  final Widget Function(Task task) tileBuilder;

  @override
  State<TodayTaskList> createState() => _TodayTaskListState();
}

class _TodayTaskListState extends State<TodayTaskList> {
  late Stream<Set<String>>? flags = widget.database == null
      ? null
      : EveningRoutine(widget.database!).watch();

  @override
  void didUpdateWidget(covariant TodayTaskList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.database != widget.database) {
      flags = widget.database == null
          ? null
          : EveningRoutine(widget.database!).watch();
    }
  }

  @override
  Widget build(BuildContext context) => flags == null
      ? _list(const {})
      : StreamBuilder<Set<String>>(
          stream: flags,
          builder: (context, snapshot) {
            if (!snapshot.hasData && !snapshot.hasError) {
              return const Center(child: CircularProgressIndicator());
            }
            // If preferences cannot be read, keep every task accessible.
            return _list(snapshot.data ?? const {});
          },
        );

  Widget _list(Set<String> eveningIds) {
    final tasks = widget.tasks;
    final today = widget.today;
    final tileBuilder = widget.tileBuilder;
    final evening = <Task>[];
    final overdue = <Task>[];
    final current = <Task>[];
    final daily = <Task>[];
    for (final task in tasks) {
      if (eveningIds.contains(EveningRoutine.identity(task))) {
        evening.add(task);
      } else if (task.recurrence == everyDayRecurrence) {
        daily.add(task);
      } else if (task.showDate != null && task.showDate!.compareTo(today) < 0) {
        overdue.add(task);
      } else {
        current.add(task);
      }
    }
    // Null entries are presentation markers, never persisted positions.
    final rows = <Task?>[
      if (overdue.isNotEmpty) null,
      ...overdue,
      if (overdue.isNotEmpty && (current.isNotEmpty || daily.isNotEmpty)) null,
      ...current,
      if (current.isNotEmpty && daily.isNotEmpty) null,
      ...daily,
    ];
    return ListView.builder(
      controller: widget.controller,
      // With its own controller the list is not "primary": without this a
      // Today shorter than the screen refuses the drag and pull to refresh
      // never starts (build 383).
      physics: const AlwaysScrollableScrollPhysics(),
      key: const PageStorageKey('task-list-today'),
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: rows.length + (evening.isEmpty ? 0 : 1),
      itemBuilder: (_, index) {
        if (index == rows.length) {
          return _EveningGroup(
            db: widget.database!,
            today: today,
            children: [for (final task in evening) tileBuilder(task)],
          );
        }
        final task = rows[index];
        if (task != null) return tileBuilder(task);
        if (index == 0 && overdue.isNotEmpty) {
          return const _GroupHeader(
            key: ValueKey('today-group-overdue'),
            label: 'Arretrate',
            overdue: true,
          );
        }
        if (overdue.isNotEmpty && index == overdue.length + 1) {
          return const _GroupHeader(
            key: ValueKey('today-group-current'),
            label: 'Oggi',
          );
        }
        return const Padding(
          key: ValueKey('today-daily-divider'),
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Divider(height: 1),
        );
      },
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label, this.overdue = false, super.key});
  final String label;
  final bool overdue;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Row(
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: overdue ? colors.error : colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Divider(
              color: overdue ? colors.error.withValues(alpha: 0.28) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _EveningGroup extends StatefulWidget {
  const _EveningGroup({
    required this.db,
    required this.today,
    required this.children,
  });
  final AppDatabase db;
  final String today;
  final List<Widget> children;
  @override
  State<_EveningGroup> createState() => _EveningGroupState();
}

class _EveningGroupState extends State<_EveningGroup>
    with WidgetsBindingObserver {
  Timer? timer;
  StreamSubscription<int>? subscription;
  int minutes = EveningRoutine.defaultMinutes;
  bool expanded = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listen();
  }

  void _listen() {
    subscription?.cancel();
    subscription = EveningRoutine(widget.db).watchStart().listen((value) {
      minutes = value;
      _refresh();
    }, onError: (Object _) => _refresh());
  }

  @override
  void didUpdateWidget(_EveningGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.db != widget.db) _listen();
    if (oldWidget.today != widget.today) _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    if (!mounted) return;
    timer?.cancel();
    final now = AppClock.now();
    final start = DateTime(
      now.year,
      now.month,
      now.day,
      minutes ~/ 60,
      minutes % 60,
    );
    final evening = !now.isBefore(start);
    if (!evening) timer = Timer(start.difference(now), _refresh);
    setState(() => expanded = evening);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: PageStorageKey('evening-${widget.today}-$minutes-$expanded'),
    initiallyExpanded: expanded,
    leading: const Icon(Icons.bedtime_outlined),
    title: Row(
      children: [
        const Flexible(child: Text('Routine serale')),
        const SizedBox(width: 8),
        Text(
          '${widget.children.length}',
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ],
    ),
    children: widget.children,
  );
}
