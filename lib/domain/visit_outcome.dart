/// What the clinic recorded for a visit. [incomplete] is an online booking
/// whose payment is pending or failed, so not a confirmed visit (build 422).
enum VisitOutcome { attended, dna, cancelled, incomplete, unknown }
