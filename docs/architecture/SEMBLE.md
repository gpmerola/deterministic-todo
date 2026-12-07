# Semble: modulo isolato

Dalla build 358 tutto il codice Semble (prenotazioni dello studio privato)
sta in `lib/features/semble/`. Lo spostamento non ha cambiato comportamento
né dati: stesse schermate, stesse chiavi di preferenza, stessa cache, stessa
chiave nel Keystore. Il funzionamento (regole, fasce, blocchi, conflitti,
ripiego iCal) resta descritto in [AGENDA](AGENDA.md).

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
