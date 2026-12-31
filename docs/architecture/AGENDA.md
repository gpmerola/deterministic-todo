# Calendario (Android, copia sul Web)

Come funziona oggi. La storia build per build è nel [CHANGELOG](../../CHANGELOG.md)
e nella cronologia git di questo file. Nel codice il Calendario si chiama
ancora `agenda` (domini, canali, chiavi SQLite, tabelle Supabase): la
rinomina della build 233 è solo visibile. Disponibilità, blocchi e avvisi
Semble sono in [SEMBLE](SEMBLE.md#comportamento-nel-calendario).

## Pagine

`AgendaPager` gestisce la navigazione, la cache e i tentativi di lettura
per le griglie di 2, 3 e 4 settimane, che partono dal lunedì. Giorno
mantiene la propria lettura puntuale.

## Fonte dei dati

Il Calendario legge il **calendario di sistema Android** (`CalendarContract`):
tutti gli account che il telefono sincronizza, cioè Google e gli account
Exchange/Outlook (Outlook con «Sincronizza calendari», oppure Samsung Email
via Exchange ActiveSync). Todo non autentica nessun account e non chiama le
API di Google o Microsoft. Un account bloccato da Intune non compare.

`AgendaChannel` (Java) fa una sola query `Instances` per intervallo con le
sole colonne necessarie; le descrizioni sono ridotte in Java ai link di
riunione. Il link Meet è cercato anche nelle proprietà estese dell'evento
(una query per finestra). Il plugin `device_calendar_plus` gestisce permesso,
elenco calendari, creazione, modifica ed eliminazione. Dalla build 421,
`createCalendar` riceve il nome dell’account Todo tramite `CalendarOptionsAndroid`.
Il calendario locale viene creato solo su richiesta esplicita e riutilizzato
per le operazioni successive. Il test in `test/calendar_service_test.dart`
verifica anche che un altro account locale non venga selezionato.

Account di lavoro (diagnosi del 5 ottobre 2026): KCL arriva da Samsung Email
(Outlook per Android aveva smesso di inserire eventi), SLaM solo come
libero/occupato pubblicato e abbonato in Google; KCL non pubblica ICS.

## Regole

- **Solo locale.** Eventi, titoli, luoghi e note non vanno in SQLite, log,
  backup Todo o Supabase, perché possono contenere dati clinici. Eccezioni
  scelte dall'utente: la copia per il Web (titoli e luoghi, senza note), il
  backup del calendario «Todo» e delle scelte, e titolo e inizio degli eventi
  nascosti in Todo.
- **Scrittura solo esplicita.** Nessuna modifica automatica agli eventi.
  Modifica ed eliminazione solo se il calendario è scrivibile e l'utente è
  l'organizzatore (`IS_ORGANIZER`); gli inviti altrui si cambiano da chi li
  organizza.
- **Lettura su richiesta.** Nessun polling in background. Rilettura
  all'apertura, al ritorno in primo piano mentre è visibile, al trascinamento,
  dopo una modifica e al cambio di calendari o filtri. Dalla build 390, solo
  mentre il Calendario è aperto e l'app in primo piano, ogni 3 minuti chiede
  la sync a Google e rilegge (`autoSyncEvery`); dopo ogni richiesta rilegge
  ancora 30 secondi più tardi (`syncSettle`), quando Google ha di solito
  consegnato. Il timer si ferma uscendo dal Calendario o dall'app.
  Calendari, scelte e intervalli letti restano
  in memoria per la sessione (al massimo 64 intervalli), così riaprendo la
  vista compare subito e si aggiorna dietro.
- **Fuso.** Sempre l'IANA del sistema (`AgendaChannel.deviceZone`), riletto a
  ogni caricamento: in viaggio segue il telefono. Se il fuso proprio
  dell'evento ha uno scarto diverso, il dettaglio aggiunge l'orario originale.
  Nuovi eventi nel fuso del sistema o in uno IANA scelto; gap e ambiguità del
  cambio d'ora chiedono un altro orario.
- **Giorni.** Un evento compare in ogni giorno civile che interseca (fine
  esclusa); prima la giornata intera, poi per inizio, fine, titolo, id.

## Viste

Offerte: **4 settimane** (predefinita), **3 settimane**, **2 settimane** e
**Giorno**. La scelta è in `app_settings.agenda_view_mode_v4`; una vista non
più offerta (Mese ed Elenco dalla build 299, 3 giorni e Settimana dalla build
395, su richiesta dell'utente) diventa 4 settimane. 3 settimane, tolta nella
build 299, è tornata nella build 395 e una scelta salvata allora vale di
nuovo. Il cambio vista conserva la data selezionata.

- **2, 3 e 4 settimane** (`AgendaWeeksView`): dal lunedì, righe che si dividono
  l'altezza, ogni giorno mostra le voci che ci stanno e poi «+N». Giornata
  intera con sfondo del calendario; con orario: ora compatta («9», «16:30»)
  e titolo sotto. Le visite con tipo e minuti nel titolo mostrano una sigla
  (`calendarVisitCode`, build 426): «FU 15», «PV 60», «PV 90 C&A»,
  «FU 15 urg», «ADHD 75», «ASD 60»; TalkBack legge il titolo intero. Sabato e domenica con tinta
  leggera; si scorre di lato.
- **Giorno** (`AgendaDayPage`): 24 ore in scala, si apre poco prima del
  primo impegno, frecce e scorrimento per il giorno vicino.
- **Griglia oraria** (`layoutDayTimeline`, `TimelineScale`, puri): ore 7–21
  piene e allargate a ogni evento della pagina, le altre compresse a 14 dp;
  eventi che iniziano entro 30 minuti si dividono la larghezza, quelli più
  tardi vanno sopra con un rientro (al massimo 4 livelli); durata minima
  visibile 20 minuti. Linea dell'ora corrente ridisegnata ogni minuto da
  `AgendaNowTick`, solo in primo piano.
- **Sovrapposizioni** (`agendaOverlaps`): bordo rosso nei blocchi a orario
  che si sovrappongono (non contano giornata intera, attività, eventi
  consecutivi e copie dello stesso evento); il dettaglio le elenca.
- **Visite raggruppate** (solo nelle griglie a 2, 3 e 4 settimane): tre o
  più visite consecutive (pause fino a 15 minuti) degli stessi calendari
  diventano un blocco di solo testo (orari nel colore del calendario e numero
  di visite, senza riquadro, build 395); il tocco apre il giorno. Solo
  presentazione. Dalla build 396 il Giorno mostra le visite una per una, come
  gli altri eventi: il blocco lì non serviva (richiesta dell'utente).
- **Barre di più giorni** (`AgendaChip(day:)`): lati aperti dove continuano,
  titolo il primo giorno e il lunedì.
- **Colori**: palette dedicata (`AgendaPalette`), colore degli eventi miscelato
  alla superficie, testo scelto per contrasto almeno 4,5:1; colori personali
  dei calendari in `agenda_calendar_colors`.

**Barra in alto**: vista, mese toccabile, o i due mesi se il periodo li
attraversa («Dic / Gen», `periodLabel`) (salto alla data, pressione lunga per
periodo, fuso e copia), nuovo evento, ingranaggio e «Altro»
(ricerca, calendari e filtri). Il secondo tocco sulla scheda Calendario torna
a oggi. **Trascinare in basso** in ogni vista (`agendaPullPredicate`, griglia a
settimane avvolta in `_PullableHeight`) rilegge il Calendario e avvia la
sincronizzazione generale dell'app.

**Navigazione sul Web e su schermi larghi** (build 390, larghezza almeno 700
o Web): frecce ‹ › accanto al mese e pulsante «Oggi». Con la tastiera ← → e
PagSu PagGiù cambiano periodo, T torna a oggi; un clic nel Calendario gli
ridà i tasti. Sul telefono si scorre come prima.

**Oggi** ha in cima `TodayAgendaStrip`: al massimo due appuntamenti che
restano, «+N», icona con il numero di eventi di giornata intera, conto alla
rovescia breve («tra 25m»). Sparisce quando non resta nulla; il tocco apre la
giornata.

## Calendari e filtri

- Tutti i calendari, ordinati per account e nome. Una scelta esplicita
  prevale (`agenda_calendar_choices`, `{id: mostrato}`, solo locale);
  altrimenti vale la visibilità del telefono.
- **Duplicati**: stesso titolo (maiuscole e spazi ignorati), inizio, fine e
  giornata intera appaiono una volta, colore del primo calendario, elenco
  delle provenienze nel dettaglio. Gli eventi del calendario «Todo» non si
  uniscono mai.
- **Esclusi**: occorrenze annullate e titoli «Canceled/Cancelled/Annullato:»;
  festività (`hideHolidays`, predefinito); «Nascondi inviti senza risposta»
  (nessuna copia con risposta); «Nascondi eventi che contengono…» (per
  esempio «Tentative»); titoli in `agendaTitlesShownOnceAccepted` finché una
  copia non è accettata. Filtri in `agenda_filter`, applicati dopo l'unione.
- **Nascondi in Todo**: per occorrenza (`agendaEventKey`) o per serie
  (`agendaTitleKey`), con «Annulla» e «Ripristina» da Calendari. Se
  l'organizzatore sposta o rinomina l'evento, ricompare.
- **Evidenzia**: stella davanti al titolo (`AgendaMarks`), preferenza
  condivisa, solo presentazione.

## Eventi

- **Dettaglio**: orario, fuso, luogo (toccabile, apre Google Maps con
  `agendaMapsUri`; mai per link o riunioni), calendari, «Partecipa» per il
  primo link Teams, Zoom o Meet (anche Meet senza `https://`), Modifica,
  Elimina; nel menu Altro: Modifica solo in Todo, Nascondi, Evidenzia, crea
  attività «Preparare» (giorno lavorativo prima) o «Follow-up» (dopo), Apri
  nel calendario. La pressione lunga apre un menu breve.
- **Nuovo evento**: dal +, toccando uno spazio libero o tenendo premuto e
  trascinando a quarti d'ora. Titolo, giornata intera, giorno e ore in
  vista; calendario, ripetizione (giorno, feriali, settimana, mese, anno,
  «Fino al»), fuso, luogo e note sotto «Altre opzioni». Proposti solo i
  calendari scrivibili; preselezionato «Nuovi eventi in», che cambia solo
  per scelta esplicita. Bozze locali in `editor_draft:agenda:*` (Riprendi o
  Scarta). L'editor aspetta la conferma della scrittura.
- **Ricorrenti**: «Solo questa» (id d'istanza) o «Tutta la serie»
  (`updateRecurring`/`deleteRecurring`). Un'occorrenza già modificata
  (`ORIGINAL_ID`) si risolve con `seriesOccurrence`; eliminarla la marca
  annullata invece di cancellarla.
- **Calendario «Todo (solo telefono)»**: calendario locale creato al primo
  uso, non sincronizzato da Android. «Modifica solo in Todo» vi salva una
  copia (`todo-copy:*`, idempotente) e nasconde l'originale.
- **Attività nel Calendario**: «Mostra nel Calendario» nell'editor di
  un'attività (preferenza condivisa `agenda_task_link:task|series:<id>`):
  compare come voce di giornata intera con casella di spunta.
- **Ricerca**: dopo le attività, sezione Eventi con una query nativa
  (`titleQuery`, da un anno indietro a due avanti, maiuscole e accenti
  ignorati), 30 risultati più vicini.

## Sincronizzazione con Google

Todo scrive nel calendario di Android; il sync adapter dell'account porta le
modifiche ai server. Per non aspettare, l'app chiede ad Android una sync
manuale urgente senza nominare l'account
(`ContentResolver.requestSync(null, CalendarContract.AUTHORITY, …)`), al
massimo ogni 2 minuti (`AgendaCloudSync`): all'apertura, al ritorno in primo
piano, ogni 3 minuti col Calendario aperto, dopo una modifica e dopo le
richieste del Web. Il trascinamento manda `force` e salta il limite dei 2
minuti (build 390).
Diagnostica nel provider ADB `todo_sync_debug` (`agenda_cloud_sync_*`).

## Copia sul Web

Il browser non vede i calendari del telefono: il telefono carica su Supabase
una **copia** di ciò che mostra (`buildAgendaMirror`, `AgendaMirror`) e il Web
la legge (`WebAgendaService`). L'utente ha accettato titoli e luoghi su
Supabase; note e descrizioni non vengono mai inviate.

- **Contenuto**: calendari mostrati (nome, colore, scrivibile, principale,
  locale), eventi da 30 giorni indietro a 24 mesi avanti (731 giorni, al
  massimo 3.500 eventi, tagliati a giorni interi) con titolo, luogo, orari
  UTC (date civili per la giornata intera), link riunione e fuso; eventi
  nascosti e filtrati restano e il Web li toglie con le preferenze condivise.
- **Invio**: all'avvio e al ritorno in primo piano (al massimo ogni
  10 minuti), dopo ogni modifica e dai job in background. Solo se cambia
  (impronta SHA-256 in `agenda_mirror_fingerprint`, al più ogni 6 ore anche
  se uguale). Per differenze (`apply_agenda_snapshot_delta_v1`) quando il
  server ha ancora l'ultima copia di questo telefono, altrimenti sostituzione
  atomica (`replace_agenda_snapshot_v1`, massimo 5.000 eventi).
- **Web**: legge `agenda_events` nel fuso del browser e tiene in memoria fino
  a 8 intervalli finché `events_digest` non cambia. Realtime su
  `agenda_snapshots` e `agenda_requests` solo mentre il Calendario è
  visibile. L'intestazione dice l'ora della copia e le modifiche in attesa.
- **Modifiche dal Web**: il Web mette `create`, `update` o `delete` in
  `agenda_requests` (RLS, al massimo 100 aperte, payload fino a 8 KB); il
  telefono le prende una sola volta (`claim_agenda_requests_v1`), le applica
  con le regole dell'Agenda e chiude con `complete_agenda_request_v1` (`done`
  o `failed` con motivo). Una richiesta rimasta a metà diventa dopo
  30 minuti «Esito sconosciuto» e non viene ripetuta. Il Web mostra l'effetto
  previsto «In attesa ·»; i rifiuti con motivo offrono «Riprova».

## Lavoro in background (Android)

Senza polling né timer nell'app, dopo l'accesso alla sincronizzazione:

1. **Calendario cambiato**: `JobInfo.TriggerContentUri` sul provider,
   raggruppato 5 s (massimo 2 minuti), con rete. Prima di avviare Dart
   calcola l'impronta delle occorrenze nella finestra; se non cambia finisce.
2. **Ogni ora circa**: applica le richieste del Web, carica la copia se
   cambiata, ripristina il job 1 dopo un riavvio.
3. **Nuovo tentativo** dopo un invio fallito: 2, 4, 8… minuti, massimo un'ora.

Se il motore dell'app è vivo il lavoro passa da lì; altrimenti un motore
headless (`agendaBackgroundMain`) fa un solo giro entro 90 secondi.
`BackgroundSessionStorage` non cancella mai la sessione salvata: se il
rinnovo fallisce il giro risponde `retry` e l'uscita dall'account resta
all'app. Esiti `done`, `retry` o `stop` (job cancellati fino alla
riprogrammazione). Nessun contenuto nei log.

## Backup del Calendario

`buildAgendaBackup` salva in `agenda_backups` (una riga per utente) gli eventi
completi del calendario «Todo», note e ricorrenze comprese, e le scelte
(filtri, nascosti, calendari mostrati, colori, «Nuovi eventi in», vista,
flag attività). Gli id dei calendari diventano «account␟nome»; le scelte di
calendari non ancora presenti restano da parte (`agenda_backup_unmatched`) e
si applicano quando compaiono. Invio solo se l'hash cambia, con
`save_agenda_backup_v1(…, base_hash)`: il server rifiuta (`conflict`) di
sovrascrivere un backup che il telefono non conosce. **Ripristina** (da
Impostazioni → Avanzate → Backup del Calendario o dalla nuvola nella barra)
inserisce solo gli eventi assenti, prima le serie e poi le eccezioni;
**Usa questo telefono** sostituisce il backup del server.

## Avvisi

- **Promemoria** a 30 minuti per gli eventi con orario visibili:
  [PROMEMORIA_CALENDARIO](PROMEMORIA_CALENDARIO.md).
- **Nuove visite urgenti**: all'avvio e al ritorno in primo piano, eventi
  dei prossimi 90 giorni con «urgente/urgenti/urgent» come parola intera e
  una parola di visita (visita, consulto, consultation, appointment,
  assessment, follow-up), escluse le forme negative. Ogni occorrenza si
  segnala una volta (memoria di soli hash); canale Android dedicato, testo
  senza dettagli clinici.
- **Collegamento Home** (Impostazioni → Avanzate → Aggiungi alla schermata
  Home): `ShortcutManager.requestPinShortcut`, apre il Calendario.

## Stima lavoro privato

Solo Android, dalla barra in alto di Oggi, importi visibili solo al tocco.
`PrivateEarningsService` legge su richiesta gli eventi del mese (corrente o
uno dei tre precedenti) dei calendari OPUK, Semble, heydoc e Online
Psychiatry, anche se nascosti, e mostra **maturato** (appuntamenti terminati)
e **previsto** (maturato più programmato). Con chiave e cognome Semble le
visite Semble vengono dalle prenotazioni (`estimateWithSembleBookings`).
Dalla build 422 una tabella mostra visite svolte, future e importo per tipo;
`earnings-notes`, chiusa, elenca ciò che resta fuori dai totali (DNA,
cancellate, pagamento online in attesa o fallito, senza prezzo). Una visita
finita vale come svolta finché Semble non dice altro: la clinica non segna gli
arrivi (nessuno su 82 visite a dicembre 2026), quindi l'app non può
distinguere una visita saltata e mai registrata. Tariffario OPUK di settembre 2026 in
`lib/domain/private_earnings.dart`: riconoscimento da etichette e durata,
tipi non riconosciuti contati come non valorizzati, nessuna estrapolazione.
ASD: £138 per gli appuntamenti da 60 minuti del vecchio percorso (titolo con
«OLD» o data precedente al 7 dicembre 2026, build 424); il nuovo percorso a
tre appuntamenti non ha ancora una tariffa e resta senza prezzo.
Semble restituisce le prenotazioni di tutta la clinica, quindi un mese occupa
più pagine: se ne chiedono tre insieme. L'ultima stima di ogni mese resta in
memoria fino alla chiusura dell'app e si vede subito mentre si aggiorna.
Importi lordi stimati. Nuove tariffe e statement seguono la
[procedura](../operations/TARIFFE_LAVORO_PRIVATO.md).

### Storico mensile (build 430)

`EarningsHistory.saveIfDue` gira con il controllo orario in background, mai
all'avvio, e salva al massimo un mese per volta:

| Quando | Che cosa salva |
|---|---|
| Ultimo giorno del mese, dalle 18 | Svolte e previste: «provvisorio» |
| Dal giorno 2 del mese dopo | Una seconda lettura, definitiva |
| Mese mancante fra i tre precedenti | Appena possibile (telefono spento, prima installazione) |

Se Semble non risponde salva la stima del solo calendario, la segna incompleta e
riprova: ogni ora l'ultima sera, poi ogni 12 ore. Un mese completo non è mai
sostituito da uno incompleto o vuoto.

Ogni mese è una voce `earnings_month:AAAA-MM` di `app_settings`: sul telefono e
nei backup, non replicata fra dispositivi. Contiene conteggi per tipo, minuti,
urgenza, età, pagatore, esito e tariffa di quel momento; mai date di visite, titoli
o pazienti. `visitSource` ricava i campi dal tipo di appuntamento:

- assicurazione per nome (PLE, Kove, Vitality, AVIVA, WPA e simili), «Altra assicurazione» o
  «Assicurazione non specificata» quando Semble scrive solo «Insurance»;
- «Self pay» quando non c'è alcuna etichetta (confermato dall'utente);
- «(R)» è Referral, cioè come arriva il paziente: il pagatore resta «non
  indicato». Semble lo scrive nella scheda del paziente, che la chiave API non può
  leggere (`forbidden`, verificato il 31 dicembre 2026);
