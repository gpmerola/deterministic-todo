# Architettura tecnica

## Confini

Un solo client Flutter/Dart genera l’app nativa Android e la web app per Chrome/Edge su macOS e Windows. La UI legge e scrive esclusivamente SQLite locale; Supabase non è mai nel percorso critico dell'interfaccia. Android usa `NativeDatabase` in background e il browser usa `WasmDatabase` con OPFS o IndexedDB. Se il browser offre soltanto memoria volatile, il bootstrap fallisce esplicitamente per evitare falsi salvataggi. Il codice è diviso in `domain` (regole pure), `data/local` (Drift/SQLite), `data/sync` (outbox e Supabase), `services` (calendario, diagnostica e import/export) e `ui`.

### Livelli controllati (build 380)

`make check` esegue `tools/check_layers.py`: `domain` è Dart puro e importa
solo `domain` (e il file pubblico di una feature); `data` e `services` non
importano mai `ui`; Supabase si raggiunge solo da `data/sync`, `services`,
`background`, `main.dart` e dallo scope dei servizi; le schermate Todo
(`lib/ui/*.dart`) non importano il Calendario (`ui/views/agenda*`,
`services/agenda*`), tranne `optional_settings.dart`, punto unico delle
integrazioni opzionali. `CivilDayClock` e `ForegroundJobs` stanno per questo
in `services/`. `tools/check_unused.py` rifiuta simboli di primo livello mai
usati e segnala quelli usati solo dai test.

Una preferenza solo locale si legge e si scrive con `LocalSettings`
(`data/local_settings.dart`, build 381); una condivisa fra dispositivi solo
con `SyncedSettings`, che registra anche il cambiamento da inviare.

Nell'interfaccia le date passano da `ui/display_dates.dart` (anno solo se
diverso da quello corrente), colori fissi, raggi e larghezze da
`ui/app_style.dart`.

## Dati e tempo

`tasks` conserva UUID v4, proprietario, titolo, note, `item_kind`, stato e `show_date` come data civile ISO `YYYY-MM-DD` (la colonna locale `due_date` è rimossa dallo schema 11), posizione manuale, ricorrenza, serie/occorrenza, metadati di versione e tombstone. `item_kind` è una colonna di compatibilità introdotta dalla 2.18.0: dalla 2.18.1 ogni valore viene presentato come normale attività e non esiste una seconda sezione organizzativa. Il default `task` mantiene compatibili database, backup e import precedenti. Le colonne orarie legacy restano nullable solo per compatibilità. Le date civili non vengono convertite in UTC: questo impedisce che cambino giorno attraversando un fuso. Gli istanti (`created_at`, `updated_at`, `completed_at`, `deleted_at`) sono microsecondi UTC Unix.

Lo schema locale 4 prepara importazioni esterne complete e rende idempotente il recupero di migrazioni interrotte: `projects` e `project_sections` conservano gerarchia e ordine, mentre `tasks` aggiunge priorità, riferimenti progetto/sezione e la coppia univoca `external_source`/`external_id`. Lo schema 5 aggiunge `item_kind` in modo non distruttivo; lo schema 6 rimuove il relativo indice ormai inutilizzato, conservando la colonna per compatibilità. Gli identificativi esterni servono soltanto a rendere l'import idempotente; gli UUID interni restano l'identità usata dall'app e dalla sincronizzazione.

L'import Todoist è stato rimosso nella build 360 (codice nel tag `archive/todoist-import-b359`). I record già importati conservano gli UUID v5 stabili derivati dall'ID Todoist e seguono le regole normali: il sync remoto applica lo stesso confronto Lamport a task, progetti e sezioni.

La posizione è un intero a 64 bit. Il riordino assegna posizioni spaziate in una transazione atomica, ma salta righe che hanno già il valore desiderato per evitare scritture e outbox inutili. I pareggi sono risolti sempre da `created_at`, quindi UUID.

## Macchina degli stati

Gli stati persistiti sono `inbox`, `available`, `scheduled`, `waiting`, `completed`. Solo comandi espliciti completano, eliminano o spostano una task. Dalla build 189 la pianificazione di una task aperta dipende soltanto da `show_date`: `inbox`, `available` e `scheduled` sono valori equivalenti, ancora scritti come proiezione della data per i client precedenti. Il cambio di giorno cambia la visibilità senza scritture. Regola completa: [pianificazione e viste](architecture/TODO_PLANNING_MODEL.md).

