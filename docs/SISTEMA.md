# Il sistema: Second Brain, Todo e calendari

Punto unico per capire come i pezzi stanno insieme e dove vanno. I dettagli tecnici
restano nei contratti collegati, lo stato nelle [release](../STATUS.md), i compiti
pronti in [TODO_NEXT](../TODO_NEXT.md). Aggiornato il 28 dicembre 2026.

Il repository è pubblico: qui niente identificativi di documenti, contatti o dati
personali.

## In breve

**Second Brain** (Google Drive) contiene ciò che sai: progetti, aree, decisioni,
prove. **Todo** contiene ciò che fai adesso. Il **Calendario di Todo** riunisce ciò
che ha un orario. L'**AI** legge le email e propone; decide sempre l'utente.

```mermaid
flowchart LR
  G[Google Calendar] <--> T[Todo sul telefono]
  M[Microsoft 365: KCL, SLaM] --> T
  S[Semble] <--> T
  T <--> B[(Supabase)]
  B <--> W[Todo sul Web]
  B -->|copia oraria e archivio mensile| D[Second Brain su Drive]
  E[Gmail personale] --> A[Script Google con DeepSeek]
  D --> A
  A -->|proposte| B
  T -->|azioni approvate| D
```

## Chi comanda su cosa

Ogni fatto ha una sola fonte. Il resto è copia o collegamento.

| Informazione | Fonte | Le altre sedi |
|---|---|---|
| Azioni, attese e scadenze con priorità | Foglio DASHBOARD AZIONI (D08) | Todo riceve proposte |
| Passi esecutivi di breve periodo | Todo, SQLite sul dispositivo | Supabase replica, Drive ha copie |
| Conoscenza, stato di progetti e aree | Schede del Second Brain | Lo script le legge, l'app non le modifica |
| Decisioni | REGISTRO DECISIONI | |
| Eventi | Il calendario che li ospita | Todo li riunisce, il Web ne ha una copia |
| Visite e disponibilità dello studio | Semble | Todo le mostra e può bloccare fasce |
| Email | Gmail | Todo ha riassunto e bozza |
| Codice e documentazione tecnica | GitHub | |

Per l'uso quotidiano il calendario principale è quello di Todo; Google Calendar è di
supporto e conserva gli eventi personali.

## Le connessioni di oggi

| Da | A | Come e quando | Limite |
|---|---|---|---|
| Todo telefono | Todo Web | Supabase, subito quando c'è rete | [Sincronizzazione](architecture/TODO_SYNC_AND_HISTORY.md) |
| Google e Microsoft 365 | Todo | Calendario di Android, all'apertura e ogni 3 minuti mentre è visibile | SLaM arriva solo come libero o occupato ([Calendario](architecture/AGENDA.md)) |
| Todo telefono | Calendario Web | Copia su Supabase, senza note | Le modifiche dal Web le applica il telefono |
| Semble | Todo | API, con riserva iCal e calendario Google ogni 30 minuti | [Semble](architecture/SEMBLE.md) |
| Todo | Semble | Blocco di una fascia, solo con un tocco | Nessuna modifica di visite o pazienti |
| Gmail personale | Todo, Proposte | Script ogni 5 minuti, con DeepSeek | Mai invii automatici; caselle di lavoro escluse ([Email](architecture/EMAIL_TASKS.md)) |
| Second Brain | Bozze e schede riunione | Lo script sceglie al massimo 4 documenti | Il testo scelto arriva a DeepSeek |
| DASHBOARD AZIONI | Todo, Proposte | Una volta al giorno | Al massimo 3 proposte al giorno |
| Todo | DASHBOARD AZIONI | «Già fatto» e «Rimanda», con un tocco | Solo Android; annullabile |
| Todo, attività aperte ed eventi | Second Brain | [Copia oraria](operations/SECOND_BRAIN.md) | Sola lettura, senza note |
| Todo, attività concluse | Second Brain | [Archivio mensile](operations/SECOND_BRAIN.md), il giorno 2 | Sola lettura, ultimi 12 mesi |
| Email con un fatto duraturo | Schede del Second Brain | Proposta «Copia e apri» | L'utente incolla a mano |

## Contesto nelle attività (build 420)

Oggi e Calendario sono i punti di ingresso prioritari. Aprendo un'attività,
anche senza progetto, l'editor cerca nel [catalogo locale](architecture/EMAIL_TASKS.md#indice-per-contesto)
fino a tre schede. Confronta parole intere del titolo, ignorando accenti, date
numeriche e parole comuni. Una sola parola richiede almeno sei caratteri o
una sigla maiuscola di 3-5 lettere nella scheda, e deve identificarne una sola.
Prevalgono più corrispondenze, poi il titolo con meno parole significative.
Il documento già collegato al progetto non compare fra i suggerimenti.
La ricerca non salva abbinamenti, non legge note o documenti e non usa AI.
Gli eventi del Calendario non cambiano.

## Che cosa manca

Una scheda non mostra ancora le attività aperte o concluse. Un fatto nuovo si riporta a mano. Le azioni vivono in due posti, il foglio e
Todo, collegati ma separati. Appuntamenti, attività e schede sullo stesso tema non si
richiamano. Le caselle di lavoro restano fuori per scelta.

