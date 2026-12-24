/// H96 Remote: Android TV remote for the H96 Max box, kept as an isolated feature.
///
/// The rest of the app touches it only through [H96RemoteAction] (Today bar).
/// Switch off with `--dart-define=H96_REMOTE=false`; remove by deleting this
/// folder, `android/h96remote` and the lines listed in
/// docs/architecture/H96_REMOTE.md.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'h96_light_card.dart';
import 'h96_remote_page.dart';

/// Compile-time switch for the whole feature.
const bool h96RemoteEnabled = bool.fromEnvironment(
  'H96_REMOTE',
  defaultValue: true,
);

/// Android only: the browser cannot open TLS sockets to a LAN device.
bool get h96RemoteAvailable =>
    h96RemoteEnabled &&
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.android;

/// The Today bar menu: light sheet, remote and Settings (build 407; two
/// icons of their own before). Where the feature is missing it is only the
/// Settings icon, as in the other sections.
class H96RemoteAction extends StatelessWidget {
  const H96RemoteAction({required this.onSettings, super.key});
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    if (!h96RemoteAvailable) {
      return IconButton(
        tooltip: 'Impostazioni',
        onPressed: onSettings,
        icon: const Icon(Icons.settings_outlined),
      );
    }
    PopupMenuItem<VoidCallback> item(
      String key,
      IconData icon,
      String label,
      VoidCallback open,
    ) => PopupMenuItem(
      key: ValueKey(key),
      value: open,
      child: Row(
        children: [Icon(icon), const SizedBox(width: 12), Text(label)],
      ),
    );
    return PopupMenuButton<VoidCallback>(
      key: const ValueKey('today-menu'),
      tooltip: 'Altro',
      icon: const Icon(Icons.more_vert),
      onSelected: (open) => open(),
      itemBuilder: (_) => [
        item(
          'h96-light-open',
          Icons.lightbulb_outline,
          'Luce',
          () => H96LightSheet.show(context),
        ),
        item(
          'h96-remote-open',
          Icons.settings_remote_outlined,
          'Telecomando TV',
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const H96RemotePage()),
          ),
        ),
        item(
          'today-settings',
          Icons.settings_outlined,
          'Impostazioni',
          onSettings,
        ),
      ],
    );
  }
}
