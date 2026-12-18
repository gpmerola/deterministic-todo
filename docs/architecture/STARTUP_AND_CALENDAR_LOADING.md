# Avvio locale e caricamento Calendario — build 260

## Confini

- `services/app_runtime.dart` apre il repository locale e, dalla build 367,
  nello stesso momento il client Supabase (sessione dal secure storage); la
  sincronizzazione parte appena entrambi sono pronti, senza aspettare il primo
  frame (`startRemote`, una volta sola; la chiamata post-frame di
  `bootstrap_app.dart` vi si unisce). Diagnostica e sincronizzazione non
  bloccano la disponibilità delle attività; un fallimento remoto si riprova
  solo con **Riprova**.
- `ui/shell/bootstrap_app.dart` conserva la stessa shell quando arrivano client
  e servizio remoto. Un fallimento remoto mostra una spiegazione e **Riprova**;
  un fallimento SQLite resta bloccante, senza ripiegare su un archivio vuoto.
- `ui/shell/sync_lifecycle.dart` sospende/riprende il servizio anche quando
  l'avvio avviene in background. La shell collega i servizi remoti arrivati
  dopo l'apertura senza ricreare navigazione o editor.
- `data/sync/sync_connection.dart` possiede auth, connettività e Realtime;
  `sync_service.dart` orchestra outbox, ricevute, merge e cancellazione delle
  richieste; un ciclo è `_uploadOutbox` (upload e ricevute) seguito, se
  completo, da `_fullPull` (panoramica, progetti, bucket, allineamento,
  eliminazioni), con fasi e progressi invariati. Stato immutabile in `sync_status.dart`, politiche in
  `sync_policy.dart`, lettura delle versioni in `realtime_versions.dart`.
  Nessuna modifica al protocollo, allo schema o alle regole di convergenza.

## Calendario

`AgendaLoadController` coordina le letture indipendenti e accorpa richieste
sovrapposte. Una modifica esplicita durante un caricamento richiede un ulteriore
passaggio; tutti i chiamanti attendono il risultato finale. La vista conserva
il risultato precedente in caso di errore, ma nasconde gli eventi quando il
permesso è revocato. Un semplice passaggio `inactive → resumed` non richiede
un nuovo caricamento; il ritorno da vero background sì.

Android `AgendaRevision` registra, al primo utilizzo autorizzato, un
`ContentObserver` sul provider Calendario. Il contatore cambia senza leggere
contenuti e senza polling, timer, wake lock o accesso di rete. Vive quanto il
processo e il token include un'identità casuale di processo. Se l'osservatore
non è disponibile, o manca il permesso, il token è nullo e le letture restano
sempre fresche.

`AgendaService.events` riusa un intervallo solo quando il token coincide e la
lettura ha meno di due minuti. Il limite temporale protegge anche da notifiche
omesse dal provider. Le richieste contemporanee per lo stesso intervallo e
revisione condividono il lavoro. Il token viene controllato anche dopo la
lettura: un cambiamento nel frattempo non valida la cache. Scritture esplicite
ed **Aggiorna** invalidano anche i risultati ancora in volo.

La cache contiene al massimo 64 intervalli, solo in memoria, e rimuove il più
vecchio quando serve spazio. Impostazioni, colori, filtri e task vengono
riletti normalmente: la revisione dei widget può ancora cambiare, ma una
riapertura senza modifiche evita di rieseguire le query native sugli eventi.
Il Web mantiene il proprio servizio di lettura della copia del telefono;
non usa l'osservatore Android.

## Ricerca e navigazione

La ricerca eventi attende 250 ms dall'ultimo carattere. Ha al massimo una
richiesta attiva e conserva soltanto l'ultima richiesta pendente. Non può
annullare una query nativa già iniziata; ne scarta l'esito se superato. Cache
limitata a otto ricerche per venti secondi, distrutta chiudendo la ricerca e
invalidata al rientro nell'app o dopo l'apertura di un evento. Errori mostrati
con **Riprova**. La ricerca task continua a usare SQLite senza questa attesa.

Durante il cambio di query della vista, `StreamBuilder` conserva internamente
l'ultimo risultato: la shell ora lo rende solo quando lo stream nuovo è
attivo. Questo evita di passare attività Inbox senza data alla vista Prossime,
che richiede date, e di mostrare temporaneamente righe della vista sbagliata.

## Verifica e limiti

Test specifici: `app_runtime_test.dart`, `event_search_controller_test.dart`,
`agenda_loading_test.dart`, oltre alle suite di calendario e sincronizzazione.
Il test nativo `integration_test/agenda_provider_smoke.dart` verifica che una
scrittura sintetica cambi il token dell'osservatore, su emulatore isolato.