## Viste e ordine

L'appartenenza alle viste è definita una sola volta in SQL (`TaskRepository.watchView`). Oggi contiene le aperte con data fino a oggi, raggruppando le Arretrate, e la Inbox (aperte senza data e senza progetto). Prossime contiene le aperte con `show_date > oggi`, per data e poi per priorità e ordinamento manuale. La ricerca è filtrata e limitata in SQLite, con le attive prima delle completate.

Le viste attive osservano uno stream SQLite che esclude completate e tombstone; Completate usa uno stream separato. Anche gli eventuali record marcati `reference` dalla breve versione 2.18.0 entrano nello stream normale, così titolo, note e link restano accessibili e possono essere spostati nei Progetti. Gli stream sono creati una volta per shell e supportati dagli indici della migrazione locale 2. Questo mantiene fuori dalla RAM la cronologia non pertinente.

Il controller del composer usa gli stessi pattern del parser per costruire gli span evidenziati, mantenendo feedback visivo e salvataggio coerenti. L'agenda genera pigramente soltanto i giorni visibili, fino a dieci anni, e usa un date picker per i salti lunghi: non apre stream, timer o richieste di rete aggiuntivi.

Dalla 2.9.0 l'unica data applicativa visibile è `show_date`, una data civile senza ora. Il valore legacy dello stato è calcolato soltanto da `legacyOpenStatus` (`inbox` senza data, `available` fino a oggi, `scheduled` nel futuro). La colonna Supabase `due_date` resta per compatibilità ma il client non la invia più. Viste, ricerca, composer e flusso di aggiornamento vivono in librerie separate sotto `lib/ui/`, fuori dall'orchestrazione di `main.dart`.

Progetti e sezioni non vengono cancellati fisicamente: “Elimina” imposta `is_archived`, conserva attività e identificatori esterni e offre Undo immediato. Rinomina, archiviazione e scambio delle posizioni incrementano `logical_version` e aggiornano `device_id`, così il merge Supabase conserva l'ordinamento scelto e resta deterministico.

La cronologia completata è una vista limitata alle 200 righe più recenti. All'avvio, i completamenti oltre 365 giorni diventano tombstone tramite lo stesso repository e la stessa outbox delle eliminazioni normali; non vengono rimossi direttamente dal file SQLite. Il reset locale usa una singola transazione e preserva `device_id`; è bloccato nella UI finché Supabase è collegato, perché una cancellazione soltanto locale verrebbe altrimenti annullata dal pull remoto.

Le note continuano a usare Markdown Todoist come formato persistente canonico, ma `LinkTextEditingController` lo converte in testo semplice durante l'editing e ricostruisce i link al salvataggio. La UI non espone URL grezzi e non richiede un nuovo schema o una dipendenza Markdown.

Il Cestino è una proiezione di tombstone attività (`deleted_at`) e archivi di progetto/sezione (`is_archived`). Il ripristino aggiorna lo stesso record e lo stesso ID; non crea copie. L'eliminazione fisica non è esposta perché rimuovere prima SQLite e poi Supabase, o viceversa, lascerebbe uno stato parziale in caso di rete interrotta. Un reset totale richiederà una RPC Supabase eseguita in una singola transazione server-side, seguita dal reset locale soltanto dopo conferma del commit remoto.

Le ricorrenze naturali sono regole calendario persistite, non testo decorativo. Al completamento l'occorrenza corrente diventa storica e il repository inserisce atomicamente la successiva con la stessa serie. L'ID dell'occorrenza è un UUID v5 derivato da `(series_id, occurrence_key)`: Android e browser generano lo stesso record anche offline. L'indice sugli stessi campi rende l'operazione idempotente; per i record storici creati prima dell'ID deterministico, un eventuale conflitto `23505` viene riconciliato sul record remoto canonico applicando il confronto Lamport e sostituendo localmente l'alias perdente. Giorni e settimane avanzano come date civili, mesi e anni mantengono il giorno ancora con clamp deterministico per mesi corti e anni bisestili.

## Budget runtime e aggiornamenti

