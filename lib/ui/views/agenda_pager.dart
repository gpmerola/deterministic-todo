import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/agenda.dart';
import '../../domain/agenda_period.dart';
import '../../domain/task.dart';
import 'agenda_page_cache.dart';
import 'agenda_page_frame.dart';

/// Shared by the timed and multi-week grids. A single day has its own
/// refresh and scroll lifecycle and doesn't retain neighbouring pages.
abstract class AgendaPager extends StatefulWidget {
  const AgendaPager({
    required this.today,
    required this.revision,
    required this.loadDays,
    required this.peekDays,
    required this.colors,
    required this.onOpenDay,
    this.controller,
    this.onPeriodChanged,
    super.key,
  });
  final CivilDate today;
  final int revision;
  final AgendaDaysLoader loadDays;
  final AgendaDaysPeek peekDays;
  final Map<String, Color?> colors;
  final ValueChanged<CivilDate> onOpenDay;
  final PageController? controller;
  final ValueChanged<CivilDate>? onPeriodChanged;
  int get pageDays;
  CivilDate get origin => mondayOf(today);
}

abstract class AgendaPagerState<T extends AgendaPager> extends State<T> {
  AgendaPagerState(this._key, this._back, this._ahead);
  final String _key;
  final int _back, _ahead;
  late final _ownController = PageController(initialPage: _back);
  PageController get controller => widget.controller ?? _ownController;
  final _cache = AgendaPageCache<List<AgendaDay>>();

  @override
  void initState() {
    super.initState();
    _cache.focus(controller.initialPage);
    _cache.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _cache.dispose();
    _ownController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.today != widget.today ||
        oldWidget.pageDays != widget.pageDays) {
      _cache.invalidate(clear: true);
    } else if (oldWidget.revision != widget.revision) {
      _cache.invalidate();
    }
  }

  CivilDate firstOf(int page) =>
      widget.origin.addDays((page - _back) * widget.pageDays);

  List<AgendaDay>? readPage(int page, CivilDate first) =>
      _cache.read(page, () => widget.peekDays(first, widget.pageDays));

  Widget content(CivilDate first, List<AgendaDay> days);
  Widget wrapPage(Widget frame) => frame;

  @override
  Widget build(BuildContext context) => PageView.builder(
    key: PageStorageKey(_key),
    controller: controller,
    itemCount: _back + _ahead,
    onPageChanged: (page) {
      _cache.focus(page);
      widget.onPeriodChanged?.call(firstOf(page));
    },
    itemBuilder: (context, page) {
      final first = firstOf(page);
      final days = readPage(page, first);
      Future<List<AgendaDay>> fetch() =>
          widget.loadDays(firstOf(page), widget.pageDays);
      if (_cache.needsLoad(page)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_cache.load(page, fetch));
        });
      }
      return wrapPage(
        AgendaPageFrame(
          failed: _cache.failed(page),
          loading: _cache.loading(page),
          onRetry: () => unawaited(_cache.retry(page, fetch)),
          child: content(first, days ?? const []),
        ),
      );
    },
  );
}
