# Stato corrente

Aggiornato il 13 dicembre 2026. Solo ciò che è vero oggi: le versioni sono in
[CHANGELOG](CHANGELOG.md), le voci aperte in [TODO_NEXT](TODO_NEXT.md), il
dettaglio delle verifiche passate negli archivi in fondo.

## Verifiche del 13 dicembre 2026

Release 2.164.0 (build 382) pubblicata da `main` (PR 41 e 42, merge
`d613b59`, [run 49052225090](https://github.com/gpmerola/deterministic-todo/actions/runs/49052225090)):
tutti gli otto job superati, incluso il confronto fra Web e Android. Prima,
via ADB (USB) il Galaxy ha ricevuto Todo Test 2.164.0-dev, versionCode 2382,
alle 01:27, installata da un `git worktree` con le chiavi trovate da sola
nella cartella principale; l'utente l'ha provata. Con il codice della 382 e
le immagini della PR 41, 4 test golden su 4. Spento sul Mac il LaunchAgent
`local.s21-adb.reconnect` (plist in `~/Library/LaunchAgents/disabled/`).

Release 2.162.0 (build 380) pubblicata da `main` (PR 39 e 40,
[run 49047046109](https://github.com/gpmerola/deterministic-todo/actions/runs/49047046109)):
tutti i job superati, incluso il confronto di versione, build e commit fra Web
e Android. Via ADB (USB) il Galaxy ha Todo Test 2.162.0-dev, versionCode
2380, aggiornata il 13 dicembre alle 00:33; l'utente l'ha provata e tutto
funziona. Le immagini di riferimento della vista a tre giorni sono state
rigenerate sul Mac (solo ora di inizio nelle celle), 4 test golden su 4.

## Verifiche del 12 dicembre 2026

Release 2.158.0 pubblicata. [Controlli della PR 35](https://github.com/gpmerola/deterministic-todo/actions/runs/49005427862)
e tutti gli otto job della pubblicazione coordinata superati, incluso il
confronto di versione, build e commit fra Web e Android.
Sul Web HTTPS, profilo isolato senza account collegato, Impostazioni mostra
2.158.0 (374) e «App aggiornata». Una nuova attività sintetica è rimasta
dopo il refresh ed è stata poi spostata nel Cestino. ADB non disponibile.
Resta il collaudo fisico sul Galaxy. La versione installata sotto è
l’ultima verificata direttamente.

## Versioni distribuite

| Canale | Versione | Stato |
|---|---|---|
| Stabile (Web e APK diretti) | 2.164.0, build 382 | [release verificata](https://github.com/gpmerola/deterministic-todo/actions/runs/49052225090) il 13 dicembre 2026 da `main` (merge `d613b59`, PR 42) |
| Todo Test (`.dev`) | 2382 | [manifest pubblicato](https://github.com/gpmerola/deterministic-todo/actions/runs/49051107261) il 13 dicembre 2026 |
| Todo Test installata sul Galaxy | 2382 | installata e verificata via ADB (USB) il 13 dicembre 2026 alle 01:27 |
| Google Play | 2.143.0, build 359 | canale archiviato dalla build 361 ([GOOGLE_PLAY](docs/archive/GOOGLE_PLAY.md)) |

Verifiche precedenti sulla build 365. Release
[48446993503](https://github.com/gpmerola/deterministic-todo/actions/runs/48446993503)
verde in ogni job (prepare, verify, android-tests, build-web, build-android,
deploy-web, publish-android, verify-release-parity). `release-info.json` e
manifest Android riportano 2.149.0, build 365, commit `a7a9779`. Controllato
a mano l'APK `arm64-v8a`: SHA-256 uguale al manifest (`71a9a8d0…f543b0`),
`versionCode` 2365, stesso certificato di firma (SHA-256 `1c628105…3aedb4`)
delle release precedenti, quindi le installazioni dirette si aggiornano
in-place. La Web pubblica in Chrome, aperta da zero, mostra subito le
attività di Oggi e il Calendario, è sincronizzata e in Impostazioni riporta
«Versione 2.149.0 (365)». La 2.148.0 (364) non è stata pubblicata come
stabile: le sue modifiche sono incluse nella 365. Release 363 e verifica del
Calendario Web in tempo reale in [archivio](docs/archive/status/2026-12.md).

## Verifiche della build 361

- `make check` verde con 779 test; `make check-generated` e
  `make check-flags-off` verdi.
- Prova a vuoto della release senza Play verde
  ([47732414754](https://github.com/gpmerola/deterministic-todo/actions/runs/47732414754)).
- **Non verificato su dispositivo:** né Todo Test 2361 né l'APK stabile sono
  stati installati o provati a schermo, perché il Galaxy era senza ADB. Della
  Web pubblicata è stato controllato solo `release-info.json`.

## Dispositivo di collaudo

- Galaxy S21 (`arm64-v8a`): Todo Test (`.dev`) è il solo client operativo; la
  build Play 121 resta installata ma `disabled-user`
  ([ANDROID_DEV_CHANNEL](docs/operations/ANDROID_DEV_CHANNEL.md)).
- ADB solo via USB autorizzata o Debug wireless sulla stessa rete: Tailscale
  è disinstallato dal 19 novembre 2026 ([ADB_WIFI](docs/operations/ADB_WIFI.md)).
- Ultimo stato letto a schermo (Todo Test 2359, 7 dicembre): 1318 attività,
  6 progetti, sync «Aggiornata», «Integrità del database: Verificata il
  7 dic, 00:45».

## Server

- Supabase: le migrazioni del 6 dicembre 2026
  (`202612060001_todo_cloud_backup_tiers.sql` e
  `202612060002_schema_migrations.sql`) sono applicate in produzione. Il
  client 2358 ha letto dal registro 19 migrazioni, tutte con l'impronta
  attesa (6 dicembre, 23:32 ora locale). Le copie nel cloud usano gli
  scaglioni 7 giornaliere, 4 settimanali, 6 mensili.
- Calendario Web in tempo reale: `202612090001_agenda_realtime.sql`
  applicata in produzione il 9 dicembre 2026 alle 23:27 UTC, su approvazione
  dell'utente, dal SQL Editor (esito positivo). Verificato subito dopo:
  `agenda_snapshots` e `agenda_requests` sono nella pubblicazione
  `supabase_realtime` (con `tasks`, `projects`, `project_sections`,
  `user_preferences`), la riga del registro ha l'impronta attesa
  `f5b20672…66d538`, RLS resta attiva su `agenda_snapshots`,
  `agenda_requests` e `agenda_events`. Evento Realtime sul Web verificato con
  la release 363 (vedi sopra).
- Panoramica con le preferenze: `202612100001_sync_overview_preferences.sql`
  applicata in produzione il 10 dicembre 2026 alle 14:23 UTC, su
  approvazione dell'utente, dal SQL Editor (testo verificato con SHA-256
  `65b60827…4e3ed6` prima dell'esecuzione). Verificato: anon non esegue
  `todo_sync_overview_v2`, authenticated sì, funzione `security invoker`,
  RLS attiva su `user_preferences`, riga del registro con l'impronta attesa
  `97383862…39f444` (21 migrazioni). Sul Galaxy con la 366 la riapertura
  senza novità registra `pull_skipped=true`.
- Copia del Calendario per differenze: `202612100002_agenda_snapshot_delta.sql`
  applicata in produzione il 10 dicembre 2026 alle 14:49 UTC, su
  approvazione dell'utente, dal SQL Editor (testo verificato con SHA-256
  `db4e043c…e35407`; prima il corpo di produzione di
  `replace_agenda_snapshot_v1` era identico a quello del repository).
  Verificato: `apply_agenda_snapshot_delta_v1` e `replace_agenda_snapshot_v1`
  eseguibili da authenticated e non da anon, colonna `events_digest`
  presente, RLS attiva su `agenda_snapshots` e `agenda_events`, nessun
  INSERT diretto per authenticated, riga del registro con l'impronta attesa
  `73082d42…d49ef`.
- Preferenze condivise: `202611300001_user_preferences.sql` applicata il
  30 novembre 2026 ([USER_PREFERENCES_SYNC](docs/architecture/USER_PREFERENCES_SYNC.md)).
- Sul server non esiste una funzione Todoist da eliminare: la migrazione
  `202608040002_todoist_import.sql` crea progetti, sezioni e funzioni di
  merge in uso.
- API per agenti esterni: attivazione in corso sul branch `agent/agent-api`,
  passi residui in [TODO_NEXT](TODO_NEXT.md).

## Scelte in vigore

- Le tre copie di sicurezza (locale settimanale, cloud, export JSON) restano
  tutte: scelta dell'utente del 7 dicembre 2026.
- Semble: chiave API del 2 novembre 2026 accettata in Todo Test; link iCal e
  calendario Google «Semble» restano come riserva.
- Rimossi nella 360–361: importazione da Todoist (tag
  `archive/todoist-import-b359`) e cattura con AI (tag
  `archive/ai-capture-b360`); chiave AI, client e API per agenti restano.

## Esiti precedenti

Archivio per mese, superato dalle sezioni sopra:
[registro puntuale fino al 7 dicembre 2026, build 331–361](docs/archive/status/2026-12.md),
[fine ottobre e novembre 2026, build 284–354](docs/archive/status/2026-11.md),
[ottobre 2026, build 190–283](docs/archive/status/2026-10.md),
[settembre 2026, build 168–189](docs/archive/status/2026-09.md),
[agosto 2026 e sintesi iniziali](docs/archive/status/2026-08.md).