Il bootstrap non carica database dei fusi e non richiede permessi di notifica: il supporto orario è assente e le date sono sempre civili. Il controllo del piccolo manifest release avviene una volta a ogni apertura, post-frame e senza bloccare la UI. Un unico workflow verifica il codice una volta, costruisce web e APK per ABI, distribuisce prima il browser e pubblica Android soltanto dopo il successo web. Manifest Android e `release-info.json` web espongono versione, build e commit e vengono confrontati pubblicamente. Il dettaglio operativo e i budget sono in [ANDROID_PERFORMANCE_E_AGGIORNAMENTI.md](operations/ANDROID_PERFORMANCE_E_AGGIORNAMENTI.md).

Le migrazioni locali verificano colonne e tabelle prima di crearle. Dallo schema 4 una migrazione interrotta può quindi riprendere senza cancellare il database o ripetere operazioni già applicate. La migrazione 5 assegna automaticamente `task` ai record esistenti; la migrazione Supabase equivalente aggiorna anche la RPC di merge. Lo schema 6 elimina soltanto l'indice locale del tipo, senza modificare righe.

## Fuso del dispositivo e calendario Android

Le pianificazioni sono esclusivamente date civili `YYYY-MM-DD`: non contengono un istante né un fuso e quindi non slittano attraversando mezzanotte, ora legale o confini geografici. Gli anni bisestili sono gestiti dal calendario civile locale. Le colonne legacy `time_minutes` e `time_zone` restano nello schema sincronizzato per compatibilità, ma ogni nuovo comando le normalizza a `null`.

Il comando esplicito “Salva + calendario” interroga il Calendar Provider Android, preferisce deterministicamente un calendario Google primario e crea sempre un evento giornaliero, perché l'app non modella orari. La coppia task/evento è salvata in `app_settings`; ripetere il comando aggiorna l’evento esistente. Non c’è pull dal calendario, nessun evento modifica una task e nessun export parte automaticamente.

## Ricorrenze

Una serie ha UUID e tipo esplicito. `calendar` supporta giorno, settimana e mese con intervallo e ancoraggio. Il giorno mensile viene limitato all'ultimo giorno del mese (es. 31 gennaio → 29 febbraio bisestile → 31 marzo, sempre calcolato dall'ancora). Ogni occorrenza ha chiave univoca `(series_id, occurrence_key)`, dove la chiave è la data civile prevista. La generazione inserisce senza modificare le occorrenze precedenti e ignora una chiave già presente. Fa eccezione una chiave presente solo come tombstone, lasciata da un Annulla del completamento: il completamento esplicito successivo la ripristina con una nuova versione Lamport (build 308), altrimenti la serie si interromperebbe in silenzio. Quel tombstone non compare nel Cestino finché la serie ha un'altra occorrenza aperta, e il ripristino di un'occorrenza aperta in quella situazione viene rifiutato (build 311).

`afterCompletion` genera solo al completamento; la data deriva dalla data civile locale del completamento più l'intervallo. Anche qui la chiave stabile rende il comando idempotente. I calcoli avvengono su date civili, non aggiungendo 24 ore a un istante, quindi i cambi DST non spostano l'ora locale.

## Sincronizzazione e conflitti

Ogni transazione utente aggiorna SQLite e aggiunge un'operazione all'outbox persistente. `operation_id` è UUID e il server lo registra con vincolo univoco: ritentare dopo crash non duplica l'operazione. Le ricevute sono immutabili e il retry usa `ON CONFLICT DO NOTHING`, coerentemente con la RLS che consente inserimento e lettura ma non alterazione della cronologia. L'outbox avvia subito il push; gli eventi PostgreSQL Realtime filtrati per `user_id` accodano soltanto gli ID modificati. Dopo 120 ms il ricevente esegue query `IN` separate per task, progetti e sezioni e applica il merge Lamport; gli stream Drift aggiornano quindi la UI senza refresh. Chiusure, errori e timeout del canale causano una nuova sottoscrizione dopo due secondi; la sottoscrizione riuscita forza un pull completo. Il timer di dieci minuti è una seconda rete di recupero in foreground per eventi persi, rete assente o processi sospesi; Realtime, outbox, connettività e resume restano immediati. Eventi arrivati durante un sync impostano un secondo passaggio, evitando finestre di perdita. L'ack rimuove l'elemento solo dopo conferma remota.

