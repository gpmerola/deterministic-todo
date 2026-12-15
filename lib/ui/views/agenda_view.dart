import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/sync/synced_settings.dart';
import '../../domain/agenda.dart';
import '../../domain/agenda_request.dart';
import '../../domain/task.dart';
import '../../features/semble/semble.dart';
import '../../services/agenda_backup.dart';
import '../../services/agenda_marks.dart';
import '../../services/agenda_reminders.dart';
import '../../services/agenda_service.dart';
import '../../services/agenda_tasks.dart';
import '../../services/calendar_shortcut_service.dart' show CalendarLaunch;
import '../../services/error_reporting.dart';
import '../../services/platform_runtime_native.dart'
    if (dart.library.js_interop) '../../services/platform_runtime_web.dart';
import '../display_dates.dart';
import 'agenda_backup_sheet.dart';
import 'agenda_calendar_picker.dart';
import 'agenda_colors.dart';
import 'agenda_day_view.dart';
import 'agenda_event_flows.dart';
import 'agenda_header.dart';
import 'agenda_load_controller.dart';
import 'agenda_week_view.dart';
import 'agenda_weeks_view.dart';

export 'agenda_calendar_picker.dart'
    show AgendaCalendarPicker, AgendaPickerResult;

/// Read-only agenda that merges every calendar the phone already syncs
/// (Google, Outlook/Exchange work accounts…). Android only.
class AgendaView extends StatefulWidget {
  const AgendaView({
    required this.service,
    required this.today,
    this.onOpenTask,
    this.onCreateTask,
    this.onSearch,
    this.onSettings,
    this.onChanged,
    this.onPull,
    this.launch,
    this.todayRequest = 0,
    this.autoSyncEvery = const Duration(minutes: 3),
    this.syncSettle = const Duration(seconds: 30),
    super.key,
  });

  /// Pull to refresh: the shell's general sync (tasks, web copy, message),
  /// run beside this view's own reload (build 383).
  final Future<void> Function()? onPull;

  /// Set by a Semble conflict notification's tap; consumed (reset to null)
  /// once the event's sheet or its day is open.
  final ValueNotifier<CalendarLaunch?>? launch;

  /// After a change made here (event, calendars, filters): the shell
  /// refreshes the web mirror.
  final VoidCallback? onChanged;

  final AgendaService service;

  /// The shell's search and settings, offered here because the app bar is
  /// hidden in Agenda.
  final VoidCallback? onSearch;
  final VoidCallback? onSettings;

  /// Opens a Todo task shown in the Agenda; the shell owns the task editor.
  final Future<void> Function(String taskId)? onOpenTask;

  /// Creates a linked Todo task from an event (Preparare / Follow-up).
  final Future<void> Function(String title, CivilDate date, String notes)?
  onCreateTask;
  final CivilDate today;
  final int todayRequest;

  /// While the Calendar is shown and the app in front, Google is asked to
  /// sync and the events re-read this often (build 390). Never in the
  /// background: the timer stops with the view or the app.
  final Duration autoSyncEvery;

  /// After a sync request, the events are re-read once more this much later,
  /// when Google has usually delivered (build 390).
  final Duration syncSettle;

  @override
  State<AgendaView> createState() => _AgendaViewState();
}

