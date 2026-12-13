# Todo: editor, viste e sincronizzazione — build 174

Dalla build 189 appartenenza alle viste, Inbox e ricerca sono descritte in
[pianificazione e viste](TODO_PLANNING_MODEL.md).

## Anteprima della descrizione — build 188

Gli elenchi mostrano fino a `notesPreviewLines` (6 dalla build 325, prima 3)
righe della descrizione con ellissi. Nell'editor il campo descrizione non ha un
limite di righe: il foglio resta compatto (460 px) per descrizioni brevi e sale
all'85% dello schermo oltre 120 caratteri o tre a capo. `notesPreview` rimuove soltanto righe vuote e spazi finali per la
visualizzazione; non modifica i dati né l'editor. Test in `test/widget_test.dart`.

## Comportamento

Prossime ritorna in cima quando si rientra da un'altra schermata. Aprire e
chiudere una task mantiene invece il contesto. Carica inizialmente 30 giorni;
**Mostra altri 30 giorni** estende la finestra. Le viste interrogano SQLite
soltanto per gli elementi visibili, senza materializzare tutte le descrizioni.

Sul desktop il salvataggio riuscito chiude il pannello dettagli. Descrizione
sempre visibile, **Aggiungi link** senza selezione preventiva e nome facoltativo;
i link incollati sono riconosciuti. Le etichette identiche mantengono URL distinti.
Dalla build 325 un link sopravvive quando la tastiera riscrive in un solo passo
l'intera parola che lo contiene, o la cancella e la riscrive subito identica;
nel campo le parole collegate sono sottolineate. La rimozione resta esplicita.
Le bozze dell'editor e della creazione rapida restano locali in `app_settings`,
sono escluse dall'export e dal cloud, e vengono rimosse al salvataggio riuscito.
L'editor salva dopo 300 ms di inattività e prima della chiusura; un errore di
storage impedisce la chiusura. Un arresto improvviso entro il debounce può
perdere gli ultimissimi caratteri. La baseline della bozza conserva gli intenti:
un campo non toccato non annulla una modifica remota arrivata nel frattempo.

## Protocollo

SQLite 8 aggiunge trigger transazionali per gli intenti di progetti e sezioni,
con payload schema 3. Le revisioni restano separate dall'outbox. Il writer usa
CAS e conferma degli esiti incerti come per le attività; i vecchi fingerprint
vengono convertiti in intenti legacy conservativi. Un conflitto blocca soltanto
la propria entità: le altre vengono inviate e il pull continua. L'ack elimina
soltanto le operazioni catturate e conserva quelle aggiunte durante l'invio.
I batch per entità mantengono l'ordine SQLite anche con timestamp uguali.

