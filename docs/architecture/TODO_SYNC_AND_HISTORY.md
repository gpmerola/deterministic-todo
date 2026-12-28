# Sincronizzazione, preferenze condivise e storico

Come funziona oggi la sincronizzazione Supabase di attività, progetti,
sezioni e preferenze, e lo storico locale. Una sola fonte: qui confluiscono i
vecchi documenti su paginazione, prestazioni e preferenze. La storia per
build e gli incidenti sono nel [CHANGELOG](../../CHANGELOG.md), nella
cronologia git e nella [diagnostica](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/diagnostics). Le parti del
Calendario (copia per il Web, richieste, backup) sono in [AGENDA](AGENDA.md).

## Principi

- SQLite è la fonte della UI; la rete non viene mai attesa dentro una
  transazione SQLite.
- Una modifica volontaria e la sua voce di outbox sono una sola transazione.
  Ogni modifica del contenuto incrementa la versione Lamport, che supera sia
  la riga attuale sia il massimo osservato.
- Nessuna assenza remota autorizza una cancellazione locale: le eliminazioni
  definitive passano dal registro `purged_entities`; le tombstone non si
  resuscitano con una modifica normale, solo con un ripristino esplicito.
- Nessun titolo, nota, UUID personale o token nei log e nella diagnostica.

## Esecuzione

`SyncService` possiede il ciclo di vita e passa lo stesso `SyncRequestScope`
alle fasi indipendenti `SyncUpload.run` e `SyncPull.run`. La prima gestisce
anche prelettura, conflitti di ricorrenza e ricevute. La seconda scarica e
unisce le righe, comunicando avanzamento, impronte, preferenze e latenza.
Le due fasi non si importano. `RealtimeQueue` raggruppa gli ID annunciati;
`sync_outbox_report.dart` conta la coda in SQL, senza leggere i payload.
`SyncAccount` separa la UI dal client di accesso.

## Scrittura

Payload schema 2:

- `create`: snapshot iniziale, applicato solo se l'UUID non esiste sul server
  (una creazione ripetuta non sovrascrive);
