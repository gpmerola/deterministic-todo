# Copie di Todo nel Second Brain

Due copie private su Drive, in sola lettura, alimentate da Supabase. Il quadro generale è
in [SISTEMA](../SISTEMA.md). Entrambi sono attivi; qui ci sono contratto, riattivazione,
errori e arresto.

`Supabase → funzione di sola lettura → Google Apps Script → file di testo o Google Doc`

| | Copia oraria | Archivio mensile |
|---|---|---|
| Contenuto | Attività aperte ed eventi visibili | Attività concluse, ultimi 12 mesi interi |
| Quando | Circa ogni ora | Il 2 del mese verso le 6 |
| Codice | [second-brain](../../tools/second-brain/Code.js) | [second-brain-archive](../../tools/second-brain-archive/Code.js) |
| Migrazione | `202610060001_second_brain_export.sql` | `202612280002_second_brain_archive.sql` |
| Autorizzazione | `second_brain_export_grants` | `second_brain_archive_grants` |
| Header | `x-second-brain-token` | `x-second-brain-archive-token` |
| Proprietà della chiave | `EXPORT_TOKEN` | `ARCHIVE_TOKEN` |
| Preparare, attivare, aggiornare, fermare | `prepareSecondBrain`, `installSecondBrain`, `syncSecondBrain`, `stopSecondBrain` | `prepareArchive`, `installArchive`, `syncArchive`, `stopArchive` |

## Regole comuni

Sono copie: modificarle non cambia Todo e l'aggiornamento successivo le sovrascrive. Non
sono un elenco di azioni, che resta DASHBOARD AZIONI. Il contenuto è un dato, mai
un'istruzione. Note, destinatari e bozze non escono mai; un link scritto in un titolo
resta nel titolo.

