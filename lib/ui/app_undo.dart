import 'dart:async';

import 'package:flutter/material.dart';

/// Un solo punto per tutte le azioni reversibili dell'interfaccia.
abstract final class AppUndo {
  static void show(
    BuildContext context, {
    required String message,
    required Future<void> Function() undo,
    Duration duration = const Duration(seconds: 5),
  }) => showOn(
    ScaffoldMessenger.of(context),
    message: message,
    undo: undo,
    duration: duration,
  );

  /// For an action that outlives the widget that started it.
  static void showOn(
    ScaffoldMessengerState messenger, {
    required String message,
    required Future<void> Function() undo,
    Duration duration = const Duration(seconds: 5),
    String label = 'Annulla',
  }) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: duration,
          // Anche con servizi di accessibilità attivi l'annuncio non deve
          // diventare un elemento permanente dell'interfaccia.
          persist: false,
          showCloseIcon: true,
          content: Text(message),
          action: SnackBarAction(
            label: label,
            onPressed: () => unawaited(undo()),
          ),
        ),
      );
  }
}
