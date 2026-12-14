import 'task.dart';

/// Planning of an open task is derived from its civil date alone.
///
/// `status` only distinguishes completed and waiting items: `inbox`,
/// `available` and `scheduled` are equivalent open values. They are still
/// written, projected from the date at write time, because older clients
/// filter on them. A civil-day transition changes visibility, never the
/// persisted task version. View membership itself is defined once, in SQL,
/// by `TaskRepository.watchView`.
TaskStatus legacyOpenStatus(String? showDate, CivilDate today) =>
    showDate == null
    ? TaskStatus.inbox
    : showDate.compareTo(today.toString()) <= 0
    ? TaskStatus.available
    : TaskStatus.scheduled;

bool isOpenStatus(String status) =>
    status != TaskStatus.completed.name && status != TaskStatus.waiting.name;

/// Outbox guard of the automatic move of an overdue daily task to today.
/// Another device may have completed, deleted or moved the task meanwhile:
/// the move is then dropped instead of reopening or redating that row.
const dailyRolloverGuard = 'daily_rollover';
