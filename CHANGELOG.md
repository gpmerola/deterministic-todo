# Changelog

Cronologia delle modifiche distribuite, dalla più recente.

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

## 2.139.0 (build 354) · Calendario mese per mese

- Nel Calendario, Web e Android, due frecce doppie accanto al menu «Altro»
  portano al mese prima o al mese dopo in tutte le viste (3 giorni,
  Settimana, 2 e 4 settimane). Lo scorrimento laterale continua a spostare
  di una pagina e la vista giorno mantiene le frecce giorno per giorno.

## Processo di pubblicazione (dalla build 354)

- La release coordinata compila Play, APK e Web in parallelo alla verifica
  invece che dopo; i test JVM Android passano nella verifica; gli APK diretti
  (universale e per processore) escono da una sola compilazione; Gradle usa
  la build cache. Nulla si pubblica senza verifica riuscita. In locale
  `make check-once` evita di ripetere i test sullo stesso albero. Le
  librerie native SQLite sono scaricate e verificate prima della
  compilazione, con tentativi, per evitare i falsi errori di hash. Stima:
  da circa 11 a circa 5–6 minuti, da misurare alla prossima pubblicazione
  ([RELEASE](docs/operations/RELEASE.md)).

## 2.138.0 (build 353) · Eventi evidenziati

- Nuova voce «Evidenzia» nel menu «Altro» della scheda evento: mette una
  stella ★ davanti al titolo in tutte le viste del Calendario e nella
  striscia di Oggi, solo in Todo (l'evento nel suo calendario non cambia).
  Si toglie con «Togli evidenza» ed è condivisa tra telefono e Web come gli
  eventi nascosti (`agenda_marked:`).

## 2.137.0 (build 352) · Preferenze condivise tra dispositivi

- Eventi nascosti, filtri del Calendario (parole, inviti senza risposta,
  festività), bordi ambra tolti e Routine serale non sono più legati al
  singolo dispositivo: telefono e Web li condividono tramite Supabase, anche
  quando togli qualcosa, e in tempo reale con l'app aperta. Vince l'ultima
  modifica; al primo avvio le scelte già fatte su ogni dispositivo vengono
  unite. Visibilità e colori dei calendari restano per dispositivo.
- Richiede la migrazione `202611300001_user_preferences.sql`; senza, tutto
  resta locale come prima
  ([USER_PREFERENCES_SYNC](docs/architecture/USER_PREFERENCES_SYNC.md)).

## 2.136.1 (build 351) · «Vai a data» nella barra

- In Prossime «Vai a data» diventa un'icona calendario nella barra in alto,
  piena quando è scelto un giorno (il suggerimento dice da quale); l'elenco
  guadagna una riga.

## 2.136.0 (build 350) · Leggibilità e date relative

- Inserimento rapido: riconosce «tra/fra» seguito da numero o parola (un,
  una, due… dieci, quindici, venti) e da giorni, settimane, mesi o anni, per
  esempio «tra una settimana», «fra un mese», «tra 3 giorni».
- Più link dello stesso sito nella stessa attività restano distinguibili:
  nome della pagina quando è leggibile, altrimenti «amazon.it › 1», «› 2». I
  parametri di tracciamento come «ref=sr_1_5» non diventano più etichette.
- Prossime: «Domani · lunedì 30 novembre» e «Dopodomani · …».
- Testi secondari (ricorrenze, note, metadati) un tono più chiari.
- Attività arretrate: «dal 27 nov» in rosso tenue accanto alle altre
  informazioni.

## 2.135.5 (build 349) · Link corti e Oggi senza riga vuota

- Nelle liste i link aggiunti dall'app mostrano solo il sito («amazon.it»
  invece di «amazon.it › ref=sr 1 5»); i nomi scritti a mano restano, e
  l'indirizzo completo è nell'editor.
- La striscia degli impegni in cima a Oggi scompare quando la giornata non
  ha più impegni; resta la riga «N tutto il giorno» se ce ne sono.

## 2.135.4 (build 348) · Editor più pulito

- Nell'editor dell'attività sparisce la riga «Salvato sul dispositivo»
  quando non c'è nulla da segnalare (resta se una modifica attende il server
  o richiede una scelta) e la spiegazione sotto «Routine serale» (resta solo
  un eventuale errore).

## 2.135.3 (build 347) · Righe pulite e riapertura più rapida

- Le righe delle attività non hanno più il ⋮: tocco per modificare, cerchio
  per completare, pressione lunga (clic destro su desktop) per Modifica,
  Completa e Cestino.
- La riga dell'account in Impostazioni dice solo «Sincronizzato» e apre
  Salute dati, dove ora stanno «Sincronizza ora» e «Scollega questo
  dispositivo».
- Alla riapertura le attività cambiate su un altro dispositivo, divise in più
  gruppi, si scaricano in parallelo (fino a sei richieste insieme) invece che
  una dopo l'altra. Il 29 novembre 13 attività in quattro gruppi avevano
  richiesto quattro richieste in fila oltre a una prima richiesta lenta di
  3,4 s dopo il risveglio del telefono.
