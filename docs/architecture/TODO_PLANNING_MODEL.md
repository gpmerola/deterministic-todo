# Todo: pianificazione, viste e struttura della shell

Fonte canonica per stato, appartenenza alle viste, Inbox, ricerca e cambio di
giorno. Sincronizzazione e storico restano in
[sincronizzazione e storico](TODO_SYNC_AND_HISTORY.md).

## Regola di pianificazione

La pianificazione di un'attività aperta dipende soltanto da `show_date`.
`status` distingue esclusivamente `completed` e `waiting`: `inbox`,
`available` e `scheduled` sono valori aperti equivalenti.

I tre valori continuano a essere scritti perché i client precedenti alla 189
(schede Web non ricaricate, build Play di riserva) filtrano ancora su di essi.
`legacyOpenStatus` in `lib/domain/task_planning.dart` li proietta dalla data al
momento della scrittura: senza data `inbox`, fino a oggi `available`, nel futuro
`scheduled`. È l'unico punto che li calcola; lo usano creazione, editor,
riapertura dopo il completamento e occorrenze ricorrenti.

- `updateDetails` riproietta lo stato solo se la data cambia davvero: salvare
  altri campi non genera un intento sul campo `status`.
- Un elemento `completed` o `waiting` conserva lo stato quando si modifica la data.
- Riaprire un'attività completata con data futura la riporta in Prossime
  (`scheduled`); prima diventava `available` e restava in Oggi.
- Il cambio di giorno cambia la visibilità; unica eccezione autorizzata:
  le quotidiane da calendario arretrate vengono riportate a oggi.

## Appartenenza alle viste

È definita una sola volta, in SQL, da `TaskRepository.watchView`. La UI ordina
e raggruppa le righe ricevute ma non le filtra di nuovo
(`lib/ui/views/task_order.dart`). Escluse sempre completate e tombstone.

| Vista | Righe |
| --- | --- |
| Oggi | aperte con data ≤ oggi; aperte senza data e senza progetto (Inbox); `waiting` solo nel giorno esatto |
| Prossime | aperte con data > oggi, nella finestra visibile |
| Progetto | tutte le non completate del progetto, qualunque data o stato |
| Completate | stream separato con limite |

Toccare l'intestazione di un giorno (o un intervallo vuoto) in Prossime apre
la creazione rapida con quella data (build 380): una data scritta nel testo
vince, `parsePlannedQuickTask` riceve il giorno toccato solo come ripiego.

Differenze rispetto alla 188, entrambe correzioni: un'attività `available` con
data futura compare in Prossime invece che in Oggi; un'attività senza data ma
in un progetto compare solo nel progetto. Le sezioni `Inbox` e `In attesa` della
shell non erano raggiungibili e sono state rimosse; lo stato `waiting` resta
nei dati e nel protocollo.

## Inbox

L'Inbox è l'insieme delle attività aperte senza data e senza progetto, mostrate
in Oggi. Nessun comportamento dipende più dal nome di un progetto.

- **Import Todoist**: rimosso nella build 360 (tag
  `archive/todoist-import-b359`). Un progetto chiamato "Inbox" è un progetto
  normale.
- **Dati esistenti**: il vecchio progetto "Inbox" importato prima della 189
  appare ora tra i progetti. **Azioni progetto → Elimina** con attività aperte, dopo
  conferma, toglie progetto e sezione a tutte le sue attività non eliminate e
  archivia il progetto, in un'unica transazione con outbox. L'annullamento
  ripristina il progetto e le attività ancora senza progetto: una scelta fatta
  nel frattempo su un'altra attività prevale. Ogni modifica resta nello storico.
- Dalla build 371 il menu del progetto attivo offre solo **Elimina** per questa operazione. La conversione è esplicita e funziona per qualunque progetto; nessuna
  migrazione automatica tocca i dati sincronizzati.
- **Elimina** (build 266) su un progetto con attività aperte usa la stessa
  conversione dopo conferma: le attività finiscono in Inbox, il progetto viene
  archiviato. Le build precedenti archiviavano lasciando le attività legate al
  progetto; `watchArchivedProjectsWithTasks` le segnala in cima a Progetti con
  **Sposta in Inbox** (annullabile, il progetto resta eliminato).
  Test: `test/project_delete_test.dart`.

## `due_date`

La colonna locale è rimossa con lo schema SQLite 11. Poiché i trigger dello
storico e l'indice `tasks_dates_idx` la citavano, la migrazione li ricrea dallo
schema Dart corrente; se il motore non supportasse `DROP COLUMN` la colonna
resterebbe inutilizzata senza bloccare l'avvio. L'export CSV non ha più la
colonna `due_date`.

La colonna Supabase resta: rimuoverla richiede una migrazione server con
approvazione esplicita. Il client non la invia più, quindi il server conserva
il valore esistente (normalmente nullo); i backup JSON vecchi che la contengono
si importano ignorandola.

