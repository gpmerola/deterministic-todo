# Stato corrente

Aggiornato il 10 dicembre 2026. Solo ciò che è vero oggi: le versioni sono in
[CHANGELOG](CHANGELOG.md), le voci aperte in [TODO_NEXT](TODO_NEXT.md), il
dettaglio delle verifiche passate negli archivi in fondo.

## Versioni distribuite

| Canale | Versione | Stato |
|---|---|---|
| Stabile (Web e APK diretti) | 2.147.0, build 363 | pubblicata il 9 dicembre 2026 da `main` (merge `8d75ede`, PR 27 e 26) su conferma `PUBBLICA` dell'utente |
| Todo Test (`.dev`) | 2362 | ultima pubblicata sul manifest rolling (la 2363 è stata installata solo via ADB) |
| Todo Test installata sul Galaxy | 2363 | installata via ADB il 9 dicembre 2026; sync urgente del calendario verificata con `dumpsys content` |
| Google Play | 2.143.0, build 359 | canale archiviato dalla build 361 ([GOOGLE_PLAY](docs/archive/GOOGLE_PLAY.md)) |

Release
[48432086617](https://github.com/gpmerola/deterministic-todo/actions/runs/48432086617)
verde in ogni job (prepare, verify, android-tests, build-web, build-android,
deploy-web, publish-android, verify-release-parity). `release-info.json` e
manifest Android riportano 2.147.0, build 363, commit `8d75ede`. Controllato
a mano l'APK `arm64-v8a`: SHA-256 uguale al manifest, `versionCode` 2363,
stesso certificato di firma (SHA-256 `1c628105…3aedb4`) della 2.145.0,
quindi le installazioni dirette 361 possono aggiornarsi in-place. La Web
pubblica in Chrome mostra «Versione 2.147.0 (363)», è sincronizzata e dopo
un ricaricamento della pagina mostra subito progetti e Calendario.
Calendario Web in tempo reale verificato il 10 dicembre alle 00:01 UTC: con
il Calendario aperto in Chrome, dopo la mezzanotte (finestra della copia
spostata, nessun dato toccato) Todo Test è stato riaperto sul Galaxy e
l'intestazione Web è passata da «Copia dal telefono · 9 dic 23:15» a
«10 dic 00:01» senza ricaricare la pagina.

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
