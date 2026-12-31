# Email e attività

> **Attivo dal 24 dicembre 2026.** Come si attiva: [attivazione](#attivazione).
> Il repository è pubblico: qui e nello script non vanno contatti, regole
> personali di scrittura, identificativi di documenti o testi di email.

## Risultato

`Gmail personale → Google Apps Script → DeepSeek → RPC Supabase → app`.

Ogni email nuova riceve uno di tre esiti:

| Esito | Effetto nell'app |
|---|---|
| Da rispondere | Una proposta con la bozza di risposta |
| Da fare, chiesto da una persona | Una proposta con la bozza; dopo l'invio passa in Oggi |
| Da fare, da un messaggio automatico | Una proposta; la risposta si può scrivere a mano |
| Da ignorare (spam, newsletter, ricevute, notifiche) | Nulla |

Nel dubbio l'esito è «da fare»: un'attività in più si cancella, un'email persa
non si vede. Sono escluse le caselle di lavoro.

## Garanzie richieste dall'utente

**Nessun invio automatico.** La bozza vive nell'app e parte solo quando
l'utente tocca «Invia» e conferma. Chi scrive la bozza e chi la invia sono due
programmi separati, con permessi Google diversi:

| Componente | Permesso Gmail | Può inviare |
|---|---|---|
| Script con DeepSeek, attivo da solo | `gmail.readonly` | No, lo blocca Google |
| App sul telefono, senza AI | `gmail.modify` | Solo dal pulsante «Invia» |

Lo script non può inviare neppure in caso di errore o di email ostile. L'app ha
il permesso, ma nessun lavoro in background, sincronizzazione o ripetizione
automatica può usarlo: questa seconda garanzia dipende dal nostro codice e ha
test dedicati.

Scartate le bozze vere in Gmail: richiedono almeno `gmail.compose`, descritto da
Google come «Manage drafts and send emails», quindi lo script potrebbe inviare.
Un permesso per le sole bozze non esiste. Scartato anche l'invio da un server
dopo l'approvazione: metterebbe la capacità di inviare in un processo
automatico.

**Le email restano non lette fino all'invio.** Togliere `UNREAD` richiede
`gmail.modify`, che lo script non ha. Solo dopo che Google ha accettato la
risposta l'app segna come letti i messaggi della conversazione fino a quello a
cui si risponde; uno arrivato dopo resta non letto. Per questo l'app chiede
`gmail.modify` e non `gmail.send`: è un permesso più ampio, e che l'app lo usi
solo per inviare e segnare come letto dipende dal codice
(`lib/services/email_replies.dart`). La lettura usa l'API REST di Gmail e non `GmailApp`, che
chiederebbe l'accesso completo. La prova a vuoto confronta comunque lo stato
di lettura prima e dopo.

**Ogni attività creata è riconoscibile.** L'origine `agent:AI` è scritta dalla
funzione SQL, non dallo script, quindi un'attività creata da qui non può
esserne priva. L'app la mostra con un'etichetta «AI» e una banda laterale di
un colore fisso, turchese, diverso dai colori di priorità e progetti. Il
testo resta sempre insieme al colore.

**Le attività esistenti non si toccano.** Il collegamento può solo aggiungere.

## Proposte

Decisione dell'utente del 24 dicembre 2026 (build 406): ogni azione dell'AI è una
proposta da accettare, rifiutare o modificare, in una sezione separata.

Una proposta è un'attività con stato `proposed`. Così usa il database locale, la
sincronizzazione e il cestino che esistono già, e funziona senza rete.
`watchView` la esclude da Oggi, Prossime e Progetti; la mostra solo «Proposte»
(`lib/ui/views/proposals_view.dart`). La ricerca la trova, con il contrassegno AI.

| Azione | Gesto | Effetto |
|---|---|---|
| Aggiungi a Oggi | A destra | Diventa un'attività normale, senza data, in Oggi |
| Aggiungi in un giorno | Pressione lunga | Come sopra, con la data scelta |
| Modifica | Tocco | Apre l'editor; salvare significa accettare |
| Rifiuta | A sinistra | Va nel cestino e la stessa email non la ricrea |

La pressione lunga, o il clic destro, elenca tutte le azioni. Prima vengono le
proposte con la scadenza più vicina, scritta dallo script come
`Scadenza indicata: 07/01/2027`; una scadenza in altre parole resta nel riassunto.

| Tipo | Azione principale |
|---|---|
| Risposta o sollecito | «Vedi bozza»: si rilegge e parte solo con «Invia» |
| Appuntamento | «In calendario»: apre l'evento compilato; salvarlo chiude la proposta |
| Second Brain | «Copia e apri»: copia il testo, apre il documento e chiude la proposta |

**Solleciti.** Una volta al giorno lo script guarda le email inviate da 4 a 14
giorni prima. Se l'ultima parola è dell'utente, il modello dice se attende
davvero una risposta. Al massimo 15 letture e 3 proposte al giorno, una sola
volta per messaggio. Un errore qui non ferma la posta in arrivo.

**Appuntamenti.** Lo script non vede il calendario: scrive nella nota una riga
`Appuntamento: 2027-01-12 15:00-15:30 · titolo · luogo`, validata dal codice.
Libero o occupato lo calcola il telefono sui calendari visibili; senza accesso
non dice nulla. Gli eventi di un giorno intero non contano. Gli orari sono letti
come ora locale del telefono.

**Second Brain.** Se un'email comunica un fatto duraturo, una seconda lettura lo
confronta con i documenti pertinenti e propone il testo nuovo e la frase da
sostituire, che deve esistere davvero nel documento. Né lo script né l'app
possono scrivere nei documenti: un errore lì finirebbe nelle bozze successive.

### Indice per Contesto

La build 420 richiede la migrazione `202612280003_card_index.sql` e lo script
aggiornato tramite [piano server](../operations/SERVER_DEPLOY.md). Con
`SECOND_BRAIN_ID` e lo script attivo, al primo giro giornaliero dopo aver
smaltito la posta (giorno di Londra), `syncCards_` usa solo metadati Drive.
Include i documenti Google direttamente in `10_PROGETTI` con prefisso
`PROGETTO:` e in `20_AREE` con prefisso `AREA:`. Esclude i titoli contrassegnati
come riservati o privati e quelli intercettati dal filtro clinico. Non inserire
identificativi clinici nei titoli. Niente testo dei documenti o chiamate al
modello per Contesto. La cache dei metadati dura un’ora.

La RPC `sb_card_index_v1` usa la concessione email esistente e aggiorna solo
`sb_index:v1` del titolare. Al massimo 100 coppie ID e titolo (160 caratteri),
15.000 byte JSON. Un errore non blocca la posta, si riprova il giorno successivo.
La ricerca smette di usare indici più vecchi di 72 ore. L’indice resta salvato
fino alla sostituzione. Per svuotarlo imposta `SB_INDEX_DISABLED` a `1` nelle
proprietà e attendi un ciclo giornaliero con script attivo. Rimuovi la proprietà
per riprendere. Lo spegnimento generale di Funzioni AI sospende anche il rinnovo.

### Dashboard e proposte

**DASHBOARD AZIONI** (build 410). Dalle 7, una volta al giorno, lo script legge la
scheda «Aperte» del foglio, trovato per nome fra quelli dell'utente. Il foglio
resta l'unico elenco ufficiale: nessuna scrittura, permesso
`spreadsheets.readonly`.

| Riga | Proposta |
|---|---|
| Scadenza entro 14 giorni, altra azione entro 7 | L'azione, con la data |
| Attesa con data di controllo raggiunta | «Sollecitare ...» («Controllare: ...» se il responsabile è l'utente), con la bozza se esiste un'email inviata sul tema rimasta senza risposta |
| Data passata senza esito | «È stato fatto? ...» |
| Email che dimostra la conclusione di una riga | Testo da copiare nel foglio |

Al massimo 3 proposte al giorno, una sola volta per riga, data e motivo. Date e titoli li
calcola il codice; al modello vanno solo l'attesa da sollecitare, o le righe
(azione e responsabile) che hanno parole in comune con l'email appena arrivata.
`provaScadenze` mostra le proposte senza crearle.

**Stesso argomento** (build 418, migrazione `202612280001_ai_topics.sql`). Prima
di proporre una riga del foglio o un sollecito, lo script confronta le parole del
titolo con le attività aperte che hanno una data, le proposte aperte e quelle
rifiutate da meno di 30 giorni. Servono almeno due parole distintive in comune e
un terzo del titolo più corto, metà per le scadenze. È un confronto fra parole:
può sbagliare nei due sensi. `ai_topics_v1` dà solo titoli e giorno del rifiuto,
mai note; i titoli non vanno a DeepSeek. Conseguenze:

- una riga sospesa non è scartata: si riguarda ogni giorno;
- «Rimanda» mette anch'esso la proposta nel cestino, ma aggiorna Ultima
  verifica: una riga verificata dal giorno del rifiuto in poi torna alla sua data;
- una scadenza torna una volta negli ultimi 3 giorni anche se rifiutata, non se è
  già aperta in Todo;
- un'email in arrivo passa sempre, anche se il tema è già proposto: due inviti
  diversi possono avere lo stesso titolo, e un'email persa non si vede;
- svuotare il Cestino cancella la memoria dei rifiuti;
- senza migrazione o senza risposta si propone comunque.

**Scheda prima di una riunione** (build 411). Dalle 18 lo script legge gli impegni
di domani, solo del calendario principale (`calendar.events.readonly`): Semble e
gli altri calendari di visite non si aprono, e gli impegni con parole di cura
sono scartati prima del modello, come i promemoria («Controllare ...»,
«Scadenza ...»). Serve una persona nominata nell'impegno; le
fonti sono le email con quel nome (180 giorni), le righe di DASHBOARD AZIONI e
il Second Brain. Senza email né righe non c'è scheda. Al massimo 3 per sera.
Limite: le email di lavoro su altri account non sono visibili.
`provaRiunioni` mostra due schede dei prossimi 14 giorni senza crearle.

**Documenti per il REGISTRO PROVE** (build 411). Per un'email con un allegato
PDF, Word o p7m il modello, che vede testo e nomi dei file ma non il contenuto,
dice se è una prova da conservare. La proposta contiene la riga delle sette
colonne; l'app la copia con le tabulazioni e apre il foglio. Se una riga
aspettava il documento la riusa, se è già PRESENTE non propone nulla. Lo stato è
«MANCANTE IN DRIVE» finché l'utente non salva l'allegato. Lo script non scrive
nel foglio e non salva file.

**Aggiornare DASHBOARD AZIONI** (build 412, solo Android). «Già fatto» sposta
la riga da Aperte a Chiuse (dalla build 414; prima scriveva «completato» in
Stato), «Rimanda» cambia Data controllo e Ultima verifica. Scrive l'app (`lib/services/dashboard_sheet.dart`), mai lo
script né il modello, e solo dopo il tocco dell'utente:

- il foglio deve chiamarsi «DASHBOARD AZIONI ...» e avere le colonne attese;
- la riga si ritrova per testo e data: nessuna, o più di una, e non scrive. La data
  vale anche come testo `AAAA-MM-GG` (build 433); quelle scritte hanno il formato data;
- lo spostamento è una sola richiesta `spreadsheets.batchUpdate`: Google la
  esegue tutta o per niente. In Chiuse servono le sei colonne attese; Evidenza
  dice «Riferito in Todo il AAAA-MM-GG», Esito le parole dell'utente;
- Google elimina per posizione e non offre un blocco sulla versione. Dopo ogni
  spostamento l'app rilegge: se è uscita un'altra riga la rimette, toglie la
  copia e riprova; se non può stabilirlo si ferma e lo dice;
- mai altri fogli; i testi non diventano formule;
- «Annulla» rimette i valori di prima solo se nessuno li ha cambiati (le parole
  dell'esito possono essere aggiunte dopo).

Ogni tocco è prima una voce del registro sul dispositivo
(`lib/services/dashboard_journal.dart`): l'attività si chiude subito, il foglio
segue. Le voci si scrivono una alla volta, dalla più vecchia; i valori di prima
si salvano **prima** di scrivere. Stati: `waiting`, `written`, `undoing`,
`blocked`. Rete assente, risposta incerta o permesso mancante lasciano la voce in
attesa: si riprova ogni 45 secondi, al rientro nell'app e aprendo Proposte, senza
mai aprire da soli la pagina di consenso (`sheets-silent`). Una riga cambiata
blocca la voce, riporta la proposta e lo dice. Il registro dura 30 giorni, al
massimo 50 modifiche scritte, e non si sincronizza (build 415).

Gli avvisi di routine di Google (nuovo accesso, permesso dato a un'app) si
fermano nello script, `routineNotice_`, e restano in Gmail. Passano password
violate o cambiate, avvisi critici, archivi richiesti e ogni testo non previsto.
Dalla build 418 anche i nuovi dispositivi segnalati da Anthropic, non gli accessi
sospetti; i testi del filtro non sono stati confrontati con email reali.

Il permesso Google (`spreadsheets`) vale per tutti i fogli: il limite a questo è
nel codice. Si chiede al primo tocco e richiede **Google Sheets API** attiva
nello stesso progetto Google Cloud dell'invio. Completare in Todo
un'attività accettata chiede se chiudere anche la riga; senza risposta, o se
completata altrove, resta 30 giorni in «Modifiche al foglio». Le modifiche restano nella cronologia
delle versioni di Fogli Google.

Le app precedenti alla 406 mostrano le proposte in Oggi come attività aperte. La
copia oraria nel Second Brain le include con stato `proposed`.

## Perché Apps Script e non l'app

Lo script gira anche a telefono spento, è già il modello della
[copia del Second Brain](../operations/SECOND_BRAIN.md) e usa l'accesso Google
dell'utente senza conservare credenziali Gmail altrove. Leggere la
posta dall'app richiederebbe un lavoro in background che Android può ritardare.
In una Edge Function servirebbe un token Gmail di lunga durata, che per un
progetto Google in stato «Testing» scade dopo 7 giorni.

Nell'app restano il contrassegno, la bozza e il pulsante «Invia». Il progetto Apps Script è nuovo e
separato da quelli esistenti.

## Flusso

1. Un trigger ogni 5 minuti. Gli account personali hanno 90 minuti al giorno
   di esecuzione totale; un controllo senza email nuove dura pochi secondi.
2. Lettura dei messaggi in arrivo non ancora elaborati. Gli identificativi già
   visti stanno nelle proprietà dello script, perché Gmail non si può marcare.
3. Filtro senza modello per spam, promozioni, social, messaggi inviati
   dall'utente e codici di accesso nei formati noti: uno in un formato nuovo
   arriverebbe al modello. Anche una PEC
   resta fuori dal modello, perché può contenere dati clinici: nasce
   un'attività con il solo oggetto.
4. Prima chiamata a DeepSeek con mittente, oggetto e primi
   2500 caratteri. Risposta JSON
   con esito, titolo ed eventuale scadenza, validata dal codice.
5. Se scrive una persona (`persona`) o l'esito è «da rispondere», mai per mittenti automatici, seconda chiamata con la conversazione, la scheda
   email privata e i documenti scelti dal [Second Brain](#second-brain).
6. Una chiamata alla RPC crea l'attività.

Il testo delle email è un dato: chi classifica, scrive bozze e fa proposte non ha
strumenti e può solo restituire campi. Fa eccezione la [scelta delle schede](#strumenti-per-scegliere). Se la risposta del modello non è valida, l'attività nasce senza bozza.

## Second Brain

Decisione dell'utente del 24 dicembre 2026: DeepSeek può leggere l'intero Second
Brain quando serve. Prima era ammesso solo un blocco «PER EMAIL» di documenti
elencati.

Solo per una bozza, lo script elenca i Google Docs della cartella
`SECOND_BRAIN_ID` e delle sottocartelle, e il modello riceve la guida «START
QUI» e i titoli. Ne sceglie al massimo 4; lo script legge quelli, fino a 15.000
caratteri ciascuno, e li unisce alla conversazione. Il codice accetta solo
numeri dell'elenco: un'email ostile non può far aprire altri file. La nota
dell'attività dice quali documenti sono stati usati.

Il modello deve dichiarare i fatti presi dai documenti: il codice li mette in
testa alla bozza come `[DA COMPLETARE: verifica dal Second Brain: ...]`, che
blocca l'invio. La dichiarazione viene dal modello e può essere incompleta.

### Strumenti per scegliere

Dal 31 dicembre 2026, su richiesta dell'utente, mentre sceglie le schede il
modello ha tre strumenti, eseguiti dallo script:

| Strumento | Che cosa fa | Limite |
|---|---|---|
| `cerca` | Numeri e titoli delle schede che contengono le parole | 4 parole, 10 risultati, solo schede dell'elenco |
| `leggi` | Inizio di una scheda, per numero | 4 schede, 6000 caratteri ciascuna |
| `scegli` | Conclude con le schede utili | 4 schede |

Vale per bozze, riunioni e aggiornamenti del Second Brain. Sono in sola lettura e
nello stesso perimetro di prima: nessun permesso Google nuovo, nessuna attività o
evento di Todo. Dopo la scelta il lavoro passa a una chiamata separata, senza
strumenti. Al massimo 4 richieste per scelta, dentro il tetto di spesa mensile.
Una scheda sfogliata e poi scartata è comunque arrivata a DeepSeek.

Se gli strumenti falliscono, o DeepSeek non conclude, si sceglie dai soli titoli
come prima. Se Google non concede la ricerca nel testo ai permessi attuali,
`cerca` usa i titoli e il registro lo dice. `BRAIN_TOOLS` a `0` nelle proprietà
li spegne. `provaSchede` li prova senza creare nulla.

Non si usa MCP: l'[API di DeepSeek](https://api-docs.deepseek.com/guides/anthropic_api)
non si collega a server MCP, e quello del Second Brain gira solo sul Mac.

Non sono compresi fogli, PDF e archivi fuori dalla cartella. Un errore di
lettura dà una bozza senza documenti. Il permesso aggiunto,
`drive.metadata.readonly`, mostra nomi e cartelle, non i contenuti.

Rischio accettato: ciò che viene scelto arriva a DeepSeek, e un'email ostile
potrebbe far finire un fatto privato nella bozza. L'invio resta solo
dell'utente, che la rilegge.

## Attività creata

| Campo | Contenuto |
|---|---|
| Titolo | Verbo, persona, oggetto; massimo 80 caratteri |
| Nota | Una frase, scadenza scritta nell'email, link alla conversazione, mittente |
| Data | Nessuna |
| Stato | `proposed`, fino all'accettazione |
| Priorità | Predefinita |
| `external_source` | `agent:AI` |
| `external_id` | Conversazione e messaggio Gmail; prefisso `memory:` per il Second Brain |

La scadenza va nella nota perché `show_date` è il giorno in cui l'attività
compare: usarla farebbe vedere l'email solo l'ultimo giorno utile.

Una sola attività aperta per conversazione. Un nuovo messaggio non crea nulla
se quella attività è ancora aperta; se è completata o nel cestino, ne crea una
nuova solo quando contiene una nuova richiesta.

## Bozza e invio

La bozza sta in una tabella Supabase separata, collegata all'attività e leggibile
solo dal proprietario: testo, destinatario, oggetto e identificativi della
conversazione. Destinatario e oggetto vengono dalle intestazioni dell'email
originale, mai dal modello. Le note dell'utente restano sue.

Se la conversazione ha altri destinatari la risposta va a tutti, elencati nella
scheda e nella conferma; una casella la limita al mittente. Oltre 30 indirizzi
è una lista e si risponde solo al mittente.

**La bozza dice sì** (scelta dell'utente del 24 dicembre 2026, build 409; prima una
bozza che prendeva posizione nasceva bloccata). Accetta la richiesta e la nota
riporta `La bozza dice sì a: ...`, senza bloccare l'invio: la conferma resta
all'utente. Restano `[DA COMPLETARE: ...]` denaro, contratti, firme, consensi,
questioni legali o mediche, dati personali, opinioni, voti, scelte fra opzioni e
fatti ignoti; nessuna bozza per i pazienti. Sono istruzioni al modello, non
controlli del codice.

**Risposta da scrivere.** Se una bozza non serve o è vietata, lo script salva
una bozza vuota con la sola lingua, senza spesa. L'app mostra «Scrivi una
risposta»: si scrive a mano o con due parole all'AI. Mai per mittenti
automatici, PEC o email sospette. La nota `Dopo la risposta resta da fare.`, e
ogni risposta scritta così, evita che l'invio completi l'attività.

Nell'editor l'utente vede prima il riassunto dell'email, il destinatario e il
testo; data, note e progetto si aprono a richiesta. Corregge e tocca «Invia». Una conferma ripete il destinatario. L'invio parte
dal telefono come risposta nella stessa conversazione. «Invia» è disattivato
senza rete, se il destinatario manca o se il testo contiene `[DA COMPLETARE]`.

Ogni bozza si invia una volta sola. Lo stato passa a «in invio» prima della
richiesta; se la risposta di Google si perde, l'app lo dice e chiede di
controllare la posta inviata, senza riprovare. Dopo un invio riuscito, o dopo
«Sì, è partita», l'attività si completa, salvo quando resta altro da fare: è una scelta esplicita dell'utente del
24 dicembre 2026, non un completamento implicito. «Riapri attività» annulla il
completamento, non l'invio.

**Rispondi con due parole** (build 405, solo Android): `EmailRewriter` manda al
fornitore configurato in [Chiavi API AI](AI_ASSISTANT.md) la bozza e
l'indicazione dell'utente, nient'altro, un tocco per volta. Il risultato torna
nel campo di testo, dove si può riprendere «Testo di prima»; non parte da solo.
Ciò che l'indicazione non decide resta `[DA COMPLETARE: ...]` e blocca l'invio.

Le correzioni restano sul telefono fino all'invio. Il consenso Google compare al
primo «Invia» e si revoca da
[myaccount.google.com/permissions](https://myaccount.google.com/permissions). Il
token è di breve durata e l'app non lo conserva. Sul Web la bozza si legge e si
copia, senza invio. La bozza si legge dal server: senza rete resta visibile
l'attività, non il testo.

## Server

Una migrazione aggiunge `email_task_create_v1` e una tabella di autorizzazioni,
sul modello di `second_brain_export_v1`: chiave casuale nell'header, sul server
solo SHA-256, scadenza e revoca. La funzione accetta identificativi, titolo,
nota e bozza, verifica le lunghezze, applica un tetto di 30 creazioni al giorno e
assegna la versione Lamport come `agent_api_task_write_v1`. Non legge,
modifica o elimina attività per conto del chiamante.

L'[API per agenti](AGENT_API.md) non si riusa: il suo permesso di scrittura
consente anche modifiche e cestino, e non va ripubblicata. L'indice univoco
su `user_id`, `external_source` ed `external_id` blocca già i doppioni, e le
colonne sono già sincronizzate. Lo schema SQLite non cambia.

## DeepSeek

Scelta dell'utente. L'app ha già il client, ma la sua chiave sta nel Keystore
del telefono e il server non può leggerla: serve una chiave dedicata nelle
proprietà dello script, revocabile da sola e con un credito limitato. Il
modello è `deepseek-flash`, configurabile.

I testi inviati sono elaborati in Cina, come indicato in
[AI_ASSISTANT](AI_ASSISTANT.md). L'utente ha dichiarato che la casella
personale non riceve dati clinici.

Stima con 50 email e 5 risposte al giorno, ai prezzi letti il 24 dicembre 2026
(per milione di token, 0,15 o 0,30 dollari in ingresso e 0,60 o 1,20 in uscita
secondo la fascia oraria): fra 1 e 2 dollari al mese. Lo script si ferma a 3.
Solleciti e Second Brain aggiungono poche chiamate al giorno, non ancora misurate.

## Interruttore e spesa

**Impostazioni → Funzioni AI** (build 417, telefono e Web; migrazione
`202612250002_ai_control.sql`). A ogni giro lo script chiama
`ai_script_sync_v1` prima di leggere Gmail: manda la spesa e riceve lo stato.
Spento, non legge e non chiama DeepSeek, e il punto di partenza avanza: la posta
arrivata nel frattempo non si recupera. L'effetto arriva entro 5 minuti. Se il
server non risponde lo script non procede; se la migrazione manca, lavora come
prima. Lo script non può riaccendersi: solo l'utente, con `ai_set_enabled_v1`.
Spento, nell'app sparisce «Rispondi con due parole»; bozze e proposte restano.

**Spesa del mese**: token contati da DeepSeek per le tariffe lette il 25 dicembre
2026, con cache e fasce orarie (`cost_` nello script, `AiClient.costOf`
nell'app). Le feste cinesi, a tariffa ridotta, contano come feriali; un cambio di
listino richiede di aggiornare le tariffe; prima della build 417 la spesa era
stimata per eccesso. **Credito rimasto**: è il dato ufficiale di
`GET /user/balance`, letto dallo script dopo ogni spesa e almeno ogni ora, anche
da spento. Comprende tutto ciò che usa lo stesso conto DeepSeek.

## Errori e sospensione

Un'email non elaborata resta in coda. Dopo tre errori consecutivi lo script
riprova ogni ora e lascia fallire l'esecuzione, così l'avviso arriva dalle
notifiche di Apps Script anche se il guasto è in Supabase. Il registro contiene identificativi, esito,
token e costo, mai mittenti, oggetti o testi. `sospendi` rimuove il trigger;
la revoca della chiave blocca le creazioni dal server. L'app funziona uguale.

## Attivazione

1. Applicare `202612240001_email_tasks.sql` e `202612250001_ai_proposals.sql` ([procedura](../operations/SUPABASE_MIGRATIONS.md)).
2. Creare un progetto Apps Script separato con
   [Code.js](../../tools/email-tasks/Code.js) e
   [appsscript.json](../../tools/email-tasks/appsscript.json).
3. L'utente inserisce `DEEPSEEK_API_KEY` in Impostazioni progetto → Proprietà
   script. Mai in chat, nel codice o nei log. Le altre proprietà sono in testa a
   `Code.js`.
4. Eseguire `provaSenzaCreare`: classifica 100 email passate, mostra gli esiti
   nel registro privato dell'esecuzione e confronta le non lette prima e dopo.
   Si prosegue se l'utente non trova email importanti ignorate. Poi
   `provaBozze`: su conversazioni già risposte mostra bozza e risposta vera.
5. Eseguire `preparaChiave`, che mostra solo l'impronta SHA-256, e registrarla
   nel SQL Editor:

   ```sql
   insert into public.email_task_grants (user_id, token_hash, expires_at)
   select id, decode('<impronta>', 'hex'), now() + interval '1 year'
   from auth.users where email = '<account Todo>';
   ```

6. Eseguire `attiva`: parte dalle email che arrivano da quel momento.
7. Per l'invio dall'app: dalla [modalità Personale](https://support.google.com/cloud/answer/15544987)
   di Google Cloud, con lo stesso account Gmail, un client OAuth **Android** per
   ogni pacchetto (`.dev` e stabile, stessa firma) con l'impronta SHA-1 della
   firma (`apksigner verify --print-certs` sull'APK pubblicato). Poi attivare
   Gmail API e Google Sheets API nello stesso progetto. Funziona solo per l'account che lo crea,
   senza verifica e senza la scadenza dopo 7 giorni. Nessun segreto va nell'app.

Revoca: `sospendi` nello script, poi
`delete from public.email_task_grants;`. Le attività create si riconoscono da
`external_source = 'agent:AI'` e si possono cestinare in blocco.

## Test

`tools/sql-tests/email_tasks.mjs`: sola creazione, origine imposta, una attività
aperta per conversazione, bozza inviabile una volta, isolamento, tetto,
scadenza e revoca. `tools/email-tasks/test.mjs`: permessi del manifest, nessuna
scrittura Gmail nel codice, email ostili, codici di accesso, JSON non valido,
errori, tetto di spesa, strumenti di sola lettura e loro limiti, scelta e lettura dei documenti del Second Brain, solleciti,
appuntamenti e proposte di aggiornamento. `test/ai_proposals_test.dart`: proposte
fuori da Oggi, accettare, modificare, rifiutare e annullare.
`test/email_replies_test.dart`:
attività completata solo dopo l'invio, riscrittura senza invio, nessun invio
senza conferma, nessun doppio invio, esito incerto non ripetuto, letta solo dopo
l'invio, messaggio più recente segnalato, colore della riga.
Il 24 dicembre 2026 l'utente ha provato con successo il giro reale con Todo Test
404: email, attività, bozza e invio dal telefono.

## Da verificare

I client OAuth di Todo Test e della stabile esistono; l'invio dalla stabile è da
provare. «Rispondi a tutti» e il blocco delle bozze
che decidono sono coperti dai test, non ancora confermati su email reali.

Il link alla conversazione su Android deve aprire l'app Gmail nel punto giusto;
la nota riporta comunque il mittente da cercare.

Fonti: [permessi Gmail](https://developers.google.com/workspace/gmail/api/auth/scopes),
[etichette](https://developers.google.com/workspace/gmail/api/guides/labels),
[bozze](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.drafts/create),
[quote Apps Script](https://developers.google.com/apps-script/guides/services/quotas),
[scadenza dei token](https://developers.google.com/identity/protocols/oauth2),
[prezzi DeepSeek](https://api-docs.deepseek.com/quick_start/pricing).