## Ricerca

Dalla build 371 `+` e `>` sono caratteri di ricerca ordinari. Il pulsante di creazione rapida conserva sintassi e anteprima.

`TaskRepository.watchSearch` filtra in SQLite titolo, descrizione e nome del
progetto (`#` limita ai progetti), applica i filtri rapidi e restituisce al
massimo `searchLimit` (100) righe: prima le attive, poi le completate, poi per
data. Ogni input distinto apre una sola query; la ricerca non carica più
l'intero archivio in memoria. `%` e `_` digitati sono caratteri letterali.

Maiuscole e accenti non contano: `lib/domain/text_fold.dart` normalizza testo
e colonne allo stesso modo (`test/search_fold_test.dart`).

## Cambio di giorno

`CivilDayClock` (`lib/services/civil_day_clock.dart`) arma un solo timer per la
mezzanotte locale e lo riarma dopo lo scatto; non esiste polling. Alla ripresa
dall'uso in background la shell chiama `refresh()`, perché un timer può
scattare in ritardo mentre il processo è sospeso. Una scheda Web aperta
durante la notte mostra così la Oggi corretta senza interazioni. Il cambio di
giorno non produce scritture né outbox per le attività ordinarie.

Dalla build 275, una sottoscrizione SQL filtrata (`maintainDailyTasks`) riporta
le attività aperte arretrate con ricorrenza esatta `calendar:day:1` a oggi.
Si attiva all'avvio e cambia data con `CivilDayClock`; intercetta anche arrivi
successivi da sync/import senza polling. Esclude completate, eliminate, in
attesa, senza data, future e ogni altra ricorrenza (anche dal completamento).
Aggiorna data e stato aperto in transazione tramite il normale percorso
Lamport/outbox: stessa attività, serie, occurrence key e posizione; nessun
completamento, nuova occorrenza o cancellazione. Ripetere il passaggio è un
no-op. La rilettura in transazione evita di applicare snapshot superati.
La data aggiornata si sincronizza; non occorre una migrazione.

Solo in Oggi, le quotidiane sono presentate in fondo, separate da una linea
quando ci sono anche attività correnti ordinarie. Arretrate resta separato;
l'ordine relativo di ciascun gruppo e le posizioni salvate sono preservati.
Test: `test/daily_reschedule_test.dart` e `test/task_views_test.dart`.

## Serie ricorrenti

`setCompleted` è una sola transazione sulla riga salvata: un'attività già
completata o nel cestino non genera nulla, e un completamento non esiste mai
senza la sua occorrenza successiva. Una ricorrenza non riconosciuta (scritta
da una versione più recente) resta intatta e il completamento è rifiutato con
`UnknownRecurrenceException`.

**Prossima data** (`TaskRepositoryOccurrences`). La chiave può essere già
occupata, per esempio quando l'occorrenza di domani è stata spostata e
completata oggi. Se è libera si crea; se è di un'occorrenza aperta la serie
prosegue da quella; se è nel cestino dopo un Annulla si riattiva; se è di
un'occorrenza completata, `calendar` passa alla data seguente mentre
`afterCompletion` mantiene la data con chiave `AAAA-MM-GG#2`, `#3` e così via.
Lo stesso suffisso evita un ID eliminato definitivamente.

**Record di serie** (`TaskSeries`, `TaskSeriesStore`). Preferenza condivisa
`task_series:<seriesId>`: `anchor` (prima data), `rule` (regola a cui
appartiene) e `ended_after` (serie dichiarata conclusa). Esiste solo quando
serve: regole mensili e annuali dal primo completamento, oppure serie concluse.
Cambiare regola fa partire l'ancora dalla data scelta; spostare una sola
occorrenza generata non cambia la serie. Se la regola dell'attività non
coincide con quella del record, il record è ignorato e l'ancora è la prima
data fra le righe con la stessa regola. I client precedenti ignorano la chiave.

**Ricorrenze interrotte**, in Salute dati: ultima occorrenza completata,
nessuna aperta. Non compaiono le serie chiuse di proposito (occorrenza aperta
cestinata, ricorrenza tolta, «È conclusa»). «Riprendi» ricontrolla in
transazione e crea una sola occorrenza da oggi in avanti; nulla è automatico.

**Annullare un completamento** ritira l'occorrenza generata: finisce nel
cestino con `createdAt` e `deletedAt` uguali, scritti insieme. Così si
distingue da quella cestinata dall'utente (`deletedAt` successivo), che chiude
la serie. Una serie rimasta solo con occorrenze completate e ritirate è
interrotta e compare in Salute dati.

Test: `test/recurrence_series_test.dart`, `test/generative_sync_test.dart`,
`test/data_health_actions_test.dart`.

## Routine serale (build 327)

