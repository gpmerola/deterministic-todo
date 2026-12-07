# Calendario unificato (Android)

Nome visibile «Calendario» dalla build 233. Identificatori di dominio, canali,
chiavi SQLite e contratti Supabase restano `agenda`: nessuna migrazione dati
legata alla rinomina.


## Semble nel browser — build 326

- `sembleSupported` (in `platform_runtime_*`) è vero su Android e sul web.
  Impostazioni → Semble, il refresh di `SembleLayer` dopo il caricamento del
  Calendario e i blocchi («+ → Semble», «Blocca in Semble») ne dipendono; i
  blocchi non escludono più `writesViaPhone`, perché sono chiamate dirette a
  Semble e non scrivono eventi nel telefono.
- Sul web `SembleSettings` usa `flutter_secure_storage_web`: chiave e cache
  restano nel browser, cifrate con WebCrypto, mai nell'account o in Supabase.
  È meno protetto del Keystore (chi controlla quel profilo del browser può
  leggerla); «Elimina chiave» la cancella da quel solo browser.
- L'API `open.semble.io/graphql` risponde con `access-control-allow-origin: *`
  e accetta `x-token` (verificato il 7 novembre 2026). Il link iCal non è
  offerto sul web: `api.heydoc.co.uk`, dominio del feed, non invia
  intestazioni CORS (verificato sulla radice, non sul feed privato).

## Disponibilità sopra un'indisponibilità — build 355

- Prima la nuova disponibilità si aggiungeva accanto all'indisponibilità
  dello stesso giorno, che in Semble prevale: il giorno restava bloccato.
  Ora `createSembleBlock(available: true)` legge le regole del giorno e
  `planAvailabilityOver` (`lib/features/semble/domain/semble_replace.dart`) decide: ogni
  indisponibilità di un solo giorno che si sovrappone all'orario scelto
  viene tolta e le sue parti fuori dall'orario sono ricreate (tipo Other),
  così si apre solo la finestra scelta. Ordine: disponibilità, parti da
  conservare, rimozione; un errore a metà lascia il giorno bloccato, mai
  aperto più del voluto.
- Blocchi ricorrenti o di più giorni (ferie, orario settimanale) non sono
  mai tolti: l'avviso dice di toglierli da Semble.
- «Annulla» toglie disponibilità e parti ricreate e rimette ogni
  indisponibilità rimossa con lo stesso orario, tipo Other (tipo e commento
  originali non tornano). Test: `test/semble_replace_test.dart`,
  `test/semble_block_test.dart`.

## Disponibilità e blocchi singoli — build 323

- `createUnavailability(available: true)` manda `unavailability: false` e
  nessun `unavailabilityType`: una disponibilità in più di un giorno. Il
  modulo «+ → Semble» sceglie tra le due; `SembleTodoBlock.available` lo
  ricorda.
- `SembleLayer.oneOffRules(today)` restituisce le regole senza ricorrenza
  non finite; Impostazioni → Semble le elenca con i blocchi di Todo non
  ancora letti e permette `deleteAvailability` dopo conferma. Le regole
  ricorrenti (orario settimanale della clinica) non sono mai offerte per la
  rimozione.

## Bordo ambra tolto stabile — build 322

- `sembleOverlapKey` è ora `k:` + SHA-256 di `AgendaEntry.key` (titolo,
  inizio, fine, giornata intera): l'`EVENT_ID` del provider cambia quando
  alcuni adattatori (Outlook, Exchange) risincronizzano, e la chiave
  `instanceId|inizio` delle build 307–321 non trovava più l'evento.
  `sembleLegacyOverlapKey` resta accettata in lettura; togliere l'esclusione
  rimuove entrambe. `sembleConflictPlan` usa la stessa chiave per l'id della
  notifica, quindi niente secondo avviso dopo una risincronizzazione (un solo
  avviso ripetuto può comparire al passaggio alla 322).

## Slot liberi Semble — build 318

- `SembleClient.slots` legge `availabilitySlots` (`startLocal`/`endLocal`,
  ora di Londra, `sembleLocalTime`) per oggi + 28 giorni, dopo ogni lettura
  riuscita delle regole. `SembleLayer._bandsOf` sostituisce, nei giorni
  coperti, le fasce verdi delle regole con gli slot uniti
  (`sembleSlotBands`); le indisponibilità restano dalle regole. Senza slot
  (errore, giorni oltre la finestra, chiave rifiutata) il verde resta quello
  delle regole. Bordo ambra e avvisi seguono lo stesso verde in app. Dalla
  build 321 gli slot letti sono salvati (`semble_slots_cache`, solo istanti)
  e `SembleConflicts.check` li passa a `sembleConflicts`, che nei giorni
  coperti usa `sembleSlotBands`.
- Verifica con lo script Apps Script del 3 novembre 2026: 12 slot in 7
  giorni, campi `startLocal`, `endLocal`, `user`, `room`.

## Blocchi Semble rimovibili — build 317

- `createSembleBlock` salva in `SembleSettings.todoBlocks` (Keystore,
  `semble_todo_blocks`) id, giorno e orari di Londra del blocco creato;
  l'Annulla lo toglie. Impostazioni → Semble li elenca con «Rimuovi»
  (`deleteUnavailability` dopo conferma, poi `SembleLayer.reset`).
- Dopo ogni lettura riuscita delle regole `pruneTodoBlocks` elimina i
  blocchi finiti e quelli della finestra letta il cui id non è più tra le
  regole (tolti in Semble). `clear()` svuota l'elenco.
- Permessi della chiave del 2 novembre 2026 verificati con uno script Apps
  Script: `createAvailability` e `deleteAvailability` ammessi; prenotazioni,
  task, pazienti e fatture solo letti dove permesso o negati.

## Semble senza chiave — build 312–314

- **Fonti.** `SembleLayer.refresh` prova nell'ordine: API con la chiave
  (regole e, con il cognome, prenotazioni); per le prenotazioni il link
  iCal (`SembleIcalClient`, una GET senza `x-token`, `parseSembleIcal` in
  `features/semble/domain/semble_ical.dart`); altrimenti nessuna prenotazione diretta
  (`google`, build 313): restano gli eventi del calendario Google «Semble»,
  che uno script Apps Script dell'utente riempie dal feed iCal ogni 30
  minuti (verificato il 30 ottobre 2026: calendario di proprietà, eventi
  senza UID del feed). Le regole invece vengono dall'ultima lettura salvata.
  `bookingsSource` (`api`, `ical`, `google`, `none`),
  `googleCalendarVisible` (dall'ultimo `adjustEntries`), `rulesFromCache`,
  `rulesSavedAt`, `bookingsSavedAt` e `icalFailure` alimentano Impostazioni
  → Semble.
- **Dati salvati.** `SembleSettings` (Keystore, mai in backup, log o
  Supabase): `semble_rules_cache` ora con `savedAt` (facoltativo: le cache
  precedenti restano leggibili) e `semble_ical_link`. `clear()` elimina
  chiave e cache ma non il link, che è la riserva senza chiave.
  `semble_bookings_cache`, scritto solo dalla build 312, viene eliminato al
  primo `refresh` della 313: una prenotazione vecchia poteva mostrare una
  visita annullata.
- **iCal.** Solo `https` (`webcal` convertito). Tempi con `Z` sono istanti;
  con `TZID` o senza fuso sono ora di Londra (`londonWallClock`). Giornate
  intere ignorate, `STATUS:CANCELLED` diventa visita annullata, fine
  mancante da `DURATION`, dai minuti del titolo o 15 minuti. Le RRULE non
  sono espanse: le prenotazioni Semble sono singole. Le visite passano da
  `sembleAdjustEntries`, quindi la copia del calendario Google le nasconde
  allo stesso minuto.
- **Come lo script (build 314).** Lo script Apps Script dell'utente
  (`syncSemble`, ogni 30 minuti, scrive nel calendario «Semble» dedicato)
  scarta `IGNORA` e rinomina con `RINOMINA`/`pulisciTitolo`;
  `sembleIcalIgnored` e `sembleIcalTitle` ne sono la copia in Dart, con
  test. Con `bookingsSource == ical` l'adattatore riceve `feedUntil`: le
  copie future del calendario Semble prima di quella data senza prenotazione
  viva allo stesso minuto sono nascoste solo nella vista, al massimo
  `sembleMaxStaleCopies` (5, come `MAX_CANCELLAZIONI`); oltre, nessuna.
  Presuppone che il calendario «Semble» contenga solo eventi dello script.
- **Ritmo.** La lettura è limitata per tentativo (15 minuti, stessa
  giornata), non più solo per successo: una chiave rifiutata non genera una
  richiesta a ogni apertura del Calendario. Il trascinamento forza.
- **Scritture.** `canBlock` è falso con la chiave rifiutata; nessuna
  scrittura passa dal link iCal.

## Inviti e bordo ambra per singolo evento — build 307

- **Inviti senza risposta.** `sembleOverlaps` conta anche gli eventi
  `unanswered` (`agendaBusyMinutes(unanswered: true)`): un invito Teams in
  orario prenotabile ha bordo e notifica. `bandsFor` continua a escluderli,
  quindi la fascia verde libera non cambia.
- **Bordo tolto a mano.** «⋯ → Togli il bordo ambra» salva
  `sembleOverlapKey` (`instanceId|inizio ms`) con scadenza alla fine
  dell'evento in `SembleSettings.ignoredOverlaps` (Keystore, mai in backup
  o Supabase). `SembleLayer.overlapsFor` le esclude salvo `includeIgnored`,
  `SembleConflicts.check` non le notifica, «Rimetti il bordo ambra» le
  toglie. Un cambio d'orario cambia la chiave e il bordo torna. Nessuna
  scrittura in Semble.

## Dalla notifica alla scheda, codice Semble riordinato — build 306

- **Tocco sulla notifica.** `AgendaSembleConflicts.java` aggiunge all'intent
  `OPEN_CALENDAR` solo l'istante d'inizio del primo evento e se è l'unico.
  `CalendarLaunchRequest` lo conserva fino a `consumeLaunch`, che risponde
  false, true o `{start, single}`. In Dart `CalendarLaunch` arriva ad
  `AgendaView.launch` (un `ValueNotifier` della shell, consumato una volta):
  dopo il primo caricamento e `SembleLayer.refresh`, la vista legge il
  giorno e apre la scheda dell'evento non visita che inizia in quell'istante,
  altrimenti il giorno.
- **Intestazione.** Restano vista, + e menu «Altro»; il selettore calendari
  è la prima voce del menu (icona filtro accesa se qualcosa è nascosto).
  Nessun pulsante Oggi: nelle griglie si torna con uno scorrimento, nel
  giorno il pulsante resta quando non si è su oggi.
- **Mese per mese (build 354).** Due frecce doppie nell'intestazione
  («Mese prima», «Mese dopo») saltano di un mese in ogni vista, Web e
  Android; lo scorrimento resta di una pagina. 3 giorni e Settimana aprono
  la pagina che contiene il giorno 1; 2 e 4 settimane contano come il mese
  con più giorni visibili e aprono la griglia che mostra di più il mese
  scelto. Salto immediato, senza animazione, per non caricare le pagine
  intermedie. Logica pura in `agenda_month_jump.dart`, test in
  `test/agenda_month_jump_test.dart`.
- **Viste.** `AgendaViewMode` ha solo 3 giorni, settimana, 2 e 4 settimane;
  `AgendaViewMode.parse` porta a 4 settimane i nomi tolti o sconosciuti
  (preferenza v4, v3, v2 e backup). Il loader non legge più giorni: lo fanno
  le viste. Le parti comuni delle griglie sono in `agenda_chip.dart`.
- **Semble.** Tutto in `lib/features/semble/` ([confini](SEMBLE.md)).
  `semble_service.dart` riesporta `semble_client.dart` (tutte le
  operazioni ammesse elencate in un punto), `semble_settings.dart` e
  `semble_layer.dart`. Le conversioni ora di Londra ↔ istante
  (`londonWallClock`, `londonDigitsOf`, `sembleBlockFor`, `sembleZoneShift`)
  sono in `features/semble/domain/semble_time.dart`, con test sui due cambi d'ora.