Il pull pagina per UUID ordinato, 500 elementi per richiesta, fino a
una pagina vuota. Una pagina corta non implica fine: il limite server può essere
inferiore. Ogni pagina è applicata in transazione, rispettando gli intenti locali.
Dalla build 177 i gruppi di attività invariati sono esclusi tramite
[impronte delle versioni](TODO_SYNC_AND_HISTORY.md#lettura-e-confronto).
Il pulsante cloud mostra la coda SQLite e apre gli elementi in attesa; l'editor
collega lo stato della task al suo storico. Il ripristino di progetti/sezioni
ripristina soltanto quella riga, senza ricreare automaticamente le relazioni.

## Cestino e migrazione server

`supabase/migrations/202609110001_safe_purge.sql` aggiunge il registro minimo
`purged_entities`: utente, UUID/tipo e istante, senza titolo o descrizione.
La successiva `202609110002_ledger_privileges.sql` revoca esplicitamente tutti
i privilegi client ereditati prima di concedere soltanto lettura e RPC previste.
Trigger server registrano le eliminazioni definitive e rifiutano la ricreazione
dello stesso UUID anche da client vecchi. RLS permette soltanto la lettura del
proprio registro; le scritture sono riservate ai trigger. Un lock transazionale
per utente serializza eliminazioni e scritture sulle tre tabelle.

Il client richiede `purge_trash_v2`: se manca, lo svuotamento definitivo fallisce
chiaramente. Non ripiega sulla cancellazione locale o sulla vecchia RPC. Il pull
del registro elimina soltanto gli UUID dichiarati, preservando lo storico locale.
Un marker locale minimo conserva gli UUID già osservati come eliminati e
impedisce che una risposta remota ritardata li faccia riapparire. Lo storico
resta leggibile, ma un UUID eliminato definitivamente non può essere ripristinato:
il contenuto può essere copiato esplicitamente in un nuovo elemento.
La vecchia RPC è anch'essa protetta dopo la migrazione. Non è possibile ricostruire
le eliminazioni definitive antecedenti alla sua applicazione. Il registro non ha
scadenza automatica, per proteggere i dispositivi rimasti offline a lungo.

La migrazione non è applicata automaticamente dal push del codice. Prima della
pubblicazione stabile occorrono approvazione per il servizio condiviso, backup
server e applicazione tramite il workflow Supabase autorizzato. Il client continua
il normale sync senza il registro quando la tabella non esiste, ma blocca lo
svuotamento definitivo. Non cancellare il registro per un rollback: perderebbe
la protezione degli UUID già eliminati. I client precedenti mantengono i vecchi
algoritmi di merge; aggiornare Web e Android per una protezione uniforme.

## Verifica riproducibile

- `make check`: analisi, suite Flutter, strumenti, link e PostgreSQL PGlite.
- `make check-generated`: verifica schema Drift generato.
- `test/sync_hardening_test.dart`: due client, CAS, risposte perse, ricevute,
  conflitti isolati, pagina server inferiore a 200 e oltre 1.000 elementi.
- `test/todo_ux_hardening_test.dart`: navigazione, editor, bozze, link e invio unico.
- `test/task_view_performance_test.dart`: 100/1.000/10.000 task sintetiche con
  descrizioni, dieci elementi visibili; misura query, non RAM/frame sul telefono.
- `tools/sql-tests/safe_purge.mjs`: migrazioni SQL reali in PostgreSQL WASM,
  rollback, RLS, vecchia RPC, tentativi di ricreazione e cancellazione account.
  Non sostituisce una prova di concorrenza su più connessioni Supabase reali.

PGlite è fissato nel lockfile, Apache-2.0, dipendenza soltanto di test; non entra
nell'APK o nel bundle Web. Installare con `npm ci --prefix tools/sql-tests`.

Per il Galaxy usare esclusivamente il package sintetico separato:

```sh
ORG_GRADLE_PROJECT_todoValidation=true flutter test --no-pub \
  integration_test/todo_validation_test.dart -d DEVICE --flavor dev \
  --dart-define=TODO_VALIDATION=true
```

Il package `.dev.validation` non registra il canale Movimento; i test rifiutano
package operativi. Per il confronto browser/telefono avviare
`python3 tools/synthetic_sync_server.py`, poi `adb -s DEVICE reverse tcp:8877 tcp:8877`.
Compilare `test/validation_app.dart` con `TODO_VALIDATION=true` e
`SYNC_FIXTURE_URL=http://127.0.0.1:8877`, servire su un'origine localhost separata.
Creare **Cross Web** con nota contenente `https://example.com/documento`, premere
il cloud e **Controlla sincronizzazione**. Eseguire poi
`integration_test/cross_device_test.dart` con gli stessi flag Android.
Flutter può rimuovere i reverse ADB all'avvio: quando il test annuncia
**browser to Android**, ripetere `adb -s DEVICE reverse tcp:8877 tcp:8877`
entro dieci secondi. Il test attende il solo trasporto locale e poi scarica
la task, cambia la nota, crea **Cross Android**, invia e riapre SQLite. Dal browser
ricontrollare il sync e verificare i due risultati anche dopo refresh.

Il server è in memoria, accetta soltanto connessioni loopback e usa identità
sintetiche: nessun account Supabase reale. La convergenza su questo trasporto
non dimostra RLS, Realtime o autenticazione in produzione. Esiti hardware,
pubblicazione e limiti ancora aperti sono riportati in [STATUS](../../STATUS.md).

Applicazione e recovery: [runbook del registro](../operations/SAFE_PURGE.md).


## Rientro nei Progetti (build 250)

La `ListView` del progetto conserva l'offset con `PageStorageKey` per progetto.
Ogni `ExpansionTile` deve avere una propria `PageStorageKey`, basata su UUID
di progetto e sezione; il gruppo «Senza sezione» usa un prefisso distinto.
Senza queste chiavi, `Expansible` ereditava l'identità della lista: la memoria
poteva contenere un `double` (scroll) dove era atteso un `bool` (aperto/chiuso),
o viceversa. Alla riapertura il cast falliva e in release appariva grigio.

Il fix riguarda solo memoria temporanea della UI: nessuna migrazione o modifica
di attività, sezioni o progetti. I test in `test/project_navigation_test.dart`
riproducono il difetto prima del fix con entrambi i percorsi Indietro,
controllano il ripristino dello scroll e l'indipendenza di sezioni, gruppo senza
sezione e progetti. Il collaudo Web usa progetti e attività sintetici su
un’origine locale separata, con verifica dopo refresh.

## Anteprima inserimento rapido (build 252)

Il composer mostra data civile completa (oggi quando non specificata),
ricorrenza, progetto e priorità effettivi. Applica prima `parseQuickAddMetadata`
e poi `QuickAddParser`, come la creazione: i token nel testo prevalgono sui
selettori. L'anteprima resta locale e non modifica titolo o dati.
Il composer segnala gli errori di parsing prima dell'invio e richiede un titolo
valido; non applica il fallback silenzioso a oggi della funzione di pianificazione.
Durante l'invio il titolo è in sola lettura e il pulsante mostra l'avanzamento.
La chiusura della tastiera durante l’invio non chiude il composer.
Una risposta negativa mantiene testo e bozza disponibili per riprovare.
Invio da tastiera rivalida il testo corrente anche prima del frame successivo.
Test: `test/quick_add_preview_test.dart`, insieme alle regressioni del composer
in `test/widget_test.dart` e `test/todo_ux_hardening_test.dart`.

## Selettori e separazione delle responsabilità (build 253)

Anteprima e selettori condividono il risultato di `parseQuickAddMetadata`.
Colore, tooltip, valore iniziale e spunta dei menu riflettono il testo corrente,
anche quando la data non è ancora valida. Una selezione esplicita aggiorna il
solo token riconosciuto dal parser; senza token aggiorna il default del composer.
La rimozione manuale di un token torna al default esplicito. Il cambio progetto
esplicito rimuove la sezione del progetto precedente; il salvataggio conserva
comunque la protezione che esclude sezioni incompatibili con il progetto parsed.

- `ui/shell/shell_navigation.dart`: cronologia limitata a 20 passaggi,
  ritorno dall'interno di un progetto, data/finestra/identità di Prossime.
  La shell conserva la barriera di salvataggio dell'editor prima di navigare.
- `services/quick_add_service.dart`: cache per l'apertura successiva, parsing
  e creazione. Dalla build 356 nessun progetto ricordato: senza `#Progetto`,
  selettore o apertura da dentro un progetto l'attività non ha progetto. Nessun `BuildContext`, timer o
  nuova query rispetto al flusso precedente.
- `ui/views/agenda_calendar_picker.dart`, `agenda_header.dart` e
  `agenda_list_widgets.dart`: filtri, comandi e righe estratti dalla vista;
  `agenda_view.dart` conserva caricamento e orchestrazione, ed esporta i simboli
  pubblici precedenti per compatibilità. La vista giorno importa l'icona dal
  modulo dedicato, evitando la dipendenza circolare con la vista principale.

Regressioni: `quick_add_preview_test`, `quick_add_metadata_test`,
`quick_add_service_test`, `shell_navigation_test`, oltre alle suite esistenti
per editor, navigazione Progetti, Calendario e cambio data civile.

## Link corti nelle liste (build 349)

`displayLinkLabel` mostra nelle liste solo il sito per le etichette generate
dall'app («sito» o «sito › …»), così una riga resta breve; le etichette scritte
dall'utente non cambiano e l'indirizzo completo resta nell'editor. Test in
`test/link_label_test.dart`.

## Leggibilità e date relative (build 350)

- `displayLinkLabels` tiene distinti più link dello stesso sito nella stessa
  attività (nome leggibile della pagina, altrimenti numero progressivo);
  `friendlyLinkLabel` scarta i segmenti con `=` (parametri di tracciamento).
- `upcomingDayLabel` aggiunge «Domani» e «Dopodomani» alle intestazioni di
  Prossime.
- `onSurfaceVariant` del tema è interpolato verso `onSurface` (35% scuro,
  25% chiaro) per i testi secondari.
- `overdueLabel` mostra «dal <giorno>» in rosso tenue sulle attività aperte
  con data passata.
- Il parser rapido riconosce «tra/fra» + numero o parola + giorni,
  settimane, mesi o anni (`test/quick_add_parser_test.dart`).

## «Vai a data» nella barra (build 351)

`UpcomingDateJump` è un'icona nella barra di Prossime (chiave
`jump-to-future-date`), piena con un giorno scelto e con il giorno nel
suggerimento; la riga sopra l'elenco non c'è più.