- sigle ignote conservate come sono, gruppo «da chiarire». Fuori
  da Semble un testo ignoto diventa «Non riconosciuto», perché può essere un nome;
- età «Non indicata» quando il tipo non la dice, come in quasi tutti i follow-up.

«Esporta CSV» condivide, solo con un tocco, due file (build 432): il riepilogo
(`earningsSummaryCsv`) affianca i mesi con visite e guadagno per totale, tipo,
pagatore, età, urgenza, tariffa ed esito; il dettaglio (`earningsCsv`) ha una riga
per gruppo. Entrambi comprendono il mese in corso, come provvisorio, senza salvarlo.

## Codice e test

`AgendaPeriod` applica lo stesso filtro e lo stesso adattamento sia alla
cache sia alla lettura aggiornata. La vista fornisce la funzione Semble.
Il dominio usa l'esito della visita e lo stato di cancellazione senza
importare la feature. I tipi di intervallo e il lunedì di riferimento sono
in `agenda_period.dart`. Le griglie non importano le altre viste.
Gli adattatori Android e Web condividono il contratto astratto. Solo
Android usa il provider nativo.

- Dominio puro: `lib/domain/agenda.dart` (unione, filtri, giorni, link),
  `agenda_links.dart`, `agenda_request.dart`, `private_earnings.dart`.
- Servizi: `agenda_service.dart` (contratto, visibilità e scelte),
  `android_agenda_service.dart` (provider, cache e permessi),
  `agenda_web_service.dart`, `agenda_mirror.dart`, `agenda_phone_sync.dart`,
  `agenda_requests.dart`, `agenda_backup.dart`, `agenda_tasks.dart`,
  `agenda_marks.dart`, `agenda_reminders.dart`, `agenda_urgent_visits.dart`,
  `lib/background/agenda_background.dart`.
- Interfaccia in `lib/ui/views/agenda_*`: `agenda_view.dart` (barra e
  pagine), `agenda_weeks_view.dart`,
  `agenda_day_view.dart`, `agenda_event_flows.dart`, `agenda_event_sheet.dart`,
  `agenda_event_editor.dart`, `today_agenda_strip.dart`.
- Android: `AgendaChannel.java`, `AgendaBackground.java`,
  `AgendaBackgroundJob.java`, `AgendaLocalEvents.java`.
- Test: `test/agenda_*_test.dart`, `AgendaChannelTest.java`,
  `AgendaBackgroundTest.java`, `AgendaLocalEventsTest.java`,
  `tools/sql-tests/agenda_*.mjs`.
