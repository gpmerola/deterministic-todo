# API per agenti esterni

> La versione 2.0 è archiviata con lo [sportello](AGENT_PROPOSALS.md) dal 22
> dicembre 2026 e non è mai stata pubblicata: non ripubblicare la funzione da
> questo codice, sul server resta la 1.0.

> Dalla versione 2.0 (build 385) gli agenti non scrivono più: ogni scrittura
> sulle attività è una proposta che l'utente approva nell'app, Calendario e
> Semble sono in sola lettura. Vedi [AGENT_PROPOSALS](AGENT_PROPOSALS.md); le
> parti sotto su scritture dirette descrivono la versione 1.0.

Richiesta dell'utente del 4 dicembre 2026: un assistente esterno (Dot di
ChatGPT, Claude, uno script) deve poter leggere e scrivere attività,
calendario e fasce Semble di Todo senza dipendere dal telefono e senza vedere
dati clinici. Nessuna modifica all'app Android o Web: versione applicativa
invariata, come per la [copia del Second Brain](../operations/SECOND_BRAIN.md).

## Contratto

`Agente → Edge Function todo-agent-api → (Supabase SQL | Google Calendar | Semble)`.

- **Token.** Ogni agente riceve un token `tda_` + 64 esadecimali, revocabile,
  con scadenza (1–366 giorni) e permessi: `tasks:read`, `tasks:write`,
  `calendar:read`, `calendar:write`, `semble:read`, `semble:write`. Il
  database conserva solo SHA-256 (`agent_api_tokens`). Emissione e revoca
  solo dal SQL Editor (ruolo `postgres`); né l'app né la service role possono
  emetterne.
- **Registro.** Ogni lettura e scrittura finisce in `agent_api_audit`
  (azione, id, campi toccati, date e orari, esito; mai titoli o note). Le
  scritture verso Google e Semble sono registrate prima dell'invio
  (`….request`) e dopo. Limite: 300 azioni registrate per token all'ora.
- **Attività.** `agent_api_task_write_v1` scrive direttamente `tasks` con una
  versione Lamport sopra ogni versione del proprietario e `device_id` pari
  all'id del token: telefono e Web la ricevono come la modifica di un altro
  dispositivo (Realtime, poi impronte). Campi ammessi: titolo, note (solo
  scrittura), `show_date`, priorità (4 = P1), progetto, sezione. Operazioni:
  crea, modifica, completa, riapri, cestino, ripristina. Le attività
  ricorrenti non si completano, riaprono o spostano di giorno dall'API: le
  regole di ricorrenza restano nell'app. Le letture non restituiscono note,
  storico o metadati di sync.
- **Calendario.** Google principale letto e scritto in diretta con un
  service account Google a cui l'utente condivide il calendario («Apporta
  modifiche agli eventi»), quindi senza telefono. Altri calendari Google in
  sola lettura con `GOOGLE_READ_CALENDAR_IDS`. I calendari di lavoro (Outlook,
  KCL), che Google non vede, vengono dalla copia caricata dal telefono
  (`agenda_mirror`), con `uploaded_at` per dire quanto è fresca; gli eventi
  dell'account Google principale lì sono saltati per non duplicarli. Copie e
  prenotazioni Semble diventano «Visita Semble», solo orari: nessun nome di
  paziente. Mai link alle riunioni, partecipanti o descrizioni. Modifica e
  cancellazione solo per eventi creati dall'API (proprietà privata
  `todoAgent`), salvo `AGENT_CALENDAR_EDIT_ANY=true`; mai eventi ricorrenti.
- **Semble.** Chiave nei secret della funzione, mai nel database. Le stesse
  sole operazioni dell'app (`lib/features/semble/services/semble_client.dart`): regole,
  slot liberi, `createAvailability`, `deleteAvailability`; nessuna query su
  prenotazioni, pazienti o commenti. Orari sempre di Londra. Una
  disponibilità sopra un'indisponibilità di un giorno la sostituisce con lo
  stesso piano della build 355 (`planAvailabilityOver`, ricopiato e testato);
  si tolgono solo regole di un giorno, mai ricorrenti, mai nel passato.

## Interfacce

Base: `https://<ref>.supabase.co/functions/v1/todo-agent-api`.

