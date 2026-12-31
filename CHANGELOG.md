# Changelog

Cronologia delle modifiche distribuite, dalla più recente.

## 2.209.0 (build 435) · Todo Test · 31 dicembre 2026

- **DNA a fine visita**: quando finisce una visita Semble arriva «DNA?». Un tocco
  segna che il paziente non si è presentato, scartarla vuol dire che è venuto. Dopo il
  tocco c’è un minuto per annullare. Funziona ad app chiusa e senza rete.
- **DNA precedenti**: nel Calendario ⚑ segna le visite di chi è già mancato negli
  ultimi 12 mesi, secondo Semble o secondo te; le date sono nella scheda dell’evento,
  dove si può anche segnare o togliere una DNA.
- Todo non scrive le DNA in Semble. Restano sul telefono, senza nomi. Si spegne in
  Impostazioni → Semble.

## 2.208.1 (build 433) · Todo Test · 31 dicembre 2026

- Proposte: «Già fatto» e «Rimanda» riconoscono anche le righe di DASHBOARD AZIONI con
  la data scritta come testo. Prima comparivano come «La riga è cambiata o non c’è più».
- «Rimanda» scrive sempre una data leggibile, anche dove c’era testo.

## 2.208.0 (build 432) · Todo Test · 31 dicembre 2026

- Storico lavoro privato, «Esporta CSV»: un riepilogo con i mesi affiancati (visite e
  guadagno per tipo, pagatore, età, urgenza, tariffa ed esito) e il dettaglio. Comprende
  anche il mese in corso, segnato come provvisorio.
- «R» compare come Referral, senza pagatore indicato.

## 2.207.1 (build 431) · Todo Test · 31 dicembre 2026

- Storico lavoro privato: PLE conta fra le assicurazioni e chi non ha etichetta è
  «Self pay», anche nei mesi già salvati.

## 2.207.0 (build 430) · Todo Test · 31 dicembre 2026

- **Storico lavoro privato**: dalle 18 dell’ultimo giorno del mese l’app salva da
  sola il guadagno stimato, diviso per tipo di visita, durata, età, pagatore
  (assicurazione per nome quando Semble la indica), esito e tariffa. Dal giorno 2
  lo aggiorna con i dati definitivi e recupera i mesi mancanti, fino a tre.
- Si apre da Stima lavoro privato → Storico, con esportazione CSV. Resta sul
  telefono e nei backup, senza date delle visite né dati dei pazienti.

## 2.206.1 (build 429) · Todo Test · 31 dicembre 2026

- Calendario e Stima lavoro privato: una prenotazione che in Semble non ha più
  un medico assegnato non compare più tra le tue visite.

## 2.206.0 (build 428) · Todo Test · 31 dicembre 2026

- Calendario: una visita annullata o spostata in Semble non resta più visibile
  fino all’aggiornamento di Google. Appena l’app legge Semble con la chiave, la
  vecchia copia sparisce e l’annullata compare barrata.
- Nuovo avviso **Cancellazioni tardive Semble**: una notifica quando una visita
  viene annullata oltre il termine della clinica, cioè a meno di 24 ore o dopo
  le 14 del venerdì per il lunedì (ora di Londra). Se l’ora esatta non è certa,
  invita a controllarla in Semble. Si spegne in Impostazioni → Semble.

## Copia oraria del Second Brain · 31 dicembre 2026

