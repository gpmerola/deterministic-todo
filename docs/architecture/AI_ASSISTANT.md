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

Dalla build 405 una sola funzione dell'app chiama il fornitore: la riscrittura
della bozza in [Email e attività](EMAIL_TASKS.md), a ogni tocco e con la sola
bozza e l'indicazione dell'utente. Regola per qualunque uso futuro:
l'assistente propone, l'utente conferma ogni elemento; nessuna modifica
automatica.

## Riorganizzazione rimossa nella build 399

La prova delle build 397 e 398 è conclusa. Rimossi pulsante, letture
trimestrali, invio a DeepSeek, approvazioni e contatore. Le modifiche già
approvate restano normali attività. Il vecchio storico locale dei costi
resta inattivo, senza letture, nuove scritture o cancellazioni automatiche.
La configurazione delle chiavi rimane disponibile.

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

- Eccezione scelta dall'utente, fuori dall'app: lo script di
  [Email e attività](EMAIL_TASKS.md) legge le email da solo e crea attività
  contrassegnate. Non può inviare; l'invio resta un tocco confermato.
- Nessuna richiesta automatica o in background: ogni invio parte da
  un'azione esplicita, e la pagina dice cosa verrà inviato.
- Nulla si crea senza la conferma della revisione.
- Prompt e risposte non si registrano nei log e non si sincronizzano.
- La scelta del fornitore conta per la privacy. DeepSeek elabora i dati in
  Cina secondo la propria informativa; Anthropic non usa per
  l'addestramento i dati inviati via API (impostazione predefinita). Da
  verificare sulle condizioni correnti prima di usare dati sensibili.
