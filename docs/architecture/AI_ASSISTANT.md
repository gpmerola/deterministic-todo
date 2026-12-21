# Assistente AI: chiave API e regole sui dati

Dalla build 205 le Impostazioni Android hanno **Chiavi API AI**, dove salvare
la chiave API di un fornitore LLM: DeepSeek, scelto dall'utente, oppure
Anthropic (Claude).

## Stato dalla build 361

La funzione **✨ Scrivi o detta** (build 206–360) è stata rimossa su richiesta
dell'utente: non era mai stata usata. Pagina, voce nel menu «Altro» del
Calendario, azioni di creazione e annullamento e il menu «Eventi creati da ✨
in» non esistono più. Codice, test e descrizione completa (contenuto inviato,
validazione, marcatore «✨ », prova reale con DeepSeek) sono nel tag
`archive/ai-capture-b360`, file `docs/architecture/AI_ASSISTANT.md` di quel
tag.

Resta, per un uso futuro, l'infrastruttura:

- la pagina **Impostazioni → Avanzate → Chiavi API AI** con fornitore, chiave, verifica
  ed eliminazione (`lib/ui/ai_settings_view.dart`);
- `AiSettings` e `AiClient` in `lib/services/ai_settings.dart`: una sola
  chiamata `completeJson(system, user)` verso DeepSeek
  (`POST https://api.deepseek.com/chat/completions`, `deepseek-flash`,
  `response_format: json_object`, `thinking: disabled`, `max_tokens: 4096`)
  oppure Claude (`POST https://api.anthropic.com/v1/messages`,
  `claude-haiku-4-5`), timeout 45 secondi, nessun registro di prompt e
  risposte, errore dedicato per le risposte troncate
  (`test/ai_client_test.dart`);
- l'[API per agenti esterni](AGENT_API.md) sul server, non toccata.

Dalla 372 l’apertura del database elimina solo la preferenza obsoleta
`agenda_ai_event_calendar`. Backup e copia Web ignorano la vecchia scelta.

## Riorganizzazione suggerita (build 397)

Su Android, in Oggi, il pulsante appare per attività aperte senza progetto o
sezione, escluse quelle in attesa. Selezionare al massimo 20 attività e,
facoltativamente, 20 progetti attivi. La selezione è vuota all'apertura.
Verificare l'anteprima ed escludere dati personali o clinici anche nei titoli.
Solo «Invia a DeepSeek» avvia una chiamata a pagamento con istruzioni fisse,
indici temporanei, titoli, priorità e nomi dei progetti selezionati (JSON fino
a 8000 unità UTF-16). Nessun invio di note, UUID, date, calendario, Semble,
Gmail o Drive. Richiede chiave DeepSeek, senza ripiego su altri fornitori.

Le proposte sono in memoria. Ogni titolo, priorità e assegnazione a progetto
è confrontabile e inizialmente deselezionata. Tornare indietro scarta la
revisione. «Applica modifiche» scrive soltanto i campi spuntati, con la
normale outbox, in una transazione locale. Un'attività senza data assegnata
a progetto esce da Oggi. Se i dati selezionati sono cambiati localmente
nel frattempo, chiudere e ricominciare. Le risposte malformate sono scartate.
Nessuna dipendenza dall'API agenti o da migrazioni server.

## Conservazione della chiave

- La chiave e il fornitore scelto stanno in `flutter_secure_storage`, cioè
  nell'Android Keystore (`ai_api_key`, `ai_provider`).
- Non vanno mai in SQLite, nei backup JSON/CSV, nei log diagnostici, in
  Supabase o nel repository.
- Dopo il salvataggio l'interfaccia mostra solo le ultime quattro cifre
  (`AiSettings.mask`).
- **Elimina chiave** chiede conferma e la cancella dal telefono. Per revocarla
  del tutto va eliminata anche dalla console del fornitore.
- Non è disponibile sul Web: nel browser non esiste un archivio
  equivalente al Keystore.

## Verifica

**Verifica e salva** fa una sola `GET` dell'elenco modelli del fornitore:
`https://api.deepseek.com/models` con `Authorization: Bearer`, oppure
`https://api.anthropic.com/v1/models` con `x-api-key` e
`anthropic-version: 2023-06-01`. Timeout di 10 secondi. Non viene inviato
nessun contenuto (attività, eventi, testo). Esiti:

- 200: valida e salvata;
- 401/403: rifiutata e **non** salvata;
- altro o errore di rete: salvata con l'avviso che la verifica non è riuscita.

Gli errori non vengono registrati, perché la chiave è negli header.

## Regole per le funzioni

- Nessuna richiesta automatica o in background: ogni invio parte da
  un'azione esplicita, e la pagina dice cosa verrà inviato.
- Nulla si crea senza la conferma della revisione.
- Prompt e risposte non si registrano nei log e non si sincronizzano.
- La scelta del fornitore conta per la privacy. DeepSeek elabora i dati in
  Cina secondo la propria informativa; Anthropic non usa per
  l'addestramento i dati inviati via API (impostazione predefinita). Da
  verificare sulle condizioni correnti prima di usare dati sensibili.
