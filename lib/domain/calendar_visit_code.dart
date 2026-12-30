/// Titles written by the Semble import: "Follow-up 15'", "Follow-up urgente
/// 15'", "Prima visita (minore) 90' · AVIVA", with «Annullata · » in front
/// of a cancelled booking.
final _visit = RegExp(
  r'^(?:Annullata · )?(Follow-up|Prima visita)( urgente)?'
  r"(?: \((adulto|minore)\))? (\d{1,3})'((?: · .*)?)$",
);

/// "ADHD Assessment (Adult) 75' · (PLE)", "ASD Assessments 60' · 3rd
/// Appointment · OLD". Only assessments and feedback: any other title about
/// ADHD or ASD, reports included, is left as it is.
final _assessment = RegExp(
  r"^(?:Annullata · )?(ADHD|ASD) ([^·']*?) ?(\d{1,3})'((?: · .*)?)$",
);

/// Short form for the narrow cells of the multi-week grids (build 426):
/// "FU 15", "PV 60", "PV 90 C&A", "FU 15 urg", "ADHD 75", "ASD 60". The type and the minutes come
/// first because the end of the line may be cut. Null for any other title:
/// only complete visit titles with their minutes are shortened.
String? calendarVisitCode(String title) {
  final assessment = _assessment.firstMatch(title);
  if (assessment != null) {
    final kind = assessment[2]!.toLowerCase();
    final feedback = kind.contains('feedback');
    if (kind.contains('report') ||
        !(feedback || RegExp('assessment|valutazione').hasMatch(kind))) {
      return null;
    }
    return [
          assessment[1],
          assessment[3],
          if (RegExp('child|minore').hasMatch(kind)) 'C&A',
          if (feedback) 'feedback',
        ].join(' ') +
        assessment[4]!;
  }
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
