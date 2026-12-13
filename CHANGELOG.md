# Changelog

Cronologia delle modifiche distribuite, dalla più recente.

## 2.167.0 (build 385) · Impostazioni più leggere e sportello «Da approvare»

**Impostazioni.** La pagina principale tiene solo le voci di ogni giorno:
Account, Attività (Completate, Senza data, Cestino, Routine serale,
Obiettivo passi), Calendario, Lavoro. Storico, Link salvati, tutti i
backup, Aggiungi alla schermata Home, Diagnostica e chiavi AI sono nella
nuova pagina **Avanzate**; nulla è stato tolto. Spariscono i gruppi che si
aprivano e chiudevano.

**Da approvare.** Gli assistenti esterni collegati all'API (Claude,
ChatGPT, script) non scrivono più le attività: ogni creazione, modifica,
completamento, riapertura, cestino o ripristino diventa una proposta. In
Oggi compare «N proposte da approvare» e in Impostazioni → Attività la voce
Da approvare: ogni scheda mostra chi propone, che cosa, prima e dopo, e il
perché; **Approva** la applica sul telefono come una tua modifica (outbox e
sync normali), **Rifiuta** la scarta. Le attività nate da una proposta
portano ovunque il contrassegno «da Claude» (nome dell'assistente), nella
lista e nell'editor; le modifiche approvate a un'attività tua non la
contrassegnano. Calendario e Semble diventano in sola lettura per gli
assistenti. Lato server: migrazione `202612130001_agent_proposals.sql` e
API agenti 2.0 (risposte 202, `GET /v1/proposals`), **da applicare e
ripubblicare a mano**: finché la migrazione manca la voce non compare.

## 2.166.0 (build 384) · Link Meet trovati in più posti

Il luogo degli eventi e il link Google Meet erano già importati e mostrati
(luogo con apertura in Google Maps, pulsante «Partecipa · Meet», anche nella
copia Web). Ora il link Meet si trova anche quando è scritto senza
`https://` e quando Google lo tiene nelle proprietà estese dell'evento
invece che nella descrizione. Un luogo che è solo un link Meet non viene più
proposto come indirizzo su Maps.

## 2.165.0 (build 383) · Trascina per sincronizzare ovunque

Trascinare verso il basso ora risponde in Oggi anche quando le attività
stanno tutte nello schermo (la lista non accettava il trascinamento) e in
ogni vista del Calendario: 2 e 4 settimane, settimana, 3 giorni e giorno,
con la griglia oraria in cima. Lo scorrimento laterale e quello delle ore
restano come prima. Da qualsiasi schermata il gesto avvia una sola
sincronizzazione generale: attività con lettura fresca, richiesta a Google
Calendar, copia del Calendario per il Web e Semble, ciascuna con i propri
limiti. A fine gesto un breve messaggio dice com'è andata:
«Sincronizzato», «Sync in corso in background», «Sync non riuscita: motivo»
oppure «Nessun account collegato».

## 2.164.0 (build 382) · Codice più ordinato prima della stabile

Nessun cambiamento visibile. `sync_service.dart` (da 1407 a circa 970
righe) è diviso con `sync_upload.dart` (invio dell'outbox e ricevute) e
`sync_pull.dart` (lettura completa, progetti, eliminazioni definitive,
ricorrenze); `task_repository.dart` (da 1269 a circa 790) con
`task_repository_links.dart`, `task_repository_projects.dart` e
`task_repository_occurrences.dart`, tutti `part` della stessa libreria.
`make todo-test` trova le chiavi di firma anche da una copia di lavoro
separata (`git worktree`), cercandole nella cartella principale del clone,
o in `TODO_TEST_KEY_DIR`. TODO_NEXT ripulito dalle prove superate.

## 2.163.0 (build 381) · Rifiniture dopo la 380

Nei risultati della ricerca compaiono pallino e nome del progetto. In Link
per servizio, la pressione lunga su una riga raggruppata elenca dove si
trova l'indirizzo. Editor e scheda degli eventi, ricerca degli eventi,
Semble, stima del lavoro privato, Storico e Diagnostica usano le stesse
date del resto dell'app, con l'anno solo se diverso da quello corrente.
In cima alle Impostazioni «Controlla aggiornamenti» è una riga sottile
finché non c'è nulla da segnalare. In Diagnostica la scheda Problemi sync
compare solo quando ci sono problemi.

Codice. Le Impostazioni sono divise in `settings_view.dart`,
`settings_backup.dart`, `settings_diagnostics.dart` e
`settings_widgets.dart`. Le preferenze solo locali passano da
`LocalSettings` (`lib/data/local_settings.dart`); quelle condivise restano
in `SyncedSettings`. Rimosse due funzioni Semble usate solo dai test
(`sembleOutcomeFor`, `sembleBlockReady`). Il test di leggerezza misura
anche l'apertura di Prossime e Progetti (al massimo 10 letture, misurate
1 e 4) e l'assenza di letture a riposo. I colori dell'anello passi sono in
`AppColors`.

## 2.162.0 (build 380) · Interfaccia più semplice e codice più ordinato

Oggi, Prossime e attività. Le date omettono l'anno corrente e usano Oggi,
Domani, Ieri o il giorno della settimana. Le arretrate dicono «Ieri»,
«3 giorni fa» e dopo una settimana «dal 21 nov». Toccare un giorno in
Prossime crea un'attività su quel giorno. Nell'editor Salva compare solo
con modifiche, la data ha la × nel chip, la ripetizione mostra il proprio
nome accanto all'icona, il campo note dice «Descrizione» e Routine serale
compare solo per le attività che si ripetono. Sul Web Ctrl+Invio salva.
Incollare un indirizzo su un testo selezionato lo trasforma in link.

Progetti. Niente ⋮ fisso: tenere premuto (o passare il mouse sul Web) per
Rinomina, Riordina ed Elimina; il riordino è una modalità con le maniglie
e «Fine». Sezioni più compatte, progetti senza attività aperte attenuati,
lo stesso pallino colorato nel selettore di progetto dell'editor.

Calendario. Cerca e Calendari e filtri sono icone dirette; il filtro si
colora quando è attivo. Il mese si legge «Dicembre». Le celle mostrano
solo l'ora di inizio, gli eventi finiti di oggi sono attenuati, tenere
premuto un giorno crea un evento. La scheda evento nasconde luogo e fuso
quando ripetono il collegamento o il fuso del dispositivo. Calendari e
filtri perde le spiegazioni e, con un solo account, il raggruppamento.

Ricerca e link. Oggi e Senza data si escludono. La ricerca tollera spazi,
apostrofi e punteggiatura diversi ed evidenzia le parole trovate. In Link
per servizio spariscono barre e icona info (l'indirizzo con pressione
lunga); lo stesso indirizzo è una riga sola con il numero di occorrenze e
si sostituisce ovunque in un colpo, Invio conferma, la sostituzione si
annulla dalla barra e, finito un servizio, si torna all'elenco. Ricerca e
Link per servizio riconoscono i servizi dalla stessa lista.

Impostazioni. Backup automatici è una sola pagina (telefono e cloud).
Importa backup sta accanto a Esporta, che chiede il formato in un piccolo
menu; Diagnostica tiene solo gli strumenti tecnici. Obiettivo passi è nel
gruppo Attività. Aprire Backup chiude Avanzate e viceversa. Offline non è
più segnalato in rosso.

Codice. main.dart (413 righe) delega ciclo di vita e azioni della shell a
`shell_lifecycle.dart` e `shell_actions.dart`; l'editor è diviso in
dettagli, pianificazione e salvataggio. Date (`display_dates.dart`), colori,
raggi e larghezze (`app_style.dart`) e fiducia nei backup
(`BackupIntegrityGate`) hanno un solo punto. Le preferenze dismesse
`last_quick_project` e `project_view:*` non entrano più nei backup e la
manutenzione quotidiana le cancella. Cestino, Senza data e l'editor non
rieseguono le query a ogni ricostruzione. `make check` aggiunge
`check_layers.py` (livelli e integrazioni separati) e `check_unused.py`
(codice inutilizzato); un test limita le query all'avvio e vieta il
polling a riposo; il canale Todo Test applica il budget di dimensione APK.
Le note di uso delle build 377 e 379 sono confluite qui.

## 2.161.0 (build 379) · Semplificazioni, calendario UK e link guidati

Un secondo tocco sulla scheda riporta in cima. Tenere premuto un link
nelle note per modificarlo, copiarlo o rimuoverlo. Il grigio indica
Nessuna priorità. Il giorno del Calendario omette Europe/London. Riprendi
sostituzione conserva sul dispositivo ricerca, servizio e link corrente.
Backup → Esporta raccoglie Markdown, CSV e JSON; accanto a Backup la data
dell'ultima copia verificata. Nessuna dipendenza aggiunta o rimossa.

## 2.160.1 (build 378) · Pagine di Problemi sync

In Problemi sync, Precedenti e Successivi appaiono solo quando servono.

## 2.160.0 (build 377) · Routine serale, giorni passati e archivio Markdown

In Oggi le attività con Routine serale restano raccolte fino all'orario
scelto (Impostazioni → Attività → Routine serale, incluso nel backup). Le
griglie del Calendario attenuano i giorni passati. Sostituzione guidata
dei link per servizio. Backup → Esporta Markdown crea uno ZIP non cifrato
con Indice.md e una cartella per progetto. In Senza data una rimozione
singola si annulla subito.

## 2.159.1 (build 376) · Verifica della settimana

Stesse funzioni della 375. Il test dello scorrimento settimanale verifica
il giorno nella griglia dopo la rimozione della riga del periodo.
Nuova build per mantenere progressivo il canale Todo Test.

## 2.159.0 (build 375) · Calendario compatto e Prossime

Una sola barra con mese toccabile, ingranaggio e indicatore di caricamento.
Un secondo tocco su Calendario riporta a oggi. I calendari si possono
richiudere per account. «Azzera filtri» compare solo con filtri attivi.
«Crea attività collegata» riunisce Preparare e Follow-up.

I Promemoria Android sono in Impostazioni → Calendario. Obiettivo passi
perde il titolo Movimento. Cestino e Senza data mostrano i conteggi positivi.
Nell’editor compare «Nessun progetto». La priorità predefinita resta grigia.
Prossime carica automaticamente altri 30 giorni fino a 180 dalla data scelta.

## 2.158.0 (build 374) · Progetti e strumenti

Il progetto aperto ha una sola barra e un + flottante. La creazione
rapida mostra il progetto selezionato. L’editor segnala con una nuvola
le modifiche in attesa e mantiene i messaggi per i conflitti e i rifiuti.
Routine serale resta visibile. Nei link una sola freccia torna prima ai
servizi. Svuota appare solo con elementi nel Cestino.

Diagnostica riunisce Salute dati, problemi di sincronizzazione ed export.
Backup automatici distingue Telefono e Cloud. La configurazione esistente
dell’AI si chiama Chiavi API AI.

## 2.157.0 (build 373) · Aggiornamenti

In cima alle Impostazioni, Android e Web mostrano la versione installata
e un pulsante per controllare gli aggiornamenti. Il pulsante indica la
verifica in corso e distingue un controllo fallito da una versione corrente.
Il controllo manuale riusa una verifica automatica già avviata.

## 2.156.0 (build 372) · Progetti, Prossime e editor

Progetti ha un solo titolo e il + nella barra. Se non ci sono sezioni
mostra direttamente le attività. Ogni sezione ha il proprio + e si
riordina per trascinamento come i progetti. Prossime raggruppa gli
intervalli vuoti. Nell’editor il progetto assegnato è visibile, il Cestino
passa nel menu e i link si aprono dalla descrizione senza etichette duplicate.

Su Android il backup del Calendario passa in Impostazioni → Backup e la
scorciatoia Home in Avanzate. Rimossa la preferenza del calendario AI
anche dalle nuove copie. API e credenziali restano disponibili.
Il componente di testo con link si chiama ora `LinkedText`.

## 2.155.0 (build 371) · Impostazioni e ricerca

Le Impostazioni raggruppano Account, Attività, Lavoro, Movimento, Backup
e Avanzate. Le ultime due sezioni si espandono al tocco. Versione e
aggiornamenti sono in fondo. Su Android la configurazione API dell’assistente
resta in Avanzate. Storico e Senza data si aprono direttamente da Attività.

La lente cerca attività, progetti e link. `+` e `>` sono testo normale,
`#` limita la ricerca ai progetti. La freccia nell’editor conserva la bozza.
Il menu dei progetti attivi ha una sola azione di eliminazione, con conferma
per spostare le attività di un progetto ancora aperto in Inbox.

## 2.154.0 (build 370) · Link per servizio

Da Cerca, tocca la catena per contare i link web in titoli, note, nomi di
progetti e sezioni, anche archiviati. Le attività completate si possono
escludere. Il cestino è escluso. Ogni occorrenza conta separatamente.
Tocca un servizio o cerca per nome, indirizzo, etichetta, attività o progetto.
Tocca una riga per sostituire solo quel link. Il filtro resta attivo e i
conteggi si aggiornano. Se il campo è cambiato occorre riaprire il link.

L'inventario legge SQLite solo a schermata aperta e riconosce indirizzi
HTTP, HTTPS e www. I servizi sconosciuti compaiono per dominio. Nessuna
richiesta ai siti o risoluzione dei reindirizzamenti.

## 2.153.0 (build 369) · Ricette e document fee fuori dal Calendario

- Le voci Semble «Repeat prescription» e «Document fee» (anche al plurale
  e con maiuscole diverse) non compaiono più nel Calendario, sul telefono
  e sul Web. Restano nella Stima lavoro privato. Interruttore in
  Impostazioni → Semble, acceso di partenza e condiviso tra i dispositivi.

## 2.152.0 (build 368) · Calendario Web più leggero

- Il Calendario Web rilegge gli eventi della copia solo quando sono
  davvero cambiati, riconoscendolo dall'impronta che il telefono invia
  dalla build 367. Un aggiornamento della copia senza eventi cambiati, un
  cambio di calendari visibili, filtri o richieste non scarica più tutti
  gli eventi di nuovo. Nessuna migrazione.

## 2.151.0 (build 367) · Calendari condivisi e sincronizzazione più leggera

- I calendari visibili sono condivisi tra telefono e Web, riconosciuti per
  account e nome: nascondere o mostrare un calendario su uno vale anche
  sull'altro. Le scelte già fatte sul telefono passano al Web da sole. I
  colori restano per dispositivo.
- La copia del Calendario per il Web viaggia per differenze: quando cambia
  un evento il telefono manda solo quello invece di tutta la copia (fino a
  5000 eventi). Se qualcosa non torna, manda la copia intera come prima.
- All'avvio la sincronizzazione parte appena il client è pronto, aperto
  insieme al database locale, senza aspettare il primo disegno della
  schermata.
- Migrazioni Supabase: `202612100001_sync_overview_preferences.sql` e
  `202612100002_agenda_snapshot_delta.sql`.

## 2.150.0 (build 366) · Calendario sincronizzato nei due sensi

- Mostrare di nuovo sul Web un evento nascosto, o togliere una parola
  filtrata, ha effetto subito: il telefono manda al Web anche quegli eventi
  e il Web li nasconde da sé con le preferenze condivise.
- «Mostra nel Calendario» di un'attività si attiva anche dal Web ed è
  condiviso da telefono e Web, togliendolo compreso. I flag già presenti sul
  telefono passano al nuovo formato da soli.
- Se dal Web cambiano i filtri inviti senza risposta o festività, o un
  flag «Mostra nel Calendario», il telefono aperto rimanda subito la copia
  del Calendario.
- All'apertura dell'app le preferenze condivise non vengono più rilette se
  non sono cambiate: una richiesta di rete in meno a ogni ritorno in primo
  piano. Richiede la migrazione Supabase
  `202612100001_sync_overview_preferences.sql`; finché non è applicata
  tutto funziona come prima.
- Nessuna modifica al database locale.

## 2.149.0 (build 365) · Settimana più fluida

- Il cambio pagina della Settimana e di 3 giorni costa circa due terzi in
  meno sul Galaxy: orario e titolo di ogni evento sono disegnati da un solo
  elemento che riusa il testo già impaginato. L'aspetto è identico pixel per
  pixel, a capo dei titoli compresi.
- A pagina ferma Todo prepara in anticipo il testo della settimana
  precedente e della successiva, un giorno alla volta e solo con i dati già
  in memoria: nessuna lettura in più dal calendario del telefono.
- Nessuna modifica a database, sincronizzazione o permessi.

## 2.148.0 (build 364) · Promemoria con meno risvegli

- Il controllo dei promemoria dopo una modifica del calendario di sistema
  aspetta 30 secondi senza altre modifiche, e al massimo 2 minuti, invece di
  1–5 secondi: una sincronizzazione Google con molte modifiche sveglia Todo
  una volta sola. Le modifiche fatte in Todo aggiornano i promemoria subito.
- Un promemoria scaduto mentre il controllo aspettava (evento creato fuori
  da Todo poco più di 30 minuti prima dell'inizio) non va perso: arriva al
  termine dell'attesa, al più circa 2 minuti dopo. Resta escluso l'avviso
  per un evento entrato già entro i 30 minuti.
- Nessuna modifica a database, sincronizzazione o permessi.

## 2.147.0 (build 363) · Sincronizzazione più leggera

- Corretta la sincronizzazione urgente con Google della build 362: Android
  scartava in silenzio le richieste per un singolo account, a cui Todo non
  ha accesso. Ora la richiesta riguarda l'autorità del calendario senza
  account (tutti gli account del calendario), al massimo una ogni 2 minuti,
  e parte anche dopo che il telefono applica modifiche fatte dal Web.
  L'esito dell'ultima richiesta è nel provider ADB `todo_sync_debug`
  (`agenda_cloud_sync_*`).
- La copia del Calendario per il Web non viene più inviata se è identica a
  quella già sul server: nessuna rete, salvo un nuovo invio ogni 6 ore.
- Il Calendario sul Web si aggiorna da solo, mentre è aperto, quando arriva
  una copia nuova dal telefono o una richiesta viene applicata. Richiede la
  migrazione Supabase `202612090001_agenda_realtime.sql`; finché manca,
  tutto funziona come prima e Manutenzione la segnala come mancante.
- Quando progetti o sezioni differiscono dal server si scaricano prima solo
  i contrassegni di versione e poi per intero soltanto le righe cambiate;
  dal registro delle eliminazioni si leggono solo le colonne usate.
- Nessuna modifica a database locale o backup; nessun job più frequente.

## 2.146.0 (build 362) · Calendario Google più rapido

- All'apertura, al ritorno nell'app, con il trascinamento per aggiornare e
  dopo ogni modifica nel Calendario, Todo chiede ad Android di sincronizzare
  subito gli account del calendario con Google, come il tasto Aggiorna di
  Google Calendar. Nessun permesso nuovo; al massimo una richiesta ogni
  10 secondi.
- La copia del Calendario per il Web parte 5 secondi dopo l'ultima modifica
  sul telefono, al massimo dopo 2 minuti (prima 1 minuto, al massimo 15).
- Nessuna modifica a database locale, server o backup.

## 2.145.0 (build 361) · Meno funzioni, una pagina di manutenzione

- Rimossa la cattura con AI «✨ Scrivi o detta» (mai usata): pagina, voce nel
  menu «Altro» del Calendario e menu «Eventi creati da ✨ in». Restano
  **Impostazioni → Assistente AI** con la chiave nel Keystore, il client del
  fornitore e l'API per agenti esterni, per usi futuri. Codice nel tag
  `archive/ai-capture-b360`.
- **Impostazioni → Manutenzione** riunisce in una pagina con tre schede
  «Senza data», «Storico» e «Sincronizzazione»; spariscono le voci separate
  «Attività senza data» e «Storico attività». Il pulsante cloud apre la
  scheda Sincronizzazione. Il Cestino resta separato, lo storico di una
  singola attività resta nell'editor.
- Rimosso il canale Google Play: niente più flavor `play`, pacchetto AAB e
  caricamento nel track interno; la release stabile pubblica Web e APK
  diretti. Nulla è stato toccato in Play Console, nei secret o sul telefono.
  Stato e procedura di ripristino in `docs/archive/GOOGLE_PLAY.md`, codice
  nel tag `archive/google-play-b360`.
- Nessuna modifica a database locale, server o backup.

## 2.144.0 (build 360) · Via l'importazione da Todoist

- Rimosse da Impostazioni → Dati e manutenzione le voci «Importa da Todoist»
  e «Verifica con export Todoist»: la migrazione è conclusa. Attività,
  progetti, sezioni e link già importati restano invariati; nessuna modifica
  al database locale o al server, e i backup JSON restano ripristinabili.
- Interno: circa 1.100 righe di codice e 500 di test in meno. Il codice resta
  nel tag `archive/todoist-import-b359`.

## 2.143.0 (build 359) · Verifica dell'integrità su richiesta

- Salute dati ha il pulsante «Verifica ora» nella riga «Integrità del
  database»: esegue
  subito lo stesso controllo che precede le copie automatiche e mostra
  l'esito. Legge soltanto: non crea e non ruota copie. Sul Web non compare.
- Corretto: in Salute dati l'aggiornamento con trascinamento generava un
  errore interno nelle sole build di sviluppo.
- Interno: la CI controlla tutti i workflow con actionlint, prova l'app con
  Semble e Telecomando TV spenti, e la release coordinata ha una prova a
  vuoto (`PROVA`) che compila e verifica tutto senza pubblicare.
- Corretto nella release: il controllo che la copia universale non contenga
  librerie x86 non poteva fallire; ora interrompe la build. Trovato da
  actionlint.

## 2.142.0 (build 358) · Struttura interna più solida

Nessun cambiamento visibile nel comportamento: stessi dati, stesse schermate.

- Interno: lo schema del database locale di ogni versione, dalla 1 alla 11,
  è archiviato in `drift_schemas/` e i test migrano da ciascuna versione
  alla corrente controllando righe, tabelle, indici e trigger. Cambiare lo
  schema senza nuova versione o senza archiviarla fa fallire i controlli.
- Interno: le decisioni del sync (quando controllare, ritentare, fermarsi in
  background e ripartire) sono ora una macchina a stati separata dalla rete
  e provata da sola; nessun cambiamento nel modo in cui i dati vengono
  inviati o ricevuti.
- Interno: i servizi dell'app sono costruiti in un solo punto
  (`AppServices`) e forniti alle schermate; la schermata principale tiene
  soltanto lo stato dell'interfaccia.
- Interno: tutto il codice Semble è in una cartella sola con un'unica porta
  verso il Calendario, controllata automaticamente. Nessun cambiamento in
  schermate, preferenze, cache o chiave salvata.
- Salute dati mostra «Funzioni del server»: dice se il server ha tutte le
  migrazioni che questa versione si aspetta, quali mancano o se il registro
  non è ancora installato. Una sola lettura all'apertura, solo con account.
  Usa la migrazione `202612060002_schema_migrations.sql`, applicata a mano
  il 6 dicembre 2026 ([procedura](docs/operations/SUPABASE_MIGRATIONS.md)): crea il
  registro delle migrazioni applicate, con righe retroattive solo per ciò che
  trova davvero nel database. Da ora ogni migrazione si registra da sola e
  `make check` lo impone.

## 2.141.0 (build 357) · Diagnostica degli errori e copie più sicure

- Gli errori non previsti dell'app finiscono nella diagnostica locale con il
  solo tipo dell'errore e poche righe di stack, mai con testo scritto da te.
- Salute dati mostra «Ultima chiusura dell'app»: se Android ha chiuso Todo
  per un errore, un blocco o poca memoria, lo vedi con data e ora
  (Android 11 o successivo).
- Quando un'operazione del Calendario non riesce, la diagnostica registra il
  tipo di errore e il codice tecnico; i messaggi a schermo non cambiano.
- Prima di ogni copia automatica, sul telefono o nel cloud, Todo controlla
  che il database sia integro. Se non lo è non crea copie nuove e non tocca
  quelle esistenti, e Salute dati mostra «Database locale da controllare».
- Backup nel cloud a scaglioni: 7 copie giornaliere, 4 settimanali e 6
  mensili al posto delle ultime 14, cioè circa sei mesi di storia nello
  stesso spazio. Serve la migrazione `202612060001_todo_cloud_backup_tiers.sql`
  ([istruzioni](docs/operations/SUPABASE_MIGRATIONS.md)), applicata il 6
  dicembre 2026; senza di essa tutto continua come prima.
- Interno: la versione di Flutter sta in un solo file (`.flutter-version`)
  letto da tutti i workflow e controllato da `make check`; le azioni GitHub
  sono fissate al commit e Dependabot propone ogni settimana aggiornamenti
  raggruppati di azioni e pacchetti, senza unirli da solo.
- Interno: l'app legge l'ora da un solo orologio sostituibile nei test
  (`AppClock`); `make check` rifiuta `DateTime.now()` altrove. I test girano
  anche con i fusi di New York e Sydney e coprono il cambio dell'ora di marzo
  e ottobre e il 29 febbraio. Corretti due test che dipendevano dalla data
  reale e dal fuso del computer.

## 2.140.1 (build 356) · Nuove attività senza progetto implicito

- Correzione: la creazione rapida ricordava l'ultimo progetto usato e ci
  metteva anche le attività successive, così ogni nuova attività finiva per
  esempio in «Ricerca e backlog KCL» senza che fosse stato scelto. Ora
  un'attività ha un progetto solo se lo indichi (`#Progetto`, il selettore o
  il + dentro un progetto); altrimenti resta senza progetto.

## Server · API per agenti esterni (4 dicembre 2026)

- Nuova Edge Function `todo-agent-api` e migrazione
  `202612040001_agent_api.sql`: un assistente esterno (Dot, Claude, script)
  legge e scrive attività, calendario Google e fasce Semble con un token
  revocabile a permessi, via REST (OpenAPI) o MCP, anche a telefono spento.
  Ogni azione è registrata senza titoli; nessun dato di pazienti. Nessuna
  modifica all'app. Attivata il 4 dicembre 2026
  ([AGENT_API](docs/architecture/AGENT_API.md)).

## 2.140.0 (build 355) · Disponibilità Semble al posto dell'indisponibilità

- Aggiungendo una disponibilità Semble su un giorno già bloccato, Todo
  toglie l'indisponibilità di quel giorno nell'orario scelto (resta solo
  fuori da quell'orario), invece di lasciarla attiva sopra la nuova
  disponibilità. Blocchi ricorrenti o di più giorni restano e vanno tolti da
  Semble. «Annulla» rimette tutto com'era.

## Versioni precedenti

Archivio per mese:
[fine ottobre e novembre 2026, build 284–354](docs/archive/changelog/2026-11.md),
[ottobre 2026, build 190–283](docs/archive/changelog/2026-10.md),
[settembre 2026, build 168–189](docs/archive/changelog/2026-09.md),
[agosto 2026 e prime versioni](docs/archive/changelog/2026-08.md).