- Diagnostica: nuovo percorso ADB `todo_sync_debug/timeline` con gli ultimi
  200 eventi di sincronizzazione (solo tempi e stati).

## 2.135.0 (build 344) · Fuso discreto e diagnostica di riapertura

- Sulle griglie del Calendario il fuso compare solo come scarto («UTC»,
  «UTC+1»), più tenue e senza icona; il nome completo resta nel modulo
  dell'evento.
- Salute dati mostra «Ultima riapertura · Dati aggiornati in N ms», cioè il
  tempo dal ritorno nell'app al primo controllo completo con il server. Via
  ADB anche `resume_check_first_ms` e `resume_check_realtime`.
- Corretto un test Semble che dipendeva dalla data reale e falliva dopo la
  fine di novembre (orologio ora fissato nel test); `make check` torna verde.
- Release stabile che raccoglie le build 331–344: telecomando TV e luce WiZ
  (icone in Oggi), Impostazioni essenziali con meno testo, icona ✨ tolta dalla
  barra, riapertura più rapida.

## 2.134.5 (build 343) · Riapertura senza attese

- Alla riapertura il controllo con il server parte subito, senza aspettare
  la chiusura del vecchio canale live, che dopo il background può restare
  appesa; il controllo eseguito quando il canale torna attivo copre le
  modifiche arrivate nel frattempo. Nuovi campi ADB `resume_check_at` e
  `resume_check_total_ms` (solo tempi).

## 2.134.4 (build 342) · Impostazioni essenziali

- In vista restano solo account, aggiornamenti, Attività (completate,
  senza data, cestino) e Strumenti (Semble, Stima lavoro privato, Obiettivo
  passi). Salute dati e Assistente AI passano in «Dati e manutenzione»,
  chiuso per impostazione predefinita, insieme a backup, import/export e
  diagnostica.
- La voce Telecomando TV esce dalle Impostazioni: si apre dall'icona in Oggi,
  accanto alla lampadina.

## 2.134.3 (build 341) · Meno testo nelle schermate

