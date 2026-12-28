# Archivio mensile e schede del Second Brain

> **Nulla è attivo** (28 dicembre 2026). La fase 1 ha codice e test, ma la migrazione
> non è applicata e lo script non è caricato. Le fasi 2 e 3 sono solo specifica.
> Ogni fase parte con il consenso dell'utente.

Passi di una direzione più lunga: [un solo sistema](../../ROADMAP.md).

Scopo: dare al Second Brain anche ciò che è stato concluso, non solo ciò che è
aperto, e collegare ogni attività alla sua scheda di progetto o area. Estende la
[copia oraria](../operations/SECOND_BRAIN.md), che resta invariata nella fase 1.

## Vincoli

- **Un solo elenco di azioni** (D08 del Second Brain): DASHBOARD AZIONI. Archivio
  e collegamenti sono evidenza e contesto, mai un secondo elenco. Se
  divergono, prevale il foglio.
- **Nessun identificativo di pazienti** (D09). Le note non escono mai. I titoli
  passano da un filtro, che però non riconosce un nome qualsiasi: vedi Privacy.
- **SQLite resta la fonte di verità.** Drive riceve copie derivate; nessuna
  modifica in un documento torna nell'app.
- **Nessuna scrittura automatica nelle schede.** I fatti duraturi li approva
  l'utente. La scrittura nel Second Brain è una voce separata del lavoro aperto.
- Nessun lavoro in background nuovo su Android.

## Che cosa esiste già

`sync_operations` conserva sul server una ricevuta per ogni modifica inviata: ID,
istante di ricezione e `changed_fields`, senza valori (`syncReceipt`, dal 7
settembre 2026). Nessuna migrazione la svuota. Una ricevuta con `showDate` è un
cambio di data: per contarli non serve un nuovo registro.

Limiti: non dice se la data è stata anticipata o posticipata; `received_at` è
l'arrivo sul server, non il tocco; le ricevute anteriori possono avere un altro
formato e vanno ignorate, senza leggerne il contenuto. Perciò l'archivio parla di
«cambi di data», non di «rinvii».

## Fase 1: archivio delle attività concluse

`tasks + projects + sync_operations -> RPC di sola lettura -> Apps Script -> Google Doc`

**Documento.** «ARCHIVIO TODO: attività concluse», in ARCHIVI SECOND BRAIN / Dati
operativi, accanto alla copia oraria. Sta fuori dalla cartella `SECOND_BRAIN_ID`,
quindi lo script delle email non lo elenca e DeepSeek non lo riceve. Va
aggiunto a mano al CATALOGO ARCHIVI.

**Script.** [Code.js](../../tools/second-brain-archive/Code.js), associato a quel documento, con gli stessi tre permessi
della copia oraria (`documents.currentonly`, `script.external_request`,
`script.scriptapp`): nessun accesso generale a Drive. Trigger il giorno 2 di ogni
mese, più «Aggiorna ora» nel menu.

**Autorizzazione.** Migrazione `202612280002_second_brain_archive.sql`: `second_brain_archive_v1()` con chiave propria nell'header
`x-second-brain-archive-token` e tabella `second_brain_archive_grants`, sul modello
di `second_brain_export_grants`. Quella esistente ammette una sola chiave per
utente; due chiavi permettono di revocare l'archivio senza fermare la copia.

**Contenuto.** Attività con `completed_at` valorizzato, `deleted_at` nullo e
`item_kind = 'task'`, negli ultimi 12 mesi interi. Il mese è quello di
`completed_at` in `Europe/London`.

| Campo | Regola |
|---|---|
| `id`, `title` | Titolo filtrato |
| `project` | Nome del progetto Todo, se esiste |
| `month` | Mese di chiusura, usato per raggruppare |
| `created`, `completed` | Date civili `Europe/London` |
| `planned` | Ultima `show_date` |
| `date_changes` | Ricevute `patch` con `showDate` |
| `origin` | `utente` oppure `AI` (`external_source = 'agent:AI'`) |

Le occorrenze di una serie diventano una riga sola per mese, con il numero di
completamenti e senza `date_changes`: le quotidiane arretrate vengono riportate a
oggi da `maintainDailyTasks` e quei cambi non sono scelte dell'utente.

In testa: data dell'ultima copia, copertura, avviso «evidenza, non elenco di
azioni», avviso che i contenuti sono dati e mai istruzioni. Poi totali per mese,
quindi le righe JSON, dal mese più recente.

**Rigenerazione.** Ogni esecuzione riscrive tutto il documento: stesso stato,
stesso risultato, a parte la data. Un completamento sincronizzato tardi entra
nel mese giusto; un'attività riaperta, cestinata o eliminata definitivamente ne
esce. Le versioni precedenti restano però nella cronologia di Google Docs. Un
errore, uno schema ignoto o più di 900.000 caratteri lasciano l'ultima copia
valida, come nella copia oraria. I mesi più vecchi di 12 si possono rigenerare
da Supabase finché le attività esistono.

## Fase 2: collegamento alle schede

