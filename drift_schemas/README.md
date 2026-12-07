# Schemi storici del database locale

Una fotografia per ogni `schemaVersion` di `lib/data/local/database.dart`,
usata da `test/migrations/schema_history_test.dart` per provare la migrazione
da ogni versione alla corrente. I file delle versioni passate sono immutabili.

- `drift_schema_vN.json`: dump di `drift_dev schema dump`. Da questi nasce
  `test/generated_migrations/` (`drift_dev schema generate`), che non va
  modificato a mano.
- `sqlite/sqlite_schema_vN.json`: lo schema SQLite completo creato da una
  nuova installazione di quella versione, compresi indici e trigger che l'app
  crea con SQL diretto (storico delle modifiche, intenti dei progetti, cache
  delle impronte) e le righe iniziali di `app_settings`. Il dump Drift non li
  conosce.

## Provenienza

| Versione | Commit di `database.dart` | Nota |
|---|---|---|
| 1 | ricostruita | senza indici di prestazione |
| 2 | ricostruita | come la 1 più `tasks_status_order_idx` e `tasks_dates_idx` |
| 3 | `3af7048` | prima versione pubblica: progetti, sezioni, import |
| 4 | `86feac2` | schema di import reso idempotente, client Web |
| 5 | `b9fa219` | colonna `item_kind` |
| 6 | `12a7dc2` | rimozione di `tasks_kind_order_idx` |
| 7 | `ed3f80a` | `activity_revisions` e trigger di storico |
| 8 | `7ffea31` | trigger di intento per progetti e sezioni |
| 9 | `dde9636` | indice dell'outbox, trigger di intento ricreati |
| 10 | `b4fb63c` | cache delle impronte |
| 11 | corrente | rimozione di `due_date` |

Le versioni 3–10 sono state ottenute eseguendo, in un worktree del commit
indicato, sia `drift_dev schema dump` sia l'apertura di un database nuovo con
il codice di allora. Le versioni 1 e 2 sono precedenti alla cronologia
pubblica: sono ricostruite togliendo dalla versione 3 ciò che il suo
`onUpgrade` aggiungeva (`from < 2`, `from < 3`); il sorgente usato è in
`reconstructed/`. Sono quindi un'inferenza coerente con il codice, non una
copia di un database d'epoca.

## Quando cambia lo schema

1. Aumentare `schemaVersion` e scrivere il passo in `onUpgrade`.
2. Eseguire `make schema-dump` (aggiunge i file della nuova versione e
   rigenera le classi di test).
3. Aggiornare `_current` in `test/migrations/schema_history_test.dart` e la
   tabella qui sopra; i test provano da soli la nuova migrazione da tutte le
   versioni precedenti.
4. `make check-generated` fallisce se dump o classi non sono aggiornati;
   `make check` fallisce se lo schema cambia senza una nuova versione.
