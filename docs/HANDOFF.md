# Handoff tecnico e di prodotto

Punto di ingresso per una nuova chat o un nuovo agente. Riscritto il
7 ottobre 2026 (build 238); la versione precedente, centrata su Movimento e
ferma alle build 95–190, è in [archivio](archive/HANDOFF_2026-08.md). Leggere
insieme ad [`AGENTS.md`](../AGENTS.md), [`TODO_NEXT.md`](../TODO_NEXT.md) e,
per gli esiti verificati, [`STATUS.md`](../STATUS.md).

## Prodotto

Deterministic Todo è un gestore personale Flutter offline-first. Android
(Galaxy S21) è il client prioritario; su desktop si usa la web app. SQLite
locale è sempre la fonte immediata dell'interfaccia; Supabase è una replica
personale. Niente analytics, collaborazione o dipendenza dalla rete per l'uso
ordinario.

Tre aree:

1. **Todo** — attività, progetti, sezioni, ricorrenze (import Todoist rimosso nella build 360, tag `archive/todoist-import-b359`).
   Contratti: [pianificazione e viste](architecture/TODO_PLANNING_MODEL.md),
   [sincronizzazione e storico](architecture/TODO_SYNC_AND_HISTORY.md),
   [sync compatta](architecture/TODO_SYNC_PERFORMANCE.md),
   [paginazione](architecture/TODO_SYNC_PAGINATION.md),
   [backup e lifecycle](architecture/TODO_BACKUP_AND_LIFECYCLE.md),
   [UX hardening](architecture/TODO_UX_HARDENING.md).
2. **Calendario** (identificatori interni ancora «agenda») — unione dei
   calendari di sistema Android, copia di sola lettura sul Web, coda di
   modifiche Web→telefono, backup su Supabase. Contratto:
   [Calendario unificato](architecture/AGENDA.md).
3. **Contapassi** — unico resto del modulo Movimento, archiviato dalla build
   190 ([MOVIMENTO](archive/MOVIMENTO.md)). Non reintrodurre GPS, Amazfit,
   Health Connect o diagnostica senza decisione esplicita dell'utente.

Le Sessioni amministrative (build 264–267) sono state rimosse nella build 268
su richiesta dell'utente; il progetto «Amministrazione» resta un progetto
normale. Codice e contratto nel tag `archive/admin-sessions-b267`.

Funzioni accessorie: telecomando TV H96 Max e luce WiZ, dalle icone in Oggi
([H96_REMOTE](architecture/H96_REMOTE.md)),
Semble ([SEMBLE](architecture/SEMBLE.md)),
chiave del fornitore AI, senza funzioni che la usino dalla build 361
([AI_ASSISTANT](architecture/AI_ASSISTANT.md)),
copia privata su Drive ([SECOND_BRAIN](operations/SECOND_BRAIN.md))
e API per agenti esterni, REST e MCP, senza telefono
([AGENT_API](architecture/AGENT_API.md)).

## Struttura del codice

- `lib/domain/` — regole pure: date civili, parser, ricorrenze, Calendario.
- `lib/domain/clock.dart` — `AppClock`, unica fonte dell'ora (build 357);
  i test fissano la data con `AppClock.source`.
- `lib/data/local/` — Drift/SQLite (`database.g.dart` è generato:
  `make check-generated`).
- `drift_schemas/` — schema di ogni `schemaVersion` (dump Drift e SQLite
  completo) e `test/generated_migrations/` generato: dopo un cambio di schema
  eseguire `make schema-dump` ([procedura](../drift_schemas/README.md)).
