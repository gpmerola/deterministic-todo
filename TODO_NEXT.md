# TODO e handover

Solo voci **aperte**; riordinato il 17 ottobre 2026. Esiti in
[STATUS](STATUS.md), storia in
[CHANGELOG](CHANGELOG.md) (versioni vecchie negli archivi mensili in
`docs/archive/`) e nella cronologia git di questo file. Leggere insieme
ad `AGENTS.md` e [`docs/HANDOFF.md`](docs/HANDOFF.md) prima di modificare.

## Attivazione API per agenti esterni

Branch `agent/agent-api` ([AGENT_API](docs/architecture/AGENT_API.md)).
4 dicembre 2026: migrazione applicata, funzione pubblicata, token di sola
lettura «dot» (30 giorni) emesso dall'utente; progetto Google Cloud
`todo-agent-516701`, service account `todo-agent-calendar` con chiave JSON
e calendario principale condiviso («Apporta modifiche», privati come
occupato); secret inseriti dall'utente (Semble con la stessa chiave del
telefono). Verificato da Claude: OpenAPI 200, token assente o falso 401
dal database. Restano: ripubblicare la funzione con l'URL OpenAPI
corretto, prova con il token vero (attività, calendario, Semble) e il GPT.

## Collaudo Routine serale

Pubblicazione completata e verificata: esiti in [STATUS](STATUS.md).
Resta il collaudo fisico sul Galaxy, non raggiungibile l'11 novembre 2026:
aggiornare Todo Test e provare la spunta nell'editor e il gruppo in Oggi.

## Collaudo Telecomando TV (build 331)

Aggiornare Todo Test sul Galaxy, Impostazioni → Casa → Telecomando TV:
ricerca del box, abbinamento con il codice, frecce, OK, Home, Indietro,
volume, testo con accenti, uscita e rientro (riconnessione). Conferma
anche che la chiave Keystore funziona con TLS 1.3 verso il box.

## Da fare con l'utente

Richiedono il telefono, il Chrome reale o dati reali: non eseguirle da soli.

- [ ] Sul Galaxy e sul Web convertire con **Sposta in Inbox** il vecchio
  progetto "Inbox", dopo aver aggiornato e ricaricato entrambi i client.
- [ ] «Tutta la serie» dall'app su un calendario Google reale: provata solo su
  emulatore.
- [ ] Collaudi Web sul profilo Chrome reale ([WEB](docs/operations/WEB.md)):
  persistenza dopo chiusura completa di Chrome (sul profilo di prova si perde
  solo un completamento chiuso entro circa 12–60 ms,
  [esiti](docs/diagnostics/2026-10-13-web-persistence.md)); import/export
  JSON con fixture sintetica; rimozione dalla vista **Attività senza data** e
  **Svuota cestino** con dati esclusivamente di prova e autorizzazione
  specifica per la cancellazione permanente.

- [ ] Build 288–289: scrivere il cognome in Impostazioni → Semble,
  confrontare i DNA della Stima lavoro privato con Semble e verificare che
  una prenotazione nuova compaia subito e non si duplichi all'arrivo della
  copia iCal. Successivi possibili, solo su richiesta: `availabilitySlots`
  (slot davvero prenotabili); blocchi di indisponibilità dalla build 297,
  semplificati nella 298 (provare sul Galaxy con l'ID stanza in
  Impostazioni). Semplificazione del Calendario fatta nella build 299:
  provarla sul Galaxy. Build 300: verificare che il primo blocco reale
  (Other, senza commento) sia accettato da Semble, il bordo ambra e la
  palette verde in tema chiaro e scuro. Idee non ancora approvate: blocco
  Semble da pressione lunga su una fascia libera, interruttore per le
  fasce Semble. I gruppi «N visite» restano (scelta dell'utente).
  Build 303–304: provare la proposta di blocco dopo «Salva», una visita
  annullata come sagoma e la notifica creando, ad app chiusa, un evento in
  una fascia prenotabile da Google Calendar. Build 306: toccare la notifica
  (deve aprire la scheda con «Blocca in Semble»), controllare intestazione e
  Impostazioni riordinate. Build 307: bordo ambra sull'invito Teams del
  4 novembre e «Togli il bordo ambra» su un evento.

- [ ] Avviso Semble ad app chiusa con la chiave del 2 novembre 2026: da
  osservare al prossimo evento che arriva in una fascia prenotabile. Lettura,
  Stima, Calendario, blocco e «Annulla» verificati sul Galaxy il 2 novembre.

## Osservazioni passive

Nessuna azione finché non emerge un problema.

- Capire perché l'invio del Calendario in background fallisce (contatore
  fallimenti a 2 il 25 ottobre 2026): leggere i nuovi motivi registrati dalla
  build 309 con il provider ADB `todo_sync_debug`, campi
  `agenda_bg_retry_causes`, `agenda_bg_last_retry_cause` e `agenda_bg_retries`
  ([ADB_WIFI](docs/operations/ADB_WIFI.md)). Ipotesi principale, già corretta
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
- Commenti, allegati, etichette, sotto-attività Todoist solo se negli export.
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
`docs/diagnostics/2026-08-08-web-android.md`; ultimi esiti
[Settimana](docs/diagnostics/2026-10-13-calendar-week-build.md),
[backup](docs/diagnostics/2026-10-16-backup-isolate-and-week-wrap.md),
[avvio Web](docs/diagnostics/2026-10-13-web-startup.md). Non introdurre
polling, timer o dipendenze senza una misura che li giustifichi.

## Stato corrente

- Repository sorgente `gpmerola/deterministic-todo`; release Android
  `gpmerola/deterministic-todo-releases`. Versioni e ultima stabile:
  [STATUS](STATUS.md) (non duplicarle qui).
- Galaxy S21 (`arm64-v8a`): **Todo Test** (`.dev`) è il solo client operativo;
  la build Play 121 resta installata ma `disabled-user`. Runbook:
  [ANDROID_DEV_CHANNEL](docs/operations/ANDROID_DEV_CHANNEL.md).
- Movimento archiviato dalla build 190: solo contapassi
  ([MOVIMENTO](docs/archive/MOVIMENTO.md)).
- Shell divisa in `lib/ui/shell/` (vedi [HANDOFF](docs/HANDOFF.md)); nuovi
  flussi vanno nei `part` esistenti, non di nuovo in `main.dart`.

## Checklist di consegna

1. controllare `git status -sb` e preservare dati personali/chiavi;
2. aggiornare versione, test e documentazione;
3. eseguire `make check-generated`, `make check`, le build release e i
   controlli Android pertinenti;
4. commit e push sul branch `agent/*`;
5. attendere e verificare entrambe le pipeline automatiche;
6. collaudare fisicamente Android e, per cambi web, refresh/persistenza in
   Chrome sul sito pubblicato.
