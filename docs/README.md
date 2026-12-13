# Mappa della documentazione

Ogni documento di `docs/` è elencato qui una volta (`make check-docs` lo
verifica). L'indice instrada verso la fonte autorevole senza duplicarne lo
stato: un fatto volatile vive in un solo documento, altrove si mette un link.

## Orientamento

| Domanda | Fonte |
|---|---|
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
- [Sincronizzazione e storico locale](architecture/TODO_SYNC_AND_HISTORY.md),
  compresa la macchina a stati
- [Sincronizzazione compatta con impronte](architecture/TODO_SYNC_PERFORMANCE.md)
- [Paginazione e divergenza Android–Web](architecture/TODO_SYNC_PAGINATION.md)
- [Editor, viste e interfaccia](architecture/TODO_UX_HARDENING.md)
- [Backup e ciclo di vita](architecture/TODO_BACKUP_AND_LIFECYCLE.md)
- [Preferenze condivise tra dispositivi](architecture/USER_PREFERENCES_SYNC.md)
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
- [Sportello Da approvare](architecture/AGENT_PROPOSALS.md): gli agenti
  propongono, l'utente approva; contrassegno delle attività venute da fuori.
- [API per agenti esterni](architecture/AGENT_API.md): REST e MCP con token
  revocabili.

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
- [Migrazioni Supabase](operations/SUPABASE_MIGRATIONS.md)
- [Backup e recovery](operations/BACKUP_RECOVERY.md)
- [Registro delle eliminazioni definitive](operations/SAFE_PURGE.md)
- [Copia privata del Second Brain](operations/SECOND_BRAIN.md)

## Evidenze datate

Report immutabili: se un fatto cambia si aggiorna `STATUS.md`, `TODO_NEXT.md`
o il runbook pertinente, e il report resta com'è.

- [Web e Android, baseline, 8 agosto 2026](diagnostics/2026-08-08-web-android.md)
- [Collaudo Todo Android ↔ Web, 8 ottobre](diagnostics/2026-10-08-todo-cross-device-smoke.md)
- [Performance, build 260](diagnostics/2026-10-12-performance-260.md)
- [Preparazione backup, baseline host](diagnostics/2026-10-13-backup-preparation.md)
- [Vista Settimana sul Galaxy, build 269–270](diagnostics/2026-10-13-calendar-week-build.md)
- [Misure sul Galaxy, build 263](diagnostics/2026-10-13-device-performance.md)
- [Osservazione tecnica della sync, 13 ottobre](diagnostics/2026-10-13-sync-observation.md)
- [Persistenza Web dopo la chiusura di Chrome, build 270–271](diagnostics/2026-10-13-web-persistence.md)
- [Avvio Web, build 270](diagnostics/2026-10-13-web-startup.md)
- [Backup in isolate e a capo memorizzati, build 278](diagnostics/2026-10-16-backup-isolate-and-week-wrap.md)
- [Latenza tra dispositivi, build 280](diagnostics/2026-10-18-cross-device-latency.md)
- [Misure sul Galaxy, build 364](diagnostics/2026-12-10-galaxy-performance-364.md)
- [Cambio pagina della Settimana, build 365](diagnostics/2026-12-10-week-page-365.md)

## Archivio

Documenti storici, non fonte dello stato corrente.

Stato e versioni per mese:

- Stato: [dicembre 2026](archive/status/2026-12.md),
  [novembre](archive/status/2026-11.md), [ottobre](archive/status/2026-10.md),
  [settembre](archive/status/2026-09.md), [agosto](archive/status/2026-08.md).
- Changelog: [novembre 2026](archive/changelog/2026-11.md),
  [ottobre](archive/changelog/2026-10.md),
  [settembre](archive/changelog/2026-09.md),
  [agosto](archive/changelog/2026-08.md).

Funzioni e canali rimossi:

- [Google Play](archive/GOOGLE_PLAY.md): canale archiviato dalla build 361,
  con la procedura di ripristino.
- [Movimento](archive/MOVIMENTO.md): che cosa resta (solo passi), che cosa è
  nel tag `archive/movimento-completo-b189` e come ripristinarlo. Dello
  stesso modulo: [cronologia performance](archive/MOVIMENTO_PERFORMANCE.md),
  [autonomia](archive/MOVEMENT_AUTONOMY.md),
  [diagnostica intensiva](archive/MOVEMENT_INTENSIVE_DIAGNOSTICS.md),
  [audit manutentivo](archive/2026-08-19-movement-maintenance.md),
  [modulo corsa Bip U](archive/RUN_TRACKER_BIP_U.md),
  [Bip U su Samsung](archive/BIP_U_SAMSUNG.md).
- [ADB via Tailscale e diagnostica Movimento](archive/ADB_TAILSCALE_E_MOVIMENTO.md)

Cronologie:

- [Handoff agosto–ottobre 2026](archive/HANDOFF_2026-08.md)
- [Tappe di comportamento per build](archive/BUILD_MILESTONES.md)
- [Android performance, versione per versione](archive/ANDROID_PERFORMANCE_CRONOLOGIA.md)
