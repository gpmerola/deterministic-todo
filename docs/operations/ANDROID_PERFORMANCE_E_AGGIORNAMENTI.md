# Android: performance, dimensioni e aggiornamenti

Regole e budget in vigore. La procedura di pubblicazione è in
[RELEASE](RELEASE.md), il canale di collaudo in
[ANDROID_DEV_CHANNEL](ANDROID_DEV_CHANNEL.md); misure storiche, motivazioni
versione per versione e audit passati sono nella
[cronologia git](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/archive/ANDROID_PERFORMANCE_CRONOLOGIA.md).

## Identità visiva

Le sorgenti canoniche dell'icona sono `assets/branding/app_icon.svg` e
`app_icon_maskable.svg`. I PNG in `android/app/src/main/res/mipmap-*` e
`web/icons/` sono derivati: non vanno ridisegnati separatamente, così Android,
favicon e PWA restano coerenti. Il rosso di marca è `#DB4035`; priorità e stati
di errore mantengono i propri colori semantici. Da Android 8 il launcher usa
`mipmap-anydpi-v26/ic_launcher.xml`: sfondo e primo piano separati evitano il
doppio bordo prodotto dalle maschere Samsung e dagli altri launcher adattivi.

La superficie web espone la stessa icona come favicon SVG, fallback PNG 16/32,
bookmark Chrome, Apple touch icon e icone PWA normali/maskable. Quando cambia
la sorgente canonica, tutte le varianti vanno rigenerate nello stesso commit;
la favicon primaria deve ricevere un nuovo nome per superare la cache dei
bookmark già esistenti.

## Obiettivi e budget

Android è ottimizzato prima per uso offline rapido e poi per dimensione. I budget attuali sono:

- APK per ABI inferiore a 25 MB;
- nessuna rete nel percorso di creazione, modifica o consultazione locale;
- nessun polling continuo quando la sincronizzazione non è configurata;
- un solo controllo leggero del manifest a ogni apertura, oltre al comando manuale;
- nessun caricamento della cronologia completata nelle viste attive;
- nessun plugin, database o servizio per orari e notifiche.
- timeline futura lazy fino a dieci anni, con salto data e senza stream aggiuntivi.

Ogni aumento significativo va misurato e documentato. Flutter porta un costo minimo non eliminabile: ogni APK include motore Flutter, snapshot AOT Dart e librerie native necessarie. Cambiare toolkit potrebbe ridurre il minimo, ma eliminerebbe la base di codice multipiattaforma richiesta.

Dalla 2.17.0 il workflow applica automaticamente il budget ai tre APK per CPU:
una release oltre 25 MiB si ferma prima della pubblicazione. Le regole
`baseline-prof.txt` e `startup-prof.txt` includono il percorso Android di avvio;
vanno rigenerate da hardware reale quando cambia l'embedding Flutter, non
estese a tentativi con classi non osservate.

Dalla build 380 lo stesso budget vale per l'APK di Todo Test, sia in
`publish-todo-test-fast.yml` sia in `make todo-test` sul Mac.
`test/startup_budget_test.dart` apre l'app su Oggi con 200 attività e
limita le letture SQLite all'avvio (15, misurate 7) e le scritture (4,
misurate 2); un minuto a riposo non deve produrre alcuna lettura. Dalla build 381
lo stesso test apre Prossime e Progetti (al massimo 10 letture, misurate 1
e 4) e verifica anche lì un minuto senza letture. Alzare un
limite richiede una riga nel CHANGELOG. La RAM resta misurata solo sul
telefono (telemetria locale sotto): nessun numero in CI.

## Avvio e CPU

Il bootstrap apre Drift su un isolate nativo in background e attiva WAL. Dalla 2.8.0 non registra plugin di notifiche o fusi, non richiede i relativi permessi e non installa receiver al riavvio.

