# Semble: modulo isolato

Dalla build 358 tutto il codice Semble (prenotazioni dello studio privato)
sta in `lib/features/semble/`. Lo spostamento non ha cambiato comportamento
né dati: stesse schermate, stesse chiavi di preferenza, stessa cache, stessa
chiave nel Keystore. Il funzionamento (regole, fasce, blocchi, conflitti,
ripiego iCal) è descritto in fondo, in
[Comportamento nel Calendario](#comportamento-nel-calendario); il resto del
Calendario è in [AGENDA](AGENDA.md).

## Struttura

```
lib/features/semble/
  semble.dart                 unico file importabile dal resto dell'app
  semble_flag.dart            interruttore di compilazione SEMBLE
  domain/                     puro, senza rete né Flutter
    semble_availability.dart  regole, ricorrenze, fasce, sovrapposizioni
    semble_bookings.dart      prenotazioni, esiti, voci mostrate sugli eventi
    semble_ical.dart          lettura del calendario iCal (ripiego senza chiave)
    semble_replace.dart       piano per sostituire disponibilità con un blocco
    semble_time.dart          ora di Londra ↔ istante
  services/
    semble_client.dart        API GraphQL: tutte le operazioni ammesse, in un punto
    semble_ical_client.dart   lettura iCal
    semble_settings.dart      chiave, preferenze e cache sul dispositivo
    semble_layer.dart         strato del Calendario (regole e prenotazioni caricate)
    semble_conflicts.dart     notifica degli eventi finiti in orario prenotabile
    semble_service.dart       riesportazione interna dei quattro file sopra
  ui/
    agenda_semble_layer.dart  fasce colorate e tavolozza
    semble_block.dart         flusso «blocca in Semble»
    semble_settings_view.dart pagina delle impostazioni
```

## Interfaccia verso il Calendario

Il resto dell'app, Calendario compreso, importa soltanto
`features/semble/semble.dart`. Quel file elenca tutto ciò che esce dal
modulo:

| Simbolo | A che cosa serve fuori dal modulo |
| --- | --- |
| `sembleEnabled`, `sembleAvailable` | interruttore e disponibilità sulla piattaforma |
| `SembleLayer` | fasce di disponibilità, visite e stato di caricamento nelle viste |
| `AgendaSembleBands`, `SemblePalette` | disegno delle fasce e colori (bordo ambra compreso) |
| `SembleBookingEntry`, `SembleBooking`, `SembleOutcome`, `isSembleCalendar`, `sembleBookingPrefix`, `sembleBlockFor` | prenotazioni mostrate sugli eventi, riconoscimento del calendario Semble, blocchi |
| `SembleConflicts` | controllo dei conflitti quando l'app va in background o arriva un evento |
| `createSembleBlock` | creazione di un blocco dall'editor degli eventi |
| `SembleClient`, `SembleException` | operazioni e errori mostrati dai flussi degli eventi |
| `SembleSettings`, `SembleSettingsView` | voce «Semble» nelle Impostazioni |

`make check` esegue `tools/check_feature_boundaries.py`: un import di
qualunque altro file di `lib/features/semble/` da fuori dalla cartella fa
fallire il controllo (vale anche per `h96_remote`). I test sono esenti,
perché provano l'interno. Per esporre un simbolo nuovo lo si aggiunge a
`semble.dart`, così l'interfaccia resta leggibile in un punto.

Il modulo può dipendere dal resto dell'app (modello del Calendario,
`AgendaService`, orologio, preferenze condivise); non il contrario.

## Interruttore

`--dart-define=SEMBLE=false` compila l'app senza la funzione attiva:

- nessuna voce «Semble» nelle Impostazioni;
- il Calendario non carica regole né prenotazioni, quindi niente fasce,
  bordi ambra o proposte di blocco;
- `SembleConflicts.check` termina subito: nessuna notifica di conflitto.

Il valore predefinito è `true` e nessuna build distribuita lo cambia.
`make check-flags-off` (anche in CI) prova l'app con `SEMBLE=false` e
`H96_REMOTE=false`: avvio, Impostazioni senza la voce Semble, controllo dei
conflitti che non legge nulla. Con
l'interruttore spento i dati restano dove sono e tornano visibili
riaccendendolo.

## Dati conservati (invariati)

- Chiave API: Android Keystore tramite `flutter_secure_storage`, voce
  `semble_api_key`; nel browser solo in quel browser. Mai in SQLite, nei log,
  nei backup o in Supabase.
- Preferenze e cache in `app_settings` (SQLite locale): `semble_user_id`,
  `semble_layer_enabled`, `semble_doctor_name`, `semble_room_id`,
  `semble_rules_cache`, `semble_conflict_alerts`, `semble_ignored_overlaps`,
  `semble_ical_link`, `semble_bookings_cache`, `semble_todo_blocks`,
  `semble_slots_cache` e le voci `semble_ignored:<id>`. I nomi sono contratto
  con i dati già sul telefono: non rinominarli.

## Regole

