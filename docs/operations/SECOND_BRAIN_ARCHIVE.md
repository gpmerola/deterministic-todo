# Attivare l'archivio mensile del Second Brain

Contratto: [SECOND_BRAIN_LINK](../architecture/SECOND_BRAIN_LINK.md). Tutti i passi
sono dell'utente; nessuna versione dell'app da installare. Se un passo dà un
errore, fermarsi e conservare il messaggio.

1. **Migrazione.** Seguire la [procedura generale](SUPABASE_MIGRATIONS.md) con
   `202612280002_second_brain_archive.sql`. Impronta del file intero:
   `7fe2996eb72e9135d7c084cc562250f0722f061df46ce5118c27d20f935e662f`.
2. **Documento.** In `ARCHIVI SECOND BRAIN/Dati operativi` creare il Google Doc
   «ARCHIVIO TODO: attività concluse», privato.
3. **Script.** Nel documento, Estensioni → Apps Script. Incollare
   [Code.js](../../tools/second-brain-archive/Code.js) in `Codice.gs` e
   [appsscript.json](../../tools/second-brain-archive/appsscript.json) nel manifest
   (Impostazioni progetto → mostra il manifest). Nessun deployment.
4. **Proprietà dello script.** `SUPABASE_URL` e `SUPABASE_ANON_KEY`, gli stessi valori
   della copia oraria. Facoltativo: `HIDDEN_WORDS`, parole separate da virgole.
5. **Chiave.** Eseguire `prepareArchive` e concedere i permessi. Il registro mostra
   `ARCHIVE_TOKEN_SHA256=...`: è solo l'impronta. La chiave resta nelle proprietà e
   non va mai copiata altrove.
6. **Autorizzazione.** Nel SQL Editor, con quell'impronta. Copia il proprietario
   dalla copia oraria, quindi non serve cercare l'ID dell'account:

   ```sql
   insert into public.second_brain_archive_grants (user_id, token_hash, expires_at)
   select user_id, decode('IMPRONTA', 'hex'), now() + interval '1 year'
   from public.second_brain_export_grants;
   ```

   Esito atteso: una riga inserita.
7. **Titoli.** Leggere l'elenco nel SQL Editor (sola lettura):

   ```sql
   select distinct t.title as titolo, p.name as progetto
   from public.tasks t
   left join public.projects p on p.id = t.project_id and p.user_id = t.user_id
   where t.user_id in (select user_id from public.second_brain_archive_grants)
     and t.item_kind = 'task' and t.deleted_at is null and t.completed_at is not null
     and to_timestamp(t.completed_at / 1000000.0) at time zone 'Europe/London'
       >= date_trunc('month', now() at time zone 'Europe/London') - interval '12 months'
     and to_timestamp(t.completed_at / 1000000.0) at time zone 'Europe/London'
       < date_trunc('month', now() at time zone 'Europe/London')
   order by 1, 2 limit 5000;
   ```

   L'elenco è prima del filtro. Se compare un paziente, aggiungere la parola a
   `HIDDEN_WORDS` o impostare `TITLES = off`. Poi ricaricare il documento e scegliere
   Archivio Todo → «1. Approva i titoli già letti».
8. **Attivazione.** «2. Attiva copia mensile»: scrive la prima copia e crea un solo
   trigger, il 2 del mese. Controllare totali e copertura in testa al documento.
9. **Catalogo.** Aggiungere il documento al CATALOGO ARCHIVI, sotto Copia Todo, e
   annotare l'esito in [STATUS](../../STATUS.md).

## Problemi

| Messaggio | Causa |
|---|---|
| `errore sorgente 404` | Migrazione non applicata o URL errato |
| `errore sorgente 401` o `403` | Chiave non registrata, scaduta o revocata |
| «Prima leggere e approvare» | Titoli non approvati o filtro cambiato |
| «Schema» o «Voce non valida» | Script e migrazione di versioni diverse |

In ogni caso resta l'ultima copia valida.

## Fermare e togliere

«Ferma copia mensile» toglie il trigger. Per revocare la lettura:
`delete from public.second_brain_archive_grants;`. Per togliere anche i dati
cestinare il documento, che porta con sé la cronologia e lo script. Per togliere
gli oggetti sul server:

```sql
drop function public.second_brain_archive_v1();
drop table public.second_brain_archive_grants;
delete from public.schema_migrations
where name = '202612280002_second_brain_archive.sql';
```