class _AgendaViewState extends State<AgendaView> with WidgetsBindingObserver {
  late final loader = AgendaLoadController(
    widget.service,
    adjustEntries: (calendars, hidden) =>
        SembleLayer.shared.adjustEntries(calendars, hidden),
  );
  bool _wasBackground = false;
  AgendaAccess? access;
  List<AgendaCalendar> calendars = const [];
  Set<String> hidden = const {};
  AgendaFilter filter = AgendaFilter.none;
  late CivilDate selectedDay = widget.today;
  bool get hasFilters =>
      hidden.isNotEmpty ||
      filter.isActive ||
      filter.hideHolidays ||
      filter.hiddenEvents.isNotEmpty;
  void _periodChanged(CivilDate first, int count) {
    final last = first.addDays(count);
    if (selectedDay.asLocalDate.isBefore(first.asLocalDate) ||
        !selectedDay.asLocalDate.isBefore(last.asLocalDate)) {
      selectedDay = first;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  AgendaViewMode mode = AgendaViewMode.fourWeeks;

  /// Kept in the date picker and event details.
  String? zone;

  /// Bumped on every successful reload so month grids drop cached events.
  int revision = 0;
  var weeksPage = PageController(
    initialPage: AgendaWeeksView.pagesBack,
    keepPage: false,
  );
  var weekPage = PageController(
    initialPage: AgendaWeekView.weeksBack,
    keepPage: false,
  );
  var threeDaysPage = PageController(
    initialPage: AgendaWeekView.weeksBack,
    keepPage: false,
  );
  bool loading = true;
  bool failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AgendaBackup.pending.addListener(_backupChanged);
    SembleLayer.shared.addListener(_sembleChanged);
    SyncedSettings.remoteChanges.addListener(_preferencesChanged);
    AgendaMarks.keys.addListener(_marksChanged);
    widget.launch?.addListener(_launchRequested);
    widget.service.remoteChanges?.addListener(_remoteChanged);
    widget.service.watchRemote(true);
    _seedFromMemory();
    unawaited(_load(changed: false));
    _startAutoSync();
  }

  Timer? _autoSync;
  Timer? _settle;

  void _startAutoSync() {
    _autoSync?.cancel();
    _autoSync = Timer.periodic(widget.autoSyncEvery, (_) => _autoTick());
  }

  void _stopAutoSync() {
    _autoSync?.cancel();
    _settle?.cancel();
    _autoSync = _settle = null;
  }

  void _autoTick() {
    if (!mounted) return;
    unawaited(widget.service.requestCloudSync());
    unawaited(_load(changed: false));
    _settleLater();
  }

  void _settleLater() {
    _settle?.cancel();
    _settle = Timer(widget.syncSettle, () {
      if (mounted) unawaited(_load(changed: false));
    });
  }

  @override
  void didUpdateWidget(covariant AgendaView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.today != widget.today) unawaited(_load());
    if (oldWidget.todayRequest != widget.todayRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goTo(widget.today);
      });
    }
    if (oldWidget.launch != widget.launch) {
      oldWidget.launch?.removeListener(_launchRequested);
      widget.launch?.addListener(_launchRequested);
    }
  }

  void _launchRequested() => unawaited(_openLaunch());

  /// A conflict notification's tap (build 306): the event's sheet, with
  /// «Blocca in Semble» first, or the day of the first of several events.
  /// Waits for the calendars of the first load.
  Future<void> _openLaunch() async {
    final notifier = widget.launch;
    final target = notifier?.value;
    if (target == null || access != AgendaAccess.granted || !mounted) return;
    notifier!.value = null;
    final day = CivilDate.fromDateTime(target.start);
    if (sembleAvailable) {
      // The sheet offers the block only once the bands are known.
      await SembleLayer.shared.refresh(today: widget.today, zoneLabel: zone);
    }
    if (!mounted) return;
    if (target.single) {
      final read = await _readDays(calendars, hidden, filter, day, 1);
      if (!mounted) return;
      final match = [
        for (final d in read)
          for (final entry in d.entries)
            if (!entry.isTask &&
                !entry.allDay &&
                entry.start.isAtSameMomentAs(target.start) &&
                !SembleLayer.shared.isVisit(entry))
              entry,
      ];
      if (match.isNotEmpty) {
        await _showEvent(match.first);
        return;
      }
    }
    _openDay(day);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _wasBackground = true;
      widget.service.watchRemote(false);
      _stopAutoSync();
    }
    if (state == AppLifecycleState.resumed && _wasBackground) {
      _wasBackground = false;
      widget.service.watchRemote(true);
      _startAutoSync();
      // The shell asks Google to sync on resume; read again once it answered.
      unawaited(_load(changed: false));
      _settleLater();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopAutoSync();
    _keys.dispose();
    widget.launch?.removeListener(_launchRequested);
    widget.service.remoteChanges?.removeListener(_remoteChanged);
    widget.service.watchRemote(false);
    AgendaBackup.pending.removeListener(_backupChanged);
    SembleLayer.shared.removeListener(_sembleChanged);
    SyncedSettings.remoteChanges.removeListener(_preferencesChanged);
    AgendaMarks.keys.removeListener(_marksChanged);
    loader.dispose();
    weeksPage.dispose();
    weekPage.dispose();
    threeDaysPage.dispose();
    super.dispose();
  }

  int _sembleBookings = SembleLayer.shared.bookingsRevision;

  /// New Semble bookings (build 289): pages re-read to add or drop them.
  /// A star was added or removed, here or on another device (build 353).
  void _marksChanged() {
    if (mounted) setState(() {});
  }

  /// Hidden events, filters or «Mostra in agenda» changed on another
  /// device (builds 352, 366).
  void _preferencesChanged() {
    final keys = SyncedSettings.remoteChanges.value;
    if (keys.any((key) => key.startsWith(agendaCalendarShownPrefix))) {
      widget.service.lastChoices = null;
    }
    if (keys.any(
      (key) =>
          key.startsWith(AgendaService.hiddenEventPrefix) ||
          key.startsWith(AgendaTaskLinks.prefix) ||
          key.startsWith(agendaCalendarShownPrefix) ||
          key == AgendaService.filterFlagsKey,
    )) {
      unawaited(_load(changed: false));
    }
  }

  /// A new copy from the phone or a request it handled (web, build 363).
  void _remoteChanged() => unawaited(_load(changed: false));

  void _sembleChanged() {
    final next = SembleLayer.shared.bookingsRevision;
    if (next == _sembleBookings) return;
    _sembleBookings = next;
    unawaited(_load(changed: false));
  }

  void _backupChanged() {
    if (mounted) setState(() {});
  }

  /// The gesture: this view's reload (Google and Semble asked too) and the
  /// shell's general sync, together.
  Future<void> _pull() async {
    await Future.wait<void>([
      _load(force: true),
      if (widget.onPull case final pull?) pull(),
    ]);
  }

  Future<void> _load({bool changed = true, bool force = false}) async {
    if (!mounted) return;
    final generation = ++_generation;
    if (changed) {
      widget.service.invalidateEventCache();
      // Pull to refresh and edits: ask Google to sync now as well; the pull
      // is never throttled, and the events are read again once Google has
      // had time to answer (build 390).
      unawaited(widget.service.requestCloudSync(force: force));
      _settleLater();
    }
    setState(() {
      loading = true;
    });
    try {
      final result = await loader.load(changed: changed);
      if (!mounted || generation != _generation) return;
      if (zone != null && result.zone != null && zone != result.zone) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Fuso orario cambiato: ${result.zone}')),
        );
      }
      setState(() {
        access = result.access;
        if (result.access == AgendaAccess.granted) {
          mode = result.mode!;
          zone = result.zone;
          calendars = result.calendars!;
          hidden = result.hidden!;
          filter = result.filter!;
        }
        failed = false;
        revision = result.revision;
        loading = false;
      });
      if (result.access == AgendaAccess.granted) unawaited(_openLaunch());
      if (isAndroidPlatform) {
        unawaited(
          AgendaReminders(widget.service).foreground(requestPermission: true),
        );
      }
      // Semble layer (build 285, browser from 326): read after the events,
      // never awaited.
      if (sembleAvailable && result.access == AgendaAccess.granted) {
        unawaited(
          SembleLayer.shared.refresh(
            today: widget.today,
            zoneLabel: zone,
            force: changed,
          ),
        );
      }
    } catch (error) {
      reportCaughtError('calendar_load', error);
      // Class and platform code only: messages may carry event details.
      if (!mounted || generation != _generation) return;
      setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  /// Web changes the phone refused, each with its reason; dismissing one
  /// only removes the notice.
  Future<void> _showFailures() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final failed = widget.service.failedRequests;
          return AlertDialog(
            title: const Text('Non applicate dal telefono'),
            content: SizedBox(
              width: 420,
              child: failed.isEmpty
                  ? const Text('Nessuna.')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final request in failed)
                          ListTile(
                            key: ValueKey('agenda-failure-${request.id}'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(agendaRequestLabel(request)),
                            subtitle: Text(request.error ?? 'Non applicata.'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (request.retryable)
                                  TextButton(
                                    onPressed: () async {
                                      try {
                                        await widget.service.retryRequest(
                                          request.id,
                                        );
                                      } catch (error) {
                                        reportCaughtError(
                                          'calendar_request_retry',
                                          error,
                                        );
                                        // Stays listed; can be tried again.
                                      }
                                      setDialogState(() {});
                                    },
                                    child: const Text('Riprova'),
                                  ),
                                TextButton(
                                  onPressed: () async {
                                    try {
                                      await widget.service.dismissRequest(
                                        request.id,
                                      );
                                    } catch (error) {
                                      reportCaughtError(
                                        'calendar_request_dismiss',
                                        error,
                                      );
                                      // Stays listed; the next load retries.
                                    }
                                    setDialogState(() {});
                                  },
                                  child: const Text('Ignora'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Chiudi'),
              ),
            ],
          );
        },
      ),
    );
    await _load();
  }

  /// Paints the last session results at once; [_load] then revalidates.
  void _seedFromMemory() {
    final service = widget.service;
    final cachedCalendars = service.lastCalendars;
    final cachedChoices = service.lastChoices;
    if (cachedCalendars == null || cachedChoices == null) return;
    access = AgendaAccess.granted;
    calendars = cachedCalendars;
    hidden = hiddenAgendaCalendars(
      cachedCalendars,
      cachedChoices,
      hideHolidays: (service.lastFilter ?? AgendaFilter.none).hideHolidays,
    );
    filter = service.lastFilter ?? AgendaFilter.none;
    mode = service.lastMode ?? AgendaViewMode.fourWeeks;
    zone = service.lastZoneLabel;
  }

  List<AgendaDay>? _peekDays(CivilDate first, int count) =>
      loader.period(calendars, hidden, filter, first, count).peek();

  Future<List<AgendaDay>> _readDays(
    List<AgendaCalendar> calendars,
    Set<String> hidden,
    AgendaFilter filter,
    CivilDate first,
    int count,
  ) => loader.period(calendars, hidden, filter, first, count).read();

  AgendaEventFlows get _flows => AgendaEventFlows(
    service: widget.service,
    calendars: calendars,
    hidden: hidden,
    zone: zone,
    onOpenTask: widget.onOpenTask,
    onCreateTask: widget.onCreateTask,
    onChanged: () {
      unawaited(_load());
      widget.onChanged?.call();
    },
  );

  Future<void> _createEvent({DateTime? start, DateTime? end}) async {
    await _flows.create(context, start: start, end: end);
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _showEvent(AgendaEntry entry) async {
    final changed = await _flows.show(context, entry);
    await _load();
    if (changed) widget.onChanged?.call();
  }

  Future<void> _quickEvent(AgendaEntry entry) async {
    final changed = await _flows.quickActions(context, entry);
    await _load();
    if (changed) widget.onChanged?.call();
  }

  Future<void> _setMode(AgendaViewMode next) async {
    if (next == mode) return;
    await widget.service.saveViewMode(next);
    if (!mounted) return;
    final today = widget.today;
    int daysBetween(CivilDate a, CivilDate b) => DateTime.utc(
      a.year,
      a.month,
      a.day,
    ).difference(DateTime.utc(b.year, b.month, b.day)).inDays;
    final delta = daysBetween(selectedDay, today);
    PageController replacement(int page, int max) =>
        PageController(initialPage: page.clamp(0, max - 1), keepPage: false);
    switch (next) {
      case AgendaViewMode.week:
        weekPage.dispose();
        weekPage = replacement(
          AgendaWeekView.weeksBack +
              (daysBetween(selectedDay, mondayOf(today)) / 7).floor(),
          AgendaWeekView.weeksBack + AgendaWeekView.weeksAhead,
        );
      case AgendaViewMode.threeDays:
        threeDaysPage.dispose();
        threeDaysPage = replacement(
          AgendaWeekView.weeksBack + (delta / 3).floor(),
          AgendaWeekView.weeksBack + AgendaWeekView.weeksAhead,
        );
      case AgendaViewMode.twoWeeks:
      case AgendaViewMode.fourWeeks:
        weeksPage.dispose();
        weeksPage = replacement(
          AgendaWeeksView.pagesBack +
              (daysBetween(selectedDay, mondayOf(today)) / (next.gridWeeks * 7))
                  .floor(),
          AgendaWeeksView.pagesBack + AgendaWeeksView.pagesAhead,
        );
    }
    await _load();
  }

  (PageController, int, CivilDate, int, int) get _grid => switch (mode) {
    AgendaViewMode.week => (
      weekPage,
      AgendaWeekView.weeksBack,
      mondayOf(widget.today),
      7,
      AgendaWeekView.weeksBack + AgendaWeekView.weeksAhead,
    ),
    AgendaViewMode.threeDays => (
      threeDaysPage,
      AgendaWeekView.weeksBack,
      widget.today,
      3,
      AgendaWeekView.weeksBack + AgendaWeekView.weeksAhead,
    ),
    AgendaViewMode.twoWeeks || AgendaViewMode.fourWeeks => (
      weeksPage,
      AgendaWeeksView.pagesBack,
      mondayOf(widget.today),
      mode.gridWeeks * 7,
      AgendaWeeksView.pagesBack + AgendaWeeksView.pagesAhead,
    ),
  };
  CivilDate _firstDay() {
    final (controller, origin, base, length, _) = _grid;
    final page = controller.hasClients ? controller.page?.round() : null;
    return base.addDays(((page ?? controller.initialPage) - origin) * length);
  }

  void _goTo(CivilDate day) {
    final (controller, origin, base, length, count) = _grid;
    if (!controller.hasClients) return;
    DateTime utc(CivilDate d) => DateTime.utc(d.year, d.month, d.day);
    final index =
        origin + (utc(day).difference(utc(base)).inDays / length).floor();
    if (index < 0 || index >= count) return;
    selectedDay = day;
    controller.jumpToPage(index);
  }

  /// One period back or forward, as a swipe would (build 390).
  void _step(int delta) {
    final (controller, _, _, _, count) = _grid;
    if (!controller.hasClients) return;
    final page =
        (controller.page ?? controller.initialPage.toDouble()).round() + delta;
    if (page < 0 || page >= count) return;
    unawaited(
      controller.animateToPage(
        page,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  late final _keys = FocusNode(debugLabel: 'agenda-keys');

  /// Web and wide screens: arrows in the header and keyboard focus.
  bool get _pager => isWebPlatform || MediaQuery.sizeOf(context).width >= 700;

  Future<void> _pickDate() async {
    final (_, origin, base, length, count) = _grid;
    final first = _firstDay();
    final active =
        selectedDay.compareTo(first) >= 0 &&
        selectedDay.compareTo(first.addDays(length)) < 0;
    final date = await showDatePicker(
      context: context,
      helpText: zone ?? 'Fuso non riconosciuto',
      currentDate: widget.today.asLocalDate,
      initialDate:
          (active ? selectedDay : first.addDays(length ~/ 2)).asLocalDate,
      firstDate: base.addDays(-origin * length).asLocalDate,
      lastDate: base.addDays((count - origin) * length - 1).asLocalDate,
    );
    if (mounted && date != null) _goTo(CivilDate.fromDateTime(date));
  }

  Future<void> _requestAccess() async {
    final result = access == AgendaAccess.denied
        ? null
        : await widget.service.requestAccess();
    if (result == null) await widget.service.openSystemSettings();
    await _load();
  }

  Future<void> _chooseCalendars() async {
    final eventCalendar = defaultEventCalendar(
      calendars,
      await widget.service.lastEventCalendar(),
      hidden: hidden,
    );
    final userColors = await widget.service.calendarColors();
    if (!mounted) return;
    final selection = await showModalBottomSheet<AgendaPickerResult>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => AgendaCalendarPicker(
        calendars: calendars,
        hidden: hidden,
        filter: filter,
        eventCalendarId: eventCalendar,
        colors: widget.service.canOpenInSystem ? userColors : null,
      ),
    );
    if (selection == null) return;
    if (selection.colors != null) {
      await widget.service.saveCalendarColors(selection.colors!);
    }
    if (selection.eventCalendarId != null) {
      await widget.service.saveEventCalendar(selection.eventCalendarId!);
    }
    await widget.service.saveCalendarChoices({
      for (final calendar in calendars)
        calendar.id: !selection.hidden.contains(calendar.id),
    });
    await widget.service.saveFilter(selection.filter);
    widget.onChanged?.call();
    await _load();
  }

  Map<String, Color?> get _colors {
    final scheme = Theme.of(context).colorScheme;
    return {
      for (final calendar in calendars)
        // Semble visits share the green of its availability (build 300).
        calendar.id: isSembleCalendar(calendar)
            ? SemblePalette.visit(scheme)
            : parseCalendarColor(calendar.colorHex),
    };
  }

  void _openDay(CivilDate day) {
    final colors = _colors;
    selectedDay = day;
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AgendaPalette(
            child: AgendaDayPage(
              initialDay: day,
              onDayChanged: (day) => selectedDay = day,
              today: widget.today,
              loadDays: (first, count) =>
                  _readDays(calendars, hidden, filter, first, count),
              peekDays: _peekDays,
              colors: colors,
              onOpen: _showEvent,
              onLongPress: _quickEvent,
              onCreate: widget.service.canWrite
                  ? (start, {end}) => _createEvent(start: start, end: end)
                  : null,
              zoneLabel: zone,
              onPull: _pull,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (access == null && loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (failed && calendars.isEmpty) {
      return _Message(
        icon: Icons.error_outline,
        text: 'Impossibile leggere i calendari del telefono.',
        action: 'Riprova',
        onAction: _load,
      );
    }
    if (access == AgendaAccess.noMirror) {
      return _Message(
        icon: Icons.cloud_off_outlined,
        text:
            'Sul Web il Calendario mostra la copia inviata dal telefono. Apri Todo '
            'sul telefono con la sincronizzazione attiva: la copia arriva in '
            'pochi secondi.',
        action: 'Riprova',
        onAction: _load,
      );
    }
    if (access != AgendaAccess.granted) {
      return _Message(
        icon: Icons.calendar_month_outlined,
        text:
            'Il Calendario legge i calendari del telefono. Se attivi la sincronizzazione, '
            'una copia viene inviata al tuo account per consultarla sul Web.',
        action: access == AgendaAccess.denied
            ? 'Apri impostazioni'
            : 'Consenti accesso al calendario',
        onAction: _requestAccess,
      );
    }
    final colors = _colors;
    final first = _firstDay();
    final length = _grid.$4;
    final last = first.addDays(length - 1);
    final anchor = length <= 7 ? last : first.addDays(length ~/ 2);
    // "Dicembre"; the year only outside the current one (build 380).
    final month = monthLabel(anchor, today: widget.today);
    String detail(CivilDate day) => shortDayLabel(day, today: widget.today);
    final mirror = widget.service.mirrorLabel;
    final warnings = [
      if (zone == null && !loading) 'Fuso non riconosciuto',
      if (mirror != null && widget.service.mirrorNeedsAttention) mirror,
    ];
    final backup = AgendaBackup.current;
    final header = AgendaHeader(
      period: month,
      periodDetails: [
        '${detail(first)} → ${detail(last)}',
        ?zone,
        ?mirror,
      ].join(' · '),
      warning: warnings.isEmpty ? null : warnings.join(' · '),
      onPickDate: _pickDate,
      backupPending: AgendaBackup.pending.value != null,
      onBackup: backup == null
          ? null
          : () async {
              if (await showAgendaBackupSheet(context, backup)) {
                widget.onChanged?.call();
                await _load();
              }
            },
      loading: loading,
      mode: mode,
      filtered: hasFilters,
      onMode: (next) => unawaited(_setMode(next)),
      onCreate: widget.service.canWrite
          ? () => unawaited(_createEvent())
          : null,
      onChoose: calendars.isEmpty ? null : _chooseCalendars,
      failures: widget.service.failedRequests.length,
      onFailures: _showFailures,
      onSearch: widget.onSearch,
      onSettings: widget.onSettings,
      onPrevious: _pager ? () => _step(-1) : null,
      onNext: _pager ? () => _step(1) : null,
      onToday: _pager ? () => _goTo(widget.today) : null,
    );
    final three = mode == AgendaViewMode.threeDays;
    final body = three || mode == AgendaViewMode.week
        ? AgendaWeekView(
            key: three ? const ValueKey('agenda-three-days') : null,
            dayCount: three ? 3 : 7,
            today: widget.today,
            revision: revision,
            controller: three ? threeDaysPage : weekPage,
            onPeriodChanged: (day) => _periodChanged(day, three ? 3 : 7),
            colors: colors,
            loadDays: (first, count) =>
                _readDays(calendars, hidden, filter, first, count),
            peekDays: _peekDays,
            onOpenDay: _openDay,
            onOpen: _showEvent,
            onLongPress: _quickEvent,
            onCreate: widget.service.canWrite
                ? (start, {end}) => _createEvent(start: start, end: end)
                : null,
          )
        // Two or four weeks.
        : AgendaWeeksView(
            key: ValueKey(mode),
            weekCount: mode.gridWeeks,
            onOpenEntry: _showEvent,
            today: widget.today,
            revision: revision,
            controller: weeksPage,
            onPeriodChanged: (day) => _periodChanged(day, mode.gridWeeks * 7),
            colors: colors,
            loadDays: (first, count) =>
                _readDays(calendars, hidden, filter, first, count),
            peekDays: _peekDays,
            onOpenDay: _openDay,
            onCreateOnDay: widget.service.canWrite
                ? (day) => _createEvent(
                    start: DateTime(day.year, day.month, day.day, 9),
                    end: DateTime(day.year, day.month, day.day, 10),
                  )
                : null,
          );
    // Keyboard (build 390): ← → and PagUp PagDown change period, T is
    // today. A click in the Calendar gives it the keys back.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.keyT): () =>
            _goTo(widget.today),
      },
      child: Focus(
        focusNode: _keys,
        autofocus: _pager,
        child: Listener(
          onPointerDown: (_) {
            if (_pager && !_keys.hasFocus) _keys.requestFocus();
          },
          child: _content(header, body),
        ),
      ),
    );
  }

  Widget _content(Widget header, Widget body) {
    return Column(
      children: [
        header,
        if (failed)
          MaterialBanner(
            content: const Text(
              'Aggiornamento non riuscito. Mostro gli ultimi dati disponibili.',
            ),
            actions: [
              TextButton(
                onPressed: loading ? null : _load,
                child: const Text('Riprova'),
              ),
            ],
          ),
        Expanded(
          child: RefreshIndicator(
            key: const ValueKey('agenda-pull-to-sync'),
            onRefresh: _pull,
            // The vertical scroll sits inside the sideways pages (week,
            // three days, and the weeks grid's pull wrapper): accept it at
            // any depth, only at its top (build 383).
            notificationPredicate: agendaPullPredicate,
            child: body,
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String text;
  final String action;
  final Future<void> Function() onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    ),
  );
}

/// Pull to refresh in the Calendar: vertical scrolls at any depth, so the
/// time grid inside the sideways pages answers when it is at its top.
bool agendaPullPredicate(ScrollNotification notification) =>
    notification.metrics.axis == Axis.vertical;
