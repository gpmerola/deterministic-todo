# Mappa della documentazione

Ogni documento di `docs/` è elencato qui una volta (`make check-docs` lo
verifica). L'indice instrada verso la fonte autorevole senza duplicarne lo
stato: un fatto volatile vive in un solo documento, altrove si mette un link.

## Orientamento

[Regole operative per area](operations/REGOLE_MODULI.md) e
[collaudi, osservazioni ed esclusioni](operations/COLLAUDI_APERTI.md).

| Domanda | Fonte |
|---|---|
| Come si collegano Second Brain, Todo e calendari, e il piano | [SISTEMA](SISTEMA.md) |
| Che cosa fa l'app | [README](../README.md) |
| Che cosa è distribuito e verificato oggi | [STATUS](../STATUS.md) |
| Che cosa resta da fare | [TODO_NEXT](../TODO_NEXT.md) |
| Come riprendere il lavoro, dove sta il codice | [HANDOFF](HANDOFF.md) |
| Regole permanenti per gli agenti | [AGENTS](../AGENTS.md) |
| Che cosa è cambiato in ogni versione | [CHANGELOG](../CHANGELOG.md) |
| Come segnalare una vulnerabilità | [SECURITY](../SECURITY.md) |

## Architettura

Contratti del comportamento corrente. Le sezioni che citano una build dicono
quando una regola è nata, non uno stato passato.

- [Architettura applicativa](ARCHITETTURA.md): confini, dati e tempo,
  ricorrenze, conflitti, privacy, radice di composizione.

Attività:

- [Pianificazione, viste e shell](architecture/TODO_PLANNING_MODEL.md)
- [Sincronizzazione, impronte, preferenze condivise e storico locale](architecture/TODO_SYNC_AND_HISTORY.md)
- [Editor, viste e interfaccia](architecture/TODO_UX_HARDENING.md)
- [Backup e ciclo di vita](architecture/TODO_BACKUP_AND_LIFECYCLE.md)
- [Avvio locale e caricamento del Calendario](architecture/STARTUP_AND_CALENDAR_LOADING.md)

Calendario:

- [Calendario unificato](architecture/AGENDA.md): fonte dei dati, contratto,
  copia per il Web, modifiche dal Web, backup, Stima lavoro privato.
- [Promemoria del Calendario](architecture/PROMEMORIA_CALENDARIO.md)
- [Semble](architecture/SEMBLE.md): confini del modulo e comportamento nel
  Calendario (disponibilità, blocchi, bordo ambra, avvisi).

Moduli accessori:

- [Telecomando TV e luce WiZ](architecture/H96_REMOTE.md)
- [Assistente AI](architecture/AI_ASSISTANT.md): chiave nel Keystore, nessuna
  funzione che la usi oggi.
- [Sportello Da approvare](architecture/AGENT_PROPOSALS.md), archiviato: gli agenti
  propongono, l'utente approva; contrassegno delle attività venute da fuori.
- [API per agenti esterni](architecture/AGENT_API.md): REST e MCP con token
  revocabili.
- [Email e attività](architecture/EMAIL_TASKS.md): da Gmail ad attività
  contrassegnate, con bozza inviata solo dall'utente.

Dalla build 382 `lib/data/sync/sync_service.dart` (circa 970 righe) delega
invio dell'outbox a `sync_upload.dart` e lettura completa a `sync_pull.dart`;
`lib/data/task_repository.dart` delega link, progetti e occorrenze a
`task_repository_links.dart`, `task_repository_projects.dart` e
`task_repository_occurrences.dart`. Sono `part` della stessa libreria:
ogni altra estrazione deve preservare test e comportamento pubblico.

## Operazioni

- [Release coordinata Android e Web](operations/RELEASE.md)
- [Canale Todo Test](operations/ANDROID_DEV_CHANNEL.md): consegna con
  `make todo-test`, build Play di riserva.
- [ADB sul telefono di collaudo](operations/ADB_WIFI.md): USB, Debug wireless,
  provider `todo_sync_debug`.
- [Performance, dimensioni e aggiornamenti Android](operations/ANDROID_PERFORMANCE_E_AGGIORNAMENTI.md):
  budget, avvio, telemetria locale, flusso OTA, firma.
- [Browser](operations/WEB.md)
- [Pubblicare migrazioni e script Google](operations/SERVER_DEPLOY.md): un comando.
- [Migrazioni Supabase](operations/SUPABASE_MIGRATIONS.md)
- [Backup e recovery](operations/BACKUP_RECOVERY.md)
- [Registro delle eliminazioni definitive](operations/SAFE_PURGE.md)
- [Copie di Todo nel Second Brain](operations/SECOND_BRAIN.md): oraria e mensile.
- [Tariffe della Stima lavoro privato](operations/TARIFFE_LAVORO_PRIVATO.md):
  nuove tariffe, decorrenze e confronto con gli statement.

## Evidenze datate

I report di misura e collaudo (agosto–dicembre 2026) sono stati tolti il
13 dicembre 2026 e restano su GitHub al
[commit `258e1a5`](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/diagnostics).

## Archivio

Documenti storici, non fonte dello stato corrente.

Stato, changelog, handoff e cronologie fino alla build 384 sono stati tolti
il 13 dicembre 2026: restano nella cronologia git e si leggono così come
erano al commit `258e1a5` ([cartella archivio](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/archive)).

Funzioni e canali rimossi:

- [Google Play](archive/GOOGLE_PLAY.md): canale archiviato dalla build 361,
  con la procedura di ripristino.
- [Movimento](archive/MOVIMENTO.md): che cosa resta (solo passi), che cosa è
  nel tag `archive/movimento-completo-b189` e come ripristinarlo.