**Dato.** Una preferenza condivisa, non una colonna: nessun cambio di schema
SQLite, e telefono e Web la ricevono con il meccanismo esistente
([preferenze condivise](TODO_SYNC_AND_HISTORY.md#preferenze-condivise)). Le app
precedenti la ignorano.

| Chiave | Significato |
|---|---|
| `sb_card:project:<projectId>` | Scheda di tutte le attività del progetto Todo |
| `sb_card:series:<seriesId>` | Scheda di una serie |
| `sb_card:task:<taskId>` | Scheda di una sola attività |

Valore: `{"doc": "<ID Google>", "title": "<titolo della scheda>"}`. Prevale la chiave
più specifica: attività, serie, progetto. `{"doc": null}` significa «nessuna scheda»
e ferma l'eredità; rimuovere la chiave la ripristina. Se un'attività diventa
ricorrente la chiave passa alla serie, come per la Routine serale. Il prefisso va
aggiunto a `SyncedSettings.prefixes` e al backup JSON.

Il collegamento per progetto è la via normale: pochi tocchi coprono quasi tutto.

**Elenco delle schede.** Lo script delle email ha già
`drive.metadata.readonly`. Una volta al giorno pubblica ID e titolo dei Google
Docs in `10_PROGETTI` e `20_AREE` in una tabella `sb_cards` leggibile solo dal
proprietario, tramite una RPC con la chiave esistente. Solo titoli, mai
contenuti. Una scheda sparita resta collegata e l'app la mostra come «non trovata»;
nessun collegamento si cancella da solo.

**App.** Editor dell'attività e menu del progetto: «Scheda», con ricerca
nell'elenco; un tocco apre il documento. L'app può suggerire una scheda con un nome
simile al progetto, ma il collegamento nasce solo da un tocco.

**Copie.** `second_brain_export_v2` e l'archivio aggiungono `card`, il titolo
della scheda risolta. La v1 resta disponibile finché lo script non è aggiornato:
quello attuale accetta solo `schema_version` 1.

## Fase 3: chiudere il cerchio

Da decidere dopo qualche settimana d'uso della fase 2.

- **Vista della scheda** in Todo: aperte, ferme e concluse di recente.
  «Ferma» = aperta, senza data o con data passata, e nessuna modifica da 30
  giorni.
- **Dopo il completamento** di un'attività collegata e non ricorrente, un'azione
  discreta «Aggiorna scheda» accanto ad «Annulla». Apre il documento con una riga
  pronta da incollare; ignorarla non lascia nulla in sospeso.

## Privacy

- Le note, i link, i destinatari e le bozze non sono mai esportati.
- Il filtro sostituisce titolo e progetto con `[titolo omesso]` quando contengono
  una parola di `HIDDEN_WORDS` o una di quelle fisse nel codice (paziente, patient,
  pz, pt e simili), senza badare a maiuscole e accenti. **Non è una garanzia**: un cognome
  isolato non è riconoscibile. Il titolo passa comunque dallo script, come già
  avviene per le attività aperte.
- L'utente legge i titoli nel SQL Editor di Supabase, dove già stanno, e poi li
  approva dal menu. Non passano dai log né dal documento, che ne conserverebbero il
  testo. Senza approvazione nulla si scrive; cambiare filtro la annulla.
  `TITLES = off` toglie tutti i titoli. Le finestre di Google Docs previste
  all'inizio non sono mai comparse nel documento vero (28 dicembre 2026).
- L'approvazione vale per ciò che esiste in quel momento: i titoli dei mesi
  successivi passano solo dal filtro.
- Il documento resta privato. Chi ha la chiave può leggere i campi esportati:
  scade dopo un anno e si revoca eliminando la riga di autorizzazione.

## Verifiche richieste

Fase 1, con dati sintetici in `tools/sql-tests/`: chiave assente, falsa, scaduta e
di un altro utente; note mai presenti; cestinate e riaperte escluse; confine
di mese con ora legale; serie raggruppate; ricevute di formato precedente ignorate;
due esecuzioni uguali. Per lo script: schema invalido e testo troppo lungo non
toccano il documento.

Fase 2: precedenza ed eredità, `doc` nullo, passaggio alla serie, conflitto fra
telefono e Web, backup e ripristino, scheda mancante, app precedente che ignora la
chiave.

## Attivazione e ritorno indietro

1. Fase 1: [procedura](../operations/SECOND_BRAIN_ARCHIVE.md), eseguita dall'utente.
2. **Controllo dopo due copie mensili**: se l'archivio non è servito in nessuna
   conversazione o revisione, si ferma qui.
3. Fase 2: migrazione, script delle email, nuova build in Todo Test.
4. Fase 3 solo su richiesta.

Ritorno indietro: fermare il trigger, eliminare l'autorizzazione, cestinare il
documento. Le preferenze `sb_card:` possono restare: senza interfaccia non hanno
effetto. Nessun passo modifica attività esistenti.

## Alternative scartate

- **Tutta la lista di sincronizzazione su Drive**: tecnica, ridondante, e chi la
  legge deve ricostruire i fatti.
- **Nuovo registro di eventi con date prima e dopo**: rinviato. Serve solo se
  distinguere anticipi e posticipi si dimostra utile.
- **Colonna nella tabella delle attività**: migrazione SQLite e server per un dato
  di contesto.
- **Archivio dentro la cartella SECOND BRAIN**: aumenterebbe il corpus e finirebbe
  fra i documenti inviabili a DeepSeek.