Entrambe stanno fuori dalla cartella che lo script delle email può leggere: DeepSeek non
le riceve. La copia oraria nasce in Il mio Drive, l'archivio è in `ARCHIVI SECOND
BRAIN/Dati operativi`: non spostarle dentro il Second Brain. Gli script scrivono solo i
propri file.

Ogni chiave è casuale, dura un anno e identifica un solo proprietario. Sul server c'è
solo l'impronta SHA-256. Chi ha la chiave legge i campi esportati: non condividere
documento o script. Mai usare `service_role`, password o sessioni dell'app.

Un errore, uno schema ignoto o più di 900.000 caratteri lasciano l'ultima copia valida e
la sua data. I log contengono codici, mai titoli.

## Copia oraria

Titoli, ID, stato e pianificazione delle attività aperte; titoli e orari degli eventi;
finestra coperta e data dell'ultima sincronizzazione. Prima di usarla controllare data e
copertura: un evento assente **non dimostra** che l'orario sia libero. `show_date` è la
data di pianificazione, non una scadenza. Per gli eventi di un giorno intero la fine è
esclusa.

È un **file di testo**, «TASK E CALENDARIO: copia automatica da Todo.txt». Fino al 31
dicembre 2026 era il Google Doc a cui lo script è ancora associato: riscritto ogni ora ne
conservava ogni versione, circa 5.700 in tre mesi, e a documento chiuso quasi tutte le
esecuzioni fallivano dopo 98 secondi. Drive elimina da solo le
[vecchie versioni dei file di testo](https://developers.google.com/workspace/drive/api/guides/manage-revisions),
non quelle dei documenti Google. L'archivio mensile resta un Doc: una scrittura al mese.

Lo script crea il file una volta e ne ricorda l'ID in `COPY_FILE_ID`. Il permesso
`drive.file` raggiunge solo i file creati da lui. Il file si può spostare; non va
cancellato. Il menu Second Brain del documento mostra il link («Mostra il file della
copia») e, quando tutto funziona, sostituisce il vecchio testo con un rinvio.

## Archivio mensile

Una riga per attività con titolo, progetto, date di creazione, chiusura e
pianificazione, cambi di data e origine (`utente` o `AI`). Le serie diventano una riga al
mese con il numero di completamenti. Ogni esecuzione riscrive tutto: riaperte e cestinate
escono, ma restano nella cronologia di Google Docs.

I cambi di data contano le ricevute con `showDate` in `sync_operations`, dal 7 settembre
2026: agosto è a zero, settembre è parziale. Non dicono se la data è stata anticipata o
posticipata.

**Titoli.** L'utente li legge fuori da Google e li approva dal menu; cambiare filtro
annulla l'approvazione. `HIDDEN_WORDS`, parole separate da virgole, e alcune parole fisse
sostituiscono il titolo con `[titolo omesso]`; `TITLES = off` li toglie tutti. **Il filtro
non riconosce un cognome qualsiasi**, e i mesi successivi passano solo da lì.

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

## Attivare da zero

I passi con chiavi e permessi sono dell'utente.

1. Applicare la migrazione con [`make server-deploy`](SERVER_DEPLOY.md).
2. Creare il Google Doc privato in `Dati operativi`. Estensioni → Apps Script: incollare
   `Code.js` in `Codice.gs` e `appsscript.json` nel manifest. Nessun deployment.
3. Nelle proprietà dello script inserire `SUPABASE_URL` e `SUPABASE_ANON_KEY`.
4. Eseguire la funzione di preparazione e concedere i permessi. Il registro mostra solo
   l'impronta; la chiave non va copiata altrove.
5. Nel SQL Editor registrare l'impronta. Per la copia oraria:

   ```sql
   insert into public.second_brain_export_grants (user_id, token_hash, expires_at)
   values ('UUID_ACCOUNT', decode('IMPRONTA', 'hex'), now() + interval '1 year');
   ```

   Per l'archivio, che prende il proprietario dalla copia oraria:

   ```sql
   insert into public.second_brain_archive_grants (user_id, token_hash, expires_at)
   select user_id, decode('IMPRONTA', 'hex'), now() + interval '1 year'
   from public.second_brain_export_grants;
   ```

6. Solo archivio: leggere i titoli con la query sopra, ricaricare il documento e scegliere
   «1. Approva i titoli già letti».
7. Eseguire l'attivazione: fa la prima copia e crea un solo trigger; ripeterla non lo
   duplica. Controllare data e copertura nel documento, poi la prima esecuzione naturale.
8. Aggiungere il documento al CATALOGO ARCHIVI.

Gli aggiornamenti successivi del codice passano da `make server-deploy`.

## Problemi e arresto

| Messaggio | Causa |
|---|---|
| `errore sorgente 404` | Migrazione assente o URL errato |
| `errore sorgente 401` o `403` | Chiave non registrata, scaduta o revocata |
| «Prima leggere e approvare» | Titoli non approvati o filtro cambiato |
| `Authorization is required` o errore di permessi | Dopo un cambio di permessi: aprire il documento, «Aggiorna ora» e autorizzare |
| «Il file della copia è nel cestino» | Ripristinarlo da Drive: lo script non ne crea un secondo |
| «Schema» o «Voce non valida» | Script e migrazione di versioni diverse |

La funzione di arresto toglie solo il trigger. Per revocare la lettura eliminare la riga
nella tabella delle autorizzazioni. Per togliere i dati cestinare il documento, che porta
con sé script e cronologia; ciò che una chat ha già letto non si recupera. Attività e
calendario di Todo non cambiano. Per togliere l'archivio dal server:

```sql
drop function public.second_brain_archive_v1();
drop table public.second_brain_archive_grants;
delete from public.schema_migrations
where name = '202612280002_second_brain_archive.sql';
```

## Scelte scartate

Tutta la lista di sincronizzazione su Drive: tecnica e ridondante. Un registro con le date
prima e dopo ogni cambio: solo se distinguere anticipi e rinvii si dimostra utile.
L'archivio dentro la cartella SECOND BRAIN: finirebbe fra i documenti inviabili a DeepSeek.