- Nessuna chiamata a Semble all'avvio dell'app o in background: il controllo
  dei conflitti usa solo le regole in cache.
- Nei test nessuna scrittura sul Semble reale: client finti e fixture
  sintetiche (`test/semble_*_test.dart`).
- Nessun nome di paziente, titolo o nota nei log.

## Rimozione

1. Cancellare `lib/features/semble/` e `test/semble_*_test.dart`.
2. Togliere gli import di `features/semble/semble.dart` (l'analizzatore li
   elenca) e gli usi dei simboli della tabella sopra nelle viste del
   Calendario, in `settings_view.dart`, `agenda_background.dart`,
   `agenda_phone_sync.dart`, `private_earnings*.dart` e
   `calendar_visit_groups.dart`.
3. Le voci `semble_*` in `app_settings` e la chiave nel Keystore restano sul
   dispositivo finché l'utente non le cancella dalla pagina Semble: farlo
   prima della rimozione.

## Comportamento nel Calendario

Sezioni spostate senza modifiche da [AGENDA](AGENDA.md) l'8 dicembre 2026,
dalla build più recente: dove due sezioni divergono vale la più recente.

### Ricette ripetute e document fee nascoste — build 369

Richiesta dell'utente dell'11 dicembre 2026: le voci amministrative non
occupano il Calendario ma restano nei conteggi. `isSembleAdminTitle`
(`lib/domain/agenda.dart`) riconosce dal titolo, senza distinzione di
maiuscole e al plurale, «Repeat prescription» e «Document fee».
`AgendaFilter.hideSembleAdmin` (flag `hide_semble_admin` in
`agenda_filter_flags`, quindi condiviso con il Web; assente vale `true`)
le esclude in `hidesEntry`, dalle copie del calendario, dalla ricerca e
dall'assistente, e in `buildAgenda` anche dalle prenotazioni aggiunte dal
feed dopo il filtro. Interruttore in Impostazioni → Semble, visibile anche
senza chiave né link. La Stima lavoro privato legge i calendari senza
filtri e continua a contarle; la copia per il Web le contiene e il Web le
nasconde con lo stesso flag.

**Fine delle visite (diagnosi dell'11 dicembre 2026).** Dalla build 295 una
visita Semble finisce con il tempo clinico del titolo (`sembleClinicalEntry`),
mentre Semble e il calendario «heydoc bookings» mostrano lo slot intero, con
i 15 minuti di pausa: per esempio una visita da 30' appare 13:00–13:30 in
Todo e 13:00–13:45 in Semble. Non è una perdita di dati; inizi, numero di
visite e blocchi coincidono.

### Disponibilità sopra un'indisponibilità — build 355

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

### Semble nel browser — build 326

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

### Disponibilità e blocchi singoli — build 323

- `createUnavailability(available: true)` manda `unavailability: false` e
  nessun `unavailabilityType`: una disponibilità in più di un giorno. Il
  modulo «+ → Semble» sceglie tra le due; `SembleTodoBlock.available` lo
  ricorda.
- `SembleLayer.oneOffRules(today)` restituisce le regole senza ricorrenza
  non finite; Impostazioni → Semble le elenca con i blocchi di Todo non
  ancora letti e permette `deleteAvailability` dopo conferma. Le regole
  ricorrenti (orario settimanale della clinica) non sono mai offerte per la
  rimozione.

### Bordo ambra tolto stabile — build 322

- `sembleOverlapKey` è ora `k:` + SHA-256 di `AgendaEntry.key` (titolo,
  inizio, fine, giornata intera): l'`EVENT_ID` del provider cambia quando
  alcuni adattatori (Outlook, Exchange) risincronizzano, e la chiave
  `instanceId|inizio` delle build 307–321 non trovava più l'evento.
  `sembleLegacyOverlapKey` resta accettata in lettura; togliere l'esclusione
  rimuove entrambe. `sembleConflictPlan` usa la stessa chiave per l'id della
  notifica, quindi niente secondo avviso dopo una risincronizzazione (un solo
  avviso ripetuto può comparire al passaggio alla 322).

### Slot liberi Semble — build 318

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

### Blocchi Semble rimovibili — build 317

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

### Semble senza chiave — build 312–314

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

### Inviti e bordo ambra per singolo evento — build 307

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

### Dalla notifica alla scheda, codice Semble riordinato — build 306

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

### Avviso in background per eventi in orario Semble — build 304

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

### Proposta alla creazione e visite annullate — build 303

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

### Bordo ambra solo sul futuro — build 302

Su richiesta dell'utente `SembleLayer.overlapsFor` passa `now` a
`sembleOverlaps`, che salta gli eventi con fine non successiva: un evento
passato non ha più bordo ambra né pulsante «Blocca in Semble». Il calcolo
avviene a ogni disegno, senza timer: un evento che finisce mentre la vista è
aperta perde il bordo al ridisegno successivo.

### Blocco dagli eventi ambra e niente barretta — build 301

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

### Ritocchi Semble — build 300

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

### Disponibilità Semble — build 285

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