## Avviso in background per eventi in orario Semble — build 304

Richiesta dell'utente: sapere degli eventi importati da soli (Teams, KCL)
che cadono in un orario prenotabile mentre l'app non è aperta.

- **Quando.** Nessun nuovo job né polling: `runAgendaBackground('reminders')`
  e `AgendaPhoneSync.background('reminders')` chiamano
  `SembleConflicts.check()` dopo `AgendaReminders.refresh()`. Il job parte
  quando il provider calendario cambia (fingerprint dei prossimi 8 giorni)
  e una volta al giorno; serve quindi che i promemoria siano attivi.
  Nell'engine dell'app il controllo salta se l'app è in primo piano: il
  bordo ambra si vede già e il registro non viene consumato. Dalla build
  305 parte anche quando l'app passa in background (una volta per uscita),
  così un evento creato o visto in Todo viene notificato senza attendere un
  altro cambiamento del calendario.
- **Dati.** Nessuna chiamata a Semble: ogni lettura riuscita salva in
  `SembleSettings` (Keystore) regole e finestra (`SembleRule.toJson`, solo
  date e orari). `sembleConflicts` cerca nei prossimi 14 giorni, entro la
  finestra, gli eventi non finiti, non visite (calendario Semble o
  prenotazione), bloccabili in un giorno di Londra e sovrapposti a una
  fascia disponibile. Calendari nascosti esclusi.
- **Notifica.** `notifySembleConflicts` passa solo hash
  (`semble|instanceId|start`), inizio e fine. `AgendaSembleConflicts.java`
  tiene il registro con scadenza alla fine dell'evento, una notifica
  riassuntiva (giorno e ora per un evento, il numero per più eventi),
  visibilità privata, tocco su `OPEN_CALENDAR`. Interruttore
  `semble_conflict_alerts` in Impostazioni → Semble; «Elimina chiave» toglie
  anche cache e preferenza.

## Proposta alla creazione e visite annullate — build 303

- **Alla creazione.** Dopo il salvataggio dal modulo, se l'evento (non in
  un calendario nascosto) supera `_canSembleBlock`, al posto del semplice
  «Evento salvato» compare uno snackbar di 10 secondi (`persist: false`)
  con «Blocca in Semble»: è lo stesso `perform(sembleBlock)` della scheda.
- **Annullate.** `sembleAdjustEntries` aggiunge ogni prenotazione con
  `deleted` la cui fine è dopo `now`, senza una prenotazione viva né un
  evento allo stesso minuto, con id `semble-booking:cancelled:<ms>` e titolo
  «Annullata · tipo». `isSembleCancelled` la esclude da
  `agendaBusyMinutes` (lo slot torna verde), dai gruppi di visite e dai
  conflitti rossi; è una visita per `sembleOverlaps`. Giornata, settimane e
  griglie la disegnano vuota, sbiadita e barrata; la scheda Semble dice che
  l'orario è di nuovo libero. Nessun dato del paziente.

## Bordo ambra solo sul futuro — build 302

Su richiesta dell'utente `SembleLayer.overlapsFor` passa `now` a
`sembleOverlaps`, che salta gli eventi con fine non successiva: un evento
passato non ha più bordo ambra né pulsante «Blocca in Semble». Il calcolo
avviene a ogni disegno, senza timer: un evento che finisce mentre la vista è
aperta perde il bordo al ridisegno successivo.

## Blocco dagli eventi ambra e niente barretta — build 301

- **Un tocco.** `AgendaEventFlows._canSembleBlock`: evento a orario, non
  attività, in un solo giorno di Londra (`sembleBlockFor`), con
  `SembleLayer.canBlock` e almeno una sovrapposizione da `overlapsFor`. La
  scheda mostra allora il pulsante pieno «Blocca in Semble»
  (`agenda-sheet-semble-block`, `AgendaEventAction.sembleBlock`), che è la
  conferma esplicita e chiama `createSembleBlock` sull'intero orario
  dell'evento (Other, senza commento, Annulla per 8 secondi). Dopo la
  rilettura la fascia è indisponibile: bordo e pulsante spariscono, quindi
  un secondo tocco non crea un doppione.
- **Griglie.** Su richiesta dell'utente («clutter») `AgendaSembleStrip` è
  stata tolta: le celle di 2 e 4 settimane non hanno più la barretta né i
  5 dp in meno; restano il bordo ambra e le fasce nelle viste orarie. La
  legenda delle Impostazioni usa `SemblePalette.legend*`.

## Ritocchi Semble — build 300

- **Gruppi nelle griglie.** In 2 e 4 settimane `AgendaDayCell` passa
  `onTap: onDay` a `CalendarVisitGroup`: il tocco apre la giornata, dove il
  gruppo si espande nelle visite. Giorno, Settimana e 3 giorni invariati.
- **Blocco.** `createUnavailability` usa per default `other` e invia
  `comment` solo se passato; Todo non lo passa. Il modulo non mostra tipi.
  Lo snackbar «Bloccato in Semble» ha `persist: false` (con un'azione
  Flutter lo terrebbe fino alla chiusura).
- **Eventi in orario prenotabile.** `sembleOverlaps` restituisce gli id
  degli eventi a orario, non attività né inviti senza risposta, che non sono
  visite (prenotazione Semble o calendario Semble, ricordati da
  `adjustEntries`) e toccano una fascia disponibile prima del taglio degli
  occupati. Giornata e settimane li bordano d'ambra
  (`SemblePalette.overlap`), le griglie con una riga ambra a sinistra; il
  conflitto fra eventi resta rosso e prevale.
- **Palette.** `SemblePalette` riunisce i colori: visite (il calendario
  Semble prende `visit` al posto del colore di sistema), disponibilità,
  bordo, indisponibilità, legenda delle Impostazioni e ambra, con varianti per
  il tema scuro.

## Calendario più semplice — build 299

Richiesta dell'utente (23 ottobre 2026: «il calendario è inondato di
funzioni»). Scelte confermate da lui: la vista 4 settimane resta; via
3 settimane, Mese ed Elenco; il resto della proposta approvato.

- **Viste.** `AgendaViewMode.offered` esclude `threeWeeks`, `month` e
  `list`: il menu le mostra solo se sono la vista corrente. La preferenza
  passa alla chiave v4: alla prima lettura la v3 (o la v2) viene copiata con
  `orOffered`, quindi una vista tolta diventa 4 settimane una sola volta; il
  ripristino di un backup fa lo stesso. I renderer restano nel codice (test e
  griglia condivisa con 4 settimane).
- **Barra.** L'Assistente ✨ (`agenda-ai-capture`) è una voce del menu
  «Altro»; restano Vista, Oggi, +, Calendari e Altro.
- **Scheda evento.** In vista Partecipa, Modifica ed Elimina; Modifica solo
  in Todo, Nascondi, Preparare, Follow-up e Apri nel calendario sono nel menu
  `agenda-sheet-more`, con le stesse azioni di prima.
- **Nuovo evento.** Titolo, «Tutto il giorno», giorno e ore in vista;
  calendario, ripetizione, fuso, luogo e note dietro «Altre opzioni»
  (`agenda-event-more`). Restano aperti modificando un evento, con una
  proposta che ha luogo o note, con una bozza ripristinata che li usa e
  quando il calendario predefinito manca.

## Disponibilità Semble — build 285

Richiesta dell'utente (22 ottobre 2026): vedere nel Calendario le fasce di
disponibilità impostate in Semble, il gestionale della clinica privata. Primo
passo in **sola lettura**, Semble → Todo.

- **Cosa si vede.** Nelle viste Giorno, 3 giorni e Settimana
  `AgendaSembleBands` disegna dietro agli eventi una tinta verde con bordo a
  sinistra dove la regola rende prenotabili, e righe grigie dove una
  indisponibilità blocca l'orario. Le indisponibilità fuori dalle fasce
  disponibili restano visibili (per esempio una sera bloccata). Le fasce
  ignorano i tocchi: toccare uno spazio libero crea ancora un evento.
- **Spazi liberi (build 287).** Su richiesta dell'utente il verde mostra
  solo il tempo prenotabile e libero: `sembleFreeBands` sottrae alle fasce
  disponibili i minuti di `agendaBusyMinutes`, cioè gli eventi già filtrati
  e uniti della giornata con orario, esclusi giornata intera, attività Todo
  e inviti senza risposta (contorno tratteggiato). Gli eventi a cavallo
  della mezzanotte sono tagliati al giorno. Vale per fasce e barretta; le
  indisponibilità non cambiano. Calcolo solo in memoria a ogni disegno.
- **4 settimane e Mese (build 286, tolta nella 301).** Su richiesta dell'utente, che usa
  soprattutto le 4 settimane: `AgendaSembleStrip` disegna sotto la data di
  ogni `AgendaDayCell` una barretta di 4 dp che va dalle 07:00 (bordo
  sinistro) a mezzanotte (bordo destro), verde per le fasce prenotabili e
  grigia per quelle bloccate; la descrizione testuale degli orari è nella
  semantica. Solo i giorni con fasce perdono 5 dp per gli eventi; gli altri
  restano identici. Elenco, ricerca, ✨ e copia per il Web non mostrano
  Semble.