La copia diventa un file di testo su Drive: il documento Google, riscritto ogni ora,
era diventato troppo lento da caricare e gli aggiornamenti fallivano
([dettagli](docs/operations/SECOND_BRAIN.md#copia-oraria)). L’app non cambia.

## Script delle email · 31 dicembre 2026

Per bozze, riunioni e aggiornamenti DeepSeek può cercare nelle schede del Second
Brain e sfogliarle prima di sceglierle, in sola lettura
([limiti](docs/architecture/EMAIL_TASKS.md#strumenti-per-scegliere)). L’app non cambia.

## 2.205.0 (build 427) · 30 dicembre 2026

- Calendario: sigle anche per le valutazioni («ADHD 75», «ASD 60»).
- In Prossime le attività ricorrenti hanno «↻» accanto al titolo; la regola
  completa resta aprendo l’attività e negli altri elenchi.

## 2.204.0 (build 426) · Todo Test · 30 dicembre 2026

- Calendario: il giorno si legge intero («Gio 31 dic») e un periodo a cavallo di
  due mesi li nomina entrambi («Dic / Gen»).
- Nelle griglie a più settimane le visite hanno una sigla con i minuti: «FU 15»,
  «PV 60», «PV 90 C&A», «FU 15 urg». Il titolo intero resta nel giorno.
- Le prenotazioni appena lette da Semble hanno subito il titolo breve
  («Follow-up 15'»), come la copia Google.
- Le descrizioni negli elenchi mostrano tutte le righe, fino a 20 (erano 6).
- «Nuova attività» dice in quale giorno finirà prima di scrivere; il campo di
  ricerca dice solo «Cerca».

## 2.203.0 (build 425) · Todo Test · 30 dicembre 2026

**Stima lavoro privato** si apre dalla barra in alto di Oggi, non più dalle
Impostazioni. Riaprendola si vede subito l’ultima stima mentre arrivano i dati
nuovi. Le pagine delle prenotazioni Semble si leggono insieme, non più una dopo
l’altra. Senza rete resta l’ultima stima fatta con Semble, con l’avviso.

## 2.202.0 (build 424) · Todo Test · 30 dicembre 2026

**Stima lavoro privato** conta gli appuntamenti ASD da 60 minuti del vecchio
percorso, £138 ciascuno. Quelli del nuovo percorso, prenotabile dal 7 dicembre,
restano senza prezzo finché la tariffa non è definita.

## 2.201.1 (build 423) · Todo Test · 30 dicembre 2026

**Stima lavoro privato**: tolte le visite senza conferma, perché la clinica non
segna gli arrivi in Semble e l’elenco le conteneva tutte. Gli importi interi
non mostrano più i decimali e **Aggiorna** resta sopra la barra di sistema.

## 2.201.0 (build 422) · Todo Test · 30 dicembre 2026

**Stima lavoro privato** più leggibile: maturato, previsto a fine mese e una
sola tabella con visite svolte, future e importo per tipo. Una riga chiusa
riassume DNA, cancellate, visite senza conferma e senza prezzo; al tocco
mostra date e importi. Le prenotazioni cancellate in Semble escludono anche
la loro copia nel calendario heydoc. Restano fuori quelle con il pagamento
online in attesa o fallito.

## 2.200.1 (build 421) · Todo Test · 29 dicembre 2026

Aggiornate dieci dipendenze compatibili con la versione di Flutter del
progetto. In Calendario, Todo continua a creare il calendario locale solo
su richiesta e a riutilizzarlo nelle operazioni successive. Restano invariati
lo schema dei dati e il funzionamento di Oggi.

## 2.200.0 (build 420) · Todo Test · 28 dicembre 2026

**Contesto** suggerisce fino a tre schede del Second Brain quando apri
un’attività, anche in Inbox. I suggerimenti cambiano con il titolo e restano
nascosti quando mancano corrispondenze sufficienti. La ricerca è locale,
funziona offline e non usa AI. La scheda già collegata al progetto compare
una sola volta.

La migrazione `202612280003_card_index.sql` e lo script `email-tasks`
aggiornato sincronizzano ogni giorno [titoli e ID delle schede ammesse](docs/architecture/EMAIL_TASKS.md#indice-per-contesto).
I contenuti dei documenti restano fuori dall’indice.

## 2.199.0 (build 419) · Todo Test · 28 dicembre 2026

**Scheda Second Brain** nel menu del progetto permette di collegare, sostituire
o scollegare un documento Google Docs. Puoi aprirlo dal progetto e dalle sue
attività. Il collegamento si sincronizza ed è incluso nel backup JSON.
Il ripristino rispetta le modifiche e le rimozioni già registrate sul dispositivo.

## Lato server, 28 dicembre 2026

- **Pubblicazione con un comando**: `make server-plan` mostra le differenze con
  Supabase e Google, `make server-deploy` pubblica quel piano e lo verifica
  ([procedura](docs/operations/SERVER_DEPLOY.md)). Nessuna modifica all'app.
- **Archivio mensile del Second Brain**: migrazione
  `202612280002_second_brain_archive.sql` e script Google per un documento privato
  con le attività concluse negli ultimi 12 mesi, senza note. Nessuna modifica
  all'app ([procedura](docs/operations/SECOND_BRAIN.md)).

## 2.198.0 (build 418) · Todo Test

- **Meno proposte ripetute**: foglio e solleciti non ripropongono un tema già
  aperto in Todo o rifiutato negli ultimi 30 giorni, anche con un altro titolo.
  «Rimanda» vale come prima; una scadenza rifiutata torna una volta negli ultimi
  3 giorni. Richiede la migrazione `202612280001_ai_topics.sql` e lo script
  Google aggiornato.
- Gli avvisi di nuovo dispositivo di Claude restano in Gmail; bandi e richieste
  di disponibilità non generano più una riga per il REGISTRO PROVE.

## 2.197.0 (build 417) · Todo Test

- **Impostazioni → Funzioni AI**: un interruttore accende e spegne la lettura
  delle email, le proposte e «Rispondi con due parole», dal telefono e dal Web.
  Le proposte già create restano. Alla riaccensione si riparte dalle email
  nuove. Richiede la migrazione `202612250002_ai_control.sql`.
- Nella stessa pagina: spesa del mese e del mese prima, dai token contati da
  DeepSeek, e credito rimasto dichiarato da DeepSeek.

## 2.196.0 (build 416) · Todo Test

- **Calendario sul Web fino a 24 mesi** invece di 90 giorni. Con moltissimi
  eventi (oltre 3.500) la copia finisce prima, sempre a giorni interi. Anche il
  documento privato del Second Brain riceve lo stesso intervallo.
- La vista a settimana arriva a due anni.

## 2.195.0 (build 415) · Todo Test

- **«Già fatto» con un tocco**: la riga si chiude subito; nel messaggio ci sono
  «Annulla» e «Aggiungi dettagli», per scrivere com'è andata solo se serve.
- **Anche senza rete**: il tocco vale subito e il foglio si aggiorna da solo
  appena la connessione torna, anche se nel frattempo l'app si chiude.
- **Controllo dopo ogni spostamento**: se qualcuno modifica il foglio nello
  stesso istante, l'app se ne accorge e rimette a posto la riga sbagliata.
- In cima a Proposte una frase dice se il foglio aspetta qualcosa; se è tutto a
  posto non si vede. Gli errori portano ad «Apri foglio».
- Le finestre di Proposte non finiscono più sotto i tasti del telefono.

## 2.194.0 (build 414) · Todo Test

- **«Già fatto» archivia la riga**: in DASHBOARD AZIONI passa da Aperte a Chiuse
  con data, esito ed evidenza «Riferito in Todo il …». «Annulla» la riporta
  com'era, nello stesso punto.
- **Attività spuntate in Oggi**: se vengono dal foglio, l'app chiede se chiudere
  anche la riga. Quelle senza risposta restano in «Modifiche al foglio».

## 2.193.0 (build 413) · Todo Test

- **Annullare con calma**: in Proposte, il menu in alto ha «Modifiche al foglio»,
  con ciò che l'app ha scritto in DASHBOARD AZIONI negli ultimi 30 giorni e
  «Annulla» accanto a ogni riga. I valori di prima si salvano prima di scrivere:
  non si perdono se la rete cade o l'app si chiude.
- «Annulla» dice sempre com'è andata.
- Script: gli avvisi di Google su nuovi accessi e permessi alle app non
  diventano più proposte. Password violate e avvisi critici sì. `provaProposta`
  crea una proposta da una riga «TEST» del foglio, per provare i pulsanti.

## 2.192.0 (build 412) · Todo Test

- **«Già fatto» e «Rimanda»** sulle proposte che vengono da DASHBOARD AZIONI:
  dopo la conferma l'app aggiorna quella riga del foglio, con Annulla. Se la
  riga è cambiata non scrive nulla.
- Queste proposte mostrano una volta sola il testo intero dell'azione.

## 2.191.0 (build 411)

- **Scheda prima di una riunione**: la sera prima, in Proposte, tema, cose in
  sospeso e domande utili. Si legge con un tocco e si toglie con un altro. Solo
  incontri di lavoro del calendario principale, mai visite.
- **Documenti per il REGISTRO PROVE**: un allegato da conservare diventa una riga
  pronta, da incollare con «Copia e apri».

## 2.190.0 (build 410) · Todo Test

- **Quattro icone in basso**: Oggi, Prossime, Proposte e Calendario. Progetti è
  nel menu in alto a destra, con la freccia per tornare indietro. Sullo schermo
  largo resta nella barra laterale.
- **Scadenze in Proposte**: ogni mattina lo script legge il foglio DASHBOARD
  AZIONI e propone al massimo tre mosse: ciò che scade, le attese da sollecitare
  e le date passate senza esito. Non scrive mai nel foglio.
- Un'email che chiude una riga del foglio propone il testo da copiare.

## 2.189.0 (build 409)

- **Una bozza per chiunque scriva di persona**, anche quando chiede di fare
  qualcosa. Di norma la bozza dice sì, la nota dice a che cosa, e si corregge
  prima di «Invia». Denaro, firme, dati personali e pazienti restano esclusi.
- Alle altre email si può rispondere con «Scrivi una risposta».
- «Accetta» diventa «Aggiungi a Oggi»: non manda nulla a nessuno.
- Se dopo la risposta resta qualcosa da fare, l'attività passa in Oggi invece di
  completarsi.

## 2.188.0 (build 408)

Stabile con le build 406 e 407: sezione Proposte, solleciti, appuntamenti e
aggiornamenti del Second Brain.

- In Oggi la scadenza delle attività nate dall'AI apre la riga: prima poteva
  finire tagliata.
- In Proposte una riga spiega i gesti, finché non la si chiude.

## 2.187.0 (build 407) · Todo Test

- **Proposte più snelle**: si scorre a destra per accettare e a sinistra per
  rifiutare, sempre con «Annulla». Resta un solo pulsante per scheda.
- Tenendo premuta una proposta si sceglie il giorno: domani, lunedì, il giorno
  della scadenza o un altro. Lì ci sono anche «Modifica» e «Rifiuta».
- La scadenza è accanto al titolo e le proposte più urgenti stanno in cima. Vale
  per le email lette dallo script aggiornato. I solleciti hanno una clessidra.
- In Oggi luce, telecomando e Impostazioni sono nel menu in alto a destra.
- Il testo delle attività è allineato anche con la banda colorata.

## 2.186.0 (build 406) · Todo Test

Nuova sezione **Proposte**, accanto a Oggi e Prossime, con il numero di quelle in
attesa. Tutto ciò che crea l'AI dalle email nasce lì e non compare in Oggi finché
non lo si accetta. Ogni proposta si accetta, si modifica o si rifiuta; ogni
scelta si può annullare.

- **Solleciti**: per un'email inviata e rimasta senza risposta, un promemoria già
  scritto. Parte solo con «Invia» e conferma.
- **Appuntamenti**: giorno e ora letti dall'email, con «Libero» o «Occupato»
  secondo il calendario del telefono; l'evento si apre già compilato.
- **Second Brain**: il testo da aggiornare, prima e dopo. «Copia e apri» copia il
  testo e apre il documento; l'app non lo modifica.
- In Oggi le attività nate dall'AI occupano una riga in meno.

Richiede la migrazione `202612250001_ai_proposals.sql` e lo script aggiornato.

## 2.185.0 (build 405)

Le email importanti diventano attività con una bozza di risposta, che si invia
dall'app dopo una conferma.

- **Rispondi con due parole**: si scrive o si detta la decisione («sì, dopo il
  10») e l'AI riscrive la bozza. Serve la chiave in Impostazioni → Avanzate →
  Chiavi API AI. Partono solo la bozza e l'indicazione.
- Dopo «Invia» l'attività si completa e si chiude da sola, con «Riapri
  attività». Se l'invio non riesce o non è confermato resta aperta.
- Schermata più leggera: riassunto, bozza senza cornici e «Invia». Data, note e
  progetto si aprono con un tocco; la tastiera non compare da sola. Gli errori
  di invio si leggono nella scheda.

## 2.184.2 (build 404) · Todo Test

La risposta a un'email con più destinatari va a tutti, mostrati nella scheda e
nella conferma. Una casella permette di rispondere solo al mittente.

## 2.184.1 (build 403) · Todo Test

Una bozza con «[DA COMPLETARE: ...]» non si può inviare: prima era bloccata solo
la forma senza spiegazione. Il controllo vale anche nel servizio di invio.

## 2.184.0 (build 402) · Todo Test

Email e attività, non ancora attivo. Uno script Google in sola lettura può
creare attività dalle email importanti, contrassegnate «da AI» con una banda
turchese. L'editor mostra la bozza di risposta: si corregge e parte solo con
«Invia» e conferma, dal telefono. Dopo l'invio, e solo allora, la conversazione
risulta letta in Gmail. Nuova migrazione server `202612240001`.

## 2.183.0 (build 401)

Salute dati è un riepilogo: «Tutto a posto» oppure solo ciò che richiede
un'azione. Le altre voci sono in «Dettagli». Tolta la riga «Preferenze
precedenti».

Ricorrenze su due dispositivi. Se un completamento è annullato su un
dispositivo e rifatto offline sull'altro, la serie conserva la prossima data;
nei casi più intrecciati compare fra le «Ricorrenze interrotte» invece di
sparire. Cestinare la prossima data continua a chiudere la serie.

Sincronizzazione. Un'occorrenza in conflitto con una già sul server non ferma
più lo scaricamento di tutte le altre modifiche.

Archiviato lo sportello «Da approvare»: codice e test restano, ma la funzione
è spenta e la sua migrazione, mai applicata, non è più segnalata come
mancante. Nessuna migrazione server.

## 2.182.0 (build 400) · Todo Test

Ricorrenze. Una serie non finisce più in silenzio: se la prossima data è già
stata usata si passa alla successiva, e «dopo il completamento» si può
ripetere più volte nello stesso giorno. Completamento e prossima data sono
salvati insieme. Completare e annullare più volte lascia una sola attività
aperta. Il giorno della serie (per esempio il 31) è registrato e condiviso
fra i dispositivi: resta lo stesso dopo lo svuotamento del cestino, e
l'etichetta dice sempre la regola applicata. Una ricorrenza creata da una
versione più recente è rifiutata con un avviso, non persa.

Salute dati mostra «Ricorrenze interrotte» quando una serie completata non ha
una prossima data: per ognuna si sceglie «Riprendi» o «È conclusa».

Sincronizzazione. Una modifica fatta sul Web dopo completamenti annullati
offline sul telefono arriva sempre. Le attività si inviano a sei per volta
(60 modifiche a 100 ms di latenza: da 7,1 a 1,7 secondi in simulazione). Le
preferenze condivise si rileggono da sole dopo un errore. Lo storico locale
scrive due righe per modifica invece di quattro.

Calendario. Sul Web, oltre 200 richieste restano visibili le più recenti; un
cambio del solo link di una riunione aggiorna la copia Web. Le regole Semble
ogni N giorni o settimane restano corrette dopo il cambio dell'ora.

Inserimento rapido. «29 febbraio» aspetta l'anno bisestile, «ogni quinto
lunedì» parte da un mese che ne ha cinque, «ogni 0 giorni» non crea una
regola non valida.

Avvio. Un database occupato si attende fino a cinque secondi; se non si apre
compare «Riprova». Tolto l'avviso quotidiano «Diagnostica prestazioni
disponibile». Schema SQLite 12: stato interno separato dalle preferenze.
Nessuna migrazione server.

## 2.181.0 (build 399) · In preparazione

Rimossa Riorganizzazione suggerita da Oggi. Le attività salvate e le chiavi
configurate restano intatte. Le build Android da terminale usano una JVM
temporanea, al massimo tre worker Gradle e la cache su disco.

## 2.180.0 (build 398) · Todo Test

Riorganizzazione suggerita esamina insieme le attività selezionate nei
prossimi tre mesi, inclusi i progetti. Si può approvare separatamente il
giorno suggerito. Anteprima e storico delle ultime 100 stime di costo locali.

## 2.179.0 (build 397) · Todo Test

Android aggiunge «Riorganizzazione suggerita» in Oggi con DeepSeek,
anteprima dei dati e conferma separata di titolo, priorità e progetto.

Corretto il calcolo dell'ultima domenica e degli eventi di più giorni al
cambio dell'ora. Inserimento rapido accetta anche «ogni ultima domenica».
Nel tema scuro il velo sugli eventi conclusi è più leggero. Oggi carica
attività ed eventi in parallelo. La ricerca Web scorre tutte le pagine
prima di ordinare i 30 risultati. La sincronizzazione delle preferenze
legge tutte le chiavi con la stessa data prima di avanzare il cursore.
Nessun cambio di schema o ricalcolo automatico delle ricorrenze salvate.

## 2.178.0 (build 396) · Giorno con le visite una per una

Nel Giorno le visite consecutive non si raggruppano più: ognuna è un evento
a sé, con il suo orario, e si apre direttamente. Il blocco di visite resta
nelle viste a 2, 3 e 4 settimane, dove il tocco apre il giorno. Nessun
cambio di schema.

## 2.177.0 (build 395) · Calendario: 2, 3 e 4 settimane, visite leggibili

Tolte le viste 3 giorni e Settimana; torna la vista 3 settimane accanto a
2 e 4. Chi aveva scelto 3 giorni o Settimana si ritrova in 4 settimane.
Nelle griglie a più settimane le visite raggruppate sono solo testo (orari
nel colore del calendario e numero di visite), senza il riquadro verde.
Nel Giorno il blocco delle visite ha una linea sottile a ogni inizio e fine
di visita, in proporzione all'orario. Nessun cambio di schema.

## 2.176.0 (build 394) · Visite raggruppate nel verde normale

Nel Calendario i blocchi che raggruppano più visite usano lo stesso verde
delle visite singole (fondo, bordo sottile e testo), in tema chiaro e scuro,
invece del filo verde scuro a sinistra e degli orari in verde scuro.
Nessun cambio di schema.

## 2.175.0 (build 393) · Todo Test

Le viste a tre giorni, settimana e più settimane condividono la navigazione
e i tentativi di lettura. Il dettaglio evento apre direttamente la scheda
e riusa le righe di menu. Gli editor condividono la gestione della bozza
quando il testo torna allo stato iniziale. Sincronizzazione, backup e fasce
Semble riusano le regole comuni. Nessuna migrazione o nuova funzione.

## 2.174.0 (build 392) · Semplificazioni interne

Giorno e settimana condividono il disegno dei blocchi e del trascinamento.
L’editor riusa i pulsanti degli orari e la pulizia della bozza dopo il
salvataggio. Un solo elenco di notifiche Realtime per tabella conserva
anche gli ID senza versione. Controlli condivisi per progetti e sezioni,
navigazione delle Impostazioni, legenda e disegno delle fasce Semble.
Nessun cambio di schema, comandi o frequenze di aggiornamento.

## 2.173.0 (build 391) · Impostazioni e messaggi

Cestino e Senza data condividono intestazione e stato vuoto. Nel Cestino
un solo componente mostra le tre categorie, con ripristino distinto per
attività, progetti e sezioni. Impostazioni e Avanzate usano la stessa
impaginazione. I messaggi semplici con pulsante di chiusura sono definiti
in un solo punto. Nessun cambio di schema o di azioni disponibili.

## 2.172.0 (build 390) · Calendario sempre aggiornato, navigazione sul Web

Col Calendario aperto l'app chiede a Google di sincronizzare ogni 3 minuti e
rilegge gli eventi, poi ancora 30 secondi dopo; si ferma uscendo dal
Calendario o dall'app, quindi nessun consumo in background. Il trascinamento
in basso forza subito la sync con Google anche se ne è appena partita una.
Sul Web e sugli schermi larghi compaiono le frecce ‹ › accanto al mese e il
pulsante «Oggi»; ← → e PagSu PagGiù cambiano periodo, T torna a oggi.
Nessun cambio di schema.

## 2.171.0 (build 389) · Ore Semble aperte sempre visibili

Nel Calendario le ore aperte in Semble ma non offerte come slot
prenotabili (già prenotate, tempo amministrativo, impostazioni di
prenotazione) compaiono in verde più tenue invece di restare vuote; il verde
pieno resta per gli slot prenotabili e le righe grigie per i blocchi. La
legenda in Impostazioni → Semble distingue «Prenotabile» e «Aperto, non
prenotabile». Nessun cambio di schema e nessuna scrittura su Semble.

## 2.170.0 (build 388) · Moduli indipendenti

Schermate separate dalla shell, letture Todo locali, invio e ricezione
indipendenti, Calendario Android e Web con un contratto comune.
Gli editor possono salvare nuovamente dopo un errore di scrittura della bozza.
Nessun cambio di schema. Indice locale con `make context`.

## 2.169.0 (build 387) · Ancora più snella

Nessun cambiamento visibile.

- Documentazione: architettura, editor, backup, pianificazione,
  prestazioni e telecomando descrivono il funzionamento attuale; HANDOFF e
  STATUS senza doppioni; i report di misura datati restano su GitHub al
  commit `258e1a5`. Ancore interne corrette.
- Codice: un solo dialogo di conferma (`confirmAction`) al posto di
  diciassette copie; icone dell'intestazione del Calendario, viste a 3 e
  7 giorni, chiusura dell'editor dopo il salvataggio, nomi italiani di
  giorni e mesi, calendari visibili (`AgendaVisibility`) e azzeramento di
  Semble scritti una volta sola.

## 2.168.0 (build 386) · Codice e documentazione più snelli

Nessun cambiamento visibile.

- Documentazione: AGENDA, SEMBLE e sincronizzazione descrivono il
  funzionamento attuale invece della storia build per build; i quattro
  documenti di sincronizzazione sono uno solo; tolti l'archivio di
  changelog e stati e tre script manuali non più usati. Le versioni tolte
  restano su GitHub al commit `258e1a5`.
- Calendario: le parti comuni delle griglie orarie (creazione su spazio
  libero, posizione dei blocchi, ore compresse, linea di ora) stanno in
  `agenda_grid_parts.dart`; le letture di `app_settings` passano tutte da
  `LocalSettings`.
- Telecomando e luce: ponte Android e client più corti, stessi comandi.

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

## Versioni precedenti

Le voci fino alla build 379 e gli archivi mensili sono stati tolti il
13 dicembre 2026: restano nella cronologia git di questo file e
nell'[archivio al commit `258e1a5`](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/archive/changelog).
