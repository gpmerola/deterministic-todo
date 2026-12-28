# Ripresa del progetto

Leggere [AGENTS](../AGENTS.md) e [lavoro aperto](../TODO_NEXT.md). Per i collegamenti
con Second Brain e calendari: [SISTEMA](SISTEMA.md).
Controllare `git status -sb`, `pubspec.yaml` e [stato distribuito](../STATUS.md).
Una copia di lavoro può precedere la versione su GitHub. Conservare le modifiche locali.

## Orientamento

`make context` elenca aree, simboli, sorgenti, test e strumenti.
`make context FEATURE=task-editor` mostra un percorso mirato.
`python3 tools/context.py --feature calendar-weeks --source --titles`
include sorgenti diretti e titoli dei test. L'indice è euristico.
Per gli invarianti leggere il contratto indicato, poi le implementazioni
coinvolte. [Architettura](ARCHITETTURA.md) e [indice](README.md).

| Area | Punto di ingresso | Verifica |
|---|---|---|
| Attività | `TaskQueries`, `TaskRepository`, `TaskEditorSession` | `task_views`, `widget_editor` |
| Calendario | `AgendaPeriod`, `AgendaService`, adattatori Android e Web | `agenda_loading`, griglie e golden |
| Replica | `SyncMachine`, `SyncService`, `SyncUpload`, `SyncPull` | `sync_*`, SQL |
| Avvio | `AppRuntime`, `AppServices`, `ui/shell` | avvio locale senza rete |
| Accessori | `features/semble`, `features/h96_remote`, `android/runtracker` | flag disattivati, dati sintetici |

SQLite alimenta subito la UI. La replica remota non condiziona il primo frame.
Android è prioritario, desktop via Web. Non registrare dati personali o segreti.
Non modificare a mano i file generati. Prima della consegna funzionale eseguire
`make check`, `make check-generated` e le verifiche di piattaforma previste
da [AGENTS](../AGENTS.md). Per le date usare anche `make check-timezones`.
