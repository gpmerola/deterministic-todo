part of '../main.dart';

// Building blocks of the Settings page (build 381: split out of
// settings_view.dart).

class _UpdateTile extends StatefulWidget {
  const _UpdateTile(this.check);
  final Future<UpdateResult> Function() check;

  @override
  State<_UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<_UpdateTile> {
  final package = appPackageInfo();
  bool checking = false;
  UpdateResult? result;

  Future<void> _check() async {
    if (checking) return;
    setState(() => checking = true);
    final outcome = await widget.check();
    if (!mounted) return;
    setState(() {
      checking = false;
      result = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final version = FutureBuilder<PackageInfo>(
      future: package,
      builder: (context, snapshot) => snapshot.hasData
          ? Tooltip(
              message: 'Build ${snapshot.requireData.buildNumber}',
              child: Text(snapshot.requireData.version),
            )
          : const SizedBox.shrink(),
    );
    final message = checking
        ? 'Verifica in corso…'
        : switch (result) {
            UpdateResult.current => 'App aggiornata',
            UpdateResult.failed =>
              'Verifica non riuscita. Tocca per riprovare.',
            UpdateResult.available => 'Aggiornamento disponibile',
            null => null,
          };
    // Build 381: a thin row while nothing needs attention; the coloured
    // card only for a check in progress, a failure or an update.
    final quiet =
        !checking && (result == null || result == UpdateResult.current);
    if (quiet) {
      return ListTile(
        key: const ValueKey('settings-update-quiet'),
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: const Icon(Icons.system_update_outlined, size: 20),
        title: const Text('Controlla aggiornamenti'),
        subtitle: message == null
            ? null
            : Semantics(liveRegion: true, child: Text(message)),
        trailing: version,
        onTap: _check,
      );
    }
    return Material(
      color: colors.primaryContainer,
      borderRadius: AppRadius.card,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        textColor: colors.onPrimaryContainer,
        iconColor: colors.onPrimaryContainer,
        leading: checking
            ? SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.onPrimaryContainer,
                ),
              )
            : const Icon(Icons.system_update_outlined),
        title: const Text('Controlla aggiornamenti'),
        trailing: version,
        subtitle: message == null
            ? null
            : Semantics(liveRegion: true, child: Text(message)),
        enabled: !checking,
        onTap: checking ? null : _check,
      ),
    );
  }
}

/// The settings group open now: opening Backup closes Avanzate and the
/// other way round (build 380), so the page never shows both lists at once.
final _openSettingsGroup = ValueNotifier<String?>(null);

/// Frequent actions are visible. Groups with an icon expand on demand.
class _SettingsGroup extends StatefulWidget {
  const _SettingsGroup(
    this.title, {
    required this.children,
    this.icon,
    this.verified,
  });
  final AppDatabase? verified;
  final String title;
  final List<Widget> children;
  final IconData? icon;

  @override
  State<_SettingsGroup> createState() => _SettingsGroupState();
}

class _SettingsGroupState extends State<_SettingsGroup> {
  final expansion = ExpansibleController();

  @override
  void initState() {
    super.initState();
    _openSettingsGroup.addListener(_closeIfOther);
  }

  void _closeIfOther() {
    if (_openSettingsGroup.value != widget.title && expansion.isExpanded) {
      expansion.collapse();
    }
  }

  @override
  void dispose() {
    _openSettingsGroup.removeListener(_closeIfOther);
    if (_openSettingsGroup.value == widget.title) {
      _openSettingsGroup.value = null;
    }
    expansion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heading = Text(
      widget.title,
      style: theme.textTheme.titleSmall?.copyWith(
        color: colors.primary,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colors.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        borderRadius: AppRadius.card,
        child: ListTileTheme.merge(
          iconColor: colors.onSurfaceVariant,
          minLeadingWidth: 24,
          child: widget.icon == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.title.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Semantics(header: true, child: heading),
                      ),
                    ...widget.children,
                  ],
                )
              : ExpansionTile(
                  key: PageStorageKey(widget.title),
                  controller: expansion,
                  onExpansionChanged: (open) {
                    if (open) {
                      _openSettingsGroup.value = widget.title;
                    } else if (_openSettingsGroup.value == widget.title) {
                      _openSettingsGroup.value = null;
                    }
                  },
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: Icon(widget.icon, color: colors.primary),
                  title: widget.verified == null
                      ? heading
                      : Row(
                          children: [
                            Expanded(child: heading),
                            _VerifiedDate(widget.verified!),
                          ],
                        ),
                  children: widget.children,
                ),
        ),
      ),
    );
  }
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage({
    required this.title,
    required this.panels,
    this.actions,
  });
  final String title;
  final Map<String, Widget> panels;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: panels.length,
    child: Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: actions,
        bottom: panels.length == 1
            ? null
            : TabBar(tabs: [for (final name in panels.keys) Tab(text: name)]),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppLayout.readableWidth),
          child: panels.length == 1
              ? panels.values.single
              : TabBarView(children: panels.values.toList()),
        ),
      ),
    ),
  );
}

/// A [StreamBuilder] whose stream is created once per widget state, so a
/// rebuild (keyboard, rotation, an outer stream) never re-runs the SQLite
/// query behind it (build 380: also used by Cestino and Senza data).
class _StableStream<T> extends StatefulWidget {
  const _StableStream({required this.create, required this.builder, super.key});
  final Stream<T> Function() create;
  final AsyncWidgetBuilder<T> builder;
  @override
  State<_StableStream<T>> createState() => _StableStreamState<T>();
}

class _StableStreamState<T> extends State<_StableStream<T>> {
  late final stream = widget.create();
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<T>(stream: stream, builder: widget.builder);
}