- `patch`: solo i campi cambiati rispetto alla versione mostrata;
- `replace`: snapshot scelto con ripristino o importazione; delimita gli
  intenti da applicare (l'ultimo `replace` e le modifiche successive).

Un editor rimasto aperto rilegge il record nella transazione, quindi i campi
che non ha toccato non sostituiscono modifiche arrivate nel frattempo. I
`null` sono scritti esplicitamente.

`TaskSyncWriter` legge la riga remota, applica gli intenti e invia un UPDATE
condizionato a UUID, versione e dispositivo della riga letta: zero righe
aggiornate significano rileggere e riprovare (massimo quattro tentativi). Usa
le policy RLS dell'utente, nessuna RPC amministrativa. All'inizio dell'invio
le righe remote in coda si leggono a lotti di 100 ID. Progetti e sezioni
partono per primi, uno alla volta; le attività fino a sei insieme
(`SyncUpload.taskConcurrency`), ognuna con il proprio controllo di versione.
Dopo un errore non parte altro, ma le scritture già inviate si attendono e si
confermano. Politica dei conflitti:
i campi degli intenti pendenti prevalgono, gli altri vengono dalla versione
remota; le versioni contrapposte restano nello storico.

Lo spostamento automatico delle quotidiane porta `guard: daily_rollover`: il
writer lo applica solo se la riga del server è ancora aperta, non eliminata e
con data precedente, così non riapre un'attività completata altrove.

**Esiti incerti.** Prima dell'UPDATE l'outbox conserva la coppia remota
attesa prima e dopo; dopo la risposta marca gli intenti `confirmed`. Se la
risposta va persa, il retry confronta: riga uguale al risultato atteso,
conferma senza riscrivere; uguale alla base, ritenta; diversa da entrambe,
conserva tutto e segnala un conflitto da risolvere nello storico. Le ricevute
`sync_operations` (blocchi da 200, solo metadati e nomi dei campi) e l'ack
eliminano solo gli operation ID catturati: le modifiche fatte durante l'invio
restano in coda.

**Rifiuti isolati.** Errori di dato o integrità (SQLSTATE `22`, `23`)
riguardano la singola riga: il gruppo diventa `server_rejected`, resta in
outbox e il ciclo prosegue. Autenticazione, RLS (`42501`), `P0001`, schema e
trasporto fermano il ciclo con backoff.

## Lettura e confronto

**Panoramica.** Un controllo completo chiama `todo_sync_overview_v2()` (con
ripiego v1, poi impronte v1, poi pull completo se le RPC mancano;
l'assenza è ricordata per il processo). Una sola richiesta restituisce:

- impronte delle attività in 256 gruppi (prime due cifre esadecimali
  dell'UUID). La firma di ogni riga è `id:versione:dispositivo:<campi>;` con
  i campi di contenuto (titolo e note prefissati dalla lunghezza in code
  point, `null` come `-`), così anche una divergenza a pari versione cambia
  il gruppo. Definizione di riferimento `taskRowSignature` in
  `lib/data/sync/task_fingerprints.dart`, replicata in SQL, PostgreSQL e
  nel server sintetico; la fixture `test/fixtures/task_fingerprint_v2.json`
  deve dare gli stessi digest ovunque;
- SHA-256 di progetti, sezioni e registro delle eliminazioni;
- `preferences_updated_at` per saltare la lettura delle preferenze.

Le impronte locali sono in cache in `local_state`
(`sync_fp:v1:tasks:<bucket>`, valore `v2:<hex>`) e invalidate da trigger SQLite
nella stessa transazione di ogni scrittura, rollback compreso. Cancellare
quelle chiavi forza solo un ricalcolo.

**Download.** Solo i gruppi diversi, fino a 6 richieste in parallelo
(`bucketFetchConcurrency`), uniti poi in ordine dall'unico writer SQLite.
Progetti e sezioni diversi: prima `id,logical_version,device_id`, poi le righe
complete il cui contrassegno differisce. Pagine keyset in ordine
**esplicitamente crescente** (`remotePages`): ogni pagina è validata (ID
strettamente crescenti e nel gruppo richiesto), altrimenti errore
`pagination` senza applicarla; la pagina vuota chiude la scansione, nessun
limite di pagine. Il merge confronta ogni pagina in una transazione, scrive
solo righe nuove o più recenti (anche a pari versione, per riparare valori
nulli), non sovrascrive righe con intenti pendenti.

**Righe locali avanti al server.** Una modifica annullata prima dell'invio
lascia sul dispositivo una versione più alta di quella del server, che non è
mai cambiato: fino alla build 399 le modifiche altrui restavano nascoste.
Ora la riga appena confermata dal server sostituisce quella locale, e un
controllo completo che trova righe locali più avanti e senza nulla in coda le
rilegge e adotta quelle del server, purché la riga locale non sia cambiata nel
frattempo. Il contenuto sostituito resta nello storico e il contatore
osservato non torna mai indietro.

**Occorrenze della stessa serie.** Si inviano in ordine, la più nuova per
prima, serie diverse in parallelo: l'intento `create` porta in `after` l'ID
dell'occorrenza precedente. Se sul server la prossima data è già nel cestino,
torna viva solo quando la precedente è di nuovo aperta (completamento annullato
altrove); se la precedente è completata, l'utente ha chiuso la serie e resta
chiusa.

**Stessa occorrenza, ID diversi.** Serie e occorrenza sono uniche sia sul
server sia in SQLite. Se una riga locale in conflitto occupa già la chiave, il
merge salta quella remota e applica il resto della pagina; la scelta resta
all'utente. Prima un solo rifiuto fermava ogni scaricamento successivo.

**Realtime.** Gli eventi portano la versione annunciata: se non supera quella
locale non si riscarica. Gli ID arrivati si leggono a lotti di 100; se il
fetch fallisce parte un controllo completo.

**Allineamento.** Dopo ogni controllo completo `SyncSnapshot.alignment`
riporta i gruppi ancora diversi senza modifiche in coda; Impostazioni →
Avanzate → Diagnostica → Salute dati mostra «N gruppi diversi» fra le voci da
controllare, oppure «Allineato» in «Dettagli».
«Riscarica tutto dal server» ignora le impronte per un ciclo; non cancella né
invia nulla.

## Ciclo di vita e ritmo

Le decisioni stanno in `SyncMachine` (`lib/data/sync/sync_machine.dart`), pura
e deterministica; `SyncService` esegue richieste, timer e Realtime. Fasi
derivate dallo stato: `stopped`, `uploading`, `downloading`, `recovering`,
`paused`.

- **Pausa e ripresa.** `bindSyncToLifecycle` (registrato prima di `start()`)
  mette in pausa su `hidden`, `paused`, `detached`, non su `inactive`. In
  pausa nessun timer né lettura; una modifica in attesa ottiene un solo
  invio, un ciclo di sola lettura viene annullato (`sync_cancelled`), gli
  invii in corso non si annullano mai. Alla ripresa un controllo completo.
- **Richieste.** Controlli completi sovrapposti condividono il ciclo; nuove
  modifiche locali ottengono un invio in coda; uno snapshot fresco
  (`freshSnapshot`, all'evento Realtime `subscribed` e al trascinamento, con
  attesa massima 8 s) chiesto a lettura iniziata richiede un altro ciclo.
- **Backoff.** 1, 3, 10, 30 s, 2 min. Per 20 s dopo avvio, ripresa o rete
  tornata (`fastRecoveryWindow`) ogni errore transitorio ritenta dopo 1 s
  senza avanzare. Rete tornata (`SyncConnection.onOnline`): azzera errori,
  riattiva Realtime e controlla. Un ritorno al focus senza pausa controlla
  solo se l'ultimo successo ha almeno 30 s. Primo controllo con timeout 8 s.
- **Errori leggibili.** Classi stabili per tipo (non per `runtimeType`, che il
  Web minifica): trasporto, `dns`, `pagination` e altre; la UI mostra come
  passeggero un errore con retry entro 1 s o fino a tre fallimenti.
- **Web.** `guardPageUnload` chiede conferma alla chiusura solo con outbox non
  vuota. `WebTransactionFlush` esegue un `SELECT 1` dopo ogni transazione
  esterna perché Drift Wasm salta il flush IndexedDB al `COMMIT`.

## Preferenze condivise

Scelte di presentazione condivise fra telefono e Web, in `app_settings`:

| Preferenza | Chiave | Valore |
|---|---|---|
| Indice Contesto | `sb_index:v1` | [Titoli, ID e scadenza in ms UTC](EMAIL_TASKS.md#indice-per-contesto), solo ricezione, escluso dal backup JSON |
| Scheda Second Brain | `sb_card:project:<projectId>` | `{"doc":"<id Google Docs>"}`, rimozione con tombstone |
| Routine serale | `evening_routine:<seriesId o taskId>` | `1` |
| Evento nascosto nel Calendario | `agenda_hidden:<sha256 40 car.>` | JSON di `HiddenAgendaEvent` |
| Filtri del Calendario | `agenda_filter_flags` | `hide_unanswered`, `words`, `hide_holidays`, `hide_semble_admin` |
| Bordo ambra tolto | `semble_ignored:<sembleOverlapKey>` | fine in ms |
| Evento evidenziato | `agenda_marked:<sha256 40 car.>` | `{"title", "start"}` |
| Attività nel Calendario | `agenda_task_link:task:<id>` o `:series:<id>` | `1` |
| Serie ricorrente | `task_series:<seriesId>` | [record di serie](TODO_PLANNING_MODEL.md#serie-ricorrenti) |
| Calendario visibile | `agenda_calendar_shown:<sha256 di account e nome>` | `1` o `0` |

Restano per dispositivo colori dei calendari, vista, calendario predefinito,
impostazioni Semble e chiavi.

`SyncedSettings` salva il valore e in `prefmeta:<chiave>` istante, rimozione e
invio pendente. `PreferenceSync` legge con un cursore su `updated_at` dopo il
primo controllo di ogni sessione (saltata se la panoramica dice che nulla è
cambiato). Per una pagina piena legge prima tutte le altre chiavi con lo
stesso timestamp in ordine di `key`. Solo allora salva il cursore temporale,
così un’interruzione ripete il gruppo incompleto. Poi apre il canale Realtime `prefs-<uid>`, e invia entro 300 ms con
`set_user_preference_v1`. Vince l'ultima modifica per chiave; una rimozione è
una riga `deleted = true`. In primo piano un errore si ritenta dopo 5 s,
raddoppiando fino a 5 minuti, e il canale si apre al primo successo. Le viste ricaricano su
`SyncedSettings.remoteChanges`. Server: tabella `user_preferences` (RLS in
sola lettura, scrittura solo via RPC, in pubblicazione Realtime). Senza la
tabella tutto resta locale.

## Storico locale

`activity_revisions` (SQLite) registra con trigger transazionali insert,
update e delete di attività, progetti e sezioni: tipo, UUID, operazione,
fonte, istante UTC, snapshot prima e dopo, e le fasi di invio
(`sync_attempt`, `sync_accepted`, `sync_confirmed`, `sync_conflict`). Dalla
build 400 una modifica dei soli timbri (versione, dispositivo, istante) non
aggiunge righe e l'esito accettato sostituisce il suo tentativo: due righe per
modifica invece di quattro.
Retention 90 giorni, pulizia all'apertura. Non entra in log, bundle
diagnostici né export ordinario; **Esporta storico** (JSON schema 1) solo su
richiesta, con avviso. «Cancella tutti i dati locali» elimina anche lo
storico.

Accesso: Impostazioni → Avanzate → Storico, oppure editor → Altre azioni →
Storico attività. 50 revisioni per pagina; **Usa la versione precedente** o
**successiva** crea, dopo conferma, una nuova modifica sincronizzabile senza
cancellare nulla. Progetti e sezioni si ripristinano riga per riga. La coda
di sincronizzazione è dal pulsante cloud o da Diagnostica → Problemi sync.

## Diagnostica

Provider ADB `todo_sync_debug` (`/status`, `/timeline`): durata, richieste,
tempi di rete, confronto e purge dell'ultimo successo; pagine, righe e
tabella dell'ultimo errore; coda, conflitti, `remote_change_latency` (mediana
e massimo del ritardo tra dispositivi, con le modifiche in attesa di
riapertura contate a parte); `preference_sync` con soli conteggi. È una
cronologia di esiti, non una prova di convergenza.

Per un incidente: annotare ora, fuso e dispositivo; aprire lo storico
dell'attività; confrontare fonte, versioni, dispositivi e operation ID;
esportare solo il materiale autorizzato. Niente retry manuali ripetuti o
ripristini massivi prima di aver conservato le copie.

## Server e recovery

Migrazioni in [`supabase/migrations/`](../../supabase/migrations/), registrate
come descritto in [SUPABASE_MIGRATIONS](../operations/SUPABASE_MIGRATIONS.md):
impronte v1 (`202609110003`), panoramica (`202609110004`), impronte v2
(`202610120001`), preferenze (`202611300001`), panoramica con preferenze
(`202612100001`). Funzioni con filtro su `auth.uid()` ed EXECUTE solo ad
`authenticated`. Recovery, solo se autorizzato: togliere le funzioni v2
riporta i client alla v1; togliere la panoramica o le impronte v1 riporta al
pull completo. Non modificare attività, registro delle eliminazioni o RLS.

## Test

`test/sync_*_test.dart` (CAS, data loss, isolamento, rete, recupero rapido,
ciclo di vita, macchina a stati, gruppi in parallelo, panoramica),
`remote_pagination_test.dart`, `task_fingerprints_v2_test.dart`,
`preference_sync_test.dart`, `activity_history_test.dart`,
`web_transaction_flush_test.dart`, `database_migration_test.dart`,
`sync_alignment_test.dart`;
`tools/sql-tests/` (impronte, panoramica, preferenze, purge) e
`tools/test_todo_sync_timeline.py`. Il server sintetico rispetta ordine
richiesto, abort e limiti di pagina come quello reale.

`generative_sync_test.dart` esegue sequenze casuali con semi fissi: una serie
su un dispositivo e due dispositivi con invii interrotti e risposte perse. Un
errore stampa seme e passi. `GENERATIVE_SEEDS=500 flutter test
test/generative_sync_test.dart` allarga la ricerca.

Le preferenze usano `SyncedSettings.forDatabase`. L'istanza condivisa viene
riutilizzata solo quando il database richiesto è lo stesso.

## Implementazione della build 393

`VersionedSyncWriter` conserva gli ID originali per lo storico e applica
il controllo su ID, versione e dispositivo per attività, progetti e sezioni.
Restano distinti conflitti e conferme. Le attività decodificano una volta
ogni operazione fino all’ultima sostituzione, anche se già confermata,
e applicano le modifiche pendenti in ordine cronologico.
