# Sportello «Da approvare», archiviato

Archiviato il 22 dicembre 2026 (build 401) per scelta dell'utente: non riproporlo. Non va
confuso con [Proposte](EMAIL_TASKS.md#proposte), che è attiva.

Gli agenti esterni avrebbero lasciato proposte da approvare con un tocco, senza scrivere
in Todo. Codice e test restano, spenti da `agentProposalsEnabled`
(`lib/domain/agent_proposal.dart`). La migrazione, mai applicata, è in
`supabase/archived_migrations/`; l'API agenti 2.0 non va ripubblicata.

**Ancora valido:** un'attività nata da fuori ha `external_source = 'agent:<nome>'` e un
contrassegno visibile in ogni elenco. Una modifica approvata a un'attività dell'utente
non la contrassegna.

Per riattivarlo serve il consenso dell'utente. Migrazione e nuova versione di
`todo-agent-api` vanno pubblicate insieme, altrimenti le scritture falliscono. Flusso,
contratto e passi completi nella
[versione integrale](https://github.com/gpmerola/deterministic-todo/blob/505647b/docs/architecture/AGENT_PROPOSALS.md).