Ogni record porta una versione Lamport `(logical_version, device_id)`. Prima di modificare, il client imposta `logical_version = max(versione locale, massimo remoto osservato) + 1`. Vince la coppia massima in ordine lessicografico: prima contatore, poi UUID stabile del dispositivo. Dopo `merge_task` il client rilegge la riga server: riconosce e rimuove l'outbox soltanto quando la versione coincide; una versione remota superiore causa rebase e retry, mentre una conferma assente mantiene l'operazione pendente. Questa regola include i tombstone e rende la convergenza indipendente dall'orologio. Gli orari UTC sono audit, mai arbitri del conflitto.

La diagnostica del sync registra soltanto metadati tecnici ammessi: ciclo,
fase, conteggi, età dell'outbox, stato rete/sessione, classe errore, retry,
recupero e numero di rebase. Non registra payload, messaggi server, titoli,
note, email, token o identificatori delle attività. Su Android un provider
separato, in sola lettura e protetto dal permesso di sistema `DUMP`, sintetizza
gli ultimi eventi del giornale per la shell ADB senza aprire SQLite.

Dalla build 357 due gestori globali (`FlutterError.onError` e
`PlatformDispatcher.onError`, `lib/services/error_reporting.dart`) scrivono
nello stesso giornale gli errori non intercettati come `unhandled_error`:
classe dell'errore, codice `PlatformException` e al massimo sei righe di stack
(posizioni nel codice), mai il messaggio. Lo stesso errore è registrato una
volta sola per apertura, con un tetto di venti eventi. I `catch` del
Calendario registrano `caught_error` con un identificatore fisso del punto,
classe e codice, lasciando invariati i messaggi a schermo. All'avvio su
Android 11+ il canale `runtime_metrics` legge una sola volta
`ApplicationExitInfo` (motivo, istante e stato dell'ultima chiusura, senza
descrizione né traccia): l'evento `last_exit` è scritto una volta per chiusura
e Salute dati mostra la riga «Ultima chiusura dell'app».

Supabase usa JWT client e RLS `auth.uid() = user_id`; nel client entrano soltanto URL e chiave anon/publishable. Il primo collegamento usa l'account personale condiviso sui propri dispositivi. La sessione viene rinnovata automaticamente e persiste tramite `flutter_secure_storage`: keystore su Android e storage cifrato dal browser. Dalla build 240 si usava la 10, che al primo accesso migra i dati Android della 9 ai nuovi cifrari; dalla build 278 si usa la 11, che legge solo dati già migrati. Le release con la 10 sono state distribuite dal 7 ottobre 2026; un client passato dalla 9 direttamente alla 11 (solo la build Play 121, disabilitata) perderebbe sessione e chiave ✨ e richiederebbe di ricollegare l'account, senza toccare SQLite. Non è richiesto un login quotidiano. La disconnessione è esplicita e locale; QR/codice monouso e revoca remota per dispositivo richiedono ancora Edge Functions e schema server dedicato. I tombstone restano almeno 90 giorni; la pulizia fisica è una futura procedura server consapevole dei checkpoint dei dispositivi.

## Inserimento rapido e agenda

`QuickAddParser` è una regola pura, locale e testabile. Estrae dal testo italiano una data civile, poi restituisce il titolo ripulito; la stessa regola alimenta l'anteprima durante la digitazione. URL `http://`, `https://` e `www.` vengono convertiti localmente nel formato Markdown canonico e resi cliccabili in titolo e descrizione, inclusi gli import Todoist. Lo stato legacy della nuova task è proiettato dalla data da `legacyOpenStatus`. Il repository salva titolo, stato e pianificazione nella stessa transazione con l'outbox. La vista Prossime ordina prima per `show_date` e presenta gruppi giornalieri, senza introdurre query di rete. L'esportazione calendario crea un evento giornaliero per singola attività e non altera la fonte di verità SQLite.