- **Appuntamenti.** Le prenotazioni arrivano già dal calendario Google
  alimentato dal feed iCal di Semble (script Apps Script esterno all'app) e
  sono eventi normali: il livello Semble non legge né duplica appuntamenti.
  Sono regole configurate, non la prova che uno slot sia libero.
- **Dati.** `lib/features/semble/domain/semble_availability.dart`, puro: `SembleRule`
  (ricorrenza `daily`/`weekly` con `interval` e `daysOfTheWeek` 0 = domenica,
  date di inizio e fine, `exclusions`) e `sembleBandsFor`, che unisce le
  disponibilità e vi sottrae le indisponibilità. Forme sconosciute (altre
  frequenze, orari non validi) sono scartate, mai indovinate.
- **Rete.** `lib/features/semble/services/semble_service.dart`: `POST
  https://open.semble.io/graphql` con header `x-token`. Le sole operazioni
  inviate sono `query { __typename }` (verifica della chiave) e
  `availabilityRules(userIds, dateRange, pagination)` con i campi `id`,
  `unavailability`, date, orari, `exclusions` e `recurrence`. Mai mutazioni
  (`createAvailability`, `updateAvailability`, `deleteAvailability`), mai
  `room { … }` (vietato alla chiave, permesso `settingsGeneral`), mai
  `comment`, che può contenere nomi. Se lo schema rifiuta `exclusions`
  come scalare la lettura è ripetuta senza. Errori GraphQL con HTTP 200
  sono classificati (`UNAUTHENTICATED`, `FORBIDDEN`) e non registrati.
- **Quando legge.** `SembleLayer.shared` legge da 7 giorni prima a 92 giorni
  dopo oggi al caricamento del Calendario (avvio, ritorno in primo piano),
  al massimo ogni 15 minuti; pull-to-refresh e cambi di calendari forzano
  la lettura. Pagine da 50, al massimo 10. Nessun polling, job o cache su
  disco: le regole restano in memoria per la sessione. Fuori dalla finestra
  letta non si disegna nulla, per non mostrare un quadro incompleto.
- **Fuso.** Le regole sono orari civili della clinica (`Europe/London`). Se
  il telefono è in un altro fuso il livello è nascosto e Impostazioni lo
  dice, invece di mostrare fasce spostate.
- **Chiave.** Impostazioni → Semble: chiave e User ID nel Keystore Android
  (`flutter_secure_storage`), come la chiave dell'assistente. Mai in SQLite,
  backup, log, Supabase o repository. «Verifica e salva» non salva una chiave
  rifiutata; si può spegnere il livello o eliminare la chiave. La chiave è
  stata creata da un Manager della clinica: revocarla si fa in Semble.
- **Test.** `test/semble_availability_test.dart`: espansione delle regole,
  sottrazione, esclusioni, intervallo, query senza mutazioni/stanza/commenti,
  paginazione, classificazione degli errori, finestra e fuso, schermata
  Impostazioni.

## Promemoria locali — build 245

**Calendario → ⋮ → Promemoria** controlla un avviso a 30 minuti per tutti gli
eventi con orario visibili, anche già presenti. Dettagli, permessi e collaudo:
[PROMEMORIA_CALENDARIO](PROMEMORIA_CALENDARIO.md).

## Serie, occorrenze modificate e ripristino — build 241

`device_calendar_plus` 0.10: `updateEvent`/`deleteEvent` agiscono su un solo
evento o una sola occorrenza (`instanceId`); le serie passano da
`updateRecurring`/`deleteRecurring`. La 0.9 porta al server di Google/Exchange
le eliminazioni e le modifiche di serie, che prima tornavano al sync
successivo, e non fa più sparire le altre occorrenze modificandone una in un
calendario locale.

Un'occorrenza già modificata è una riga eccezione con un id proprio, senza
«@». `AgendaService` la risolve con `seriesOccurrence` (nativo) nello slot
«serieId@inizioOriginale»:

- «solo questa», eliminazione: `cancelOccurrence` marca l'eccezione
  `STATUS_CANCELED`, come il Calendario di Android. Cancellare la riga
  avrebbe fatto ricomparire l'occorrenza originale;
- «tutta la serie», modifica o eliminazione: si usa la serie, non la riga.

Dalla build 244 la query `instances` legge anche `ORIGINAL_ID` e passa
`changedOccurrence`: `AgendaEntry.recurring` è vero anche per queste righe,
così il dettaglio mostra «Evento ricorrente» e i flussi chiedono la portata.
Verificato su Google reale (build 243): modifica di una sola occorrenza,
eliminazione di un'occorrenza modificata (eccezione annullata) e di
un'occorrenza normale arrivano al server senza toccare le altre.

Ripristino del backup: il provider abbina le eccezioni alla serie tramite
`_sync_id`. Una serie del calendario locale «Todo» non ne ha, e un'eccezione
inserita contro di essa toglieva dalle Instances tutte le altre occorrenze:
una serie ripristinata mostrava solo le occorrenze modificate.
`AgendaLocalEvents.keySeries` assegna prima un `_sync_id` come sync adapter
dell'account locale (mai su calendari sincronizzati), come fa la libreria.

Verificato su emulatore con `tools/agenda_provider_smoke.py`: ripristino con
occorrenze visibili, modifica ed eliminazione di una occorrenza senza effetti
sulla serie, eliminazione della serie da un'occorrenza modificata, nessun
evento sintetico residuo. Regressioni Dart in `agenda_occurrence_delete_test.dart`.

## Conferme temporanee e contrasto — build 238

La conferma di `hide` imposta `persist: false`, durata 6 secondi e X; svuota
le conferme precedenti per evitare code. «Annulla» ripristina l’evento;
chiusura e timeout lasciano intatto il filtro salvato. Con la versione Flutter
in uso l’azione rendeva la SnackBar persistente per default: test di regressione
coprono timeout, ripetizione, X, annullamento e persistenza del filtro.

Rimossa l’opacità globale dalle celle passate/fuori mese e dagli eventi
terminati nell’elenco; fuori mese cambia solo il colore del numero giorno.
Testo base più netto. `agendaOnFill` sceglie nero/bianco opachi con contrasto
maggiore; gli orari colorati vengono corretti verso nero/bianco fino a un
contrasto di almeno 4.5:1 rispetto alla superficie. Test con colori chiari,
scuri e intermedi, più regressioni su celle passate e lista.

## Stima lavoro privato — build 258

Solo Android, **Impostazioni → Stima lavoro privato**, senza importi visibili
prima del tap. Dalla build 259 mostra due misure: **Maturato finora**, per gli
appuntamenti già terminati, e **Totale previsto del mese**, maturato più quanto
già programmato (inclusi gli appuntamenti in corso). Mostra anche la quota
programmata e dettagli separati con i rispettivi eventi non valorizzati.
Nessuna estrapolazione per giorni liberi o prenotazioni non ancora presenti.
`PrivateEarningsService` legge su richiesta dal provider locale gli eventi
dal primo giorno del mese civile corrente al primo del mese successivo escluso
(fuso del dispositivo). Nessun polling, rete, persistenza dei risultati o
log dei contenuti. Il pulsante Aggiorna ricalcola anche il mese dopo un cambio
data. Il Web non espone la funzione: la finestra del mirror può non contenere
l'intero mese corrente.

Calendari individuati per nome/account OPUK, Semble, heydoc o Online Psychiatry;
la visibilità nell'agenda non influisce sul conteggio. Si riusa la deduplicazione
esatta del calendario (titolo, inizio, fine, all-day); copie con titoli diversi
restano distinte e il limite è dichiarato nella scheda. Nessun dato personale
viene usato come fixture. Permessi mancanti, calendari assenti o errore provider
producono un messaggio, mai un falso importo zero.

**Stima dalle prenotazioni (build 293).** Quando le prenotazioni del mese
sono state lette, `estimateWithSembleBookings` le trasforma in voci con il
tipo di visita come titolo e l'esito della prenotazione, scarta le voci dei
calendari Semble e ogni altra voce privata che inizia al minuto di una
prenotazione o un `deviceOffset` prima, e passa tutto a
`estimatePrivateEarnings`. Le prenotazioni cancellate con una prenotazione
viva nello stesso minuto sono ignorate. La scheda mostra quante visite
vengono da Semble; senza prenotazioni resta il calcolo per titolo descritto
sotto.

**DNA da Semble (build 288).** Con chiave e cognome in Impostazioni →
Semble, `PrivateEarningsService` legge con `SembleClient.bookings` le
prenotazioni del mese (query `bookings` per intervallo di date, pagine da
100, al massimo 20, timeout 12 s) selezionando solo `start`, `end`,
`deleted`, `doctorName`, `appointment { title }` e `bookingJourney { arrived
consultation departed dna }`. La chiave non può leggere il medico come
utente (`settingsSeeUsers`), quindi le prenotazioni dell'utente si
riconoscono dal cognome contenuto in `doctorName`; la query restituisce
quelle di tutta la clinica, scartate in memoria. Semble non ha uno stato di
presenza: l'esito viene dal percorso (`dna` valorizzato = DNA; arrivo, visita
o uscita = svolta; `deleted` = cancellata). `sembleOutcomeFor` abbina ogni
evento del calendario Semble (`isSembleCalendar`) alla prenotazione che
inizia nello stesso minuto, restringendo per tipo di visita contenuto nel
titolo se più medici iniziano insieme; esiti discordi o assenti restano
sconosciuti e non cambiano nulla. DNA e cancellate escono da maturato e
previsto e compaiono a parte. Nessun dato viene salvato; senza cognome, senza
rete o con errore la stima resta quella per titolo e la scheda lo dice.