- `lib/data/sync/` — outbox, versioni Lamport, tombstone, Supabase/Realtime.
  Connessione in `sync_connection.dart`, politiche in `sync_policy.dart`,
  decisioni in `sync_machine.dart` (macchina a stati pura: fasi, pausa,
  ripresa, tentativi; [dettagli](architecture/TODO_SYNC_AND_HISTORY.md#macchina-a-stati-build-358)),
  esecuzione in `sync_service.dart` (`_syncOnce` delega a
  `_uploadOutbox` in `sync_upload.dart` e `_fullPull` in `sync_pull.dart`,
  estensioni private della stessa libreria dalla build 382). Preferenze condivise (eventi nascosti,
  filtri, bordi ambra, Routine serale) in `synced_settings.dart` e
  `preference_sync.dart` ([USER_PREFERENCES_SYNC](architecture/USER_PREFERENCES_SYNC.md)).
- `lib/services/` — calendario, backup, import/export, aggiornamenti, AI.
- `lib/features/semble/` — tutto Semble (dominio, servizi, UI), raggiunto dal
  resto dell'app solo tramite `semble.dart`; flag `SEMBLE`
  ([confini e comportamento](architecture/SEMBLE.md)). `make check` rifiuta altri import.
- `lib/domain/agenda.dart` — modello e unione del Calendario; link a
  riunioni e Maps in `agenda_links.dart`, impaginazione giornaliera in
  `agenda_timeline.dart` (riesportati da `agenda.dart`).
- `lib/services/app_services.dart` — radice di composizione (build 358):
  `AppServices` costruisce una sola volta i servizi dell'app (Calendario,
  copie, creazione rapida, orologio del giorno, lavori in primo piano) da ciò
  che `AppRuntime` ha aperto; `ui/shell/app_services_scope.dart` li fornisce
  ai widget con un `InheritedWidget` (`AppServicesScope.read/of`). Un servizio
  nuovo si aggiunge lì, non nello stato di un widget.
- `lib/ui/` — shell: `lib/main.dart` (circa 410 righe dalla build 380) tiene
  il solo stato d'interfaccia di `_TaskShellState`, che legge i servizi
  da `services`; i flussi sono `part` in `ui/shell/` come
  estensioni dello stato: `shell_lifecycle.dart` (primo piano, background,
  manutenzione delle giornaliere), `shell_actions.dart` (navigazione,
  creazione rapida), `todo_app.dart` (tema), `shell_layout.dart`
  (impalcatura, scorciatoie, pannello desktop), `shell_content.dart` (vista
  selezionata e riquadri attività), `shell_capture.dart` (attività collegate agli eventi e ricerca),
  `shell_maintenance.dart` (manutenzione giornaliera). Le estensioni usano
  `_update` al posto di `setState`. Un flusso nuovo va in uno di questi
  `part`, non di nuovo in `main.dart`. I listener (`addListener`,
  `addHandler`) restano metodi della classe: un tear-off di estensione non è
  garantito uguale alla rimozione. L'editor è `task_editor.dart` più
  `task_editor_details.dart` (descrizione, link, progetto),
  `task_editor_planning.dart` (data, ripetizione, priorità) e
  `task_editor_save.dart` (salvataggio, calendario, eliminazione), estensioni
  che usano `_set`. Le Impostazioni sono `settings_view.dart` (pagina),
  `settings_backup.dart` (esporta, importa, backup automatici),
  `settings_diagnostics.dart` (Diagnostica) e `settings_widgets.dart`
  (gruppi, riga aggiornamenti, pagina a schede), dalla build 381. Stato navigazione in
  `ui/shell/shell_navigation.dart`; creazione rapida in
  `services/quick_add_service.dart`. Calendario: orchestrazione in
  `ui/views/agenda_view.dart`, filtri, header ed elenco in moduli separati
  ([confini](architecture/TODO_UX_HARDENING.md)).
- `android/app` — canali nativi Calendario, scorciatoia Home, debug provider.
- `android/runtracker` — contapassi (Room + Recording API, nessun GPS/BLE).
- `android/h96remote` + `lib/features/h96_remote/` — telecomando TV isolato
  dietro flag, rimovibile ([H96_REMOTE](architecture/H96_REMOTE.md)).
- `supabase/migrations/` — applicate a mano solo dopo consenso specifico
  ([procedura](operations/SUPABASE_MIGRATIONS.md)); test in `tools/sql-tests/`.
  Dalla build 358 ogni file nuovo termina con la registrazione nel registro
  (`tools/supabase_migrations.py stamp`, poi `write` per
  `lib/data/sync/expected_server_migrations.g.dart`, generato);
  `lib/data/sync/server_migrations.dart` confronta l'elenco del server per
  Salute dati.
- `web/` — `drift_worker.js` e `sqlite3.wasm` compilati: vanno rigenerati
  insieme a un aggiornamento di `drift`/`sqlite3`.

Dettagli: [ARCHITETTURA](ARCHITETTURA.md).

Avvio locale/remoto e cache Calendario: [confini e verifiche](architecture/STARTUP_AND_CALENDAR_LOADING.md).

## Consegna

- Repository sorgente `gpmerola/deterministic-todo`; release Android
  `gpmerola/deterministic-todo-releases`. Versioni distribuite e stato del
  Galaxy: [STATUS](../STATUS.md).
- `make check` (analisi, test Flutter, strumenti, link documentazione, SQL) e
  `make check-generated` prima di ogni commit funzionale.
  `make check-timezones` ripete i test con i fusi di Londra, New York e
  Sydney (la CI `verify` lo esegue sempre).
- La versione di Flutter è solo in `.flutter-version` (workflow e
  `make check-ci`); le azioni GitHub sono fissate per SHA con la versione in
  commento e `.github/dependabot.yml` propone gli aggiornamenti settimanali
  (mai uniti automaticamente): per cambiare Flutter si modifica quel file in
  un commit dedicato.
- Todo Test (`.dev`): `make todo-test`, ADB via USB o Debug wireless (Tailscale
  disinstallato il 19 novembre 2026)
  ([ADB_WIFI](operations/ADB_WIFI.md),
  [ANDROID_DEV_CHANNEL](operations/ANDROID_DEV_CHANNEL.md)). La build Play 121
  resta installata ma `disabled-user`: non riattivarla né disinstallarla.
- Release stabile (Web e APK diretti; Play archiviato dalla build 361) solo dopo conferma
  `PUBBLICA`: [RELEASE](operations/RELEASE.md),
  [GOOGLE_PLAY](archive/GOOGLE_PLAY.md), [WEB](operations/WEB.md).
- Performance e aggiornamenti:
  [ANDROID_PERFORMANCE_E_AGGIORNAMENTI](operations/ANDROID_PERFORMANCE_E_AGGIORNAMENTI.md).

## Segreti e dati sensibili

Non inserire mai in chat, Git, log, diagnostica o fixture: credenziali
Supabase, GitHub o Play Console, chiavi di firma, chiavi API dell'assistente,
titoli/note delle attività o dettagli di eventi reali, dati di attività fisica.
La chiave API Semble (build 285) sta solo nel Keystore del telefono.
La publishable key Supabase è configurazione client; service role, chiavi di
firma e token restano segreti.

## Ripresa consigliata

1. Leggere `AGENTS.md`, `TODO_NEXT.md` e questo file; controllare `git status -sb`.
2. Le voci aperte più utili sono i collaudi con l'utente sul Galaxy elencati
   in `TODO_NEXT.md`.
3. Ogni modifica funzionale: versione/build in `pubspec.yaml`, CHANGELOG,
   STATUS, `make check`, `make todo-test` e prova sul Galaxy.