- Stima lavoro privato: restano importi, dettaglio, non valorizzati, DNA e
  ora dell'ultimo calcolo; le note su regole, calendari e tariffario sono
  solo nella documentazione ([AGENDA](docs/architecture/AGENDA.md#stima-lavoro-privato--build-258)).
- Backup automatici, Backup nel cloud, Backup del Calendario, Storico
  attività e collegamento dell'account: introduzioni ridotte a una riga o
  tolte. Restano le conferme prima di sostituire o cancellare dati.

## 2.134.2 (build 340) · Luce a portata di mano

- Icona lampadina in Oggi, accanto al telecomando: apre subito i controlli
  della luce in un foglio compatto.
- Fuori dalla Wi-Fi di casa la luce non è raggiungibile in locale (WiZ non
  offre un accesso pubblico al proprio cloud): il foglio lo dice e offre
  «Apri WiZ», che passa all'app ufficiale, funzionante anche in rete mobile.

## 2.134.0 (build 338) · Luce WiZ nel telecomando

- In fondo al telecomando la sezione Luce comanda una lampadina WiZ sulla
  Wi-Fi di casa: accensione, intensità e otto colori (tre bianchi e cinque
  colori). «Collega la lampadina WiZ» la trova in rete; serve «Consenti
  comunicazione locale» nell'app WiZ. Comunicazione diretta in LAN, senza
  cloud. «Dimentica la lampadina» nelle impostazioni del telecomando.

## 2.133.1 (build 337) · Meno ingombro

- Tolta l'icona ✨ Assistente dalla barra in alto (su richiesta).
- Impostazioni più snelle: niente sottotitoli descrittivi, sezioni
  «Attività», «Strumenti» (Semble, Stima, Assistente AI, Telecomando TV,
  Obiettivo passi) e «Dati». Nelle pagine Assistente AI e Semble via i
  paragrafi informativi e la sezione «Cosa legge e cosa scrive»; restano solo
  i comandi e le conferme essenziali.

## 2.133.0 (build 336) · Telecomando essenziale

- Schermata semplificata: pad, Indietro, Home, volume e muto, scorciatoie
  YouTube, Netflix, Prime Video e Google Play, campo di testo. Stato,
  velocità della rete, volume e «Dimentica il box» stanno nelle impostazioni
  del telecomando (ingranaggio); in alto compare una striscia solo se la
  connessione ha un problema.
- Icona del telecomando in Oggi accanto al contapassi, oltre alla voce in
  Impostazioni.
- Corretto il crash all'uscita dal telecomando: la chiusura del socket
  arrivava dopo lo spegnimento della sessione.
- Provato e scartato il telecomando via Bluetooth (build 334–335, mai
  pubblicate come stabili): il box non accetta l'abbinamento con un telefono.

## 2.131.2 (build 333) · Telecomando più reattivo

- Tenendo premuti frecce e volume il box ripete il tasto finché non lo si
  lascia, come col telecomando fisico.
- Pulsanti del pad più grandi e stato della connessione sempre visibile in
  alto; se la connessione al box è lenta compare «Rete lenta verso il box».
- Mentre la schermata è aperta il Wi-Fi del telefono resta fuori dal
  risparmio energetico (blocco a bassa latenza, rilasciato uscendo); dopo
  una caduta il primo tentativo di riconnessione è immediato.

## 2.131.1 (build 332) · Correzioni abbinamento

- La chiave del telefono ora permette la firma RSA-PSS richiesta dal box con
  TLS 1.3: con la 331 l'abbinamento falliva sempre sul telefono.
- Attesa di connessione 8 s e un secondo tentativo automatico se il box è
  lento a rispondere; errore TLS distinto da box non raggiungibile.

## 2.131.0 (build 331) · Telecomando TV

- Nuova voce Impostazioni → Casa → Telecomando TV, solo su Android: comanda
  il TV Box H96 Max sulla stessa Wi-Fi con frecce, OK, Indietro, Home,
  volume e muto, e scrive nel campo di testo attivo sulla TV (accenti e
  simboli compresi) con invio esplicito, più Cancella e Invio. Il box si
  trova da solo in rete o si inserisce l'indirizzo; la prima volta si digita
  il codice mostrato sulla TV. Usa il protocollo ufficiale Android TV,
  cifrato, solo in rete locale, con chiave nell'Android Keystore e
  certificato del box fissato dopo l'abbinamento. Nessun lavoro all'avvio né
  in background, nessun log del testo, nessuna nuova dipendenza. Modulo
  isolato, spegnibile con `--dart-define=H96_REMOTE=false` e rimovibile
  ([architettura](docs/architecture/H96_REMOTE.md)).

## 2.130.0 (build 330) · Backup nel cloud

- Con un account collegato, il telefono salva ogni giorno una copia del
  backup Todo nel tuo account Supabase, soltanto se qualcosa è cambiato;
  restano le ultime 14 copie e vengono eliminate solo copie di backup più
  vecchie, mai attività. Impostazioni → Dati e manutenzione → Backup nel
  cloud mostra l'ultima copia e permette di ripristinarla, o una precedente,
  da qualsiasi telefono collegato allo stesso account, con la consueta
  anteprima e conferma. Protezione: RLS per utente come per le attività
  sincronizzate, senza chiave locale. Richiede la migrazione
  `202611190001_todo_cloud_backups.sql`; senza di essa il foglio dice che le
  copie non sono raggiungibili e nient'altro cambia.

## 2.129.0 (build 329) · Ritardo misurato onestamente

- In Salute dati la riga «Arrivo ultima modifica da altro dispositivo»
  distingue le modifiche arrivate con l'app aperta (vero ritardo della
  sincronizzazione, in ms) da quelle fatte mentre l'app era chiusa: per
  queste mostra «trovata alla riapertura, comparsa X ms dopo», cioè quanto
  dopo il ritorno in primo piano è apparsa, senza contare il tempo in cui
  l'app era chiusa. L'evento `remote_change_latency` e il provider ADB
  aggiungono `reopen_count` e `reopen_median_ms`.

## 2.128.0 (build 328) · Sincronizzazione più pronta

- Per circa 20 secondi dopo il ritorno in primo piano, un cambio di rete o
  l'avvio, un errore di rete passeggero viene ritentato ogni secondo invece
  di attendere 3, 10 o 30 secondi; anche il canale in tempo reale si
  ricollega dopo 1 s invece di 2. Fuori da questa finestra resta il backoff
  di prima. Versioni, coda di invio e ricevute non cambiano.
- Tirando giù le liste delle attività (Oggi, Inbox, Prossimi, progetti e le
  altre viste di attività) parte un controllo con il server. Senza account
  il gesto non fa nulla e l'elenco resta quello salvato sul dispositivo;
  l'indicatore del gesto attende al massimo 8 secondi.
- Impostazioni e Salute dati mostrano lo stato del canale in tempo reale
  («Live», «Live in collegamento…», «Live non collegato») con «aggiornato
  X fa», ricalcolato solo mentre la schermata è aperta.
- Nuova misura del ritardo reale delle modifiche arrivate da un altro
  dispositivo: evento diagnostico `remote_change_latency` (percorso, numero,
  mediana e massimo in ms, valori scartati), ultimo valore in Salute dati e
  nel provider ADB `todo_sync_debug`. Nessun titolo o contenuto.

## 2.127.0 (build 327) · Routine serale

- In Oggi, soltanto le attività contrassegnate manualmente compaiono nel
  gruppo «Routine serale», inizialmente chiuso e apribile con un tocco.
  Le altre quotidiane restano nella lista normale. Nessun orario automatico.
- Nell'editor, la spunta «Routine serale» salva subito una preferenza locale,
  valida per tutta la serie e inclusa nei backup JSON. Non si sincronizza
  tra dispositivi. Date, completamenti, ordine salvato e ricorrenza non cambiano.

## 2.126.0 (build 326) — Semble anche nel browser

- Nella web app compare **Impostazioni → Semble**: la chiave API si inserisce
  una volta nel browser e resta salvata solo lì (spazio cifrato del browser),
  come sul telefono resta nel Keystore. Non viene sincronizzata con l'account
  né salvata in Supabase; ogni dispositivo ha la sua copia.
- Con la chiave il Calendario web mostra disponibilità, visite e bordi ambra
  come sul telefono; «+ → Semble» e «Blocca in Semble» funzionano anche dal
  browser, perché parlano direttamente con Semble senza scrivere eventi nel
  telefono.
- Nel browser non c'è la riserva con link iCal: il server del feed non
  consente letture da una pagina web. Avvisi di sovrapposizione, assistente AI e
  stima lavoro privato restano solo su Android.

## 2.125.2 (build 325) — Descrizioni più lunghe e link che restano link

- Nella lista l'anteprima della descrizione arriva a 6 righe (prima 3).
  Nell'editor dell'attività il campo descrizione cresce con il testo e il
  pannello occupa fino all'85% dello schermo (prima 460 px, circa tre righe
  visibili); nell'aggiunta rapida il campo arriva a 10 righe; nelle note
  degli eventi del Calendario mostra tutto il testo (prima 6 righe).
