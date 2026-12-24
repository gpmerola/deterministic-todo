/// H96 Remote: Android TV remote for the H96 Max box, kept as an isolated feature.
///
/// The rest of the app touches it only through [h96MenuEntries] (Today menu).
/// Switch off with `--dart-define=H96_REMOTE=false`; remove by deleting this
/// folder, `android/h96remote` and the lines listed in
/// docs/architecture/H96_REMOTE.md.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../ui/bar_menu.dart';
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

/// What this feature adds to the menu of Today; nothing where it is missing.
List<BarMenuEntry> h96MenuEntries(BuildContext context) => [
  if (h96RemoteAvailable) ...[
    (
      key: 'h96-light-open',
      icon: Icons.lightbulb_outline,
      label: 'Luce',
      open: () => H96LightSheet.show(context),
    ),
    (
      key: 'h96-remote-open',
      icon: Icons.settings_remote_outlined,
      label: 'Telecomando TV',
      open: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const H96RemotePage())),
    ),
  ],
];
