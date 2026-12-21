# Sportello «Da approvare»

> **Archiviato il 22 dicembre 2026 (build 401)** per scelta dell'utente: potrebbe
> tornare utile, quindi codice e test restano. È spento con
> `agentProposalsEnabled` (`lib/domain/agent_proposal.dart`), la migrazione non
> è mai stata applicata e sta in `supabase/archived_migrations/`, l'API agenti
> 2.0 non va ripubblicata. Il resto della pagina descrive la funzione accesa.
>
> Per riattivarlo, con il consenso esplicito dell'utente: riportare il file in
> `supabase/migrations/`; se nel frattempo esistono migrazioni più recenti,
> rinominarlo con una data successiva e rifare `python3
> tools/supabase_migrations.py stamp <file>` e `write`; ripristinare
> `agent_proposals` nella verifica Realtime di
> `tools/sql-tests/schema_migrations.mjs` e il percorso in
> `tools/sql-tests/agent_proposals.mjs`; compilare con
> `--dart-define=AGENT_PROPOSALS=true` o cambiare il valore predefinito;
> applicare la migrazione e ripubblicare `todo-agent-api` insieme.

Richiesta dell'utente del 13 dicembre 2026: Claude, ChatGPT o gli script non
scrivono mai direttamente in Todo; lasciano proposte che l'utente approva o
rifiuta con un tocco. Ciò che viene da fuori deve restare ben distinto da ciò
che l'utente ha inserito a mano. Build 385, API agenti 2.0.

## Flusso

`Agente → todo-agent-api → agent_api_propose_v1 → agent_proposals (pending)
→ Realtime → app «Da approvare» → Approva: SQLite + outbox → agent_proposal_decide_v1`.

1. **Proposta.** Ogni scrittura sulle attività dell'API (REST o MCP: crea,
   modifica, completa, riapri, cestino, ripristina) chiama
   `agent_api_propose_v1` e risponde `202` con `proposal_id`, `status:
   pending` e `task_id`. La funzione controlla permesso `tasks:write`, campi
   ammessi (titolo, note, giorno, priorità, progetto, sezione), formato,
   proprietà dell'attività e un massimo di 200 proposte in attesa. Il campo
   facoltativo `reason` (fino a 500 caratteri) spiega il perché. Per una
   nuova attività il server sceglie subito l'UUID che avrà l'attività.
   Nessuna riga di `tasks` cambia.
2. **Arrivo.** L'app legge le proposte in attesa con una sola query
   (`agent_proposals`, RLS sul proprietario) quattro secondi dopo l'avvio,
   al trascinamento per sincronizzare, all'apertura della lista e quando
   Realtime segnala una riga nuova. Nessun polling.
3. **Decisione.** **Approva** applica la proposta con il `TaskRepository`,
   esattamente come una modifica dell'utente (stesso dispositivo, versione
   Lamport, outbox e sync), poi registra `approved` con
   `agent_proposal_decide_v1`. **Rifiuta** registra `rejected` e non tocca
   nulla. Una decisione è definitiva; ripeterla è innocuo.
4. **Conflitti.** Se la proposta non si applica più (attività eliminata o
   completata nel frattempo, progetto archiviato, giorno di una ricorrente,
   attività non presente sul dispositivo) l'app lo dice e la proposta resta
   in attesa: l'utente la può rifiutare. Nessuna correzione automatica.
5. **Idempotenza.** Una creazione usa l'UUID scelto dal server: approvarla
   due volte (risposta persa, secondo dispositivo) non crea doppioni.
   Se la registrazione della decisione fallisce, la modifica locale resta e
   la proposta rimane in lista; un nuovo «Approva» completa la registrazione
   senza riapplicare due volte.

## Distinguere ciò che viene da fuori

- **Attività create da una proposta**: `external_source = 'agent:<nome del
  token>'` e `external_id = <id della proposta>`. Le colonne esistono già in
  SQLite e Supabase (import Todoist) e viaggiano con lo snapshot di
  creazione: nessuno schema nuovo. Il nome è l'etichetta del token emesso
  dall'utente (`Claude`, `dot`, …), quindi l'utente sceglie come appare.
- **Contrassegno**: in ogni riga di attività (Oggi, Prossime, Progetti,
  ricerca) un'etichetta colorata con icona «da Claude»; nell'editor
  «Proposta da Claude» con spiegazione. Il colore (tertiary) non è usato per
  priorità o errori.
- **Modifiche approvate a un'attività dell'utente** non la contrassegnano:
  l'attività resta sua. La traccia è la proposta stessa sul server
  (`agent_proposals`, con agente, campi e data della decisione) e lo
  Storico locale come per ogni modifica.
- **Proposte**: ogni scheda mostra assistente, azione, titolo, valori prima
  e dopo, motivo e ora.

## Server

Migrazione `supabase/archived_migrations/202612130001_agent_proposals.sql`
(idempotente):

- tabella `agent_proposals` (RLS: il proprietario legge le proprie; nessun
  client inserisce o modifica; Realtime);
- `agent_api_propose_v1` e `agent_api_proposals_v1` solo per la service
  role (Edge Function); l'agente vede lo stato delle proprie proposte,
  senza testi;
- `agent_proposal_decide_v1` per l'utente autenticato;
- `agent_api_task_write_v1` resta ma la service role perde il diritto di
  eseguirla: l'API non può più scrivere attività nemmeno per errore.

API 2.0 (`supabase/functions/todo-agent-api/index.ts`): risposte 202 per le
scritture sulle attività, `GET /v1/proposals`, strumento MCP
`list_proposals`; le scritture su Calendario e Semble rispondono `403
proposals_only` e gli strumenti relativi spariscono. Il codice di quelle
scritture resta, non raggiungibile, per un futuro passo con approvazione.

## Fuori ambito per ora

Proposte di eventi del Calendario o fasce Semble: oggi sola lettura. Un
passo successivo può applicarle dal telefono (Calendario Android) o dal
server dopo l'approvazione, con lo stesso contrassegno.

## Attivazione

Serve il consenso esplicito dell'utente per ogni passo in produzione:

1. applicare la migrazione nel SQL Editor
   ([procedura](../operations/SUPABASE_MIGRATIONS.md));
2. ripubblicare `todo-agent-api` (Verify JWT disattivato, come prima);
3. aggiornare l'app alla build 385: la voce Da approvare compare solo dopo
   il passo 1.

Prima del passo 2 l'API vecchia continua a scrivere direttamente; dopo il
passo 1 e prima del 2 le scritture falliscono (la service role non può più
eseguire `agent_api_task_write_v1`), quindi i due passi vanno fatti insieme.

## Test

`test/agent_proposals_test.dart` (nessuna scrittura senza approvazione,
contrassegno, idempotenza, rifiuto, conflitti, decisione non registrata,
banner e scheda), `tools/sql-tests/agent_proposals.mjs` (niente scritture
dirette, validazione, isolamento, RLS, decisioni, registro senza titoli,
limite), `tools/agent-api/test.mjs` (202, motivo, sola lettura di
Calendario e Semble, strumenti MCP). Non provato contro Supabase reale.
