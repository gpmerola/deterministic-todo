/// Titles written by the Semble import: "Follow-up 15'", "Follow-up urgente
/// 15'", "Prima visita (minore) 90' · AVIVA", with «Annullata · » in front
/// of a cancelled booking.
final _visit = RegExp(
  r'^(?:Annullata · )?(Follow-up|Prima visita)( urgente)?'
  r"(?: \((adulto|minore)\))? (\d{1,3})'((?: · .*)?)$",
);

/// Short form for the narrow cells of the multi-week grids (build 426):
/// "FU 15", "PV 60", "PV 90 C&A", "FU 15 urg". The type and the minutes come
/// first because the end of the line may be cut. Null for any other title:
/// only complete visit titles with their minutes are shortened.
String? calendarVisitCode(String title) {
  final match = _visit.firstMatch(title);
  if (match == null) return null;
  return [
        match[1] == 'Follow-up' ? 'FU' : 'PV',
        match[4],
        if (match[3] == 'minore') 'C&A',
        if (match[2] != null) 'urg',
      ].join(' ') +
      match[5]!;
}
