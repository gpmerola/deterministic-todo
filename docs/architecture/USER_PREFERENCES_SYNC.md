# Preferenze condivise tra dispositivi (build 352)

Fino alla build 351 alcune scelte di presentazione vivevano solo sul
dispositivo dove erano state fatte. Dalla 352 sono condivise da telefono e Web
tramite Supabase:

| Preferenza | Chiave locale (`app_settings`) | Valore |
|---|---|---|
| Routine serale | `evening_routine:<seriesId o taskId>` | `1` |
| Evento nascosto nel Calendario | `agenda_hidden:<sha256 della chiave evento, 40 caratteri>` | JSON di `HiddenAgendaEvent` |
| Filtri del Calendario | `agenda_filter_flags` | `{"hide_unanswered", "words", "hide_holidays", "hide_semble_admin"}` |
| Bordo ambra tolto | `semble_ignored:<sembleOverlapKey>` | fine dell'occorrenza in ms |
| Evento evidenziato (build 353) | `agenda_marked:<sha256 della chiave evento, 40 caratteri>` | `{"title", "start"}` |
| «Mostra in agenda» di un'attività (build 366) | `agenda_task_link:task:<id>` o `agenda_task_link:series:<id>` | `1` |

| Calendario visibile (build 367) | `agenda_calendar_shown:<sha256 di account e nome, 40 caratteri>` | `1` mostrato, `0` nascosto |

Il calendario visibile è riconosciuto per account e nome, non per l'ID, che
cambia da dispositivo a dispositivo; la chiave è un'impronta, quindi gli
indirizzi degli account non arrivano al server. Vince sulla scelta locale per
ID, che resta come ripiego. Si scrive solo quando una scelta cambia ciò che
si vede. Al primo avvio con la 367 il telefono condivide una volta le scelte
che aveva già; il Web no. La copia per il Web porta ora tutti i calendari,
quelli non mostrati sul telefono con `shown: false` e senza eventi: se il Web
ne mostra uno, il telefono lo mostra a sua volta e, se aperto, rimanda subito
la copia con i suoi eventi.

Restano per dispositivo: colori dei calendari, vista scelta, calendario
predefinito, impostazioni Semble e chiavi.

Dalla build 366 il Calendario Web applica da sé eventi nascosti e parole
filtrate: la copia del telefono li contiene (vedi `AGENDA.md`, «Cosa entra
nella copia»), così mostrare di nuovo un evento sul Web ha effetto subito.
Quando dal Web cambiano i filtri ancora applicati dal telefono (inviti senza
risposta, festività) o un flag «Mostra in agenda», il telefono aperto
rimanda subito la copia (`AgendaPhoneSync.mirrorAffectedBy`).

## Modello

- Ogni scrittura passa da `SyncedSettings` (`lib/data/sync/synced_settings.dart`),
  che salva il valore nella sua chiave e, in `prefmeta:<chiave>`, l'istante
  client della modifica, se è una rimozione e se va ancora inviata.
- `PreferenceSync` (`lib/data/sync/preference_sync.dart`) legge le righe
  nuove con un cursore su `updated_at`, applica quelle più recenti della
  modifica locale e invia le modifiche in attesa con la RPC
  `set_user_preference_v1`. Vince l'ultima modifica per chiave; una
  rimozione è una riga con `deleted = true`, così si propaga anch'essa.
- Dalla build 366, con la migrazione `202612100001_sync_overview_preferences.sql`
  applicata, la panoramica `todo_sync_overview_v2` riporta anche
  `preferences_updated_at` (ultima modifica delle preferenze dell'utente, o
  null). Se il cursore locale è già a quell'istante la lettura all'apertura
  viene saltata e restano solo gli invii in attesa: una richiesta in meno
  per ogni ritorno in primo piano. Senza la migrazione la chiave manca e la
  lettura avviene come prima. Il diario `preference_sync` registra
  `pull_skipped`, visibile anche nella timeline di `todo_sync_debug`.
- Lettura completa dopo il primo controllo di ogni sessione in primo piano,
  poi un canale Realtime dedicato (`prefs-<uid>`), aperto solo dopo aver
  verificato che la tabella esiste, e invio entro 300 ms da ogni modifica
  locale. Nessuna richiesta in più nei controlli periodici.
- Primo avvio con la 352: i valori già presenti senza metadati vengono
  marcati come modifiche da inviare (unione dei dispositivi). Il vecchio
  filtro unico `agenda_filter` e la mappa `semble_ignored_overlaps` nel
  secure storage vengono divisi una volta nelle nuove chiavi.
- Le viste che tengono questi valori in memoria (Calendario, livello Semble)
  si ricaricano su `SyncedSettings.remoteChanges`; la Routine serale legge
  `app_settings` in streaming.
- Senza la migrazione la RPC o la tabella rispondono «non trovata»
  (`PGRST202`/`PGRST205`): tutto resta locale come prima e il prossimo
  avvio riprova.

## Server

Migrazione additiva `supabase/migrations/202611300001_user_preferences.sql`:
tabella `public.user_preferences` (chiave primaria `user_id, key`), RLS in
sola lettura per il proprietario, scrittura solo tramite RPC
`security definer` con blocco per utente e limiti di dimensione, tabella
aggiunta alla pubblicazione Realtime. Test: `tools/sql-tests/user_preferences.mjs`.

## Diagnostica

Evento `preference_sync` con soli conteggi (`pulled`, `pushed`, `available`),
visibile nella cronologia ADB `.../todo_sync_debug/timeline`.

## Test

`test/preference_sync_test.dart` (due dispositivi, rimozioni, ultimo vince,
primo caricamento, tabella assente), `test/agenda_filter_sync_test.dart`
(divisione del filtro e rimozione di un singolo evento),
`test/semble_overlap_test.dart`, `test/evening_routine_test.dart`.
