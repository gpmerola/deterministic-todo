# Email e attività

> **Progetto del 24 dicembre 2026, non realizzato.** Nessun codice, permesso
> Gmail o migrazione esiste ancora. Deriva dalla SOP privata dell'utente e
> dalle sue scelte del 23 e 24 dicembre 2026. Il repository è pubblico: qui non
> vanno contatti, regole personali di scrittura o testi di email.

## Risultato

`Gmail personale → Google Apps Script → DeepSeek → RPC Supabase → app`.

Ogni email nuova riceve uno di tre esiti:

| Esito | Effetto nell'app |
|---|---|
| Da rispondere | Un'attività con la bozza di risposta |
| Da fare (pagare, prenotare, inviare un documento) | Un'attività senza risposta |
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
| App sul telefono, senza AI | `gmail.send` | Solo dal pulsante «Invia» |

Lo script non può inviare neppure in caso di errore o di email ostile. L'app ha
il permesso, ma nessun lavoro in background, sincronizzazione o ripetizione
automatica può usarlo: questa seconda garanzia dipende dal nostro codice e ha
test dedicati.

Scartate le bozze vere in Gmail: richiedono almeno `gmail.compose`, descritto da
Google come «Manage drafts and send emails», quindi lo script potrebbe inviare.
Un permesso per le sole bozze non esiste. Scartato anche l'invio da un server
dopo l'approvazione: metterebbe la capacità di inviare in un processo
automatico.

**Le email restano non lette.** Togliere `UNREAD` richiede `gmail.modify`, che
lo script non ha. La lettura usa l'API REST di Gmail e non `GmailApp`, che
chiederebbe l'accesso completo. La prova a vuoto confronta comunque lo stato
di lettura prima e dopo.

**Ogni attività creata è riconoscibile.** L'origine `agent:AI` è scritta dalla
funzione SQL, non dallo script, quindi un'attività creata da qui non può
esserne priva. L'app la mostra con un'etichetta «AI» e una banda laterale di
un colore fisso, turchese, diverso dai colori di priorità e progetti. Il
testo resta sempre insieme al colore.

**Le attività esistenti non si toccano.** Il collegamento può solo aggiungere.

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

1. Un trigger ogni 15 minuti. Gli account personali hanno 90 minuti al giorno
   di esecuzione totale: con 96 esecuzioni restano circa 56 secondi ciascuna.
2. Lettura dei messaggi in arrivo non ancora elaborati. Gli identificativi già
   visti stanno nelle proprietà dello script, perché Gmail non si può marcare.
3. Filtro senza modello per spam, promozioni, mittenti automatici e messaggi
   inviati dall'utente.
4. Prima chiamata a DeepSeek con mittente, oggetto e prime righe. Risposta JSON
   con esito, titolo ed eventuale scadenza, validata dal codice.
5. Solo per «da rispondere», seconda chiamata con la conversazione, la scheda
   email privata e al massimo un blocco di progetto. Il codice sceglie i
   documenti da un elenco chiuso; il resto del Second Brain non parte mai.
6. Una chiamata alla RPC crea l'attività.

Il testo delle email è un dato: il modello non ha strumenti e può solo
restituire campi. Se la risposta del modello non è valida, l'attività nasce senza bozza.

## Attività creata

| Campo | Contenuto |
|---|---|
| Titolo | Verbo, persona, oggetto; massimo 80 caratteri |
| Nota | Una frase, link alla conversazione, scadenza scritta nell'email |
| Data | Nessuna: l'attività entra in Inbox |
| Priorità | Predefinita |
| `external_source` | `agent:AI` |
| `external_id` | Conversazione e messaggio Gmail |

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

Nell'editor dell'attività l'utente vede destinatario, oggetto e testo, può
correggerlo e tocca «Invia». Una conferma ripete il destinatario. L'invio parte
dal telefono come risposta nella stessa conversazione. «Invia» è disattivato
senza rete, se il destinatario manca o se il testo contiene `[DA COMPLETARE]`.

Ogni bozza si invia una volta sola. Lo stato passa a «in invio» prima della
richiesta; se la risposta di Google si perde, l'app lo dice e chiede di
controllare la posta inviata, senza riprovare. Dopo l'invio l'attività resta
aperta: la completa l'utente.

L'accesso Google per l'invio si concede e si revoca dalle Impostazioni e resta
sul telefono. Sul Web la bozza si legge e si copia, senza invio.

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

## Errori e interruttore

Dopo tre errori consecutivi lo script si sospende e lascia fallire
l'esecuzione, così l'avviso arriva dalle notifiche di errore di Apps Script
anche se il guasto è in Supabase. Il registro contiene identificativi, esito,
token e costo, mai mittenti, oggetti o testi. Una funzione rimuove il trigger;
la revoca della chiave blocca le creazioni dal server. L'app funziona uguale.

## Fasi

| Fase | Contenuto | Si passa oltre se |
|---|---|---|
| 0 | Prova su 100 email passate, senza creare nulla | L'utente non trova email importanti ignorate; al massimo 5 attività inutili; stato di lettura invariato |
| 1 | Contrassegno nell'app e attività senza risposta, una settimana | Nessun doppione, sincronizzazione corretta anche offline |
| 2 | Bozze nell'app, da copiare in Gmail, una settimana | Almeno 7 su 10 usabili con poche modifiche |
| 3 | Pulsante «Invia» | Prove riuscite verso un indirizzo dell'utente |

La fase 0 richiede solo lo script, `gmail.readonly` e la chiave DeepSeek. Il
flusso inverso della SOP, da attività a bozza, è rimandato.

## Test previsti

SQL: creazione, ripetizione, attività aperta, completata e cestinata, tetto
giornaliero, chiave scaduta, isolamento fra account. Script, con rete finta e
fixture sintetiche: email con istruzioni ostili, JSON non valido, errore del
modello, più messaggi nella stessa conversazione. Un controllo sul manifest
rifiuta qualunque permesso Gmail diverso da `gmail.readonly`. App: etichetta e
colore in tema chiaro e scuro; nessun invio senza tocco e conferma, nessun
doppio invio, esito incerto non ripetuto, invio richiamato da un solo punto.

## Da verificare

L'accesso con `gmail.send` da un'app personale non verificata da Google, per
Todo Test e per la stabile: in stato «Testing» il consenso potrebbe scadere ogni
7 giorni. Se risultasse scomodo, resta la fase 2 con copia in Gmail. Va
controllato anche che la risposta inviata non segni come letta l'originale.

Il link alla conversazione su Android deve aprire l'app Gmail nel punto giusto;
se non lo fa, l'attività riporta anche mittente e oggetto da cercare.

Fonti: [permessi Gmail](https://developers.google.com/workspace/gmail/api/auth/scopes),
[etichette](https://developers.google.com/workspace/gmail/api/guides/labels),
[bozze](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.drafts/create),
[quote Apps Script](https://developers.google.com/apps-script/guides/services/quotas),
[scadenza dei token](https://developers.google.com/identity/protocols/oauth2),
[prezzi DeepSeek](https://api-docs.deepseek.com/quick_start/pricing).
