import 'package:flutter/material.dart';

/// Shared frame for Trash and Undated. Keep the local undo messenger
/// inside Undated and the parent messenger for Trash.
Widget taskListSheet(
  BuildContext context, {
  required String title,
  required String emptyLabel,
  required String actionLabel,
  required VoidCallback? onAction,
  required Widget? list,
  Widget Function(Widget)? wrap,
}) {
  final body = Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            if (onAction != null)
              TextButton(onPressed: onAction, child: Text(actionLabel)),
            IconButton(
              tooltip: 'Chiudi',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
      const Divider(height: 1),
      Expanded(child: list ?? Center(child: Text(emptyLabel))),
    ],
  );
  return SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.82,
    child: wrap?.call(body) ?? body,
  );
}