**Orari dell'API Semble (build 295).** L'API etichetta come UTC l'ora di
Londra della clinica: una visita alle 10:00 in BST arriva come
`10:00:00.000Z`, e la schermata di Semble e la copia iCal mostrano 10:00
(verificato il 23 ottobre 2026). `SembleBooking.fromJson` legge quindi le
cifre come ora di Londra (`londonWallClock`: BST dall'ultima domenica di marzo
all'ultima di ottobre, alle 01:00 UTC) e le converte nel fuso del telefono
(build 296); un offset esplicito diverso da `Z` resta un istante. Anche le
fasce di disponibilità, scritte in ora di Londra, sono spostate di
`sembleZoneShift` (differenza a mezzogiorno di Londra) e tagliate alla
mezzanotte locale: il layer non è più nascosto fuori da Europe/London. Le build 291–294 interpretavano la `Z` come UTC, mostravano le
prenotazioni un'ora dopo e spostavano di conseguenza il calendario Semble:
quello spostamento è stato tolto e il calendario non viene mai spostato.

**Durata dal titolo (build 295).** Ogni slot Semble aggiunge 15 minuti di
pausa (`appointment.duration` = titolo + 15). `sembleTitleMinutes` legge i
minuti dal titolo («15 min», «60'»); `sembleClinicalEntry` fa finire lì le
voci del calendario Semble e le prenotazioni aggiunte, solo in
visualizzazione. `sembleFreeBands` scarta i pezzi liberi più corti di 30
minuti, così la pausa non diventa verde. `buildAgenda` accetta `adjust`
(lista completa, ordinata con `compareAgendaEntries`), a cui
`SembleLayer.adjustEntries` passa `sembleAdjustEntries`.

**Blocchi verso Semble (build 297).** È l'unica scrittura verso Semble. Nel
nuovo evento, quando `SembleLayer.canBlock` (chiave, User ID e ID stanza
salvati, noto dall'ultima lettura, senza rete), la scelta in cima «Evento |
Blocco Semble» (build 298) riduce il modulo a giorno, orari del telefono e
tipo (Admin, Ferie, Malattia, Altro, gli altri sotto «Altri tipi»; l'ultimo
usato resta in memoria). Il pulsante «Blocca» è la conferma e chiama
`createSembleBlock`; se Semble rifiuta, il modulo resta aperto col motivo. `sembleBlockFor` converte gli orari del telefono in
ora di Londra (`londonDigitsOf`) e rifiuta un blocco che attraversa la
mezzanotte di Londra (24:00 ammesso come fine). Al tocco su «Blocca»
`createUnavailability` invia `createAvailability` con `unavailability`,
`room`, `user`, `startDate`, `startTime`, `endTime`, tipo e commento «Da
Todo», **senza `endDate`** (Semble lo rifiuta senza ricorrenza). Lo
snackbar «Annulla» chiama `deleteAvailability` solo sull'id restituito. Il
modulo si chiude e la bozza viene rimossa; il calendario del telefono non
cambia. Il layer viene riletto subito.

**Prenotazioni dirette (build 289).** `SembleLayer`, insieme alle regole e
con lo stesso limite di 15 minuti, legge con `SembleClient.bookings` le
prenotazioni con il cognome da ieri a +28 giorni e le tiene solo in memoria
(`bookingsRevision`). La stessa `sembleAdjustEntries` aggiunge le
prenotazioni non cancellate solo se un calendario Semble è visibile e nessuna
voce con orario, di qualsiasi calendario, inizia nello stesso minuto
(build 290). Le voci
aggiunte hanno `instanceId` con prefisso `semble-booking:`, il primo
calendario Semble, titolo uguale al tipo di visita, `isOrganizer` falso; il
tocco apre una scheda di sola lettura e non esistono modifica, eliminazione
o scrittura verso Semble.

Tariffario OPUK di settembre 2026 verificato nel Second Brain il 12 ottobre;
regole e importi in pence in `lib/domain/private_earnings.dart`. La stima è
lorda, non certifica l'esecuzione della prestazione né l'incasso. Il previsto
assume che tutte le prenotazioni incluse si svolgano. Attribuzione al mese
della data di inizio: un evento a cavallo di mesi appartiene solo al mese in
cui inizia. Alla fine esatta dell'evento il valore passa da programmato a
maturato senza cambiare il totale. Esclusi annullati, no-show/DNA, inviti senza
risposta, all-day e task da entrambe le misure. Riconoscimento da etichette esplicite e
durata (non da nomi di persone). Una durata esplicita nel titolo prevale sulla
durata dello slot se è unica e non supera lo slot, che può includere tempo
amministrativo. ADHD adulti conta separatamente valutazione e feedback,
senza un secondo addebito per report/admin; ASD è escluso perché la tariffa
risulta ancora in revisione; assessment ADHD C&A escluso perché manca una fee
documentata. Tipi e durate non riconosciuti sono contati come
non valorizzati. Nessuna estrapolazione per prestazioni fuori calendario.

Dalla build 341 la scheda mostra solo importi, dettaglio, non valorizzati,
DNA/cancellazioni e l'ora del calcolo. Le note prima visibili in app restano
valide qui: mese scelto (corrente o uno dei 3 precedenti) per data di inizio;
calendari OPUK, Semble e heydoc anche se nascosti; annullati e assenze
esclusi; con chiave e cognome Semble le visite Semble vengono dalle
prenotazioni; il previsto assume che gli appuntamenti si svolgano; tariffario
di settembre 2026, ADHD con valutazione e feedback separati e report
incluso, minori come adulti da confermare con OPUK, ASD e tipi non
riconosciuti esclusi, prestazioni fuori calendario non comprese, copie con
titoli diversi possono essere contate due volte; importi lordi stimati, non
incassi confermati.

## Palette dedicata — build 237

`AgendaPalette` applica al solo Calendario superfici neutre (chiare o ardesia),
accenti blu e fasce data grigio-azzurre. La pagina giorno mantiene la palette
quando viene aperta come nuova route. Tipografia, luminosità, outline per
alto contrasto e impostazioni dell’app sono conservati. Nessuna modifica alle
preferenze dei colori: il rendering miscela il colore degli eventi alla
superficie (20% chiaro, 40% scuro), con bordi nelle viste orarie e testo
scelto in base alla luminosità. Gruppi con tinta al 16% e bordo nel colore
del calendario. Le altre sezioni continuano a usare il tema dell’app.

## Tre settimane e vista memorizzata — build 236

`threeWeeks` riusa `AgendaWeeksView` con 21 giorni: dal lunedì della settimana
corrente fino alla domenica della seconda successiva, anche tra mesi/anni.
Paginazione di 21 giorni; «Oggi» torna alla settimana corrente. Cambio vista
conserva la data selezionata. Il raggruppamento visite è attivo anche qui.
La scelta dal menu continua a salvare il nome della modalità in SQLite
(`agenda_view_mode_v3`): una nuova istanza legge l’ultima scelta. Nessuna
migrazione o modifica delle preferenze esistenti; quattro settimane resta
il valore iniziale quando manca una preferenza. Testano il ripristino tutte
le modalità scelte dal menu, oltre a 21 celle, cambio anno, paging e «Oggi».

## Visite compatte e collegamento Home — build 233

Dalla build 235 tutte le viste (giorno, tre giorni, settimana, due, tre e quattro
settimane, mese ed elenco) raggruppano tre o più visite dello stesso
insieme ordinato di calendari. Dalla build 234 la pausa tra fine e inizio
successivo può essere compresa tra zero e 15 minuti inclusi (nella 233
era richiesta la contiguità esatta).
Riconoscimento prudente tramite etichette visita/visite, consulto/consultazione,
consultation, appointment, assessment e follow-up. Titoli non riconosciuti,
eventi di giornata intera, task, inviti senza risposta, modifiche Web in attesa,
eventi a cavallo di giorni e sovrapposizioni visibili restano singoli. Una pausa
superiore a 15 minuti interrompe il gruppo. La trasformazione è pura, senza persistenza: conserva
gli oggetti originali e non modifica provider, mirror, backup o sincronizzazione.
Il blocco mostra entrambi gli orari completi e il numero di visite; un tap
apre una lista degli originali, selezionabili per il dettaglio normale.
Il conteggio «+N» conta eventi nascosti, non gruppi.
Nelle viste orarie il blocco copre l’intervallo dalla prima all’ultima visita,
senza alterare la scala del tempo. La geometria usa un proxy solo di presentazione;
il tap apre sempre gli eventi originali, mai il proxy. Giorno ricarica dopo
l’apertura del dettaglio come per i singoli eventi.

Android: «Calendario → ⋮ → Aggiungi alla schermata Home» usa
[`ShortcutManager.requestPinShortcut`](https://developer.android.com/reference/android/content/pm/ShortcutManager#requestPinShortcut(android.content.pm.ShortcutInfo,%20android.content.IntentSender)),
senza dipendenze né nuovi permessi. ID stabile `calendar`, icona vettoriale e
Intent esplicito al package corrente: Todo Test non apre il fallback Play.
Richiesta accettata dal launcher e icona effettivamente aggiunta sono stati
distinti; la UI invita alla conferma Android senza dichiarare prematuramente
il successo. Se già presente non richiede un duplicato; launcher non supportato
ed errori hanno messaggi espliciti.

La Activity condivisa gestisce avvio a freddo e `onNewIntent`; Dart consuma una
richiesta pendente una sola volta, anche se arriva prima del listener. Il bridge
è solo foreground e indipendente dal motore di sincronizzazione. La shell usa
la normale navigazione: un editor/modal già aperto non viene chiuso forzatamente
dal collegamento e conserva le modifiche. Test con fixture sintetiche in
`calendar_visit_groups_test.dart`, `calendar_shortcut_test.dart` e JVM
`CalendarLaunchRequestTest`.

Dalla build 191. Problema: KCL, SLaM e gli altri account Microsoft 365, insieme
alle riunioni Teams, si integrano male in Google Calendar (link ICS lenti o
disattivati, abbonamenti incompleti). Un collegamento diretto a Microsoft Graph
richiederebbe il consenso dell'amministratore di ogni tenant, di solito negato
dall'NHS e dalle università.

## Affidabilità e uso quotidiano — build 229

Dalla build 231 la vista predefinita mostra quattro settimane: dal lunedì
della settimana corrente alla domenica della terza successiva, esattamente
28 giorni anche a cavallo di mese e anno. Scorrimento laterale di 28 giorni;
«Oggi» riporta alla settimana corrente. Riusa la griglia parametrica delle due
settimane, senza query a mesi interi né nuove dipendenze. La preferenza v3
migrava una volta il vecchio «Mese» a «4 settimane»; dalla build 299 Mese
non è più offerto e la v4 sposta anche un «Mese» esplicito (vedi sopra).

Dalla build 232 il «+» per creare un evento è nella barra superiore, accanto
a «Oggi», con gli stessi permessi e flusso di salvataggio. Il pulsante flottante
sulla griglia è rimosso; nessun raggruppamento automatico delle visite.

- L'editor attende la conferma della scrittura prima di chiudersi, blocca i
  doppi tap e conserva i campi in caso di errore. Le bozze `editor_draft:agenda:*`
  usano SQLite locale, debounce di 300 ms e flush alla pausa/uscita; nessun
  invio cloud o inclusione nel backup Agenda. Alla riapertura si sceglie
  «Riprendi» o «Scarta bozza». Il calendario mancante richiede una nuova
  selezione; le bozze di modifica sono separate per evento e ambito della serie.
- Il salvataggio esplicita calendario, copia personale o coda verso il
  telefono. Le proposte AI restano proposte fino alla loro conferma dedicata.
- Un refresh generale fallito mantiene l'ultima vista disponibile in memoria,
  con avviso e «Riprova». Una revoca dei permessi impedisce invece la lettura
  e nasconde gli eventi. Questa cache non garantisce riapertura Web offline
  dopo la terminazione del processo/browser.
- Un cambio vista mantiene la data selezionata; lo scorrimento cambia il
  periodo di riferimento. «Oggi» riporta al giorno corrente anche nell'elenco.
  Dalla build 230 il riepilogo filtri è nel pannello «Calendari», insieme ad
  «Azzera filtri»: la scelta mostra tutto, inclusi gli originali nascosti,
  solo dopo «Applica». Il calendario non ha più una riga aggiuntiva di filtri.
  Le righe delle date hanno uno sfondo leggermente distinto in mese, due
  settimane, settimana, tre giorni ed elenco, senza aumentare l'altezza.
- La data finale è modificabile anche per eventi con orario: una fine
  precedente all'inizio è un errore, non uno spostamento implicito a domani.
  I nuovi eventi Android possono scegliere un fuso IANA da quelli di sistema.
  Le ore civili sono convertite nativamente; gap e ambiguità del cambio d'ora
  richiedono un altro orario. La durata nel fuso scelto è etichettata nominale;
  l'intervallo effettivo segue gli offset delle due date. Il termine delle
  ricorrenze include l'intera data finale nel fuso scelto. Eventi esistenti e
  Web usano gli orari del dispositivo/browser; il selettore è per le nuove
  creazioni Android. Nessuna nuova dipendenza.
- «Modifica solo in Todo» salva un'identità opaca `todo-copy:*` insieme alla
  copia nel provider Android (`CUSTOM_APP_URI`). Un retry aggiorna la stessa
  copia anche se il processo termina prima che SQLite nasconda l'originale.
  Il provider accetta questo percorso solo nel calendario locale Todo. Il
  marker sopravvive al backup/ripristino. Il ripristino delle eccezioni usa
  DURATION e lascia al provider ORIGINAL_ALL_DAY, entrambi vincoli verificati
  con una serie sintetica sul provider reale. La copia è indipendente dalle future
  modifiche dell'originale; nascondere/ripristinare è una scelta locale.
- «Nascondi» offre un annullamento che rimuove soltanto la relativa regola,
  senza riscrivere gli altri filtri.

Verifica: `make check`, `:app:testDevDebugUnitTest`, build release Android/Web.
Regressioni in `test/agenda_hardening_test.dart`, `AgendaTimeZonesTest.java` e
`AgendaCopyOperationTest.java`. Il collaudo riproducibile
`python3 tools/agenda_provider_smoke.py --serial emulator-5554` rifiuta i
telefoni reali: usa il package separato `.dev.validation` sul solo emulatore, verifica
copia/retry, ripristino ripetuto, relazione serie/occorrenza modificata, note e
fusi, poi rimuove i propri eventi. Usa un database Todo in memoria e conserva
gli APK di distribuzione preesistenti. Richiede emulatore arm64 acceso, SDK,
JDK 17 e firma Todo Test locale. Esito atteso: `Agenda native provider smoke:
PASS`; un fallimento non autorizza cancellazioni dei calendari. Il package Todo Test ordinario non viene sostituito.
Restano distinti il test sintetico e il ripristino di serie reali su un telefono
vuoto, che richiede un collaudo dedicato senza alterare i calendari personali.

## Fonte dei dati

L'agenda legge il **calendario di sistema Android** (`CalendarContract`). Il
plugin `device_calendar_plus`, già usato per l'esportazione, gestisce permesso,
elenco calendari e apertura degli eventi. Dalla build 196 gli eventi arrivano da
`AgendaChannel`, nativo: una sola query `Instances` per intervallo, con solo le
colonne necessarie. Il plugin eseguiva due query extra per ogni evento
(partecipanti e promemoria) e trasferiva le descrizioni HTML complete degli
inviti. Le descrizioni sono ridotte in Java ai soli URL Teams, Zoom e Meet. Vi compaiono
tutti gli account che il telefono sincronizza: Google e qualsiasi account
Exchange o Outlook per cui l'app Outlook ha attivo **Sincronizza calendari**.
Todo non autentica nessun account e non contatta Microsoft o Google.

Se un'organizzazione vieta via Intune la copia del calendario sul telefono,
quell'account non compare; non esiste un aggiramento lato app.

## Contratto

- **Scrittura solo esplicita.** Toccare un evento apre un dettaglio (build 201)
  con orario, fuso, luogo, calendario, «Partecipa» e le azioni **Modifica**,
  **Elimina** e **Apri nel calendario** (`showEventModal`). Modifica ed
  eliminazione compaiono solo se il calendario è scrivibile e sei tu
  l'organizzatore (`IS_ORGANIZER`). Gli inviti di altri si cambiano dal
  calendario di chi li organizza, altrimenti la loro sincronizzazione
  sovrascriverebbe la modifica. Per un evento ricorrente si sceglie **Solo
  questa** occorrenza (`updateEvent`/`deleteEvent` con l'id d'istanza) o
  **Tutta la serie** (`updateRecurring`/`deleteRecurring` con
  `EventSpan.allEvents`: la serie si sposta dello stesso scarto
  dell'occorrenza). L'eliminazione singola chiede conferma. Il modulo di
  modifica rilegge l'evento completo con `getEvent`, note comprese, e non
  permette di cambiare calendario. Dalla build 199 si possono **creare** eventi: con il pulsante
  **+** dell'Agenda o della vista giorno, oppure toccando uno spazio libero
  nella vista giorno, che preimposta la mezz'ora toccata. Il modulo chiede
  titolo, calendario, giornata intera o orari (un'ora di default), luogo e note
  facoltativi. L'evento è scritto nel calendario scelto con il plugin
  (`createEvent`) e con il fuso IANA del sistema; lo carica online la
  sincronizzazione dell'account (Google o Outlook). Sono proposti solo i
  calendari modificabili. Quello preselezionato è l'ultimo usato
  (`app_settings.agenda_last_event_calendar`, locale). In mancanza, un
  primario Google mostrato nell'Agenda: il telefono ha più account Google,
  ognuno con il proprio primario, e dalla build 200 quelli nascosti
  nell'Agenda vengono saltati. Poi qualsiasi calendario mostrato, poi un
  primario Google, poi il primo modificabile. Gli eventi creati non entrano in SQLite Todo né in Supabase.
- **Solo locale.** Eventi, titoli, luoghi e descrizioni non vengono salvati in
  SQLite (salvo titolo e inizio degli eventi nascosti in Todo, dalla
  226), nei log, nei backup o su Supabase: possono contenere dati clinici.
  Eccezioni scelte dall'utente: la copia per il Web (build 212) e il backup
  del calendario di Todo e delle scelte (build 227). È
  salvata soltanto la scelta dei calendari in
  `app_settings.agenda_calendar_choices`, una mappa `{id: mostrato}`. La build
  191 usava `agenda_hidden_calendars`, letta una volta come "nascosti". Gli ID
  sono locali al dispositivo e non vengono sincronizzati.
- **Fuso orario (build 201).** Il fuso riconosciuto è sempre visibile come
  identificatore IANA con lo scarto da UTC, per esempio «Europe/London ·
  UTC+1». Compare sotto l'intestazione dell'Agenda, sotto la data della vista
  giorno, nel dettaglio e nel modulo dell'evento. Lo fornisce
  `AgendaChannel.deviceZone` (`ZoneId.systemDefault()`), mai abbreviazioni, e
  viene riletto a ogni caricamento e al rientro in primo piano: in viaggio
  segue il telefono. Tutti gli orari sono mostrati in quel fuso. Se il fuso
  proprio dell'evento (`EVENT_TIMEZONE`) ha in quel momento uno scarto
  diverso, il dettaglio aggiunge «Orario originale 13:00–14:00 Europe/Rome»,
  calcolato in Java. I nuovi eventi usano il fuso del sistema. Se Android non
  lo riconosce, l'interfaccia lo dice invece di indovinare.
- **Settimana (build 203).** Sette colonne con le ore in scala (48 dp per
  ora), come la vista giorno: i buchi liberi della settimana si vedono a
  colpo d'occhio. Gli eventi di giornata intera e le attività stanno in una
  fascia in alto (al massimo due righe, poi «+N»). Scorrendo in orizzontale si
  cambia settimana, da un anno indietro a tre avanti. Toccando un evento si apre
  il dettaglio, toccando l'intestazione di un giorno la vista giorno, toccando
  uno spazio libero un nuovo evento alla mezz'ora toccata.
- **Mese a schermo intero (build 205; opzionale dalla 231).** Ogni mese occupa tutta
  l'altezza: le righe (5 o 6 settimane, dal lunedì) si dividono lo spazio e
  ogni giorno mostra tutte le voci che ci stanno, poi «+N». I giorni dei mesi
  vicini completano le settimane; dalla 238 è distinto solo il numero giorno. Dalla build 206 si cambia mese
  scorrendo di lato, come in Settimana e Giorno; lo stesso vale per la vista
  2 settimane. L'intervallo va da un anno indietro a tre avanti. La preferenza della vista ha una
  nuova chiave (`agenda_view_mode_v2`), così una scelta «2 settimane» salvata
  in precedenza non sostituisce il nuovo predefinito. Nell'Agenda la barra di
  navigazione in basso è più bassa (56 dp, etichetta solo sulla voce
  attiva), il **+** è piccolo e la riga in alto misura 36 dp.
- **Spazio ai giorni (build 204).** Nell'Agenda la barra superiore dell'app
  (anello passi, sincronizzazione, ricerca, impostazioni) è nascosta. Sopra i
  giorni resta una sola riga di 40 dp con il menu della vista (Settimana,
  2 settimane, Mese, Elenco), **Oggi**, il fuso riconosciuto, i calendari
  (icona e conteggio) e **⋮** con Cerca e Impostazioni. Intervalli di date e
  giorni della settimana usano caratteri e margini più piccoli. Dalla build
  219 il fuso delle griglie sta a destra del titolo del periodo, perché
  nella riga veniva tagliato («Londo…»); l'Elenco lo tiene nella riga. La
  barra in basso è la stessa di tutte le sezioni.
- **Celle (build 203; orario dalla 204; due righe dalla 219).** Nelle viste
  2 settimane e Mese gli eventi di giornata intera hanno lo sfondo del
  colore del calendario. Quelli con orario mostrano l'ora d'inizio compatta
  («9», «16:30»: `compactTime`) in grassetto nel colore del calendario e,
  sotto, il titolo su tutta la larghezza. Prima stavano sulla stessa riga e
  il titolo restava di 4–5 lettere. Le attività hanno una casella di
  spunta. Nel tema scuro i colori dei calendari sono smorzati
  (`agenda_colors.dart`); nella settimana i titoli vanno a capo solo tra le
  parole (`agenda_word_wrap.dart`). L'aspetto di Settimana e 3 giorni è
  bloccato da immagini di riferimento (`test/agenda_week_golden_test.dart`,
  build 270), generate su macOS: le verifica `make check` sul Mac, mentre
  la CI Linux le salta perché vi rasterizza il testo in modo diverso.
- **2 settimane (build 201, predefinita).** Due settimane dal lunedì riempiono
  lo schermo, così ogni giorno ha spazio per più eventi, con l'ora d'inizio
  davanti al titolo. Scorrendo in verticale si passa alla quindicina
  successiva o precedente, fino a 6 mesi indietro e 3 anni avanti. Ogni giorno
  mostra tutti gli eventi che ci stanno, oppure «+N». **Mese** ed **Elenco**
  restano selezionabili; la scelta è salvata.
- **Viste.** Dalla build 194 alla 200 la vista predefinita era **Mese**: griglie mensili
  con lunedì come primo giorno, da 12 mesi indietro a 36 avanti, che scorrono in
  verticale come in Google Calendar. Ogni cella mostra fino a tre eventi colorati
  dal calendario, o due più «+N»; i giorni passati mantengono testo a piena opacità dalla 238. Toccare un
  giorno apre il dettaglio con orari, luoghi e pulsante riunione. **Oggi**
  riporta al mese corrente. **Elenco** è la vista per giorni delle build
  191–193. La scelta è salvata in `app_settings.agenda_view_mode`.
- **Cache in memoria.** Calendari, scelte, vista e intervalli letti restano in
  memoria per la sessione dell'app (al massimo 64 intervalli, mai su disco).
  Riaprendo l'Agenda la vista li mostra subito e li rilegge in background; un
  mese già visibile non si svuota durante la rilettura.
- **Lettura su richiesta.** Nessun polling né worker. Nella vista Mese ogni mese
  interroga il provider solo quando viene costruito sullo schermo, e il
  risultato resta in memoria finché la vista non si ricarica. Si ricarica
  all'apertura, al ritorno in primo piano mentre è visibile, al
  pull-to-refresh e al cambio di calendari. L'Elenco parte da 14 giorni e cresce
  di 14 alla volta.
- **Calendari.** Sono elencati tutti, ordinati per account e nome. Una scelta
  esplicita in **Calendari** prevale; altrimenti vale la visibilità impostata
  nell'app calendario del telefono, quindi i calendari che il telefono nasconde
  (festività, account secondari) partono spenti ma si possono accendere.
- **Duplicati.** Lo stesso evento presente in più calendari (titolo uguale senza
  distinzione di maiuscole e spazi finali, stesso inizio, fine e flag giornata
  intera) appare una volta. Il colore viene dal primo calendario nell'ordine
  sopra, e sotto il titolo sono elencati tutti i calendari di provenienza.
- **Annullati.** Le occorrenze con stato `canceled` non sono mostrate.
- **Filtri (build 197).** Si impostano in **Calendari** e sono salvati in
  `app_settings.agenda_filter`, solo sul dispositivo. **Nascondi inviti senza
  risposta** esclude le occorrenze con `SELF_ATTENDEE_STATUS = INVITED`, cioè
  gli eventi tratteggiati di Outlook (broadcast e simili). Gli inviti accettati,
  provvisori o creati da te restano. **Nascondi eventi che contengono…**
  esclude i titoli che contengono una delle parole, senza distinguere le
  maiuscole. Con il libero/occupato SLaM pubblicato su Google i blocchi senza
  risposta hanno titolo «Tentative»: la parola «Tentative» li nasconde. I filtri
  si applicano prima dell'unione dei duplicati; con un filtro attivo l'icona di
  **Calendari** diventa un imbuto.
- **Vista giorno (build 197).** Toccare un giorno nella vista Mese apre una
  pagina con le 24 ore in scala (64 dp per ora), così i vuoti tra gli impegni
  sono proporzionali. Gli eventi sovrapposti vanno in colonne affiancate, con
  durata minima visibile di 20 minuti; gli eventi a cavallo della mezzanotte
  sono tagliati al giorno; quelli di giornata intera stanno in alto. La pagina
  si apre poco prima del primo impegno, oppure intorno all'ora attuale se il
  giorno è vuoto. Oggi ha una linea dell'ora corrente (Giorno, 3 giorni,
  Settimana): dalla build 283 `AgendaNowTick` la ridisegna da sola a ogni nuovo
  minuto con un timer allineato al minuto, attivo solo in primo piano, e la
  rilegge subito al ritorno in primo piano (anche sul Web, scheda di nuovo
  visibile); si ricostruisce solo la linea, non la griglia. Il cambio di giorno
  resta a `CivilDayClock`. Scorrendo in orizzontale
  si passa al giorno precedente o successivo. Un blocco di almeno un'ora mostra
  «Partecipa · Teams/Zoom/Meet». Il calcolo è `layoutDayTimeline`, puro e
  testato.
- **Riunioni online.** Il primo link Teams (`teams.microsoft.com/l/meetup-join`,
  `teams.microsoft.com/meet`, `teams.live.com/meet`), Zoom (`*.zoom.us/j/`) o
  Google Meet trovato in URL, luogo o descrizione diventa un pulsante che apre
  l'app esterna.
- **Giorni.** Un evento compare in ogni giorno civile che interseca (fine
  esclusa); un evento di durata zero compare nel giorno di inizio. Prima gli
  eventi di giornata intera, poi per inizio, fine, titolo e ID occorrenza. Gli
  eventi a cavallo della mezzanotte mostrano «dalle 22:00» o «fino 02:00».
- **Piattaforme.** Solo Android. Sul Web la sezione non è mostrata.

## Agenda sul Web (build 212)

Il browser non vede i calendari del telefono. Il telefono quindi carica su
Supabase una **copia** di ciò che mostra la sua Agenda, e il Web la legge.
Dalla build 213 il Web può anche creare, modificare ed eliminare eventi
tramite una coda applicata dal telefono (sezione successiva). L'utente ha accettato la presenza dei titoli degli eventi su
Supabase, dichiarando che non contengono dati di pazienti.

**Cosa entra nella copia** (`buildAgendaMirror`):

- calendari mostrati (con colore e nome), filtri applicati e duplicati uniti;
- finestra da 30 giorni indietro a 90 avanti;
- per ogni evento: titolo, luogo, inizio e fine in UTC (gli eventi di
  giornata intera anche come date civili), link della riunione, fuso
  dell'evento e orario originale;
- per ogni calendario anche se è scrivibile (`writable`, dalla 213), così il
  Web offre la modifica solo dove il telefono può scrivere. Dalla 215
  la copia segna anche `main` («Nuovi eventi in») e `ai` (calendario ✨):
  sul Web sono i predefiniti, salvo una scelta fatta nel browser;
- le chiavi «Mostra in agenda» delle attività. Le attività stesse arrivano al
  Web dalla normale sincronizzazione.

Note e descrizioni non vengono inviate.

**Scrittura.** Una sola RPC, `replace_agenda_snapshot_v1(jsonb)`
(migrazione `202610040001_agenda_mirror.sql`), sostituisce l'intera copia
dell'utente in un'unica transazione: elimina gli eventi precedenti, inserisce i
nuovi e aggiorna `agenda_snapshots`. È `security definer` con `auth.uid()`
come proprietario. Le tabelle hanno RLS «select own»; INSERT, UPDATE, DELETE e
TRUNCATE sono revocati a `anon` e `authenticated`; `anon` non legge. Limite:
5.000 eventi. Verificata con PGlite (`tools/sql-tests/agenda_mirror.mjs`).

**Quando il telefono carica** (`AgendaMirror`):

- all'avvio e al ritorno in primo piano, al massimo ogni 10 minuti;
- subito dopo una modifica nell'Agenda, una creazione ✨, un'attività
  collegata o un cambio di calendari o filtri.

Dalla build 213 anche in background, quando cambia il calendario del
telefono (vedi «Aggiornamento in background»). Se fallisce, nessun errore
visibile: riprova al passaggio successivo.

**Web** (`WebAgendaService`):

- tutte le viste, il dettaglio, la vista giorno e la ricerca leggono
  `agenda_events`;
- gli orari sono nel fuso del browser, letto come IANA da
  `Intl.DateTimeFormat`; gli eventi di giornata intera mantengono le loro
  date;
- l'intestazione mostra «Copia dal telefono · <ora del caricamento>» e,
  se ci sono, quante modifiche sono «in attesa»;
- sul Web non c'è «Apri nel calendario»; ci sono +, Modifica ed Elimina
  (vedi sotto), «Partecipa» e «Preparare/Follow-up»;
- senza una copia, un messaggio spiega di aprire Todo sul telefono;
- anche **Oggi** sul Web mostra la riga degli impegni.

## Modifiche dal Web (build 213)

Solo il telefono può scrivere nei suoi calendari. Il Web quindi mette la
richiesta in coda in `agenda_requests` e il telefono la applica come una
modifica fatta nell'Agenda.

**Coda** (migrazione `202610050001_agenda_requests.sql`):

- una riga per richiesta: `create`, `update` o `delete`, occorrenza
  (`instance_key`), «tutta la serie» e `payload`;
- orari in UTC, giornate intere come date civili: fusi diversi tra browser
  e telefono non spostano nulla;
- RLS «own»; il browser può inserire solo tipo, occorrenza, serie e
  payload. Stato, proprietario e orari li impostano i default e le RPC;
- una richiesta si può cambiare o ritirare finché il telefono non la prende;
- al massimo 100 richieste aperte e payload fino a 8 KB.

**Telefono** (`AgendaRequestProcessor`):

- `claim_agenda_requests_v1` consegna ogni richiesta **una sola volta**
  (stato `processing`), in ordine di creazione;
- il telefono la applica e poi chiama `complete_agenda_request_v1`, con
  `done` oppure `failed` e un motivo breve in italiano;
- se il telefono si interrompe a metà, dopo 30 minuti la richiesta diventa
  «Esito sconosciuto: controlla il calendario sul telefono». Non viene mai
  ripetuta, così un evento non nasce mai due volte;
- le richieste chiuse si cancellano dopo 14 giorni.

**Regole di applicazione:**

- il calendario deve esistere ed essere scrivibile sul telefono;
- una modifica mantiene calendario, note e regola di ripetizione del
  telefono. Le note non sono nella copia, quindi dal Web non si modificano;
- modificare un evento sparito è un errore; eliminarlo è già fatto;
- note e ripetizione viaggiano solo con una creazione.

**Quando il telefono applica:**

- all'apertura e al ritorno in primo piano, al massimo una volta al minuto;
- dal lavoro in background orario.

Subito dopo, il telefono carica una nuova copia.

**Web:**

- finché la copia non riflette la richiesta, il Web mostra l'effetto
  previsto marcato «In attesa ·» (`applyAgendaRequests`, in ordine di
  creazione qualunque sia l'ordine delle righe; fino alla 214 era ⏳):
  nuovi eventi aggiunti, modifiche
  già applicate, eliminazioni nascoste;
- un evento «In attesa» ancora in coda si può modificare o eliminare, cioè ritirare;
- le richieste rifiutate compaiono con l'icona rossa nell'intestazione, con
  il motivo. «Ignora» toglie solo l'avviso. Dalla build 257 «Riprova»
  rimette in coda una copia identica (tipo, occorrenza, serie, payload) come
  nuova richiesta e poi toglie l'avviso: il telefono la riapplica con le
  stesse regole. È offerto solo per i rifiuti con motivo esplicito, in cui
  il telefono non ha scritto nulla; mai per «Esito sconosciuto», che potrebbe
  essere stato applicato e quindi creare un doppione.

## Aggiornamento in background (build 213)

Per tenere aggiornato il Web senza aprire Todo, senza polling e senza timer
nell'app, ci sono due job Android (`AgendaBackground`,
`AgendaBackgroundJob`). L'app li programma solo dopo l'accesso alla
sincronizzazione.

1. **Calendario cambiato.** Usa un `JobInfo.TriggerContentUri` su
   `CalendarContract.CONTENT_URI`:
   - raggruppa le notifiche per 1 minuto, al massimo 15, e richiede la rete;
   - prima di avviare Dart calcola un'impronta SHA-256 delle occorrenze
     nella finestra della copia, con una query sola;
   - se l'impronta non è cambiata (contabilità di sync di Google o Outlook),
     finisce lì.
2. **Ogni ora circa** (persistente, flex 20 minuti, con rete). Applica le
   modifiche in coda dal Web e, dalla 216, carica la copia se l'impronta è
   cambiata. Ripristina anche il job 1 dopo un riavvio, quando Android
   dimentica i trigger sul contenuto.
3. **Nuovo tentativo** (dalla 216). Dopo un caricamento fallito con il
   calendario cambiato, un job singolo con rete riprova dopo 2, 4, 8…
   minuti, al massimo un'ora; il contatore si azzera al primo successo.
   Nella prova reale della 215 un'eliminazione non era arrivata al Web
   perché la rete del telefono cambiava durante il caricamento.

**Dove gira Dart.** Se il motore dell'app è vivo, il lavoro passa da lì:
una sola sessione Supabase e nessun doppio rinnovo del token. Altrimenti
parte un motore headless (`agendaBackgroundMain`), che:

- apre lo stesso database e la sessione salvata, senza deep link;
- attende il recupero della sessione, perché `Supabase.initialize` non lo
  attende;
- se la sessione è scaduta la rinnova e, prima di chiudersi, salva la
  sessione corrente;
- fa un solo giro e viene distrutto, al più tardi dopo 90 secondi.

**Sessione: regola di sicurezza (dalla 217).** Il motore headless usa
`BackgroundSessionStorage`, che non cancella mai la sessione salvata.

Il difetto nelle build 213–216: il motore partiva con
`autoRefreshToken: false`. Con una sessione scaduta (app non aperta da più
di un'ora), gotrue faceva il logout locale e supabase_flutter cancellava la
sessione dal telefono, quindi l'utente doveva rifare il login. Segnalato
dall'utente il 4 ottobre 2026; regressione in
`test/background_session_test.dart`.

Ora, se il rinnovo non riesce, il giro risponde `retry` e lascia la
sessione all'app, l'unica che può uscire davvero dall'account. Dopo un
nuovo login i job si riattivano a ogni apertura.

**Esiti.** Dart risponde `done` (si memorizza l'impronta), `retry` oppure
`stop` (nessun accesso o nessun permesso calendario): con `stop` i job
vengono cancellati finché l'app non li riprogramma. Nessun contenuto entra
nei log.

## Sovrapposizioni (build 213)

`agendaOverlaps` segnala gli eventi con orario che si sovrappongono a un
altro evento con orario, di qualunque calendario. Non contano:

- eventi di giornata intera e attività;
- eventi consecutivi (uno finisce quando l'altro inizia);
- lo stesso evento presente in due calendari, già unito.

Nella vista giorno e nella vista settimana i blocchi in conflitto hanno il
bordo rosso; la vista giorno aggiunge ⚠ all'orario. Il dettaglio
dell'evento elenca «Si sovrappone a:» con orari e titoli.

## Calendario e lista più vicini (build 211)

- **Oggi** ha in cima una riga con gli impegni che restano della giornata:
  fino a tre con orario, «+N» e quanti sono di giornata intera.
  - Le attività segnate sono escluse, perché sono già nella lista.
  - La riga si rilegge all'apertura, al ritorno in primo piano e a mezzanotte,
    senza timer.
  - Toccandola si apre la vista giorno, con dettaglio, creazione e modifica
    come nell'Agenda (`AgendaService.agendaDays`).
- Il dettaglio di un evento ha **Preparare (giorno prima)** e **Follow-up
  (giorno dopo)**: un'attività «Preparare: <titolo>» o «Follow-up: <titolo>»,
  con note «Collegata a: <titolo · giorno ora>».
  - La data è il giorno lavorativo prima dell'inizio, o dopo la fine (per
    gli eventi di giornata intera, l'ultimo giorno).
  - L'attività è segnata «Mostra in agenda». Calcolo deterministico
    (`linkedTaskFor`), senza AI.
- **Calendario principale.** «Nuovi eventi in» cambia solo per scelta
  esplicita. Fino alla 210 ogni creazione lo spostava sull'ultimo calendario
  usato, quindi un evento ✨ portava anche il **+** su «✨ Assistente».
  «Aggiungi a Google Calendar» dall'editor di un'attività usa lo stesso
  calendario (`mainCalendarKey`) invece del primo primario Google in ordine
  alfabetico. Nessun indirizzo è scritto nel codice: la scelta resta sul
  telefono.
- **Leggibilità.**
  - Nell'intestazione il fuso è abbreviato («London · UTC+1», il nome IANA
    completo resta nel dettaglio e nella vista giorno). Dalla build 344
    sulle griglie compare solo lo scarto («UTC», «UTC+1»), tenue e senza
    icona, su richiesta dell'utente; il nome IANA completo resta nel modulo
    dell'evento.
  - Il menu della vista mostra icona, nome breve e freccia («Mese ▾»).
  - Sabato e domenica hanno una tinta leggera nelle griglie.

## Attività Todo nell'agenda (build 203)

Nel menu ⋮ dell'editor di un'attività (solo Android) si attiva **Mostra in
Agenda**. L'attività compare nel giorno della sua data come voce di giornata
intera, dopo gli eventi, con una casella di spunta (barrata se completata).
Toccandola si apre l'editor. Per un'attività di una serie ricorrente il flag
vale per l'intera serie (`series:<id>`), così ogni occorrenza compare. Senza
data l'attività non compare finché non ne riceve una.

Il flag è **solo locale**: `app_settings.agenda_task_links`, un elenco di
`task:<id>` e `series:<id>`. L'Agenda esiste solo su Android, mentre una
colonna sincronizzata avrebbe richiesto una migrazione Supabase e modifiche
al codice di sincronizzazione. Viaggia con i backup; non passa da Supabase.

## Ricorrenza nella creazione (build 203)

Il modulo **Nuovo evento** ha **Ripeti**: non si ripete, ogni giorno, giorni
feriali (lun–ven), ogni settimana nello stesso giorno, ogni mese nello stesso
giorno, ogni anno nella stessa data. Si può aggiungere **Fino al**, con
l'ultimo giorno incluso (UNTIL alla fine di quel giorno, in UTC). La regola
passa al plugin come `RecurrenceRule` (`AgendaService.recurrenceRuleFor`).
Modificando una serie esistente la regola resta quella attuale.

## Ricerca unificata (build 203)

Il comando universale (lente) mostra, dopo le attività, una sezione
**Eventi**: titoli che contengono il testo, almeno 2 caratteri, nei calendari
mostrati nell'Agenda, con i filtri applicati. L'intervallo va da un anno
indietro a due avanti. È una sola query nativa (`instances` con
`titleQuery`), al massimo 200 righe. Dalla build 213 ignora maiuscole e
accenti («attivita» trova «attività»): un `LIKE` largo, con `_` al posto
delle lettere che possono essere accentate, restringe in SQLite; poi il
titolo, normalizzato in NFD e senza segni diacritici, conferma in Java. poi
si mostrano i 30 risultati più vicini, prima i prossimi e poi i passati più
recenti. Toccando un risultato si apre lo stesso dettaglio dell'Agenda. Nulla
viene salvato. I filtri della ricerca (Oggi, Senza data, …) riguardano solo
le attività e nascondono la sezione Eventi.

## Calendario, secondo giro (build 220)

- **3 giorni** (`AgendaViewMode.threeDays`): `AgendaWeekView` con
  `dayCount: 3`, da oggi, si scorre di 3 giorni in 3 giorni. Nei blocchi
  larghi almeno 90 dp compare l'intervallo «9:00–10:00».
- **Cascata** (`layoutDayTimeline`, `TimelineBlock.indent`,
  `timelineSlot`):
  - eventi che iniziano entro 30 minuti l'uno dall'altro si dividono la
    larghezza;
  - un evento che inizia più tardi e si sovrappone viene disegnato sopra,
    con un rientro del 12% della corsia per livello (al massimo 4 livelli).
- **Orari** (`compactTime`): sempre «H:mm».
- **Barre di più giorni**: `AgendaChip(day:)` lascia aperti e squadrati i
  lati che continuano; il titolo compare il primo giorno e il lunedì.
- **Oggi** con il numero del giorno; icone distinte per le viste.
- **Elenco**: dalla build 238 anche gli eventi già finiti restano a piena opacità.

**Prove su emulatore.** `tools/emulator_agenda_seed.py` crea in un
emulatore Android tre calendari locali e circa 80 eventi sintetici. Tra
questi: sovrapposizioni, eventi di giornata intera e di più giorni, una
serie settimanale e un evento in un altro fuso. Lo script si rifiuta di
girare su un dispositivo che non è un emulatore.

Sul Mac l'emulatore è l'AVD `todo_s21` (1080×2400, 420 dpi, come il
Galaxy S21), con immagine `android-35;google_apis;arm64-v8a`. Va avviato
con `-no-window`, il tema scuro si imposta con `cmd uimode night yes` e il
fuso con `cmd alarm set-timezone Europe/London`. Così le prove
dell'interfaccia non usano il telefono dell'utente né dati reali.

## Calendario, terzo giro (build 221)

- **Inviti senza risposta**: dalla build 223 `AgendaEntry.unanswered` vale
  se almeno una copia è «invitato» e nessuna ha una risposta
  (`AgendaSourceEvent.answered`: accettato, rifiutato o forse). Le copie
  Exchange di Samsung Email riportano spesso «nessuno», che vale come
  sconosciuto. Il filtro «Nascondi inviti senza risposta»
  (`AgendaFilter.hidesEntry`) si applica dopo l'unione. I titoli
  «Canceled:», «Cancelled:» e «Annullato:» (`isCanceledTitle`) sono
  trattati come annullati. Nei blocchi c'è solo il bordo nel
  colore del calendario, nel mese il titolo è in corsivo attenuato, e il
  dettaglio lo segnala. La copia per il Web non porta questo dato.
- **Colori personali**: `AgendaService.calendarColorsKey`
  (`agenda_calendar_colors`, `{id: "#RRGGBB"}`, locale).
  `calendars()` li applica sopra quelli del provider, quindi valgono in
  ogni vista e nella copia per il Web. Si scelgono dal pallino nel pannello
  Calendari, con la tavolozza di Google Calendar o «Colore originale».
- **Ore compattate** (`TimelineScale`):
  - in pieno le ore 7–21, allargate a ogni evento della pagina;
  - le altre ore sono alte 14 dp, con fascia tenue ed etichetta solo
    all'inizio;
  - tocchi e trascinamenti usano `minuteAt`;
  - la settimana usa una scala unica per le colonne.
- **Oggi** (`relativeStartLabel`): «ora» per l'evento in corso, «tra
  N min» per il primo che inizia entro un'ora. Il pulsante riunione
  nella barra è stato rimosso nella build 276; resta nel Calendario. Un solo timer, solo in quel caso, fino al minuto successivo, e
  mai in background.
- **Vista giorno**: frecce per il giorno prima e dopo.
- **Pressione lunga** (`AgendaEventFlows.quickActions`): menu breve.
  Modifica ed Elimina compaiono solo per gli eventi modificabili.
- **Creare trascinando** (`dragSpan`, `AgendaCreateAt`): pressione lunga
  su uno spazio libero, trascinamento a quarti d'ora in entrambe le
  direzioni (almeno 15 minuti), poi il modulo con `initialEnd`.

`tools/emulator_agenda_seed.py` ora:
- si può rilanciare: sostituisce gli eventi dei calendari demo;
- aggiunge un invito senza risposta e una riunione Teams tra 20 minuti;
- protegge i `:` nei valori del comando `content`.

## Fonti dei calendari di lavoro (5 ottobre 2026)

Diagnosi via ADB sul Galaxy: in Agenda mancavano eventi KCL che Teams
mostrava.

Outlook per Android, che copiava `k2473476@kcl.ac.uk` nel calendario di
sistema:
- da agosto non inseriva più eventi singoli nuovi;
- scriveva come annullate (`eventStatus=2`) alcune occorrenze valide.

Disattivando e riattivando «Sincronizza calendari» il calendario è stato
ricreato, ma solo dopo diverso tempo.

Soluzione stabile: lo stesso account in **Samsung Email** (Office365,
accesso tramite il broker Microsoft del telefono), con solo il calendario
attivo. Samsung Email scrive nel provider di sistema via Exchange
ActiveSync (`com.samsung.android.exchange`). Le due copie, Exchange e
Outlook, sono unite dall'Agenda e restano due fonti indipendenti.

Altri account:
- SLaM rifiuta Samsung Email: l'accesso condizionale ammette solo app
  approvate. Resta il libero/occupato pubblicato e abbonato in Google
  (calendario «SLAM»);
- KCL non permette di pubblicare il calendario in ICS.

## Elenco e riga di Oggi (build 224)

- **Elenco**: `CustomScrollView` con un `SliverMainAxisGroup` per giorno.
  L'intestazione del giorno (`_DayHeaderDelegate`, 38 dp, figlio
  `SizedBox.expand` per evitare l'errore di geometria di
  `SliverMainAxisGroup`) resta fissa finché scorrono i suoi eventi. Oggi
  riporta l'elenco in cima.
- **Riga di Oggi**: `TodayAgendaStrip.colorOf` disegna un pallino nel colore
  del calendario davanti a ogni impegno; i colori vengono da
  `AgendaService.lastCalendars`, quindi anche quelli scelti dall'utente.

## Festività (build 225)

`AgendaFilter.hideHolidays` (salvato come `hide_holidays`; assente vale
`true`) fa nascondere a `hiddenAgendaCalendars` ogni calendario per cui
`isHolidayCalendar` riconosce il nome: holiday, festività, Feiertag,
férié e i calendari coreani di Samsung. Vale in tutte le viste, nella
ricerca, per l'assistente ✨ e nella copia per il Web. Nel pannello
Calendari quei calendari appaiono spenti, con «Festività: nascosto»,
finché l'opzione è attiva. «Compleanni» non è una festività.

## Mostrati solo se accettati (build 274)

Su richiesta dell'utente alcuni inviti compaiono solo dopo averli accettati:
oggi «Peer Review & Safeguarding concerns». La regola è in un punto solo,
`agendaTitlesShownOnceAccepted` / `hiddenUntilAccepted` in
`lib/domain/agenda.dart`, applicata in `mergeAgendaEntries` dopo l'unione
dei duplicati: basta una copia accettata (tipicamente quella Google, mentre
Exchange spesso non conosce la risposta). Il canale Android invia
`accepted` (`SELF_ATTENDEE_STATUS` = accettato); in attesa, forse,
rifiutato o sconosciuto valgono come non accettato. Titolo confrontato senza
maiuscole e con gli spazi compressi; per aggiungere titoli basta estendere
l'insieme. Il Web non ha la risposta nella copia Supabase e non ne ha
bisogno: il telefono la pubblica già filtrata, quindi le sue righe contano
come accettate. Nessun evento viene modificato sul calendario.

## Solo in Todo (build 226)

Richiesta dell'utente (5 ottobre 2026): cancellare, creare o modificare
eventi nell'Agenda senza alterare i calendari di origine. Le azioni sui
calendari di origine restano, con nomi espliciti («Modifica nel
calendario», «Elimina dal calendario»), solo dove erano già permesse.

- **Nascondi in Todo** (`AgendaService.hideEvent`). Salva in
  `agenda_filter.hidden_events` una voce `{key, title, start, all_day}`:
  - `key` è `agendaEventKey` dell'occorrenza unita (titolo, inizio, fine,
    giornata intera), quindi nasconde tutte le copie della stessa riunione
    nei vari account;
  - per un evento ricorrente si può scegliere «Tutta la serie»: la chiave
    diventa `agendaTitleKey` e nasconde ogni evento con quel titolo
    (maiuscole e accenti ignorati);
  - se l'organizzatore sposta o rinomina l'evento, la chiave cambia e
    l'evento ricompare: meglio vedere uno spostamento che perderlo;
  - le occorrenze finite da oltre 400 giorni escono dalla lista al
    salvataggio successivo, le serie restano;
  - si applica dopo l'unione (`AgendaFilter.hidesEntry`), in ogni vista,
    nella ricerca, per ✨ e nella copia per il Web. Sul Web la scelta resta
    nel browser e non arriva al telefono.
  - Calendari › «Nascosti in Todo (N)» elenca le voci con «Ripristina».
- **Calendario di Todo** (`AgendaService.localCalendar`). Un calendario
  `ACCOUNT_TYPE_LOCAL` con account `Todo`, nome «Todo (solo telefono)»,
  creato con `createCalendar` del plugin solo al primo salvataggio di un
  evento in esso. Android non sincronizza gli account `LOCAL`: gli eventi
  restano sul telefono (e nella copia per il Web). Compare anche nelle app
  calendario del telefono. Dalla 227 è nel backup su Supabase (sotto).
  - `AgendaCalendar.localOnly`; nella copia per il Web `local: true`, così
    il Web può creare e modificare eventi lì tramite la coda.
  - I suoi eventi non si uniscono mai con quelli degli altri calendari
    (`agendaEventKey(localOnly: true)`) e una serie nascosta per titolo non
    li nasconde: la copia modificata ha spesso lo stesso titolo
    dell'originale.
- **Modifica solo in Todo** (`AgendaEventFlows.editInTodo`, solo telefono).
  Legge l'occorrenza completa (`draftFor`), apre il modulo precompilato
  sul calendario di Todo, salva la copia senza ripetizione e poi nasconde
  l'originale. Il link della riunione finisce nelle note se l'originale lo
  teneva solo nel campo URL. Sul Web non è offerta: nasconderebbe
  l'originale solo nel browser.
- Prova sull'emulatore (`todo_s21`, calendari demo): copia modificata al
  posto dell'originale, originale ancora presente nel provider, nascondi
  dal menu della pressione lunga, ripristino dal pannello.
- Test: `test/agenda_hidden_test.dart`.

## Backup su Supabase (build 227)

Richiesta dell'utente (5 ottobre 2026): non perdere i dati dell'Agenda se
perde il telefono. I calendari degli account (Google, KCL, SLaM) stanno già
sui loro server. Resta solo ciò che esiste in Todo; l'utente ha scelto
Supabase e di includere le note.

**Contenuto** (`buildAgendaBackup`, una riga per utente in
`agenda_backups.payload`):

- gli eventi del calendario «Todo (solo telefono)», letti per intero dalla
  tabella `Events` (`AgendaLocalEvents.read`): titolo, inizio e fine o
  durata, giornata intera, fusi, luogo, **note**, regole di ripetizione
  (`RRULE`, `RDATE`, `EXRULE`, `EXDATE`) e occorrenze modificate
  (`ORIGINAL_ID`, `ORIGINAL_INSTANCE_TIME`);
- le scelte: filtro con gli eventi nascosti, calendari mostrati, colori,
  «Nuovi eventi in», calendario ✨, vista e flag «Mostra in agenda».

Gli ID dei calendari valgono solo su un telefono: il backup li sostituisce
con «account␟nome» (`agendaCalendarKey`).

**Calendari non ancora presenti (build 228).** Fino alla 227 la scelta o il
colore di un calendario che il telefono nuovo non aveva ancora (per esempio
KCL prima di riconfigurare Samsung Email) andava perso: il backup salvato
dopo il ripristino non lo conteneva più. Ora `UnmatchedAgendaSettings`:

- tiene da parte, in `app_settings.agenda_backup_unmatched`, visibilità,
  colori, «Nuovi eventi in» e ✨ dei calendari assenti;
- li rimette nel backup a ogni salvataggio (`buildAgendaBackup(unmatched:)`);
- li applica non appena il calendario compare (`applySetAside`, a ogni
  costruzione del backup) e li toglie dalla lista;
- per «Nuovi eventi in» e ✨ ricorda la scelta del telefono al momento del
  ripristino: se l'utente ne sceglie un'altra, vince la sua.

Regressione in `test/agenda_backup_test.dart`.

**Quando** (`AgendaBackup.save`, chiamato da `AgendaPhoneSync`):

- dopo ogni modifica nell'Agenda, all'avvio, al ritorno in primo piano e in
  ogni giro del lavoro in background;
- il telefono calcola l'hash SHA-256 del JSON canonico (chiavi ordinate):
  se è uguale all'ultimo salvato (`app_settings.agenda_backup_base`) non
  usa la rete;
- un errore non fa ripetere il job in background: riprova al giro dopo.

**Protezione da sovrascritture** (`save_agenda_backup_v1(backup, hash,
base_hash)`, migrazione `202610050002_agenda_backup.sql`):

- il server sostituisce il backup solo se è ancora quello che il telefono
  ha salvato o ripristinato per ultimo (`base_hash`);
- altrimenti risponde `conflict` e non scrive: un telefono nuovo e vuoto
  non può cancellare il backup buono, né un telefono vecchio ritrovato
  quello scritto dopo;
- RLS «select own», scritture solo tramite la RPC, al massimo 4 MB.
  Verificata con PGlite (`tools/sql-tests/agenda_backup.mjs`).

**Ripristino** (`AgendaBackup.restore`):

- con un conflitto l'Agenda mostra una nuvola nell'intestazione; la stessa
  scheda si apre da ⋮ › Backup dell'Agenda, con data, numero di eventi
  Todo e di nascosti;
- **Ripristina** crea il calendario di Todo se manca e inserisce solo gli
  eventi assenti (`AgendaLocalEvents.restore`; firma titolo, inizio,
  ripetizione, istante originale): ripeterlo non crea doppioni. Prima le
  serie, poi le occorrenze modificate (`CONTENT_EXCEPTION_URI`);
- le scelte sostituiscono quelle del telefono per i calendari presenti; i
  flag «Mostra in agenda» si sommano;
- poi il telefono salva il nuovo stato come backup.
- **Usa questo telefono**, con conferma, sostituisce il backup
  dell'account con quello del telefono.

Nulla di tutto questo entra nei log.

Migrazione applicata il 5 ottobre 2026 (SHA-256 `3334fe02…6ee1b`). Sul
Galaxy 2227 il primo backup è stato salvato e un «Ripristina» con lo stesso
contenuto non ha aggiunto nulla. Resta da provare un ripristino di eventi
reali su un telefono vuoto.

## Codice e test

- `lib/domain/agenda.dart`: unione, duplicati, link e giorni, puro.
- `lib/services/agenda_service.dart`: permessi, provider, calendari nascosti.
- `lib/ui/views/agenda_view.dart`: vista, Elenco, selettore calendari, etichette.
- `lib/ui/views/agenda_chip.dart`: voce di cella e iniziali dei giorni comuni alle griglie (la vista Mese è stata eliminata nella build 306).
- `lib/ui/views/agenda_day_view.dart`: vista giorno in scala.
- `lib/ui/views/agenda_weeks_view.dart`: vista a 2 settimane.
- `lib/ui/views/agenda_week_view.dart`: vista settimana a colonne.
- `lib/ui/views/agenda_event_flows.dart`: dettaglio, creazione, modifica ed
  eliminazione condivisi da viste e ricerca.
- `lib/services/agenda_tasks.dart`: flag locali «Mostra in agenda».
- `lib/ui/views/agenda_event_sheet.dart` e `agenda_event_editor.dart`:
  dettaglio, creazione, modifica ed eliminazione.
- `android/app/.../AgendaChannel.java`: query nativa e riduzione ai link.
- `lib/domain/agenda_request.dart`, `lib/services/agenda_requests.dart`,
  `agenda_phone_sync.dart` e `lib/background/agenda_background.dart`: coda
  dal Web, telefono e job in background.
- `android/app/.../AgendaBackground.java` e `AgendaBackgroundJob.java`: job,
  impronta e motore headless.
- `lib/domain/text_fold.dart`: ricerca senza accenti (attività, Agenda, Web).
- `tools/emulator_agenda_seed.py`: calendari sintetici per l'emulatore.
- `lib/services/agenda_backup.dart`, `lib/ui/views/agenda_backup_sheet.dart`
  e `android/app/.../AgendaLocalEvents.java`: backup e ripristino.
- `test/agenda_test.dart`, `agenda_hidden_test.dart`, `agenda_backup_test.dart`,
  `agenda_requests_test.dart`,
  `agenda_overlap_test.dart`, `search_fold_test.dart`,
  `AgendaChannelTest.java`, `AgendaBackgroundTest.java`,
  `AgendaLocalEventsTest.java`, `tools/sql-tests/agenda_requests.mjs` e
  `agenda_backup.mjs`: regressioni.


## Avviso di nuove visite urgenti (248)

Solo su Android, avvio e ritorno dal background controllano gli eventi dal
provider locale nei prossimi 90 giorni civili. Non viene forzata la rete: una
visita deve essere già arrivata al calendario di sistema. Nessun polling,
nuovo job o servizio; controlli contemporanei sono accorpati. Filtri e unione
dei duplicati sono quelli del Calendario. Gli eventi terminati o annullati
sono esclusi; anche una visita tutto il giorno è ammessa se non terminata.

Il titolo deve contenere una parola intera `urgente`, `urgenti` o `urgent`
insieme a visita/visite, consulto/consultazione, consultation, appointment,
assessment o follow-up. `non urgente`, `non-urgent`, `not urgent` e `no urgent`
escludono l'avviso. Nessuna inferenza da nomi, descrizioni, calendario di
appartenenza o priorità Todo. Le forme sono state verificate sui titoli con
lettura autorizzata e output limitato alle sole etichette, senza conservare
contenuti personali.

Al primo controllo vengono segnalate anche le visite urgenti già presenti e
ancora future/in corso. In seguito si avvisano soltanto occorrenze non ancora
segnalate; un evento spostato a un altro orario è una nuova occorrenza. La
memoria locale contiene soltanto hash di identità/inizio e scadenze, cancellate
quando l'evento è terminato. Cambiare solo il titolo, nascondere/mostrare un
evento o riaprire l'app non azzera tale memoria. Il canale nativo serializza
lettura, notifica e salvataggio; se le notifiche sono bloccate non consuma le
occorrenze. Un errore tra invio e salvataggio può ritentare lo stesso riepilogo,
che usa sempre lo stesso identificatore Android.

Il canale Android **Nuove visite urgenti** è indipendente dall'interruttore
«Avvisa 30 minuti prima»: si può disattivare dalle impostazioni notifiche di
Android. Alta importanza, icona triangolare, accento rosso, «URGENTE» all’inizio
del titolo (249: leggibile anche nel banner compatto Samsung) e
riepilogo senza nomi o dettagli clinici; tap apre Calendario. Banner, suono e
aspetto effettivo dipendono dalle impostazioni Android/Samsung, compreso Non
disturbare. Nessun full-screen intent o superamento delle preferenze Android.

Verifiche: `test/agenda_urgent_visits_test.dart` e harness isolato
`integration_test/agenda_urgent_visit_smoke.dart` (soli dati sintetici, nessuna
lettura/scrittura del calendario). Esecuzione sul dispositivo autorizzato:
`python3 tools/urgent_visit_smoke.py --serial SERIAL`; richiede SDK Flutter,
firma locale e ADB connesso. Installa solo Todo Validation e lascia una
notifica sintetica per ispezione; output atteso `Urgent visit native smoke:
PASS`. In caso di FAIL controllare i permessi notifiche di Todo Validation
e ripetere; non cancellare i dati di Todo Test.

## Barra Calendario in Oggi (build 276)

`TodayAgendaStrip` dedica una riga a ciascuno dei primi tre appuntamenti,
con orari allineati, titoli fino a due righe e pallini dei calendari.
Padding verticale di 14 dp e altezza minima di 64 dp danno più respiro.
Il riepilogo degli altri impegni e di quelli di giornata intera è separato.
Resta il conto alla rovescia; il pulsante Teams/Zoom/Meet è rimosso soltanto
da questa barra. Tutta la superficie apre il giorno del Calendario, dove
restano i collegamenti alle riunioni. Nessuna modifica ai dati degli eventi.

## Eventi evidenziati (build 353)

«Evidenzia» nel menu «Altro» della scheda evento aggiunge una stella ★ davanti
al titolo dell'occorrenza (`AgendaMarks.displayTitle`) nelle griglie, nella
vista giorno e settimana, nella scheda e nella barra di Oggi. È solo
presentazione: titolo e calendario dell'evento non cambiano. Chiave per
occorrenza (titolo, inizio, fine), sincronizzata con le preferenze condivise
([USER_PREFERENCES_SYNC](USER_PREFERENCES_SYNC.md)). Primo uso: i quattro
incontri «Case based discussions» del 2027 in cui l'utente presenta o
presiede (5 gennaio, 6 aprile, 4 maggio, 2 novembre). Test:
`test/agenda_marks_test.dart`.

## Barra Calendario nascosta a fine giornata (build 349)

Quando non restano appuntamenti a orario né eventi di giornata intera, la
barra non occupa più la riga «Nessun altro impegno oggi»: scompare e le
attività salgono. Con soli eventi di giornata intera resta la riga
«N tutto il giorno · nessun altro impegno». Il giorno resta raggiungibile
dalla scheda Calendario.

## Barra Calendario compatta (build 315)

La barra occupava troppo spazio in cima a Oggi. Ora mostra al massimo due
appuntamenti (`TodayAgendaStrip.maxRows`), una riga ciascuno con titolo
troncato, senza icona iniziale; padding verticale 6 dp, altezza minima
36 dp. Gli altri impegni diventano «+N» a destra e quelli di giornata intera
un'icona calendario con il numero (etichetta accessibile «N tutto il
giorno»). Il conto alla rovescia è abbreviato da `compactRelativeLabel`
(«tra 25m», «tra 1h», «ora»). Senza appuntamenti a orario resta una sola
riga di testo per esteso. A scala testo 1,5 la barra resta sotto 90 dp
(test). Comportamento al tocco, ricarica e timer invariati.

## Luogo su Google Maps (build 277)

`agendaMapsUri` (dominio, puro) trasforma il luogo di un evento in una
ricerca `https://www.google.com/maps/search/?api=1&query=…`, con spazi e a
capo compattati. Restituisce null per testo vuoto, link (`http`, `www.`) e
luoghi che sono solo riunioni online (Teams, Zoom, Meet). Nel dettaglio
dell'evento la riga del luogo diventa toccabile (`agenda-sheet-location`) e
la pressione lunga aggiunge «Apri in Google Maps». L'apertura usa
`LaunchMode.externalApplication`: su Android l'app Maps intercetta il link,
sul Web si apre il sito. L'indirizzo lascia il dispositivo solo al tocco
esplicito; nessun dato evento cambia. Test: `test/agenda_maps_link_test.dart`.