- Un link nella descrizione o nel titolo non torna più testo normale quando
  la tastiera Android riscrive la parola attorno al cursore per aggiungere
  uno spazio, o la cancella e la riscrive in due passi: il link resta finché
  il suo testo è ancora lì, identico. Togliere un link resta esplicito.
- Nell'editor le parole con un link sono sottolineate come nella lista.

## 2.125.1 (build 324) — Release stabile della 323

- Nessuna modifica funzionale rispetto alla 323. Il 6 novembre 2026 la
  pubblicazione Web della 323 è scaduta su GitHub Pages (deploy bloccato in
  `updating_pages`, poi annullato) dopo che Google Play aveva già accettato
  la build 323: come da runbook la release riparte con una build nuova.

## 2.125.0 (build 323) — Disponibilità e blocchi Semble dall'app

- Nel Calendario, **+ → Semble** (prima «Blocco Semble») sceglie fra
  **Non disponibile** e **Disponibile**: con giorno e orario crea in Semble
  un blocco o una disponibilità in più, senza creare eventi nel telefono.
- Impostazioni → Semble, sezione **Disponibilità e blocchi singoli**: elenca
  le disponibilità e i blocchi di un solo giorno ancora da venire, sia quelli
  creati da Todo sia quelli messi in Semble, ciascuno con **Rimuovi** dopo
  una conferma. Gli orari settimanali ricorrenti non sono elencati: si
  cambiano in Semble.

## 2.124.4 (build 322) — Il bordo ambra tolto resta tolto

- «Togli il bordo ambra» ricordava l'evento con l'id del telefono, che per
  alcuni calendari (Outlook, Exchange) cambia a ogni sincronizzazione: il
  bordo tornava. Ora l'evento è riconosciuto da titolo, inizio e fine,
  salvati solo come impronta cifrata. Anche l'avviso ad app chiusa usa la
  stessa impronta e non si ripete dopo una sincronizzazione. I bordi tolti
  prima restano validi; se l'evento cambia orario o titolo il bordo torna.

## 2.124.3 (build 321) — Avvisi Semble con gli orari davvero liberi

- L'avviso ad app chiusa per un evento in orario Semble usa gli ultimi slot
  liberi letti (salvati cifrati sul telefono), non più solo le regole: un
  evento in un orario già occupato da una visita non viene segnalato. Dove
  gli slot non sono stati letti restano le regole. Nessuna chiamata a Semble
  in background.

## 2.124.2 (build 320) — ADHD minori come adulti nella Stima

- Le valutazioni e i feedback ADHD per minori (Child & Adolescent) sono
  contati come quelli degli adulti, £215 e £85: il tariffario OPUK di
  settembre 2026 nomina solo gli adulti e l'utente ha scelto questa
  ipotesi finché OPUK non conferma. La Stima lo scrive nelle note.

## 2.124.1 (build 319) — Quali eventi non hanno prezzo

- Nella Stima lavoro privato la nuova voce **Non valorizzati** elenca data,
  ora e titolo degli eventi rimasti senza prezzo (tipo non riconosciuto,
  ASD o durata diversa dal tariffario), così si vede da dove arrivano.

## 2.124.0 (build 318) — Orari davvero liberi e Stima dei mesi passati

- Il verde Semble nel Calendario mostra ora gli slot che Semble offrirebbe
  davvero, già al netto di visite e pause, per le prossime 4 settimane. Più
  avanti, o se Semble non li restituisce, resta il verde delle regole di
  disponibilità come prima. Le righe dei blocchi non cambiano.
- Stima lavoro privato: un menu accanto al titolo sceglie il mese corrente
  o uno dei 3 precedenti. Per un mese passato la stima è chiusa: solo il
  maturato, senza previsto né programmati.

## 2.123.0 (build 317) — Blocchi Semble rimovibili in ogni momento

- I blocchi creati con «Blocca in Semble» compaiono in Impostazioni →
  Semble, sezione **Blocchi creati da Todo**, con giorno e orario del
  telefono e di Londra. **Rimuovi**, dopo una conferma, li cancella da
  Semble anche dopo gli 8 secondi dell'Annulla.
- L'elenco si pulisce da solo: escono i blocchi finiti e quelli tolti
  direttamente in Semble. Todo ricorda solo id, giorno e orari.

## 2.122.4 (build 316) — Copia della chiave Semble

