# Semble: modulo isolato

Tutto il codice Semble (prenotazioni dello studio privato) sta in
`lib/features/semble/` dalla build 358. Il funzionamento (regole, fasce, blocchi, conflitti,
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
| `SembleClient`, `SembleException`, `SembleFailure` | operazioni e errori mostrati dai flussi degli eventi e dalla stima |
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

Come funziona oggi; la storia per build è nel [CHANGELOG](../../CHANGELOG.md)
e nella cronologia git di questo file. Semble è il gestionale della clinica
privata; le prenotazioni arrivano anche come eventi del calendario Google
«Semble», riempito da uno script Apps Script dell'utente dal feed iCal ogni
30 minuti.

### Fonti e letture

- **Chiave API** (`POST https://open.semble.io/graphql`, header `x-token`):
  regole di disponibilità (`availabilityRules`), slot liberi
  (`availabilitySlots`, oggi + 28 giorni) e, con il cognome del medico in
  Impostazioni, prenotazioni (`bookings`, da ieri a +28 giorni, riconosciute
  dal cognome in `doctorName`). Mai `room { … }` né `comment` in lettura.
  Semble omette le cancellate se non si chiede `includeDeleted`: lo fa solo
  la Stima lavoro privato (`history`), con `cancelledAt` e `status`. Se la
  richiesta è rifiutata, la stima usa le sole prenotazioni vive.
  Errori GraphQL classificati, mai registrati.
- **Senza chiave**: le prenotazioni dal link iCal (`SembleIcalClient`, solo
  `https`, `parseSembleIcal`, stesse regole `IGNORA`/`RINOMINA` dello script),
  altrimenti solo gli eventi del calendario Google «Semble»; le regole
  dall'ultima lettura salvata. `bookingsSource` (`api`, `ical`, `google`,
  `none`) e le date delle cache sono mostrati in Impostazioni → Semble.
- **Quando**: `SembleLayer.refresh` al caricamento del Calendario, al massimo
  un tentativo ogni 15 minuti (`minAge`); il trascinamento forza. Nessuna
  chiamata all'avvio o in background.
- **Orari**: l'API etichetta come UTC l'ora di Londra della clinica; le cifre
  si leggono come ora di Londra (`londonWallClock`) e si convertono nel fuso
  del telefono. Regole e slot sono spostati con `sembleZoneShift`. Conversioni
  in `domain/semble_time.dart`, con test sui due cambi d'ora.

### Che cosa si vede

- **Fasce** (Giorno; `AgendaSembleBands`; 3 giorni e Settimana tolte nella build 395): verde dove si
  è prenotabili e liberi (`sembleFreeBands`: disponibilità meno eventi a
  orario, scartati i pezzi sotto 30 minuti; nei giorni coperti dagli slot
  vale `sembleSlotBands`), righe grigie dove un'indisponibilità blocca.
  Dalla build 389, nei giorni degli slot, le ore aperte dalle regole ma non
  offerte da Semble come slot (già prenotate, tempo amministrativo,
  impostazioni di prenotazione) restano visibili in verde più tenue
  (`SembleBandKind.open`, legenda «Aperto, non prenotabile»): non contano
  come tempo prenotabile e non accendono il bordo ambra. Le
  fasce ignorano i tocchi. Le griglie a settimane non le mostrano.
- **Visite**: il calendario Semble ha il colore `SemblePalette.visit`; ogni
  visita finisce con i minuti clinici del titolo (`sembleClinicalEntry`,
  senza i 15 minuti di pausa dello slot). Le prenotazioni dirette senza un
  evento allo stesso minuto si aggiungono come voci `semble-booking:` di
  sola lettura (`sembleAdjustEntries`), con lo stesso titolo breve della copia
  Google (`sembleShortTitle`; la Stima usa quello originale); le annullate future compaiono
  barrate «Annullata · tipo» e lasciano lo slot verde. Con l'iCal, fino a 5
  copie Google rimaste senza prenotazione viva sono nascoste.
- **Voci amministrative**: «Repeat prescription» e «Document fee»
  (`isSembleAdminTitle`) sono nascoste ovunque con il flag condiviso
  `hide_semble_admin` (predefinito acceso, Impostazioni → Semble); la Stima
  lavoro privato continua a contarle.
- **Bordo ambra**: un evento futuro a orario, non visita (inviti senza
  risposta compresi), che tocca una fascia disponibile (`sembleOverlaps`).
  Il conflitto rosso fra eventi prevale. «Togli il bordo ambra» salva
  `sembleOverlapKey` (`k:` + SHA-256 della chiave dell'evento) fino alla fine
  dell'evento; un cambio d'orario lo fa tornare.

### Scritture verso Semble

Le sole mutazioni sono `createAvailability` e `deleteAvailability`, sempre
dopo un tocco esplicito, con «Annulla».

- **Blocco**: «Blocca in Semble» nella scheda di un evento ambra, nello
  snackbar dopo aver creato un evento, oppure «+ → Semble» (Blocco o
  Disponibilità). `sembleBlockFor` converte in ora di Londra e rifiuta ciò
  che attraversa la mezzanotte di Londra; tipo Other, nessun commento, senza
  `endDate`. Serve `SembleLayer.canBlock` (chiave valida, User ID e stanza).
- **Disponibilità sopra un'indisponibilità**: `planAvailabilityOver` toglie
  le indisponibilità di un solo giorno che si sovrappongono e ricrea le parti
  fuori dall'orario scelto, nell'ordine che in caso di errore lascia il giorno
  bloccato. Blocchi ricorrenti o di più giorni non si toccano.
- **Blocchi di Todo**: salvati in `semble_todo_blocks`, elencati con le
  regole singole non finite in Impostazioni → Semble, con «Rimuovi»;
  `pruneTodoBlocks` dimentica quelli finiti o tolti in Semble. Le regole
  ricorrenti della clinica non sono mai offerte per la rimozione.

### Avviso degli eventi in orario prenotabile

`SembleConflicts.check()` gira dopo i promemoria nel lavoro in background del
calendario e quando l'app passa in background, solo con le regole e gli slot
salvati (nessuna rete). Cerca nei prossimi 14 giorni gli eventi non visita
che toccano una fascia disponibile e ne passa ad Android solo hash, inizio e
fine. `AgendaSembleConflicts.java` tiene il registro, mostra una notifica
riassuntiva privata e al tocco apre la scheda dell'evento (o il giorno).
Interruttore `semble_conflict_alerts`. Nel browser Semble funziona con chiave
e cache cifrate nel solo browser; il link iCal non è offerto (il dominio del
feed non invia CORS).

### Test

`test/semble_*_test.dart`: regole e sottrazioni, slot, orari di Londra, iCal,
prenotazioni ed esiti, blocchi e sostituzione, conflitti, impostazioni. Client
finti, nessuna scrittura sul Semble reale.

## Implementazione della build 393

Calendario e controllo in background usano `sembleDayBands` per applicare
lo spostamento di fuso e limitare la disponibilità ai giorni coperti da
`SembleSlotWindow`. Una finestra vuota è diversa da una lettura assente.
Gli inviti senza risposta contano nel bordo ambra anche quando sono esclusi
dal calcolo dei minuti occupati.