La spunta esplicita nell'editor salva immediatamente una preferenza di
presentazione in `app_settings`, chiave `evening_routine:<seriesId o taskId>`.
Non modifica date, ricorrenza, posizione o completamento e non genera outbox.
Fino alla build 351 la preferenza era locale al dispositivo; dalla 352 è
condivisa tramite `public.user_preferences`
([preferenze condivise](TODO_SYNC_AND_HISTORY.md#preferenze-condivise)) ed è ancora portabile con il
backup JSON. Se un'attività diventa ricorrente, la preferenza passa alla nuova
serie con una modifica sincronizzata.

In Oggi le attività contrassegnate già appartenenti alla vista sono raccolte in
fondo nel gruppo «Routine serale», inizialmente chiuso. Si apre/chiude a mano;
il conteggio è neutro, nessun timer o apertura automatica. Lo stato di apertura
è mantenuto durante la navigazione e si azzera nel nuovo giorno. Il gruppo
scompare se vuoto. Le altre quotidiane mantengono la presentazione precedente.
Progetti, Prossime e ricerca continuano a mostrare le attività normalmente.
Se la lettura delle preferenze fallisce, le attività restano tutte accessibili.

Test: `test/evening_routine_test.dart` (spunta, raggruppamento, riapertura
SQLite, serie e backup), oltre alle regressioni delle viste esistenti.

## Moduli delle attività

`TaskQueries` raccoglie le letture locali di `TaskRepository`.
`task_status.dart` definisce le regole di stato senza importare il parser
o chi invia le modifiche. `TaskEditorSession` collega bozze, attività
in attesa di invio, routine, esportazione e rilettura dopo il salvataggio.
Il desktop può chiedere di conservare la bozza tramite `TaskEditorHandle`.
`DraftQueue` serializza le scritture degli editor attività ed evento.
Ogni editor gestisce l'errore e conserva la possibilità di riprovare.

## Struttura della shell

`lib/main.dart` contiene avvio, tema, navigazione e layout della shell. Il
resto vive in librerie separate, testabili senza avviare l'app:

| File | Responsabilità |
| --- | --- |
| `ui/app_section.dart` | destinazioni principali |
| `ui/views/today_view.dart` | Oggi con gruppo Arretrate |
| `ui/views/upcoming_view.dart` | timeline Prossime e "Vai a data" |
| `ui/views/projects_view.dart` | progetti, sezioni, azioni e Sposta in Inbox |
| `ui/views/task_order.dart` | ordinamento di presentazione |
| `ui/completion_hold.dart` | riga completata (build 271) o cestinata con lo scorrimento (273) tenuta in lista durante l'animazione, già salvata |
| `ui/search.dart` | ricerca e accesso a Link per servizio |
| `ui/quick_add_sheet.dart` | composer rapido e bozza locale |
| `ui/shell/app_update_flow.dart` | controllo e installazione aggiornamenti |
| `services/civil_day_clock.dart` | giorno civile corrente |
| `ui/shell/daily_steps_controller.dart` | passi del giorno, obiettivo e celebrazione |

Le viste ricevono le righe già filtrate e un `tileBuilder`: non dipendono dalla
shell né dall'editor. Dalla build 239 i passi sono un `ChangeNotifier`
ascoltato solo da anello e Impostazioni: il controllo al minuto non ridisegna
più l'intera shell e notifica solo se passi o obiettivo cambiano.

## Prossime e ordinamento

Prossime calcola gli intervalli vuoti sulle date civili e li espande al
tocco; uno scorrimento verso il fondo amplia la finestra SQL di 30 giorni,
fino a 180, e «Vai a data» riparte da 30. I conteggi delle Impostazioni usano
aggregati SQLite e includono nel Cestino progetti e sezioni archiviati. Il
trascinamento di progetti e sezioni rilegge gli ID in ordine dentro una
transazione e rifiuta la modifica se l'ordine è cambiato. Lo stato `waiting`
e la colonna server `due_date` restano solo per compatibilità: nessuna
conversione implicita.

## Verifica

- `test/task_planning_view_test.dart`: viste, proiezione dello stato,
  riapertura, Sposta in Inbox con annullamento.
- `test/task_views_test.dart`: ordinamento, Oggi, Prossime, mezzanotte.
- `test/civil_day_clock_test.dart`: un solo timer, recupero dopo sospensione.
- `test/sync_foreground_test.dart`: ricerca in SQLite, ordine, limite, `%`.
- `test/database_migration_test.dart`: migrazione 10 → 11 con trigger e indice.

## Implementazione della build 393

Gli editor di attività ed eventi passano a `EditorDrafts.persist` le
modifiche o un valore nullo per cancellare la bozza tornata allo stato
iniziale. Ogni editor mantiene la propria coda. Salva e Salva nel calendario
condividono la protezione dai doppi invii e chiudono dopo il successo.
