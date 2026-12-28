# Migrazioni Supabase

Le migrazioni in `supabase/migrations/` si applicano con
[`make server-deploy`](SERVER_DEPLOY.md), solo dopo il consenso esplicito
dell'utente sul piano mostrato. La procedura manuale qui sotto resta di riserva. Ogni file è immutabile dopo l'applicazione: una correzione è una
nuova migrazione.

## Procedura manuale di riserva

1. Sul Mac, nella copia aggiornata del repository, eseguire `make check-sql`:
   deve terminare senza errori. Include `migration_rehearsal.mjs`: due account
   sintetici con dati, poi la migrazione più recente, poi ciò che l'app chiede
   al server (righe conservate, RLS, versione, ricevute, preferenze). Per
   provarne più d'una, dopo `make check-sql`:
   `node tools/sql-tests/migration_rehearsal.mjs <primo-file>.sql`.
2. Calcolare l'impronta del file e confrontarla con quella riportata in
   [STATUS](../../STATUS.md) o nella pull request:

   ```sh
   shasum -a 256 supabase/migrations/<file>.sql
   ```

3. Esportare un backup JSON dall'app (Impostazioni → Backup).
4. Aprire il progetto Supabase di produzione → SQL Editor → New query,
   incollare l'intero contenuto del file e premere Run. L'esito atteso è
   «Success. No rows returned».
5. Se compare un errore, non riprovare modificando il testo: copiare il
   messaggio e fermarsi. Le migrazioni di questa pagina creano soltanto
   oggetti nuovi, quindi un errore non lascia modifiche parziali (lo script è
   eseguito in un'unica transazione dal SQL Editor).
6. Annotare in STATUS data, ora UTC ed esito.

## Registro delle migrazioni (build 358)

Dalla migrazione `202612060002_schema_migrations.sql` il server tiene la
tabella `public.schema_migrations` (nome del file, SHA-256 del corpo, data di
registrazione, indicatore `retroactive`). Nessun client la legge o la scrive
direttamente: gli utenti autenticati ottengono l'elenco con la funzione di
sola lettura `list_schema_migrations_v1()`.

- **Corpo e impronta.** Il «corpo» è il file fino alla riga
  `-- registry: everything above this line is the hashed body.`; per le
  migrazioni precedenti al registro, che non hanno quella riga, è l'intero
  file e l'impronta coincide con `shasum -a 256 <file>`.
- **Ogni migrazione nuova si registra da sola.** Dopo aver scritto il file:

  ```sh
  python3 tools/supabase_migrations.py stamp supabase/migrations/<file>.sql
  python3 tools/supabase_migrations.py write
  ```

  `stamp` aggiunge o aggiorna in fondo la chiamata a
  `register_schema_migration`; `write` rigenera
  `lib/data/sync/expected_server_migrations.g.dart`. `make check` fallisce se
  manca il piede, se l'impronta è vecchia o se l'elenco generato non è
  aggiornato.
- **Nell'app.** Salute dati, con un account collegato, fa una sola lettura
  all'apertura e mostra «Funzioni del server»: «Aggiornate (N migrazioni)»,
  oppure quali mancano o hanno contenuto diverso, oppure «Registro non
  installato» finché questa migrazione non è applicata. Senza rete la riga
  non compare. Nessuna lettura periodica.
- **Dal Mac.** Nel SQL Editor eseguire
  `select * from public.list_schema_migrations_v1();` non restituisce righe
  (non c'è un utente autenticato): usare
  `select name, sha256 from public.schema_migrations order by name;`,
  esportare il risultato come JSON e confrontarlo:

  ```sh
  python3 tools/supabase_migrations.py compare <righe>.json
  ```

  Esito atteso: «server and repository agree on N migrations»; altrimenti
  una riga per ogni file `missing`, `different` o `unknown`.

## 202612090001_agenda_realtime.sql

Aggiunge `agenda_snapshots` e `agenda_requests` alla pubblicazione
`supabase_realtime`, così il Calendario Web (build 363 o successiva) si
aggiorna da solo mentre è aperto. Non tocca dati, policy o funzioni; si
registra da sola. Ripeterla è innocuo. Applicata il 9 dicembre 2026 (vedi
[STATUS](../../STATUS.md)). Verifica:

```sql
select tablename from pg_publication_tables
where pubname = 'supabase_realtime' order by 1;
```

Ritorno indietro, se servisse (il Web torna ad aggiornarsi solo al
caricamento):

```sql
alter publication supabase_realtime drop table public.agenda_snapshots;
alter publication supabase_realtime drop table public.agenda_requests;
delete from public.schema_migrations
where name = '202612090001_agenda_realtime.sql';
```

## 202612060002_schema_migrations.sql

Crea la tabella, le tre funzioni e le righe retroattive. Non modifica e non
elimina nulla di esistente. Le righe retroattive non sono scritte sulla
fiducia: ogni migrazione precedente è registrata solo se un oggetto che ha
creato esiste davvero; quelle non trovate restano fuori e compaiono come
mancanti in Salute dati.

Le due migrazioni del 6 dicembre sono indipendenti e si possono applicare in
qualunque ordine:

- **Prima gli scaglioni (`…0001`), poi il registro (`…0002`).** Nessun passo
  in più: il registro trova la funzione v2 e registra la riga da solo.
- **Prima il registro, poi gli scaglioni.** Il file degli scaglioni è
  precedente al registro e non ha il piede (la sua impronta era già stata
  comunicata e non va cambiata). Dopo averlo applicato, eseguire una volta
  nel SQL Editor:

  ```sql
  select public.register_schema_migration(
    '202612060001_todo_cloud_backup_tiers.sql',
    '98e873cc188c4a484702eee0881667d220684310022d516b85995480470699fd'
  );
  ```

  Ripeterla è innocuo; con un'impronta diversa viene rifiutata.

Verifica dopo l'applicazione: aprire Impostazioni → Avanzate →
Salute dati con la build 371 o successiva. Se è applicato solo il registro la
riga dice «Manca 1 aggiornamento: 202612060001»; con entrambe dice
«Aggiornate (19 migrazioni)». Un secondo Run dello stesso file fallisce con
«already exists» senza cambiare nulla.

Ritorno indietro (nessun dato dell'utente coinvolto; il client torna a
mostrare «Registro non installato»):

```sql
drop function public.list_schema_migrations_v1();
drop function public.register_schema_migration(text, text);
drop function public.schema_migrations_has_function(text);
drop table public.schema_migrations;
```

## 202612060001_todo_cloud_backup_tiers.sql

Aggiunge la sola funzione `save_todo_cloud_backup_v2` (conservazione 7
giornaliere, 4 settimanali, 6 mensili). Non tocca tabella, policy o la v1.
Contratto: [backup nel cloud](../architecture/TODO_BACKUP_AND_LIFECYCLE.md#copia-nel-cloud-android-con-account).

- Prima dell'applicazione il client (build 357 o successiva) usa la v1 e
  conserva le ultime 14 copie, come oggi.
- Dopo l'applicazione, alla prima copia giornaliera successiva il client usa
  la v2. Le copie esistenti non vengono toccate finché non arriva una copia
  nuova; a quel punto restano quelle previste dagli scaglioni.
- Verifica: Impostazioni → Backup → Backup automatici → Cloud → «Crea
  ora» dopo una modifica qualsiasi; la copia nuova compare in cima.
- Ritorno indietro: eseguire
  `drop function public.save_todo_cloud_backup_v2(text, text, text, integer, text);`
  Il client torna da solo alla v1. Nessun dato viene perso.
