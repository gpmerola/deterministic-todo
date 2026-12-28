# Istruzioni permanenti per gli agenti

Queste regole si applicano a ogni modifica nel repository.

All’inizio di ogni nuova sessione leggere integralmente `TODO_NEXT.md` e
`docs/HANDOFF.md` oltre a questo file: contengono stato reale, blocchi esterni,
priorità, architettura e verifiche ancora mancanti.

Durante una conversazione lunga rileggere `TODO_NEXT.md` indicativamente ogni
5 o 6 prompt dell'utente e dopo cambi di obiettivo o compattazioni. Completata la
risposta al task corrente, proporre facoltativamente al massimo una voce
pertinente e non bloccata. Non interrompere attività urgenti, non ripetere la
stessa proposta e non suggerire modifiche che contaminino test attivi.

Direzione scelta dall'utente: fondere un passo alla volta Todo e Second Brain
([SISTEMA](docs/SISTEMA.md)). Progettando una funzione valutare se può avvicinare al
risultato, senza allargare il compito né creare doppioni; nessuna fase si attiva
senza consenso.

## Obblighi di consegna

- Ogni modifica completata e verificata deve essere committata e pubblicata sul repository GitHub; non lasciare lavoro valido soltanto nella copia locale.
- Usare un branch `agent/*`, pushare il branch e mantenere aggiornata la pull request. Non pushare modifiche non verificate.
- La documentazione fa parte del codice: ogni modifica di comportamento, architettura, schema, build, release o limitazione deve aggiornare nello stesso commit almeno README, `docs/` e/o `CHANGELOG.md` secondo pertinenza.
- Non dichiarare completata una funzione senza analisi statica e test proporzionati. Ogni regressione deterministica deve avere un test.
- Non committare keystore, password, token o chiavi amministrative. La chiave Android resta in `private_release_keys/` e nei GitHub Actions Secrets.

## Regole per area

Prima di intervenire leggere le sezioni pertinenti delle
[regole operative obbligatorie](docs/operations/REGOLE_MODULI.md).
Restano valide anche quando si lavora da un indice compatto.

Per ogni modifica funzionale e per build, Web e rilascio leggere Android.
Incrementare versione e build, usare `make todo-test` e provare sul Galaxy.
La stabile richiede `PUBBLICA`. Non riattivare Play. Android ha priorità.
Verificare il Web con build release, HTTPS e persistenza dopo refresh.

Per ADB leggere anche Configurazione locale. Per H96, Semble e Movimento
leggere le rispettive sezioni. Tenere i moduli isolati. Nessuna scrittura
reale Semble nei test. Solo il contapassi è attivo.

## Determinismo e dati

- La UI usa SQLite locale come fonte di verità e non aspetta mai la rete.
- Non introdurre riordini, riprogrammazioni, completamenti o eliminazioni implicite.
- Il calendario Android è un’integrazione esplicita: SQLite resta fonte di verità. Preferire il calendario Google primario già configurato nel sistema, memorizzare l’ID evento e aggiornare lo stesso evento senza duplicati.
- L'ora corrente si legge solo da `AppClock` (`lib/domain/clock.dart`) o da un
  parametro `DateTime Function()` che lo usa come predefinito: `make check`
  rifiuta `DateTime.now` altrove in `lib/` (`tools/check_clock.py`). I test con
  date fisse sostituiscono `AppClock.source` e lo ripristinano con
  `AppClock.reset`.
- Usare sempre identificatori IANA del fuso forniti dal sistema operativo; non salvare abbreviazioni ambigue e non usare Google Calendar come fonte dell’ora.
- Ogni cambio di schema SQLite richiede una nuova `schemaVersion`, il passo
  in `onUpgrade` e `make schema-dump`: i file in `drift_schemas/` delle
  versioni passate non si modificano mai.
- Ogni nuova migrazione in `supabase/migrations/` termina con la propria
  registrazione: `python3 tools/supabase_migrations.py stamp <file>` e poi
  `write`. I file già comunicati o applicati non si modificano; `make check`
  rifiuta piedi mancanti o impronte vecchie
  (`docs/operations/SUPABASE_MIGRATIONS.md`).
- Migrazioni e script Google: `make server-plan`, poi `make server-deploy` solo
  con il consenso dell'utente su quel piano (`docs/operations/SERVER_DEPLOY.md`).
- Preservare versioni Lamport, tombstone, UUID e idempotenza di outbox e ricorrenze.
- Non registrare titoli o note nei log e non introdurre analytics o tracking.

Il riferimento operativo per performance e release Android è `docs/operations/ANDROID_PERFORMANCE_E_AGGIORNAMENTI.md`.
Il comando locale canonico è `make check`; `make check-generated` verifica
separatamente che il codice Drift generato sia aggiornato.

## File esclusi dagli assistenti AI

<!-- ai-ignore:begin (generato da tools/ai_ignore.py, non modificare) -->
Non leggere né indicizzare questi percorsi (fonte unica `.aiignore`; Gemini e Claude li bloccano già con `.geminiignore` e `.claude/settings.json`, Codex non ha un file di esclusione e segue questa lista). Si leggono solo se il compito li riguarda direttamente, per esempio una migrazione dello schema.

- `/private_release_keys/`
- `/supabase/config.json`
- `*.jks`
- `*.keystore`
- `/web/drift_worker.js`
- `/web/sqlite3.wasm`
- `*.g.dart`
- `/drift_schemas/`
- `/test/generated_migrations/`
- `/pubspec.lock`
- `/build/`
- `/coverage/`
- `/temp/`
- `.dart_tool/`
- `.gradle/`
- `node_modules/`
- `*.png`
- `*.jpg`
- `*.jpeg`
- `*.webp`
- `*.ico`
- `*.apk`
- `*.aab`
<!-- ai-ignore:end -->