## Regole che non cambiano

1. Fondere significa collegare, non copiare tutto ovunque.
2. Todo funziona subito e senza rete.
3. L'AI propone, l'utente approva. Nessun invio, evento o modifica a una scheda parte da solo.
4. Nessun identificativo di pazienti fuori dai sistemi clinici (D09).
5. Ogni passo è utile da solo e si può annullare.
6. Prima di aggiungere un pezzo si guarda se quelli esistenti sono usati.

## Piano di integrazione

Punto di arrivo, voluto dall'utente il 28 dicembre 2026: quello che sai e quello che
devi fare si leggono e si aggiornano come un unico sistema. Ogni aggiornamento
dovrebbe avvicinare a questo risultato, senza allargare il proprio compito.

La prima tappa è in prova nella build 419. Il collaudo degli archivi mensili
prosegue separatamente. Le tappe successive richiedono consenso. Prima di
estendere le integrazioni si valuteranno attese e date di controllo in Todo
per semplificare la gestione delle azioni. D08 resta in vigore.

| Tappa | Che cosa cambia per te | Dipende da |
|---|---|---|
| 0. Fondamenta | Copie, proposte, foglio, pubblicazione con un comando | Fatta |
| 1. Collegamento | Ogni progetto di Todo punta alla sua scheda: un tocco la apre | Link Google Docs inserito a mano |
| 2. Vista per scheda | Aperte, ferme e concluse di un tema, insieme | Tappa 1 usata per qualche settimana |
| 3. Ritorno alla scheda | Chiudi un'attività, rivedi una riga già pronta e l'app la scrive | Tappa 2; permesso Google di scrittura |
| 4. Un solo elenco | Todo e DASHBOARD AZIONI senza doppioni | Decisione dell'utente su D08 |
| 5. Calendario collegato | Dall'evento a scheda e attività; sposti e annulli da Todo | Tappa 1 |
| 6. Una sola domanda | «A che punto sono con…?» cerca in schede, attività e calendario | Tappe 1 a 5; scelta sulla privacy dell'AI |

### Tappa 1: collegamento manuale (build 419)

Nel menu del progetto scegli «Scheda Second Brain» e incolla il link Google
Docs. Il pulsante nel progetto e l'icona accanto al progetto nell'editor aprono
lo stesso documento. Spostando un'attività cambia anche la scheda disponibile.
Le sezioni usano quella del progetto. Nessuna eccezione per attività o serie.

La [preferenza condivisa](architecture/TODO_SYNC_AND_HISTORY.md#preferenze-condivise)
conserva solo l'ID del documento. Il backup JSON la include. Il ripristino rispetta
collegamenti e rimozioni già registrati sul dispositivo. «Scollega» rimuove solo
il riferimento. La modifica è locale anche senza rete. Google gestisce accesso
e disponibilità del documento quando lo apri. Todo verifica il formato del link,
senza interrogare Drive. Nessuna modifica agli archivi, ai permessi o al server.

### Tappe 2 e 3

«Ferma» significa aperta, senza data o con data passata, e senza modifiche da 30 giorni.
La scrittura riusa il modello del foglio: testo mostrato prima, registro sul telefono,
rilettura dopo, «Annulla». Se il punto da cambiare non si ritrova, non si scrive.

### Tappa 4: la decisione da prendere

Oggi vale D08: l'elenco ufficiale è il foglio e Todo contiene solo i passi brevi. Le
strade sono tre: lasciare così; far diventare Todo la fonte e il foglio una vista
generata; lasciare il foglio come fonte e Todo come sua interfaccia.

Raccomandazione tecnica, non adottata: **Todo come fonte**, perché funziona offline,
ha già storico e annullamento ed evita una scrittura fragile per posizione. Prima
servono in Todo i campi che oggi ha solo il foglio: responsabile o attesa, data di
controllo, evidenza. Il passaggio richiede una copia del foglio, un periodo di
confronto e l'aggiornamento di D08.

### Tappe 5 e 6

L'evento si collega con lo stesso meccanismo delle attività. Spostare e annullare parte
sempre dal Calendario di Todo, solo dove l'utente è l'organizzatore. L'ulteriore
aggregazione dei calendari KCL e SLaM è stata esclusa e non va riproposta.

La ricerca unica può iniziare senza AI, con una ricerca per parole. Con l'AI va deciso
prima chi elabora i dati: DeepSeek, un fornitore europeo o un modello locale.

### Quando fermarsi

Se una tappa non viene usata per un mese, non si passa alla successiva. Se una copia o
una proposta non serve, si spegne: ogni connessione ha il suo interruttore o la sua
[procedura di arresto](operations/SECOND_BRAIN.md).

## Dove intervenire

| Problema | Primo controllo |
|---|---|
| Telefono e Web diversi | Impostazioni → Avanzate → Diagnostica → Salute dati |
| Eventi mancanti | Sincronizzazione dell'account su Android, poi Calendari e filtri |
| Nessuna proposta | Impostazioni → Funzioni AI, poi esecuzioni dello script su Google |
| Copia o archivio vecchi | Data in testa al documento, poi [procedura](operations/SECOND_BRAIN.md) |
| Server da aggiornare | `make server-plan` ([procedura](operations/SERVER_DEPLOY.md)) |
