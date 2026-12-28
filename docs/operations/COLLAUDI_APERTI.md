# Dettagli delle verifiche aperte

Parte di [TODO_NEXT](../../TODO_NEXT.md). Le esclusioni restano in vigore.

## Attivazione API per agenti esterni

Branch `agent/agent-api` ([AGENT_API](../architecture/AGENT_API.md)).
4 dicembre 2026: migrazione applicata, funzione pubblicata, token di sola
lettura «dot» (30 giorni) emesso dall'utente; progetto Google Cloud
`todo-agent-516701`, service account `todo-agent-calendar` con chiave JSON
e calendario principale condiviso («Apporta modifiche», privati come
occupato); secret inseriti dall'utente (Semble con la stessa chiave del
telefono). Verificato da Claude: OpenAPI 200, token assente o falso 401
dal database. Restano: ripubblicare la funzione con l'URL OpenAPI
corretto, prova con il token vero (attività, calendario, Semble) e il GPT.

## Sportello «Da approvare»: archiviato

Scelta dell'utente del 22 dicembre 2026, da non riproporre. Nulla da applicare
o ripubblicare; per riattivarlo un giorno vedere
[AGENT_PROPOSALS](../architecture/AGENT_PROPOSALS.md).

## Collaudi fisici ancora da confermare

Build 401: aprire Salute dati, controllare il riepilogo e i «Dettagli» e che le
eventuali «Ricorrenze interrotte» siano davvero serie finite per errore; completare una
ricorrente spostata a oggi; cambiare sul Web un'attività completata e
riaperta offline sul telefono.

Sul Galaxy, quando capita: spunta Routine serale nell'editor e gruppo in Oggi;
Telecomando TV (ricerca, abbinamento, tasti, testo accentato, riconnessione).
Dettagli in CHANGELOG alle rispettive build.

Dalle release fra 388 e 418, mai confermati sul telefono: gesti di Proposte;
bozze favorevoli con email vere; permesso Fogli Google nella stabile, chiesto al
primo uso; pulsanti delle finestre sopra i tasti del telefono; barra a quattro
icone; schede delle riunioni e righe del REGISTRO PROVE; filtro sugli avvisi di
Claude. Difetto noto, non corretto: nel tema scuro il velo sugli eventi già
finiti di oggi (`agendaNowLayer`) scurisce le visite.

## Da fare con l'utente

Richiedono il telefono, il Chrome reale o dati reali: non eseguirle da soli.

- [ ] Sul Galaxy e sul Web convertire con **Elimina → Sposta in Inbox ed elimina** il vecchio
  progetto "Inbox", dopo aver aggiornato e ricaricato entrambi i client.
- [ ] «Tutta la serie» dall'app su un calendario Google reale: provata solo su
  emulatore.
- [ ] Collaudi Web sul profilo Chrome reale ([WEB](../operations/WEB.md)):
  persistenza dopo chiusura completa di Chrome (sul profilo di prova si perde
  solo un completamento chiuso entro circa 12–60 ms,
  [esiti](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-10-13-web-persistence.md)); import/export
  JSON con fixture sintetica; rimozione dalla scheda **Attività → Senza data** e
  **Svuota cestino** con dati esclusivamente di prova e autorizzazione
  specifica per la cancellazione permanente.

- [ ] Semble sul Galaxy (build 288–307, dettagli in CHANGELOG): una
  prenotazione nuova compare subito e non si duplica all'arrivo della copia
  iCal; il primo blocco reale viene accettato da Semble. Idee non approvate:
  blocco da pressione lunga su una fascia libera, interruttore per le fasce.

- [ ] Avviso Semble ad app chiusa con la chiave del 2 novembre 2026: da
  osservare al prossimo evento che arriva in una fascia prenotabile. Lettura,
  Stima, Calendario, blocco e «Annulla» verificati sul Galaxy il 2 novembre.

## Osservazioni passive

Nessuna azione finché non emerge un problema.

- Capire perché l'invio del Calendario in background fallisce (contatore
  fallimenti a 2 il 25 ottobre 2026): leggere i nuovi motivi registrati dalla
  build 309 con il provider ADB `todo_sync_debug`, campi
  `agenda_bg_retry_causes`, `agenda_bg_last_retry_cause` e `agenda_bg_retries`
  ([ADB_WIFI](../operations/ADB_WIFI.md)). Ipotesi principale, già corretta
  nella 309: invii concorrenti all'avvio scambiati per fallimento.
- Second Brain: prima esecuzione automatica oraria e frase da una nuova chat
  con Drive collegato (STATUS).
- Un giorno di batteria: il job Calendario a trigger deve fermarsi
  all'impronta quando non cambia nulla.
- Impronte v2 (produzione dal 12 ottobre 2026): `diverged_buckets` su più
  cicli reali.
- Al prossimo avviso sync, non forzare retry: leggere lo stato con il
  provider ADB `todo_sync_debug` (fase, classe errore, outbox, recupero).

## Idee aperte, solo su richiesta

- Fuso diverso alla creazione di un evento (oggi quello del telefono).
- Unione heydoc/Semble (stesso inizio, titoli diversi).
- Opzione sincronizzata «Mostra in agenda» (colonna + migrazione Supabase).
- Rimuovere `due_date` da Supabase solo con migrazione approvata.
- RPC Supabase transazionale prima di un «cancella tutto» cloud + dispositivo.
- Revoca remota del singolo dispositivo.
- Backup automatico anche fuori dal telefono (es. Supabase cifrato): oggi
  Documenti/Todo backup, copiabile dall'utente.

Escluse dall'utente (12 e 16 ottobre 2026), da non riproporre: ulteriore
aggregazione dei calendari KCL/SLaM (anche via ICS), pulizia del Markdown nei
titoli degli eventi creati, azioni dirette in Problemi di sincronizzazione,
ricerca indipendente dagli accenti, misure di prestazioni sul Galaxy, note,
ripetizione e cambio calendario degli eventi modificati dal Web.
Escluse il 25 ottobre 2026: etichetta TalkBack e area di tocco di 27 dp dei
link nelle righe delle attività; pulsanti piccoli nella barra del Calendario
(«Nuovo evento», «Altro») e anello dei passi in Oggi.

Prima di ottimizzare, misurare: baseline in
[baseline](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-08-08-web-android.md); ultimi esiti
[Settimana](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-10-13-calendar-week-build.md),
[backup](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-10-16-backup-isolate-and-week-wrap.md),
[avvio Web](https://github.com/gpmerola/deterministic-todo/blob/258e1a5/docs/diagnostics/2026-10-13-web-startup.md). Non introdurre
polling, timer o dipendenze senza una misura che li giustifichi.