La creazione usa lo stesso modal bottom sheet rapido su Android e browser. Sopra 900 px il browser adatta navigazione e larghezza al mouse e alla tastiera e presenta la task selezionata come editor inline nella colonna destra; riusa `TaskEditor`, repository e stream esistenti senza duplicare il dominio. L'editor è identificato dal solo UUID della task: un aggiornamento remoto non ricrea widget, focus o controller. Se i campi corrispondono ancora alla versione precedente, i nuovi valori remoti vengono applicati; una bozza locale divergente resta invece intatta. Non sono registrate scorciatoie globali di creazione o ricerca: resta soltanto `Esc`, che chiude prima l'editor laterale e poi torna indietro, mentre Invio fisico nel titolo viene gestito localmente dall'editor e salva. La timeline futura deriva dai task attivi già osservati e materializza pigramente soltanto i giorni visibili: non apre nuovi stream, timer o query di rete. Il repository restituisce alla UI la data civile realmente materializzata dopo il completamento di una ricorrenza, evitando di duplicare nel livello grafico il calcolo del calendario.

La vista Oggi partiziona in memoria il solo snapshot attivo già osservato in
Arretrate (`show_date < data civile locale`) e Oggi, conservando la lista lazy e
l'ordinamento per priorità dentro ogni gruppo. La partizione è esclusivamente
visiva: non modifica stato, data o sincronizzazione delle attività.

La cancellazione gestuale è confinata da destra verso sinistra e richiede il
72% della larghezza. Il superamento della soglia produce una sola conferma
tattile; movimento e riduzione della riga hanno durate distinte per evitare il
salto percettivo degli elementi vicini. La cancellazione SQLite parte insieme
all'uscita visiva e l'azione Undo ne attende il completamento prima del restore,
preservando l'ordine delle operazioni senza bloccare l'interfaccia.

Il completamento mantiene un controllo circolare con area Material costante:
il tap produce subito spunta e feedback tattile, ma non sposta la riga. Dopo
200 ms la riga riduce verticalmente il proprio spazio per 170 ms e soltanto al
termine aggiorna SQLite; così lo stream non può rimuoverla durante la conferma
né causare un salto degli elementi vicini. Un guard locale ignora tocchi doppi.
La riga usa un feedback Material a bassa opacità, così titolo e descrizione
comunicano l'area interattiva senza nuovi controlli. L'Undo di completamento
dura due secondi; quello delle cancellazioni resta di cinque secondi.

## Privacy e backup

Titoli e note risiedono nel database locale e, dopo login/sync, nel progetto Supabase dell'utente. Non ci sono analytics né logging del contenuto. La diagnostica salva esclusivamente eventi e conteggi consentiti, con versione/build e un ID casuale limitato alla singola apertura; ruota su file Android o IndexedDB browser e viene esportata soltanto su comando. JSON versionato è il formato completo e validato; CSV è interoperabile ma non costituisce un backup completo. Integrità prima di ogni copia, verifica manuale e data dell'ultima copia verificata stanno solo in `BackupIntegrityGate` (`data/local/integrity_check.dart`, build 380). L'interfaccia di backup separa serializzazione e destinazione, così potrà aggiungere cifratura autenticata senza cambiare il dominio.

## Radice di composizione (build 358)

`BootstrapApp` apre i dati locali con `AppRuntime` e, dopo il primo frame, i
servizi remoti. `TodoApp` racchiude l'app in `AppServicesHost`, che costruisce
`AppServices` (`lib/services/app_services.dart`) e lo espone con
`AppServicesScope`, un `InheritedWidget` senza librerie aggiuntive.

- `AppServices` possiede: repository e riferimenti a client e sync (che
  restano di `AppRuntime`), `dayClock`, `quickAdd`, `foregroundJobs`,
  `calendarShortcut`, `agendaService`, `aiActions`, `autoBackup` e, legati
  all'account, `agendaSync` e `cloudBackup`. Ogni servizio nasce al primo uso,
  come prima: l'avvio non fa lavoro in più.
- Quando l'avvio remoto termina o viene ritentato, l'host chiama
  `bindRemote`, che ricrea i soli servizi legati all'account, e incrementa
  `remoteRevision`: lo shell se ne accorge in `didChangeDependencies` e
  ricollega la parte d'interfaccia senza perdere la navigazione.
- `TaskShell` non ha più parametri: tiene navigazione, editor, ricerca,
  evidenziazione delle righe cambiate e ciclo di vita. Restano nello shell,
  perché aprono finestre o messaggi, il flusso degli aggiornamenti
  (`AppUpdateFlow`) e l'anello dei passi (`DailyStepsController`, con la sua
  notifica di obiettivo raggiunto).
- Nei test `TodoApp(repository: …)` continua a bastare: costruisce da solo
  il proprio `AppServices`.
