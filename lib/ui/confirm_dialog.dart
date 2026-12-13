import 'package:flutter/material.dart';

/// The app's yes/no question: [cancel] on the left, [confirm] filled on
/// the right. True only when the user chose [confirm]; dismissing the
/// dialog, allowed unless [dismissible] is false, counts as [cancel].
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? content,
  required String confirm,
  String cancel = 'Annulla',
  Key? confirmKey,
  bool dismissible = true,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: dismissible,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: content == null ? null : Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(cancel),
          ),
          FilledButton(
            key: confirmKey,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirm),
          ),
        ],
      ),
    ) ??
    false;
