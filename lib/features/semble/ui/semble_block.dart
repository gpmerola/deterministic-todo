import 'package:flutter/material.dart';

import '../../../domain/clock.dart';
import '../../../domain/task.dart';
import '../domain/semble_availability.dart';
import '../domain/semble_replace.dart';
import '../domain/semble_time.dart';
import '../services/semble_service.dart';

/// Whether Settings hold everything a Semble block needs (build 297).
Future<bool> sembleBlockReady(SembleSettings settings) async {
  try {
    final config = await settings.read();
    return config.ready && config.roomId != null;
  } on Object {
    // No secure storage (web, tests): no block action.
    return false;
  }
}

/// Creates a Semble unavailability of type Other, without comment, for
/// [start]–[end] (builds 298, 300), or with [available] an extra
/// availability (build 323) that replaces the one-day unavailability it
/// overlaps (build 355, see [planAvailabilityOver]). Called
/// only from the explicit "Blocca in Semble" button; the snackbar offers to
/// delete exactly that block. Throws [SembleException] when Semble refuses,
/// so the form can show why.
Future<void> createSembleBlock(
  BuildContext context, {
  required DateTime start,
  required DateTime end,
  SembleSettings? settings,
  SembleClient? client,
  SembleLayer? layer,
  bool available = false,
}) async {
  final store = settings ?? SembleSettings();
  final semble = client ?? SembleClient();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final config = await store.read();
  final key = await store.apiKey();
  if (key == null || config.userId == null || config.roomId == null) {
    throw const SembleException(SembleFailure.noKey);
  }
  final block = sembleBlockFor(start, end);
  // An availability replaces the one-day unavailability it overlaps
  // (build 355): read the day's rules before creating anything.
  final plan = available && block != null
      ? planAvailabilityOver(
          await semble.rules(
            key: key,
            userId: config.userId!,
            first: block.date,
            last: block.date,
          ),
          block,
        )
      : (
          remove: const <SembleRule>[],
          recreate: const <SembleBlock>[],
          kept: 0,
        );
  final created = await semble.createUnavailability(
    key: key,
    userId: config.userId!,
    roomId: config.roomId!,
    start: start,
    end: end,
    available: available,
  );
  Future<String> recreate(SembleBlock part) => semble.createBlock(
    key: key,
    userId: config.userId!,
    roomId: config.roomId!,
    block: part,
  );
  Future<void> remember(String id, SembleBlock part, bool open) => store
      .addTodoBlock(
        SembleTodoBlock(
          id: id,
          date: part.date,
          startTime: part.startTime,
          endTime: part.endTime,
          available: open,
        ),
      )
      .catchError((Object _) {});
  // First the hours kept closed around the new window, then the removal:
  // a failure half way leaves the day blocked, never opened too widely.
  final kept = <String>[];
  for (final part in plan.recreate) {
    final id = await recreate(part);
    kept.add(id);
    await remember(id, part, false);
  }
  for (final rule in plan.remove) {
    await semble.deleteUnavailability(key: key, id: rule.id);
    await store.removeTodoBlock(rule.id).catchError((Object _) {});
  }
  // Kept so Settings can remove it later (build 317).
  if (block != null) await remember(created, block, available);
  final shared = layer ?? SembleLayer.shared;
  Future<void> refresh() => shared.refresh(
    today: CivilDate.fromDateTime(AppClock.now()),
    force: true,
  );
  // The new block appears as an unavailable band once Semble is read again.
  await refresh().catchError((Object _) {});
  messenger?.showSnackBar(
    SnackBar(
      content: Text(switch ((available, plan.remove.length, plan.kept)) {
        (false, _, _) => 'Bloccato in Semble.',
        (true, 0, 0) => 'Disponibilità aggiunta in Semble.',
        (true, _, 0) => 'Disponibilità aggiunta, tolta l\'indisponibilità.',
        (true, _, _) =>
          'Disponibilità aggiunta. Resta un blocco ricorrente o di più '
              'giorni: toglilo da Semble.',
      }),
      duration: const Duration(seconds: 8),
      // With an action Flutter keeps a snackbar until dismissed; this one
      // must go by itself (build 300).
      persist: false,
      action: SnackBarAction(
        label: 'Annulla',
        onPressed: () async {
          try {
            await semble.deleteUnavailability(key: key, id: created);
            await store.removeTodoBlock(created).catchError((Object _) {});
            // Put back the unavailability the availability replaced (as
            // type Other, like every block made here).
            for (final id in kept) {
              await semble.deleteUnavailability(key: key, id: id);
              await store.removeTodoBlock(id).catchError((Object _) {});
            }
            for (final rule in plan.remove) {
              final part = (
                date: block!.date,
                startTime: sembleTime(rule.startMinute),
                endTime: sembleTime(rule.endMinute),
              );
              await remember(await recreate(part), part, false);
            }
            await refresh();
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  available
                      ? 'Disponibilità Semble annullata.'
                      : 'Blocco Semble annullato.',
                ),
              ),
            );
          } on Object catch (error) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  error is SembleException
                      ? 'Blocco non annullato: ${error.message}'
                      : 'Blocco non annullato: toglilo da Semble.',
                ),
              ),
            );
          }
        },
      ),
    ),
  );
}
