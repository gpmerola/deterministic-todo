import 'package:flutter/material.dart';

typedef BarMenuEntry = ({
  String key,
  IconData icon,
  String label,
  VoidCallback open,
});

/// Everything of the app bar that is not used every minute.
class BarMenu extends StatelessWidget {
  const BarMenu({required this.entries, super.key});
  final List<BarMenuEntry> entries;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    key: const ValueKey('bar-menu'),
    tooltip: 'Altro',
    icon: const Icon(Icons.more_vert),
    onSelected: (open) => open(),
    itemBuilder: (_) => [
      for (final entry in entries)
        PopupMenuItem(
          key: ValueKey(entry.key),
          value: entry.open,
          child: Row(
            children: [
              Icon(entry.icon),
              const SizedBox(width: 12),
              Text(entry.label),
            ],
          ),
        ),
    ],
  );
}
