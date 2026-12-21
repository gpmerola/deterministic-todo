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

## Riorganizzazione suggerita (build 398)

In Oggi su Android, «Seleziona il trimestre» include le attività aperte
datate da oggi fino a tre mesi civili dopo (estremo finale escluso, giorno
limitato a fine mese), anche con progetto. Inbox senza data e arretrati
si aggiungono singolarmente. Escluse le attività in attesa, completate
e nel cestino. Contano solo le righe già presenti in SQLite, senza generare
occorrenze future. La selezione parte vuota. Verificare l'anteprima ed
escludere dati personali o clinici anche nei titoli e nei nomi dei progetti.

«Invia a DeepSeek» avvia una chiamata a pagamento con istruzioni fisse,
intervallo, indici temporanei, titoli, priorità, giorni, indicatori data
fissa e progetto assegnato, nomi e associazioni dei soli progetti scelti.
Limite di 400000 byte UTF-8 per i dati JSON. Se superato, ridurre la
selezione. Nessun invio di note, UUID, eventi, Semble, Gmail o Drive.
Richiede chiave DeepSeek, senza ripiego su altri fornitori.

Il modello esamina l'insieme e propone cambiamenti per al massimo 35 attività.
Ogni titolo, priorità, giorno e assegnazione a progetto richiede una spunta.
Le date restano nel periodo, protette per serie e attività con orario.
Nessuna riassegnazione di progetti esistenti. Tornare indietro scarta le
proposte. «Applica modifiche» scrive solo i campi approvati, con la normale
outbox in una transazione locale. Se i dati coinvolti sono cambiati, chiudere
e ricominciare. Risposte malformate o troncate vengono scartate.

### Stime dei costi

Prima dell'invio si stimano i token in ingresso dai byte UTF-8 divisi per
tre più 20, in uscita 20 più 65 per attività fino a 35. Nessuno sconto cache
in anteprima. Dopo la risposta si usano i contatori di input, cache e output
[di DeepSeek](https://api-docs.deepseek.com/api/create-chat-completion/),
anche se i suggerimenti sono scartati. Senza contatori resta una previsione
che può includere tentativi falliti. Il totale locale copre gli ultimi 100
invii, con orario, quantità e importi in USD, senza testi o identificatori
delle attività. Chiave locale `local_reorganization_cost_v1`.
Le [tariffe Flash](https://api-docs.deepseek.com/quick_start/pricing/) del
21 dicembre 2026 sono in `reorganization_cost.dart`. Fascia calcolata
all'invio in UTC, senza calendario delle festività cinesi. Non è una fattura.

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