I conteggi di richieste nei test sono deterministici; tempi di avvio, RAM,
fluidità e batteria richiedono misure sul dispositivo. La misura diagnostica
`startup` indica ora il repository locale pronto; non comprende più l'avvio
remoto. Un tempo Android `am start -W` misura l'Activity e non certifica da
solo il primo frame interattivo Flutter. Esiti e numeri sono in
[diagnostica build 260](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-10-12-performance-260.md).

## Pagine e operazioni foreground — build 261

Le viste a più settimane (due, tre e quattro; settimana e tre giorni fino alla
build 394) usano
`AgendaPageCache`: massimo sette pagine per vista, inclusi errori e richieste
pendenti. Le letture recenti restano in memoria; la pagina visibile è protetta
dall'espulsione. Una pagina espulsa viene riletta quando serve. Un risultato
arrivato dopo espulsione, invalidazione o dispose viene ignorato e non può
ricreare stato vecchio. La revisione conserva l'anteprima fino al nuovo esito;
cambio giorno o numero di giorni/settimane cancella le pagine incompatibili.
Le anteprime provenienti dalla cache del servizio vengono comunque validate
con una lettura della revisione corrente. Nessun precaricamento aggiunto.

`ForegroundJobs` avvia indipendentemente passi, aggiornamenti, backup,
manutenzione iniziale e diagnostica. Al resume usa gli stessi identificatori
per evitare sovrapposizioni. La manutenzione conserva la frequenza precedente
(all'avvio, una volta al giorno); i backup conservano la propria politica
settimanale. Promemoria e visite urgenti mantengono l'ordine richiesto dai
permessi, separati dalle altre operazioni.

Un errore produce soltanto fase e classe dell'errore nella diagnostica locale.
Scadenza osservazione: 30 secondi, due minuti per il backup. Il timeout non
annulla IO né consente una seconda scrittura: il lavoro mantiene la propria
esclusione finché termina davvero. Per aggiornamenti e richieste permessi non
si applica un timeout all'attesa dell'utente; il controllo HTTP mantiene il
proprio timeout. Nessun timer periodico nuovo e nessun retry automatico nuovo.

Test: `agenda_page_cache_test.dart`, `foreground_jobs_test.dart` e suite UI
Calendario. La preparazione dell'ottimizzazione backup è separata:
[benchmark sintetico](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-10-13-backup-preparation.md).

## Recupero delle pagine — build 262

Tutte le viste paginabili (più settimane) mostrano
«Calendario non aggiornato» con **Riprova** se la lettura fallisce. I dati già
caricati restano visibili, ma non vengono presentati come appena aggiornati.
Il retry riguarda solo quella pagina, conserva l'anteprima, accorpa tocchi
ripetuti e rispetta invalidazione/espulsione/dispose. Nessun retry periodico.
La cornice comune è `agenda_page_frame.dart`; test di tutte le viste in
`agenda_page_retry_test.dart` e della conservazione in `agenda_page_cache_test.dart`.


## Dettaglio giornaliero e ricerca (build 263)

Il dettaglio giornaliero usa lo stesso `AgendaPageFrame` delle griglie per
caricamento, errore minimizzato e Riprova. Una sola lettura per timeline può
restare attiva; il retry conserva la pagina e la posizione precedenti. Una
risposta vuota riuscita diventa un giorno vuoto, senza spinner permanente.
Dopo lo smontaggio i risultati non aggiornano lo stato.

La ricerca attività distingue attesa, risultato vuoto ed errore SQL. Durante
il cambio dello stream non renderizza lo snapshot conservato della query
precedente. Testo e filtri determinano una sola query; i filtri e il retry
invalidano esplicitamente la UI, anche se SearchDelegate è già in modalità
suggerimenti. La ricerca eventi conserva il proprio controller e la cache.
Nessun messaggio di eccezione contenente dati viene esposto nell'interfaccia.

Verifiche: `test/agenda_day_retry_test.dart`, `test/search_state_test.dart`.
Misure Android riproducibili: `tools/device_performance.py` (package di
validazione separato, nessun accesso al database operativo); con
`--scenario calendar` misura solo lo scorrimento delle pagine (la Settimana
fino alla build 394, dalla 395 le 4 settimane), fra due
pagine e, dalla build 365, su settimane nuove con pause
([esiti](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-10-13-calendar-week-build.md),
[build 365](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-12-10-week-page-365.md)).

## Implementazione della build 393

La scheda di dettaglio si apre con `AgendaEventSheet.show`. Il menu
rapido usa gli stessi nomi di `AgendaEventAction` per le azioni comuni.
Le azioni esterne di partecipazione e mappe restano separate.
