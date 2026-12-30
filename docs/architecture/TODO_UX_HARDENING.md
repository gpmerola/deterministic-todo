# Todo: editor, composer, liste e cestino

Come funzionano oggi editor, inserimento rapido, liste e cestino definitivo.
Appartenenza alle viste, Inbox e ricerca: [pianificazione e viste](TODO_PLANNING_MODEL.md).
Sincronizzazione: [TODO_SYNC_AND_HISTORY](TODO_SYNC_AND_HISTORY.md). La storia
per build è nel [CHANGELOG](../../CHANGELOG.md) e nella cronologia git.

## Editor

Il foglio resta compatto (460 px) per descrizioni brevi e sale all'85% dello
schermo oltre 120 caratteri o tre a capo; la descrizione non ha limite di
righe. Sul desktop l'editor è inline nella colonna destra e il salvataggio
riuscito lo chiude. **Aggiungi link** non richiede una selezione, il nome è
facoltativo, i link incollati sono riconosciuti, etichette uguali tengono URL
distinti; un link sopravvive quando la tastiera riscrive in un passo la parola
che lo contiene, e nel campo le parole collegate sono sottolineate.

Bozze dell'editor e della creazione rapida: locali in `local_state`, escluse
da export e cloud, rimosse al salvataggio. Salvataggio dopo 300 ms di
inattività e prima della chiusura; un errore di storage impedisce la chiusura.
La baseline della bozza conserva gli intenti: un campo non toccato non annulla
una modifica remota arrivata nel frattempo.

## Inserimento rapido

Il composer mostra data effettiva (oggi se assente), ricorrenza, progetto e
priorità: applica `parseQuickAddMetadata` e poi `QuickAddParser` come la
creazione, e i token nel testo prevalgono sui selettori. Una selezione
esplicita aggiorna solo il token riconosciuto; senza token cambia il default.
Cambiare progetto toglie la sezione del precedente. Errori di parsing e titolo
mancante sono segnalati prima dell'invio, senza ripiego silenzioso su oggi.
Durante l'invio il titolo è in sola lettura; una risposta negativa lascia
testo e bozza. Senza `#Progetto`, selettore o apertura da un progetto
l'attività non ha progetto. Il parser riconosce anche «tra/fra» + quantità +
giorni, settimane, mesi o anni.

Responsabilità: `ui/shell/shell_navigation.dart` (cronologia di 20 passi,
ritorno da un progetto, finestra di Prossime), `services/quick_add_service.dart`
(parsing e creazione, senza `BuildContext` né timer).

## Liste

- Anteprima della descrizione intera, fino a `notesPreviewLines` (20) righe; `notesPreview`
  toglie solo righe vuote e spazi finali, senza toccare i dati.
- Link: nelle liste solo il sito per le etichette generate dall'app
  (`displayLinkLabel`), più link dello stesso sito tenuti distinti
  (`displayLinkLabels`), parametri di tracciamento scartati.
- In Prossime una ricorrenza è solo «↻» accanto al titolo
  (`recurrenceAsMark`, build 427): il giorno è già nell'intestazione.
- Prossime torna in cima rientrando da un'altra schermata, carica 30 giorni
  (**Mostra altri 30 giorni**), intestazioni «Domani» e «Dopodomani», icona
  «Vai a data» nella barra (`jump-to-future-date`).
- Le attività aperte con data passata mostrano «dal <giorno>» in rosso tenue.
- Progetti: offset e sezioni aperte restano grazie a una `PageStorageKey` per
  progetto e per sezione (il gruppo «Senza sezione» ha un prefisso suo).
- Le viste interrogano SQLite solo per gli elementi visibili.

## Cestino definitivo

`purged_entities` (migrazioni `202609110001_safe_purge.sql` e
`202609110002_ledger_privileges.sql`) registra utente, tipo, UUID e istante,
senza contenuti. Trigger server registrano le eliminazioni definitive e
rifiutano la ricreazione dello stesso UUID, anche da client vecchi; RLS
consente solo la lettura del proprio registro; un lock per utente serializza
eliminazioni e scritture. Il client usa `purge_trash_v2` e, se manca, lo
svuotamento fallisce chiaramente. Il pull del registro elimina solo gli UUID
dichiarati; un marker locale impedisce che una risposta ritardata li faccia
riapparire. Un UUID eliminato non si ripristina: si copia il contenuto in un
nuovo elemento. Il registro non scade e non va cancellato per un rollback.
Procedura: [SAFE_PURGE](../operations/SAFE_PURGE.md).

## Verifica

`make check` e `make check-generated`; test mirati
`todo_ux_hardening_test.dart`, `quick_add_preview_test.dart`,
`quick_add_metadata_test.dart`, `quick_add_service_test.dart`,
`shell_navigation_test.dart`, `project_navigation_test.dart`,
`link_label_test.dart`, `task_view_performance_test.dart` (fino a 10.000
attività sintetiche) e `tools/sql-tests/safe_purge.mjs` (PGlite, solo test).

Collaudo sul Galaxy solo nel package sintetico `.dev.validation`:

```sh
ORG_GRADLE_PROJECT_todoValidation=true flutter test --no-pub \
  integration_test/todo_validation_test.dart -d DEVICE --flavor dev \
  --dart-define=TODO_VALIDATION=true
```

Il confronto browser e telefono usa `python3 tools/synthetic_sync_server.py`
(solo loopback, identità sintetiche), `adb -s DEVICE reverse tcp:8877 tcp:8877`,
`test/validation_app.dart` compilata con `TODO_VALIDATION=true` e
`SYNC_FIXTURE_URL=http://127.0.0.1:8877`, poi
`integration_test/cross_device_test.dart`; se Flutter toglie il reverse
all'avvio, ripeterlo quando il test annuncia **browser to Android**. Non prova
RLS, Realtime o autenticazione di produzione.
