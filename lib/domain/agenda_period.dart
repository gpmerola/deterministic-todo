import 'agenda.dart';
import 'task.dart';

typedef AgendaDaysLoader =
    Future<List<AgendaDay>> Function(CivilDate first, int days);
typedef AgendaDaysPeek = List<AgendaDay>? Function(CivilDate first, int days);

/// New event at [start]; [end] when dragged to a length, otherwise an hour.
typedef AgendaCreateAt = Future<void> Function(DateTime start, {DateTime? end});

/// Monday of the week containing [day].
CivilDate mondayOf(CivilDate day) =>
    day.addDays(-(day.asLocalDate.weekday - DateTime.monday));