Il controllo aggiornamenti parte dopo il primo frame, non blocca la UI e memorizza `last_update_check_us` in `app_settings`. I controlli automatici successivi sono saltati per sei ore. Il controllo manuale nelle Impostazioni ignora intenzionalmente questo limite.

Non aggiungere servizi Android persistenti per gli aggiornamenti. La sincronizzazione reagisce a modifica, riconnessione e ritorno in primo piano. Il controllo di sicurezza ogni dieci minuti esiste soltanto mentre l’app è visibile e viene sospeso in background. Per il singolo account personale privilegia la convergenza rapida con una query incrementale economica; Realtime resta il percorso normale immediato. Progetti e sezioni già confermati dal server sono identificati tramite la coppia Lamport `(logical_version, device_id)` e non vengono reinviati finché non cambiano.

Eccezione documentata, build 213: due job `JobScheduler` per l'Agenda sul
Web (`docs/architecture/AGENDA.md`, «Aggiornamento in background»). Non
sono servizi persistenti:

- uno parte solo quando il provider calendario notifica una modifica.
  Raggruppa le notifiche, esce dopo una query se l'impronta SHA-256 non è
  cambiata e avvia Dart solo per una modifica vera;
- l'altro gira circa una volta l'ora con rete e applica le modifiche in coda
  dal Web.

Esistono solo con la sincronizzazione attiva e si cancellano senza accesso
o senza permesso calendario. `RECEIVE_BOOT_COMPLETED` serve a
`JobScheduler` per conservare il job orario dopo un riavvio: l'app non
registra receiver propri.

Prima del push, l’outbox viene compattata logicamente per `entity_id`: più modifiche pendenti della stessa attività causano un solo `merge_task` della versione finale, mentre tutte le operazioni vengono comunque riconosciute e rimosse soltanto dopo il successo. Il pull carica le attività locali interessate con una sola query SQLite e applica poi il confronto Lamport in memoria, evitando una query per ogni riga remota.

Una nuova riga nell'outbox avvia il sync dopo 120 ms, così più tocchi ravvicinati
restano accorpati. Realtime gestisce il percorso immediato sul dispositivo
ricevente; il controllo completo ogni dieci minuti rimane come recovery. Quando
l'app è in background gli eventi non avviano lavoro e il rientro forza un sync.
Errori, timeout o chiusure di Realtime riaprono il canale dopo due secondi e la
nuova sottoscrizione forza una riconciliazione completa.
Il ricevente raccoglie gli ID per tabella e interroga esclusivamente quei
record; anche import e raffiche di modifiche producono una query per tabella,
non un pull completo per evento.

Gli errori di trasporto temporanei vengono ritentati dopo 2, 10 e 30 secondi,
poi al massimo ogni 2 minuti, esclusivamente in foreground. Pausa e background
annullano il timer. Gli errori strutturali Supabase non generano loop: il loro
codice sicuro resta visibile e nell'outbox, mentre titoli, token e payload non
entrano mai nel messaggio. Le impronte Lamport di tutti i progetti e sezioni
sono lette con una sola query SQLite anziché una query per elemento.

## RAM e query SQLite

`TaskShell` conserva due stream Drift creati una sola volta:

- `watchActive()` esclude tombstone e completate;
- `watchCompleted()` carica esclusivamente la cronologia completata.

Il cambio schermata seleziona lo stream pertinente. Questo evita di tenere in RAM tutta la cronologia durante Oggi, Prossime e Progetti. Gli indici SQLite della migrazione 2 sono:

- `tasks_status_order_idx (deleted_at, status, position, created_at, id)`;
- `tasks_dates_idx (deleted_at, show_date, due_date)`.

