import 'package:flutter/painting.dart';

/// The app's fixed colours, radii and widths in one place (build 380).
/// Everything else comes from the Material colour scheme.
abstract final class AppColors {
  /// Brand colour: the + button, and red keeps meaning "attention"
  /// (overdue, high priority, delete, errors).
  static const brandRed = Color(0xffdb4035);

  /// Seed of the everyday accent (links, selection, today, buttons). Until
  /// build 217 the brand red was the primary colour too, so confirmations,
  /// links and plain buttons looked like errors (UI review, 5 October 2026).
  static const accentSeed = Color(0xff3b6fb6);

  /// Tasks created by the assistant: used for nothing else, never for a
  /// priority or a project.
  static const aiTask = Color(0xff00acc1);

  /// The step ring once the daily goal is reached (build 381: moved here
  /// from the indicator): ring, the darker number on light themes, glow.
  static const stepGoalRing = Color(0xffffa000);
  static const stepGoalText = Color(0xffb86e00);
  static const stepGoalGlow = Color(0xffffc107);
}

abstract final class AppRadius {
  /// Settings groups and the update banner.
  static const card = BorderRadius.all(Radius.circular(18));

  /// Highlighted task rows.
  static const row = BorderRadius.all(Radius.circular(14));

  /// Small controls and snack bars.
  static const control = BorderRadius.all(Radius.circular(12));

  /// Calendar blocks in the day view.
  static const block = BorderRadius.all(Radius.circular(6));

  /// Calendar chips, week blocks and their veils.
  static const chip = BorderRadius.all(Radius.circular(3));
}

abstract final class AppLayout {
  /// Widest column for reading lists and settings on large screens.
  static const readableWidth = 720.0;
}
