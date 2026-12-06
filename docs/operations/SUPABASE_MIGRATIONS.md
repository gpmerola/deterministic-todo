# Migrazioni Supabase: applicazione manuale

Le migrazioni in `supabase/migrations/` si applicano a mano, una alla volta,
solo dopo il consenso esplicito dell'utente. Nessun agente le applica in
produzione. Ogni file è immutabile dopo l'applicazione: una correzione è una
nuova migrazione.

## Procedura generale

1. Sul Mac, nella copia aggiornata del repository, eseguire `make check-sql`:
   deve terminare senza errori.
2. Calcolare l'impronta del file e confrontarla con quella riportata in
   [STATUS](../../STATUS.md) o nella pull request:

   ```sh
   shasum -a 256 supabase/migrations/<file>.sql
   ```

3. Esportare un backup JSON dall'app (Impostazioni → Dati e manutenzione).
4. Aprire il progetto Supabase di produzione → SQL Editor → New query,
   incollare l'intero contenuto del file e premere Run. L'esito atteso è
   «Success. No rows returned».
5. Se compare un errore, non riprovare modificando il testo: copiare il
   messaggio e fermarsi. Le migrazioni di questa pagina creano soltanto
   oggetti nuovi, quindi un errore non lascia modifiche parziali (lo script è
   eseguito in un'unica transazione dal SQL Editor).
6. Annotare in STATUS data, ora UTC ed esito.

## 202612060001_todo_cloud_backup_tiers.sql

Aggiunge la sola funzione `save_todo_cloud_backup_v2` (conservazione 7
giornaliere, 4 settimanali, 6 mensili). Non tocca tabella, policy o la v1.
Contratto: [backup nel cloud](../architecture/TODO_BACKUP_AND_LIFECYCLE.md#backup-nel-cloud-android-con-account-build-330).

- Prima dell'applicazione il client (build 357 o successiva) usa la v1 e
  conserva le ultime 14 copie, come oggi.
- Dopo l'applicazione, alla prima copia giornaliera successiva il client usa
  la v2. Le copie esistenti non vengono toccate finché non arriva una copia
  nuova; a quel punto restano quelle previste dagli scaglioni.
- Verifica: Impostazioni → Dati e manutenzione → Backup nel cloud → «Crea
  ora» dopo una modifica qualsiasi; la copia nuova compare in cima.
- Ritorno indietro: eseguire
  `drop function public.save_todo_cloud_backup_v2(text, text, text, integer, text);`
  Il client torna da solo alla v1. Nessun dato viene perso.