Uno stream creato dentro `build` riesegue la query a ogni ricostruzione:
dalla build 380 Cestino, Senza data e l'indicatore delle modifiche in attesa
dell'editor lo creano una volta sola (`_StableStream` o un campo `late
final`).

Il riordino confronta la posizione desiderata con quella persistita e non scrive né aggiunge outbox per righe già nella posizione corretta. Tutte le scritture necessarie restano transazionali e deterministiche.

## Profilo Galaxy S21

Il Galaxy S21 usa un processore ARM a 64 bit e riceve quindi `android-arm64-v8a`, non il fallback universale. Lo schermo adattivo può arrivare a 120 Hz: l’interfaccia evita timer di animazione decorativa e mantiene liste lazy, così Flutter produce frame solo in risposta a input o cambiamenti dati. Non viene forzato un refresh rate specifico, lasciando ad Android/Samsung la gestione energetica adattiva.

L’accesso al calendario avviene esclusivamente premendo “Salva + calendario” e crea un evento giornaliero; non introduce servizi, polling, OAuth o processi Google aggiuntivi. La sincronizzazione remota dell’evento è quella già gestita dall’account calendario del telefono.

Per i collaudi senza cavo, pairing, connessione, riconnessione e limiti di ADB
wireless sono documentati in
[`ADB_WIFI.md`](ADB_WIFI.md). Il pairing persistente non
garantisce una sessione sempre connessa: IP e porta vanno trattati come valori
effimeri e mai salvati nel repository.

## Telemetria prestazionale locale

Le istruzioni del dialogo prestazioni sono indipendenti dal fornitore AI:
l'utente può portare il prompt e i log esportati all'assistente che preferisce.
«Copia prompt» ed «Esporta log» restano azioni esplicite; l'app non apre né
invia automaticamente il materiale a un servizio AI.

Dalla 2.2.0 la diagnostica registra solo sul dispositivo, senza timer o invii esterni:

- `performance_snapshot`: millisecondi di avvio, RAM RSS e, su Android dalla
  2.24.1, PSS totale con ripartizione Java/native/grafica, byte SQLite,
  attività attive/completate e outbox, raccolti ad avvio e cambio
  foreground/background;
- `frame_sample`: media e massimo dei tempi build/raster e frame oltre 16,67 ms, aggregato ogni 600 frame o andando in background per ridurre le scritture;
- `sync_completed`: durata, righe remote, entità effettivamente caricate e progetti/sezioni saltati perché invariati;
- `sync_failed`: tipo/codice tecnico e durata prima dell’errore.
- `update_check`: canale, esito, durata e natura automatica/manuale;
- `interaction_latency`: durata di apertura composer/editor, cambio schermata,
  creazione, modifica e completamento. Non contiene ID, titoli, note o URL.

La 2.16.14 inizializza l'identità auth prima di ascoltare gli eventi Supabase:
la notifica iniziale della stessa sessione non duplica più il primo sync
completo; login e cambio account continuano invece a forzarlo.

La 2.24.1 limita la cache immagini Flutter a 16 MiB e la svuota quando l'app
passa in background. Nello stesso momento rimuove il canale Supabase Realtime;
al resume lo ricrea e avvia il pull completo già previsto, quindi la riduzione
di socket e memoria non introduce finestre di perdita. RSS resta utile per
confrontare il processo nel tempo, ma PSS è la misura primaria per attribuire
al processo pagine condivise in modo proporzionale.

La 2.16.20 sovrappone durante il bootstrap diagnostica, attivazione delle task
pianificate e inizializzazione Supabase. Sul Web il documento precarica
`sqlite3.wasm` e `drift_worker.js` e mostra uno stato HTML immediato prima del
primo frame Flutter. Il report reale del 5–8 agosto 2026 è in
[`../diagnostics/2026-08-08-web-android.md`](../diagnostics/2026-08-08-web-android.md).

Su Android i dati sono segmentati per giorno e dimensione nello storage privato,
con retention locale di 7 giorni. Non contengono titoli, note, email, URL, token,
identificatori di attività o identificatori dispositivo. Ogni riga include
versione/build, schema log e un identificatore casuale valido soltanto per
l'apertura corrente. La raccolta è event-driven e non mantiene servizi o
polling aggiuntivi.

## Misura dell'avvio sul dispositivo

`python3 tools/device_startup.py --serial <seriale>` misura tre avvii a
freddo e tre riprese di Todo Test. La prima riga riporta temperatura della
batteria e stato termico: confrontare due misure solo se coincidono. Con
stato termico 2 o più il telefono limita il processore e gli stessi avvii
risultano circa 1,4 volte più lenti (6 dicembre 2026). A schermo bloccato lo
strumento si ferma, perché dietro la schermata di blocco l'avvio non viene
misurato. Per valutare una modifica installare uno dopo l'altro, nella stessa
sessione, il commit precedente e quello nuovo con la stessa versione.

## Flusso OTA

Il flavor `dev` usa package `.dev` e nome **Todo Test**. Convive con la build
Play rimasta sul telefono e si aggiorna con `adb install -r` usando la firma
diretta stabile. I sandbox non condividono
dati, login, Keystore o permessi. Il contapassi usa un abbonamento Recording
API per package: tenerlo attivo in un solo client. Runbook:
[`ANDROID_DEV_CHANNEL.md`](ANDROID_DEV_CHANNEL.md).

1. Il client scarica il piccolo `manifest.json` pubblico.
2. Confronta semanticamente la versione installata e quella remota.
3. Su Android individua l’ABI e sceglie l’asset specifico; `android` è soltanto fallback per versioni precedenti.
4. `ota_update` scarica l’APK nella directory interna dell’app senza aprire GitHub.
   Il file si chiama `deterministic-todo-VERSIONE-BUILD.apk` e il plugin
   sostituisce solo un file con lo stesso nome: dalla build 309
   `DownloadedApkCleanup` cancella all'avvio e dopo `MY_PACKAGE_REPLACED` gli
   APK di build già installate o precedenti (numerazione logica, senza
   l'offset 2000 di Todo Test) e conserva quelli più recenti, che potrebbero
   attendere l'installer. Dalla 310 cancella anche i file con il nome usato
   fino a settembre 2026 (`deterministic-todo-VERSIONE.apk`, senza build).
   Nient'altro nella memoria dell'app viene toccato.
5. Il client mostra la percentuale e passa lo SHA-256 dichiarato nel manifest.
6. Se l’hash non coincide, l’installazione viene interrotta.
7. Android mostra la conferma di sistema. Un’app normale sideloaded non può installarsi silenziosamente; servirebbero Play Store, MDM o privilegi da app di sistema.
8. Nel canale diretto l’APK usa un `versionCode` maggiore e la stessa chiave
   della linea diretta; SQLite rimane nella directory dati dell’app. Un'installazione
   proveniente da Play non può ricevere l'APK diretto in-place.

## Firma e segreti

La chiave stabile della linea diretta/upload è generata una sola volta. La
copia locale è in `private_release_keys/`, ignorata da Git; GitHub Actions
riceve materiale e password attraverso `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD` e `ANDROID_KEY_PASSWORD`. L’alias è
`deterministic-todo`. Google Play App Signing conserva separatamente la chiave
di distribuzione Play.

La perdita della chiave impedisce di aggiornare installazioni esistenti. Eseguire un backup cifrato esterno della directory privata. Non spostare mai password o keystore nel repository, negli artefatti CI o nei log.

## Ottimizzazioni future ammesse

- Profilare un dispositivo reale con Flutter DevTools in modalità profile prima di intervenire sulla UI.
- Paginare Completate se la cronologia supera diverse migliaia di record.
- Spostare la ricerca a query SQL/FTS5 se dataset reali dimostrano latenza misurabile.
- `--split-debug-info` è attivo: i simboli Dart sono separati dall’APK e conservati per 30 giorni come artefatto privato della build. L’offuscamento resta escluso finché non è necessario.
- Rimuovere una dipendenza solo dopo aver verificato Android e la build web release.

Non sacrificare firma, hash, persistenza, funzioni corrette o determinismo per guadagni teorici non misurati.