- In Impostazioni → Semble l'icona **Copia chiave** copia negli appunti la
  chiave API salvata, dopo una conferma. Gli appunti si svuotano dopo un
  minuto se contengono ancora la chiave. La chiave non viene mai mostrata.

## 2.122.3 (build 315) — Barra Calendario di Oggi più compatta

- In cima a Oggi la barra degli impegni occupa molto meno spazio: al massimo
  due appuntamenti, ciascuno su una sola riga, senza l'icona iniziale.
- Gli altri impegni sono indicati con «+N» a destra e quelli di tutto il
  giorno con una piccola icona calendario e il numero.
- Il conto alla rovescia è abbreviato: «tra 25m», «tra 1h», «ora».
- Toccando la barra si apre sempre il giorno nel Calendario.

## 2.122.2 (build 314) — Link iCal Semble allineato allo script

- Le visite lette dal link iCal hanno gli stessi titoli brevi del calendario
  Google («Follow-up 30' · Vitality») e, come fa lo script di importazione,
  «Repeat prescription» e «Reports & letters» non compaiono come visite.
- Con il link appena letto, le visite future del calendario Google
  «Semble» che nel feed non ci sono più (spostate o annullate) vengono
  nascoste subito, senza aspettare il giro dello script. Se fossero più di
  5 non ne viene nascosta nessuna, come il limite dello script. Il
  calendario del telefono non viene modificato.

## 2.122.1 (build 313) — Senza API, le visite dal calendario Google Semble

- Se l'API Semble non risponde e non c'è il link iCal, le visite sono solo
  quelle del calendario Google «Semble», che lo script aggiorna dal feed
  iCal ogni 30 minuti. Le visite salvate sul telefono dalla build 312 non
  vengono più mostrate, perché potevano essere state annullate nel
  frattempo, e sono eliminate al primo avvio.
- Impostazioni → Semble indica da dove arrivano le visite e avvisa se il
  calendario Google «Semble» manca o è nascosto.
- Le disponibilità restano quelle dell'ultima lettura: il calendario Google
  non le contiene.

## 2.122.0 (build 312) — Semble anche senza chiave

- Se la chiave API Semble manca o viene rifiutata, il Calendario continua a
  mostrare le ultime disponibilità lette (fasce verdi, bordo ambra e avvisi)
  e le ultime visite lette, ora salvate cifrate sul telefono (visite tolte
  nella build 313). Impostazioni → Semble indica da quando sono vecchie.
- Nuova sezione **Riserva senza chiave** in Impostazioni → Semble: si incolla
  il link iCal del proprio calendario Semble (https:// o webcal://). Quando
  la chiave non funziona le visite delle prossime 4 settimane arrivano da
  quel link, senza aspettare l'aggiornamento del calendario Google. Del feed
  si leggono solo orario, titolo e annullamento; il link resta nel Keystore
  e non viene mostrato. Eliminare la chiave non elimina il link.
- Con la chiave rifiutata il nuovo evento non propone più «Blocco Semble» e
  Semble non viene interrogato a ogni apertura del Calendario: al massimo
  ogni 15 minuti, o subito trascinando per aggiornare.
- La chiave, il client API e il blocco restano invariati: una chiave nuova
  incollata in Collegamento riattiva tutto.

## 2.121.2 (build 311) — Release stabile e Todo Test: nessun doppione dal Cestino dopo Annulla

- Dopo l'Annulla di un completamento, la copia dell'occorrenza annullata non
  compare più nel Cestino: ripristinarla avrebbe duplicato la ricorrente. Se
  un ripristino creerebbe comunque un doppione, viene rifiutato con un
  messaggio.

## 2.121.1 (build 310) — Anche gli APK di agosto

- La pulizia cancella anche gli APK scaricati con il vecchio nome di agosto
  2026 (solo versione, senza build), che la 309 lasciava: sul Galaxy erano
  tre file per 68 MB.

## 2.121.0 (build 309) — Spazio liberato e Calendario in background più affidabile

- Gli aggiornamenti interni lasciavano sul telefono ogni APK scaricato (circa
  24 MB l'uno). Ora all'avvio e dopo ogni aggiornamento vengono cancellati
  quelli di versioni già installate; un APK più recente in attesa di
  installazione resta.
- L'invio del Calendario in background non segna più come fallito un invio
  che trova un altro invio in corso: aspetta e lo ripete. I job svegliati
  insieme per lo stesso stato del calendario fanno il lavoro una volta sola.
- Il motivo di ogni nuovo tentativo è registrato senza contenuti (solo classe
  di errore e conteggi) e leggibile con il provider di diagnostica ADB.
- Tolti i permessi non usati aggiunti dal plugin degli aggiornamenti e
  attivato il gesto «indietro» predittivo di Android, con la stessa
  navigazione di prima.

## 2.120.1 (build 308) — Release stabile e Todo Test: ricorrenti che non spariscono dopo Annulla

- Completare una ricorrente, premere Annulla e poi completarla di nuovo
  interrompeva la serie: il messaggio annunciava la prossima occorrenza, che
  però restava nel Cestino. Ora il nuovo completamento la ripristina. Se una
  ricorrente è sparita così in passato, si recupera dal Cestino.
- Il test sul Galaxy della vista Prossime a 400 px non risente più della
  tastiera reale (solo test, nessun cambiamento nell'app).

## 2.120.0 (build 307) — Bordo ambra anche sugli inviti, e toglibile a mano

- Gli inviti a cui non hai ancora risposto (per esempio Teams) che cadono in
  un orario Semble prenotabile ora hanno il bordo ambra e la notifica come
  gli altri eventi. Le fasce verdi libere non cambiano.
- Nella scheda di un evento con il bordo ambra, «⋯ → Togli il bordo ambra»
  lo toglie solo da quell'evento, senza toccare Semble né le disponibilità;
  da lì stesso «Rimetti il bordo ambra». Vale anche per la notifica. Se
  l'evento cambia orario il bordo torna.

## 2.119.0 (build 306) — Notifica che porta al blocco, Calendario e Impostazioni più ordinati

- Toccando la notifica di un evento in orario Semble si apre direttamente la
  scheda dell'evento, con «Blocca in Semble» in cima. Se gli eventi sono più
  di uno si apre il giorno del primo.
- Intestazione del Calendario più pulita: tolti l'icona Oggi e il contatore
  dei calendari («16/32»); «Calendari e filtri» è nel menu «Altro».
- Impostazioni divise in sezioni (Attività, Calendario e lavoro, Movimento,
  Dati). La pagina Semble mostra prima lo stato, poi cosa fa nel
  Calendario; i campi di collegamento sono raccolti e si chiudono quando la
  chiave funziona.
- Manutenzione del codice: eliminate le viste Mese, Elenco e 3 settimane
  (già tolte dal menu nella build 299; una scelta salvata apre 4 settimane),
  servizio Semble diviso in client, impostazioni e livello del Calendario,
  conversioni dell'ora di Londra in un solo modulo con test per ora legale e
  solare, una sola copia degli eventi e un registro delle notifiche comune.

## 2.118.0 (build 305) — Avviso Semble anche per gli eventi creati in Todo

- Quando Todo va in background, controlla subito gli eventi in orario
  Semble prenotabile non ancora segnalati: anche un evento creato o visto
  nell'app ora riceve la notifica, senza aspettare un altro cambiamento del
  calendario.

## 2.117.0 (build 304) — Avviso per eventi arrivati in orario Semble

- Se mentre l'app è chiusa arriva nel calendario un evento (Teams, KCL,
  Google…) che cade in un orario prenotabile di Semble, una notifica lo
  segnala con giorno e ora, senza titolo. Toccandola si apre il Calendario:
  l'evento ha il bordo ambra e si blocca in Semble con un tocco.
- Ogni evento è segnalato una sola volta. Interruttore in Impostazioni →
  Semble, «Avvisa per eventi in orario Semble» (attivo).
- Nessuna chiamata a Semble in background: usa le disponibilità lette
  l'ultima volta che l'app era aperta.

## 2.116.0 (build 303) — Proposta di blocco e visite annullate

- Se crei un evento che cade in un orario prenotabile di Semble, il
  messaggio di conferma offre subito **Blocca in Semble** (10 secondi).
- Una visita annullata in Semble resta nel Calendario come sagoma vuota e
  barrata, «Annullata · tipo», finché il suo orario non è passato: lo slot
  torna verde come libero.

## 2.115.0 (build 302) — Bordo ambra solo sul futuro

- Il bordo ambra (e il pulsante «Blocca in Semble») compare solo sugli
  eventi non ancora finiti.

## 2.114.0 (build 301) — Blocca dall'evento, griglie più pulite

- Toccando un evento con il bordo ambra, la scheda ha in alto il pulsante
  **Blocca in Semble**: un tocco blocca in Semble l'orario dell'evento
  (Other, senza commento), con «Annulla» per 8 secondi. Poi il bordo
  sparisce.
- Tolta la barretta di disponibilità sotto la data nelle viste a 2 e 4
  settimane.

## 2.113.0 (build 300) — Ritocchi Semble

- Nelle viste a più settimane toccare un gruppo «N visite» apre il giorno;
  nella giornata il gruppo si espande come prima.
- Il blocco Semble è sempre di tipo Other e senza commento: il modulo non
  chiede più il tipo.
- Il messaggio «Bloccato in Semble» sparisce da solo dopo 8 secondi
  (prima restava finché non lo si chiudeva).
- Gli eventi che non sono visite ma cadono in un orario prenotabile di
  Semble hanno un bordo ambra, nelle giornate, nelle settimane e nelle
  griglie.
- Palette Semble tutta verde: visite verde pieno, disponibilità verde
  chiaro, indisponibilità a righe grigio-verdi; leggibile anche in tema
  scuro.

## 2.112.0 (build 299) — Calendario più semplice

- Viste: restano 4 settimane, 2 settimane, Settimana e 3 giorni (toccando
  un giorno si apre la giornata). Tolte 3 settimane, Mese ed Elenco: se
  erano la vista salvata, il Calendario si apre su 4 settimane.
- L'Assistente ✨ passa nel menu «Altro» della barra.
- Scheda di un evento: in vista Partecipa, Modifica ed Elimina; Nascondi,
  Modifica solo in Todo, Preparare, Follow-up e Apri nel calendario sono
  sotto il pulsante «⋯».
- Nuovo evento: subito titolo, giorno e ore; calendario, Ripeti, fuso,
  luogo e note sotto «Altre opzioni».

## 2.111.0 (build 298) — Blocco Semble più semplice

- In cima al modulo **Nuovo evento** c'è la scelta **Evento | Blocco
  Semble** (al posto dell'icona senza testo). Con «Blocco Semble» il modulo
  mostra solo giorno, ora di inizio e fine e il tipo; il pulsante in alto
  diventa **Blocca** e crea subito il blocco, senza una seconda scheda.
- Tipi rapidi: Admin, Ferie, Malattia, Altro; gli altri sotto «Altri tipi».
  L'ultimo tipo usato resta selezionato finché l'app è aperta.
- Se Semble rifiuta, il modulo resta aperto con il motivo. «Annulla» nello
  snackbar per 8 secondi resta invariato.

## 2.110.0 (build 297) — Blocca orari in Semble dal Calendario

- Nel modulo **Nuovo evento** (anche aperto trascinando su uno spazio vuoto
  del Calendario) c'è l'icona **Blocca in Semble**: con gli orari del modulo
  apre una scheda che mostra giorno, orario (e l'ora di Londra se diversa) e
  il tipo (Altro, Admin clinico, Admin, Riunione, Ferie, Malattia, CPD,
  Studio). «Blocca in Semble» crea un'indisponibilità di un giorno con
  commento «Da Todo»; non viene salvato nessun evento nel telefono. Per
  8 secondi «Annulla» cancella esattamente quel blocco.
- Serve l'**ID stanza Semble** nel nuovo campo di Impostazioni → Semble: la
  chiave non può leggere le stanze. Senza, l'icona non compare.
- È la prima scrittura verso Semble e parte solo dopo la conferma. Blocchi
  oltre la mezzanotte di Londra sono rifiutati.

## 2.109.0 (build 296) — Semble anche fuori dal Regno Unito

- Gli orari di Semble sono ora di Londra: ora vengono convertiti nell'ora
  del telefono con le regole britanniche di ora legale e solare (ultima
  domenica di marzo e di ottobre). In Italia una visita alle 10:00 di Londra
  compare alle 11:00, come la copia del calendario Google, e la stima del
  lavoro privato usa l'orario giusto.
- Le disponibilità Semble non sono più nascoste fuori dal fuso di Londra:
  sono spostate nell'ora del telefono. Le Impostazioni lo indicano.

## 2.108.0 (build 295) — Orari Semble giusti, durata dal titolo

- Correzione delle build 291–294: l'API di Semble manda l'ora di Londra
  etichettata come UTC. Ora le cifre sono lette così come sono, quindi le
  prenotazioni coincidono con Semble e con il calendario. Il calendario
  Semble non viene più spostato di un'ora: era giusto.
- Le visite Semble nel Calendario finiscono quando finisce il tempo clinico
  scritto nel titolo («15 min», «60'»): i 15 minuti di pausa che Semble
  aggiunge a ogni slot non sono più disegnati come visita, e non diventano
  verdi negli spazi liberi.

## 2.107.1 (build 294) — Correzione dell'ora per giornata intera

- Le visite Semble a mezz'ora o un'ora di distanza non coincidevano con
  Semble: la copia del calendario un'ora prima cadeva spesso sull'orario di
  un'altra prenotazione e la build 292 la lasciava dov'era. Ora la decisione
  è presa per giornata: se le visite del calendario Semble coincidono con le
  prenotazioni più spesso spostate di un'ora che al loro orario, si spostano
  tutte insieme.

## 2.107.0 (build 293) — Stima dalle prenotazioni Semble

- Con chiave e cognome in Impostazioni → Semble, la **Stima lavoro privato**
  prende le visite Semble del mese direttamente dalle prenotazioni: tipo di
  visita, orario ed esito (svolta, DNA, cancellata) arrivano da Semble e non
  più dai titoli e dagli orari del calendario. Le copie del calendario Semble,
  e quelle di altri calendari privati che iniziano con una prenotazione
  (anche un'ora prima), non sono contate. heydoc e le altre visite restano
  dal calendario.
- Una prenotazione cancellata e sostituita nello stesso minuto non conta
  come cancellazione. Senza chiave, cognome o rete la stima resta quella
  per titolo e lo dice.

## 2.106.0 (build 292) — Visite Semble all'ora giusta

- Il calendario Google collegato a Semble scrive l'ora UTC come se fosse
  l'ora di Londra: con l'ora legale ogni visita compare un'ora prima. Con
  chiave e cognome in Impostazioni → Semble, una visita del calendario Semble
  che inizia esattamente un'ora (lo scarto UTC del telefono) prima di una
  prenotazione reale viene mostrata all'ora della prenotazione, con il suo
  titolo; la copia letta da Semble non viene più aggiunta. Gli eventi degli
  altri calendari non vengono mai spostati e il calendario del telefono non
  viene modificato.
- La Stima lavoro privato abbina DNA e cancellazioni anche a queste visite.
- Correzione delle note della build 291: l'API manda gli orari in UTC con
  `Z`; la lettura degli orari senza fuso resta come difesa ma non era la
  causa dei doppioni.

## 2.105.3 (build 291) — Orari Semble corretti

- Semble manda gli orari delle prenotazioni in UTC senza indicarlo: l'app li
  leggeva come ora del telefono e, con l'ora legale, le copie dirette
  comparivano un'ora prima di quelle del calendario, quindi doppie. Ora un
  orario senza fuso è letto come UTC. Lo stesso errore impediva di abbinare
  DNA e cancellazioni nella Stima lavoro privato.

## 2.105.2 (build 290) — Niente prenotazioni Semble doppie

- La prenotazione letta da Semble sparisce appena un qualsiasi evento con
  orario inizia nello stesso minuto, non solo uno del calendario chiamato
  Semble: la copia iCal può stare in un calendario con un altro nome e nella
  build 289 compariva due volte.

## 2.105.1 (build 289) — Prenotazioni Semble subito nel Calendario

- Con chiave e cognome in Impostazioni → Semble, le prenotazioni delle
  prossime 4 settimane compaiono nel Calendario appena esistono in Semble,
  senza aspettare il giro iCal → Google → telefono. Hanno il colore del
  calendario Semble, come titolo solo il tipo di visita e si aprono in una
  scheda di sola lettura con il pulsante «Apri Semble».
- Quando arriva la copia dal calendario Google (stesso minuto di inizio nel
  calendario Semble) quella diretta sparisce: nessun doppione. Le cancellate
  non compaiono; se il calendario Semble è nascosto non compare nulla.
- Lettura insieme alle regole di disponibilità, al massimo ogni 15 minuti
  all'apertura del Calendario; niente salvato, niente paziente.

## 2.105.0 (build 288) — DNA e cancellazioni da Semble nella stima

- **Stima lavoro privato** legge da Semble le prenotazioni del mese con il
  proprio cognome (nuovo campo in Impostazioni → Semble) e, per ogni visita
  del calendario Semble, l'esito registrato in reception: le visite segnate
  DNA (did not attend) e le prenotazioni cancellate in Semble escono dai
  totali e sono mostrate a parte con l'importo non maturato.
- Si leggono solo orario, tipo di visita, nome del medico e i quattro
  momenti del percorso (arrivo, visita, uscita, DNA): mai paziente, commenti,
  riferimenti o motivo di cancellazione. Nulla viene salvato. Senza chiave,
  senza cognome o se Semble non risponde la stima resta quella di prima e lo
  dice.

## 2.104.2 (build 287) — Solo gli spazi davvero liberi

- Il verde Semble (fasce in Giorno, 3 giorni e Settimana, barretta in 4
  settimane e Mese) non copre più il tempo già occupato da eventi con
  orario: resta solo dove si è prenotabili e liberi. Contano tutti gli
  eventi mostrati, visite Semble e riunioni di altri calendari; non contano
  eventi di giornata intera, attività Todo e inviti senza risposta. Le
  indisponibilità restano grigie com'erano.

## 2.104.1 (build 286) — Disponibilità Semble anche in 4 settimane e Mese

- Nelle viste 4 settimane e Mese ogni giorno con regole Semble mostra sotto
  la data una barretta sottile dalle 7 a mezzanotte: verde dove si è
  prenotabili, grigia dove l'orario è bloccato. Gli orari esatti sono letti
  dal lettore di schermo.
- Legenda di Impostazioni → Semble con colori pieni, leggibili anche nel
  tema scuro.

## 2.104.0 (build 285) — Disponibilità Semble nel Calendario

- Nuova voce **Impostazioni → Semble** (solo Android): si incollano la chiave
  API Semble e il proprio User ID; la chiave resta cifrata nel Keystore del
  telefono, fuori da backup, log e Supabase.
- Calendario: nelle viste Giorno, 3 giorni e Settimana le regole di
  disponibilità Semble compaiono dietro agli eventi, verde dove si è
  prenotabili e a righe grigie dove Semble blocca l'orario (ricorrenze
  settimanali, aggiunte una tantum, indisponibilità ed esclusioni).
- Sola lettura: l'app invia a Semble soltanto `__typename` per verificare la
  chiave e la lettura di `availabilityRules`; nessuna mutazione, nessun
  campo stanza o commento. Gli appuntamenti prenotati restano quelli del
  calendario Google alimentato dal feed iCal di Semble, senza duplicati.

## 2.103.1 (build 284) — Istruzioni diagnostiche indipendenti dall'assistente

- Il dialogo delle prestazioni invita a usare un assistente AI a scelta, senza
  indirizzare esclusivamente a Codex. Copia del prompt ed esportazione dei log
  mantengono il comportamento esistente e non inviano nulla automaticamente.

## Versioni precedenti

Archivio per mese:
[ottobre 2026, build 190–283](docs/archive/changelog/2026-10.md),
[settembre 2026, build 168–189](docs/archive/changelog/2026-09.md),
[agosto 2026 e prime versioni](docs/archive/changelog/2026-08.md).