- **REST.** `Authorization: Bearer tda_…`. Descrizione OpenAPI 3.1 pubblica
  in `/openapi.json` (senza dati). Percorsi `/v1/me`, `/v1/tasks`,
  `/v1/tasks/{id}` (PATCH, DELETE), `/v1/tasks/{id}/complete|reopen|restore`,
  `/v1/calendar/events` (GET max 62 giorni, POST),
  `/v1/calendar/events/{id}` (PATCH, DELETE), `/v1/semble/availability`
  (GET max 28 giorni, POST), `/v1/semble/availability/{id}?date=` (DELETE).
- **MCP** (Streamable HTTP, risposte JSON) su `/mcp`. Strumenti filtrati per
  permesso; quelli di scrittura sono annotati come non di sola lettura, così
  ChatGPT e Claude chiedono conferma. Per i client che non mandano
  intestazioni c'è `/mcp/<token>`: il token compare nell'URL e può finire
  nei log di chi lo chiama, quindi usarlo solo con un token dedicato e
  revocabile. OAuth non è implementato.

Disponibilità di Dot (verificata il 4 dicembre 2026 su fonti pubbliche, non
sul piano dell'utente): i server MCP personalizzati in ChatGPT risultano su
Pro (sola lettura), Business ed Enterprise, non su Plus, e OpenAI non
documenta se Dot li usi. La via REST funziona con un GPT personalizzato
(Azioni con chiave API Bearer) e con qualunque altro client.

## Attivazione

Serve l'accesso amministrativo dell'utente: il repository non contiene
credenziali.

1. `make check`. Applicare nel SQL Editor
   `supabase/migrations/202612040001_agent_api.sql`.
2. Edge Functions → Deploy new function → editor, nome `todo-agent-api`,
   incollare `supabase/functions/todo-agent-api/index.ts`, **Verify JWT
   disattivato** (oppure `supabase functions deploy todo-agent-api
   --no-verify-jwt`).
3. Edge Functions → Secrets: `SEMBLE_API_KEY` (meglio una chiave Semble
   dedicata, revocabile da sola), `SEMBLE_USER_ID`, `SEMBLE_ROOM_ID` (gli
   stessi di Impostazioni → Semble), `GOOGLE_SERVICE_ACCOUNT_JSON`,
   `GOOGLE_CALENDAR_ID` (indirizzo del calendario principale). Facoltativi
   `GOOGLE_READ_CALENDAR_IDS`, `AGENT_CALENDAR_EDIT_ANY`. Senza Google o
   Semble le relative chiamate rispondono 503 e il resto funziona.
4. Google Cloud: progetto, Google Calendar API attiva, service account,
   chiave JSON. In Google Calendar → Impostazioni del calendario principale →
   Condividi con persone specifiche: email del service account, «Apporta
   modifiche agli eventi». Revoca: togliere la condivisione.
5. Token, nel SQL Editor. Prima prova in sola lettura:
   `select public.agent_api_issue_token_v1('dot', array['tasks:read','calendar:read','semble:read'], 30);`
   Il token compare una volta sola: copiarlo direttamente nel client, mai in
   chat o file del repository.
6. Verifica: `GET /v1/me` con il token, poi una lettura del calendario.

## Revoca, registro e recovery

- Revoca immediata: `select public.agent_api_revoke_token_v1('dot');`.
- Senza scadenza (scelta dell'utente del 4 dicembre 2026), resta revocabile:
  `update public.agent_api_tokens set expires_at = 'infinity' where label = 'dot';`.
- Registro: `select at, token_label, action, target, detail, ok from public.agent_api_audit order by at desc limit 50;`.
- Un'attività sbagliata si recupera dal cestino o dallo storico dell'app
  (la modifica dell'agente è una revisione come le altre). Un evento si
  cancella dall'API o dal calendario; una regola Semble da Semble.
- Telefono perso o cambiato: l'API continua a funzionare; si ferma solo
  l'aggiornamento della copia dei calendari di lavoro.

## Test

- `tools/sql-tests/agent_api.mjs` (PGlite): permessi, isolamento tra
  account, Lamport, blocco delle ricorrenti, registro senza titoli, limite
  orario, riservatezza della copia (Semble, link), revoca e scadenza.
- `tools/agent-api/test.mjs` (Node, rete finta): autenticazione, permessi
  prima di ogni chiamata esterna, attività, Google (ora legale di Londra,
  solo eventi dell'API), Semble (ordine delle scritture), MCP e OpenAPI.
  `tsc --strict` sul file della funzione è passato al momento della scrittura.
- Non provato contro Supabase, Google o Semble reali: richiede l'attivazione
  dell'utente.
