import 'package:flutter/material.dart';
import '../data/local/database.dart';
import '../domain/task.dart';
import 'display_dates.dart';
import 'priority_color.dart';
import 'project_color.dart';

/// "Oggi", "Domani", a weekday in the coming week, then "Sab 12 dic"; the
/// year only outside the current one (build 380).
String taskDateLabel(CivilDate date, {CivilDate? today}) =>
    relativeDayLabel(date, today: today);
PopupMenuButton<int> taskPriorityMenu({
  Key? key,
  bool enabled = true,
  required ValueChanged<int> onSelected,
  required int effectivePriority,
}) {
  return PopupMenuButton<int>(
    key: key,
    tooltip: effectivePriority == 1
        ? 'Nessuna priorità'
        : 'Priorità P${5 - effectivePriority}',
    initialValue: effectivePriority,
    enabled: enabled,
    icon: Icon(Icons.circle, size: 20, color: priorityColor(effectivePriority)),
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (var raw = 4; raw >= 1; raw--)
        CheckedPopupMenuItem(
          checked: raw == effectivePriority,
          value: raw,
          child: Row(
            children: [
              Icon(Icons.circle, size: 18, color: priorityColor(raw)),
              const SizedBox(width: 10),
              Flexible(
                child: Text(raw == 1 ? 'Nessuna priorità' : 'P${5 - raw}'),
              ),
            ],
          ),
        ),
    ],
  );
}

PopupMenuButton<String> taskProjectMenu({
  Key? key,
  bool enabled = true,
  required ValueChanged<String> onSelected,
  required List<Project> availableProjects,
  required String? effectiveProject,
}) {
  final selected = availableProjects
      .where((p) => p.id == effectiveProject)
      .firstOrNull;
  final projectName = selected?.name;
  return PopupMenuButton<String>(
    key: key,
    tooltip: projectName == null ? 'Progetto' : 'Progetto: $projectName',
    initialValue: effectiveProject ?? '',
    enabled: enabled,
    onSelected: onSelected,
    itemBuilder: (_) => [
      CheckedPopupMenuItem<String>(
        checked: effectiveProject == null,
        value: '',
        child: Text('Nessun progetto'),
      ),
      for (final project in availableProjects)
        CheckedPopupMenuItem<String>(
          checked: effectiveProject == project.id,
          value: project.id,
          child: Row(
            children: [
              ProjectDot(project.color),
              const SizedBox(width: 8),
              Flexible(child: Text(project.name)),
            ],
          ),
        ),
    ],
    child: SizedBox(
      height: 48,
      child: Row(
        children: [
          if (selected != null) ...[
            ProjectDot(selected.color),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              projectName ?? 'Nessun progetto',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    ),
  );
}
