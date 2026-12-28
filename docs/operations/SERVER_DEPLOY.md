# Pubblicare la parte server con un comando

`make server-plan` confronta il repository con Supabase e Google senza scrivere
nulla. `make server-deploy CODE=...` pubblica esattamente quel piano. Sostituisce
l'incolla manuale nel SQL Editor e in Apps Script. Codice:
[server_deploy.py](../../tools/server_deploy.py).

## Uso

```sh
make server-plan                    # sola lettura, mostra il codice
make server-deploy CODE=<codice>    # solo dopo il consenso dell'utente
```

Un agente può eseguire il piano. Per la pubblicazione serve il consenso esplicito
dell'utente su quel piano, ogni volta.

1. Si pubblica soltanto ciò che è unito in `origin/main` e quindi verificato dalla CI.
2. Migrazioni: il [registro](SUPABASE_MIGRATIONS.md) dice quali mancano. Il comando
   si ferma se una è diversa, sconosciuta o fuori ordine, o se manca un backup nel
   cloud delle ultime 48 ore. Ognuna è inviata intera, in una sola richiesta, e
   deve risultare registrata prima di passare alla successiva.
3. Script: codice e manifest di `second-brain`, `second-brain-archive` ed
   `email-tasks`. Dopo il caricamento sono riletti e confrontati. Proprietà, chiavi,
   trigger e documenti non sono toccati.
4. Il codice del piano cambia se cambiano server, script o repository: un codice
   vecchio non scrive nulla.

Restano manuali: prima creazione di uno script, chiavi e proprietà, autorizzazioni
Google, trigger e query di attivazione. L'[API agenti](../architecture/AGENT_API.md)
è esclusa apposta: non va ripubblicata.

## Preparazione, una volta per Mac

Requisito: Node. Gli accessi sono dell'utente, nel Terminale:

1. `make server-setup` installa le versioni bloccate di `supabase` e `clasp`.
2. Attivare «API Google Apps Script» in
   [Impostazioni](https://script.google.com/home/usersettings).
3. `make server-login-google` e `make server-login-supabase`.
4. Creare `~/.config/todo-server/config.json`, permessi 600, fuori dal repository
   perché è pubblico:

   ```json
   {
     "supabase_project_ref": "<ref del progetto>",
     "scripts": {
       "second-brain": "<ID>",
       "second-brain-archive": "<ID>",
       "email-tasks": "<ID>"
     }
   }
   ```

   Gli ID sono negli indirizzi dei progetti Supabase e Apps Script.

Le credenziali le conservano gli strumenti ufficiali sul Mac e permettono di
modificare tutti i progetti dell'account, non solo Todo. Non copiarle nel
repository, nella CI o in chat. Per revocarle: Supabase → Account → Access Tokens;
[Account Google](https://myaccount.google.com/connections) → clasp.

## Problemi

| Messaggio | Che cosa fare |
|---|---|
| `non installato` | `make server-setup` |
| `Access token not provided`, `No credentials found` | ripetere l'accesso |
| `diversi da origin/main` | unire la PR, poi `git switch main` e `git pull` |
| `nessun backup nel cloud` | nell'app, Impostazioni → Backup → Crea ora |
| `non corrisponde a nessuna versione` | lo script è stato modificato su Google: confrontarlo; per sostituirlo aggiungere `OVERWRITE=<nome>` |
| `esito sconosciuto`, `non risulta registrata` | non riprovare: rieseguire `make server-plan` e leggere lo stato reale |

Tornare indietro: per uno script, ripristinare la versione precedente con una PR e
ripubblicare; per una migrazione, la sezione dedicata in
[SUPABASE_MIGRATIONS](SUPABASE_MIGRATIONS.md) o una nuova migrazione.
