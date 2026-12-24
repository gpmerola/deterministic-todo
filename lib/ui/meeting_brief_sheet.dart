import 'package:flutter/material.dart';

import '../domain/ai_proposal.dart';

/// The page before a meeting. True once the user is done with it.
Future<bool> showMeetingBrief(
  BuildContext context, {
  required String title,
  required MeetingBrief brief,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        final faint = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        List<Widget> section(String name, List<String> lines) => [
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(name, style: theme.textTheme.titleSmall),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(line, style: theme.textTheme.bodyLarge),
              ),
          ],
        ];
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 10),
              Text(brief.theme, style: theme.textTheme.bodyLarge),
              ...section('In sospeso', brief.pending),
              ...section('Da chiedere', brief.questions),
              if (brief.sources case final sources?) ...[
                const SizedBox(height: 18),
                Text('Scritto dall’AI. Fonti: $sources', style: faint),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey('brief-done'),
                onPressed: () => Navigator.pop(sheet, true),
                child: const Text('Letta, togli'),
              ),
            ],
          ),
        );
      },
    ) ??
    false;
