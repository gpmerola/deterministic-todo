# Architettura tecnica

Vista d'insieme stabile. I contratti di dettaglio sono nei documenti di
[`architecture/`](README.md); la mappa dei file è in [HANDOFF](HANDOFF.md).

## Confini

Un solo client Flutter genera l'app Android e la web app (Chrome ed Edge). La
UI legge e scrive solo SQLite locale; Supabase non è mai nel percorso critico.
Android usa `NativeDatabase`, il browser `WasmDatabase` con OPFS o IndexedDB;
se il browser offre solo memoria volatile l'avvio fallisce in modo esplicito.

`make check` controlla i livelli (`tools/check_layers.py`): `domain` è Dart
puro; `data` e `services` non importano `ui`; `data` non importa `services` e
registra gli eventi tecnici con `EventLog` (`domain/event_log.dart`); Supabase si raggiunge solo da
`data/sync`, `services`, `background`, `main.dart` e dallo scope dei servizi;
le schermate Todo non importano il Calendario, tranne
`optional_settings.dart`. Le feature isolate (Semble, telecomando) si
raggiungono solo dal loro file pubblico. `tools/check_unused.py` rifiuta
simboli mai usati.

Preferenze: solo locali con `LocalSettings` (`data/local_settings.dart`),
condivise solo con `SyncedSettings`, entrambe in `app_settings`. Contatore
Lamport, impronte, cursori, marker di eliminazione e bozze stanno invece in
`local_state` (schema 12, `data/local/local_state.dart`), che non si esporta e
non si sincronizza. Date nell'interfaccia da
`ui/display_dates.dart`, colori, raggi e larghezze da `ui/app_style.dart`, ora
corrente solo da `AppClock`.

## Lettura e sostituzione dei moduli

`make context` genera un indice locale senza avviare Flutter. Per esempio
`make context FEATURE=upload` mostra il contratto, le dipendenze dirette
e una selezione di test. `python3 tools/context.py --feature upload --source`
aggiunge i file principali. `--titles` include i nomi letterali dei test.
Le espressioni regolari non risolvono il dispatch dinamico. Schemi storici,
worker compilato, lockfile e file generati restano disponibili su richiesta.

`make context-budgets` segnala librerie grandi contando anche le parti.
Considera entrambi i rami degli import condizionali. Le soglie invitano
a una revisione. I test in `tools/test_context.py` bloccano il ritorno
delle dipendenze transitive rimosse. Per una nuova area aggiornare
`FEATURES` e indicare test e documento pertinenti.

La shell compone schermate autonome. Il punto di ingresso esporta i nomi
pubblici per compatibilità. Importare la libreria specifica nei nuovi client.
Per sostituire un componente, eseguire prima i suoi test sul comportamento
esistente, cambiare l'implementazione dietro lo stesso contratto e ripetere
la suite. Nessuna doppia scrittura sui dati reali.

## Dati e tempo

`tasks` ha UUID v4, titolo, note, stato, `show_date` come data civile ISO
`YYYY-MM-DD`, posizione, priorità, progetto e sezione, ricorrenza,
serie/occorrenza, `external_source`/`external_id` (unici in coppia), versione
Lamport e tombstone. Le date civili non passano mai da UTC, quindi non
cambiano giorno attraversando un fuso; gli istanti sono microsecondi UTC.
Colonne di compatibilità (`item_kind`, orari legacy, `due_date` sul server)
restano ma non si usano. Le migrazioni locali controllano colonne e tabelle
prima di crearle, così una migrazione interrotta riprende.

Stati: `inbox`, `available`, `scheduled`, `waiting`, `completed`. Solo comandi
espliciti completano, eliminano o spostano; per un'attività aperta conta solo
`show_date`, e il cambio di giorno cambia la visibilità senza scritture
([pianificazione e viste](architecture/TODO_PLANNING_MODEL.md)).

Progetti e sezioni non si cancellano fisicamente: «Elimina» archivia, con
Annulla. Il Cestino mostra tombstone e archivi e ripristina lo stesso record.
I completamenti oltre 365 giorni diventano tombstone con la normale outbox.

## Ricorrenze

Una serie ha UUID e tipo. `calendar` avanza per giorni, settimane, mesi o anni
su date civili, con il giorno del mese limitato all'ultimo giorno disponibile
e sempre calcolato dall'ancora, registrata nella serie; `afterCompletion` parte dalla data del
completamento. Ogni occorrenza ha chiave `(series_id, occurrence_key)` e ID
UUID v5 derivato da essa: Android e browser generano lo stesso record anche
offline e il completamento è idempotente. Una chiave rimasta solo come
tombstone dopo un Annulla viene ripristinata dal completamento successivo.
Regole complete, record di serie e serie interrotte in
[TODO_PLANNING_MODEL](architecture/TODO_PLANNING_MODEL.md#serie-ricorrenti).

## Sincronizzazione

Ogni modifica aggiorna SQLite e aggiunge all'outbox nella stessa transazione;
versioni Lamport `(logical_version, device_id)` decidono i conflitti, mai gli
orologi. Dettagli di scrittura CAS, impronte, Realtime, preferenze condivise
e storico: [TODO_SYNC_AND_HISTORY](architecture/TODO_SYNC_AND_HISTORY.md).
Supabase usa JWT e RLS `auth.uid() = user_id`; nel client entrano solo URL e
chiave publishable; la sessione persiste con `flutter_secure_storage`.

## Calendario di sistema

«Salva + calendario» dall'editor crea o aggiorna un evento di giornata intera
nel calendario Android scelto e salva l'associazione in `app_settings`; nessun
evento modifica un'attività. Il Calendario unificato è descritto in
[AGENDA](architecture/AGENDA.md).

## Diagnostica e privacy

Nessun analytics, nessun contenuto nei log. Il giornale registra solo eventi
e conteggi ammessi, con versione e un ID casuale per apertura, e si esporta
solo su comando. `error_reporting.dart` registra gli errori non intercettati
(classe, codice, al più sei righe di stack, mai il messaggio, al più venti
per apertura); su Android 11+ `last_exit` riporta il motivo dell'ultima
chiusura. Su Android il provider ADB `todo_sync_debug`, protetto da `DUMP`,
riassume il giornale senza aprire SQLite. Backup: [TODO_BACKUP_AND_LIFECYCLE](architecture/TODO_BACKUP_AND_LIFECYCLE.md).

## Avvio e servizi

`BootstrapApp` apre i dati locali con `AppRuntime` e, dopo il primo frame, i
servizi remoti. Un database locale occupato si attende 5 secondi
(`busy_timeout`); se l'apertura fallisce la schermata offre «Riprova».
`AppServices` (`services/app_services.dart`) costruisce una
volta i servizi, ognuno al primo uso, e `AppServicesScope` li espone ai
widget; `bindRemote` ricrea solo quelli legati all'account. Nei test
`TodoApp(repository: …)` basta da solo. Il controllo degli aggiornamenti
parte dopo il primo frame senza bloccare. Budget e release:
[ANDROID_PERFORMANCE_E_AGGIORNAMENTI](operations/ANDROID_PERFORMANCE_E_AGGIORNAMENTI.md),
avvio e cache del Calendario:
[STARTUP_AND_CALENDAR_LOADING](architecture/STARTUP_AND_CALENDAR_LOADING.md).
