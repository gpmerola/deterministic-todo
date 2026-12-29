# Release coordinata Android e browser

## Prerequisiti

- versione `x.y.z+build` monotona in `pubspec.yaml`;
- branch `agent/**` autorizzato negli environment `android-release` e
  `github-pages`;
- secret Android e `RELEASE_REPO_TOKEN` configurati;
- working tree senza segreti o artefatti generati.

## Verifiche delle pull request

Il workflow Verify confronta il risultato del merge con il commit di base.
Se cambiano solo file Markdown nella radice o in `docs/`, verifica link,
indice, esclusioni degli assistenti e sintassi dei workflow. Per le altre
modifiche, `make check-generated`, `make check-core` (tutto `make check`
tranne la suite Flutter) e le verifiche con funzioni opzionali disattivate
girano in parallelo ai gruppi di test Flutter.

`tools/ci_tests.py` segue gli import Dart in senso inverso, include i test
modificati e aggiunge sempre i controlli critici di dati, replica, migrazioni,
backup, ricorrenze, orologio, avvio e aggiornamenti. I file selezionati
sono ripartiti in tre gruppi disgiunti. Una modifica della sola riga versione
può accompagnare la modifica Dart. Se mancano collegamenti ai test, un file
è rimosso o cambia altro codice, si usa la suite completa. La selezione è
euristica, un uso indiretto può sfuggire alla mappa degli import.

In parallelo si ripetono i test delle date scelti da `CIVIL` a Londra,
New York e Sydney. Aggiungere i nuovi casi sensibili al fuso alla selezione.
La domenica alle 03:17 UTC e con avvio manuale Verify esegue tutta la suite
nel fuso predefinito e negli altri tre. Il controllo finale `verify` richiede
tutti i risultati previsti. In locale restano `make check`, `make check-generated`
e `make check-timezones`. Il parallelismo può aumentare i minuti di calcolo.

## Preparazione anticipata e riuso

Un push su `main` che modifica `pubspec.yaml` prepara la stabile in background.
La preparazione esegue le stesse verifiche e compilazioni di `PROVA`. Solo
`PUBBLICA` consente di distribuire. Un nuovo avvio di preparazione può
annullare quello precedente, senza interrompere una pubblicazione in corso.

Con `PUBBLICA` su `main`, `tools/release_candidate.py` cerca una preparazione
riuscita al primo tentativo dello stesso workflow, repository e commit di
`main`, compresa una `PROVA` manuale. Devono risultare riusciti i quattro job
di verifica e compilazione. Gli archivi Web e Android durano sette giorni.
Si verificano SHA-256 degli archivi, file attesi, identità Web e Android,
URL e hash di ogni APK. I simboli Dart rimangono nella preparazione originale.

Se la preparazione manca, è in corso o è scaduta, il workflow ricompila
ed esegue tutti i controlli. Un errore di accesso o una discordanza degli
artefatti blocca la pubblicazione. Verificare la causa e ripetere `PROVA`
sul commit corretto prima di un nuovo `PUBBLICA`. Il job `ready` richiede
tutti i controlli verdi oppure il riuso verificato di entrambi gli archivi.
La sequenza Web, Android e controllo di parità resta obbligatoria.

## Prova a vuoto

Avviando `Publish Android and Web Release` con la conferma `PROVA` al posto
di `PUBBLICA` girano `prepare`, `verify`, `android-tests` e le due
compilazioni (APK diretti e Web) con firma e controlli veri; i
job che pubblicano (`deploy-web`, `publish-android`,
`verify-release-parity`) richiedono ciascuno `PUBBLICA` e vengono saltati.
Non tocca Pages né la release GitHub e non consuma il numero di
versione. Funziona da qualunque branch `agent/**`, perché non usa
l'environment `github-pages`.

```sh
gh workflow run publish-android-release.yml --ref <branch> -f confirmation=PROVA
```

La pubblicazione vera parte da un branch ammesso dall'environment
`github-pages` (oggi `main` e pochi branch elencati nelle sue policy): un
branch `agent/**` nuovo va prima unito a `main`.

Ogni pull request esegue inoltre `actionlint` su tutti i workflow, compresi
quelli che girano solo il giorno della release (job `actionlint` in
`verify.yml`, binario ufficiale verificato con SHA-256).

## Flusso canonico

1. Eseguire formatter, generazione Drift, analisi e test.
2. Aggiornare documentazione, stato e changelog quando pertinenti.
3. Commit e push del branch `agent/**`.
4. `Publish Android and Web Release` (dalla build 354): il job `prepare`
   controlla versione, build e riuso. Quando serve compilare partono insieme
   `verify` (build_runner, test Python, analisi, test Flutter),
   `android-tests` (test JVM `:runtracker`, `:h96remote`,
   `:app:testDirectDebugUnitTest`, dopo `flutter build apk --config-only` che
   genera il wrapper Gradle non versionato) e le due compilazioni (dalla build 361, senza il bundle Play),
   APK diretti e Web. Nessun job di pubblicazione parte finché `verify` e
   `android-tests` non sono riusciti: se falliscono, le compilazioni si
   buttano. Gli APK diretti escono da una sola compilazione
   `--split-per-abi`, che con `isUniversalApk` (in
   `android/app/build.gradle.kts`, solo con quella proprietà) produce anche
   l'universale `app-direct-release.apk`, senza librerie x86 (controllato nel
   workflow). Gradle usa la build cache (`org.gradle.caching`); la
   configuration cache non è compatibile con il plugin Flutter. Le librerie
   native SQLite che l'hook `sqlite3` scaricherebbe vengono prima scaricate e
   verificate da `tools/ci/seed_sqlite_native.sh` (curl con tentativi, hash
   presi dal pacchetto fissato in `pubspec.lock`) nella cartella condivisa
   dell'hook, che poi le riusa: il download dell'hook non ritenta e non
   controlla lo stato HTTP, e il 1 dicembre 2026 ha fallito più volte in CI
   con «Hash of downloaded file». Le due compilazioni Android ritentano
   comunque una volta. La compilazione completa richiede tipicamente da 4 a 8 minuti secondo le cache.
   In locale `make check-once` ripete `make check` solo se commit, modifiche
   o file non tracciati sono cambiati dall'ultima esecuzione riuscita.
5. Dalla build 361 non esiste più il caricamento su Google Play
   ([canale archiviato](../archive/GOOGLE_PLAY.md)).
6. Chrome viene distribuito e controllato tramite `release-info.json`.
7. Solo dopo il successo web viene creata la release Android diretta `latest`.
8. Il job finale confronta versione, build e commit dei due endpoint pubblici;
   inoltre richiede tutti e quattro gli APK Android, con hash e URL appartenenti
   alla release corrente.

Output atteso: workflow verde, `release-info.json` raggiungibile, manifest
Android con gli stessi identificativi e quattro APK con SHA-256 (universale più
tre architetture).

Versione pubblicata, versione disponibile e versione realmente installata sono
tre stati distinti e vanno registrati in `STATUS.md`.

## Linee di firma Android

Dalla build 361 si pubblica una sola linea, l'APK diretto. Un'installazione
proveniente da Google Play (ultima versione 2.143.0, build 359) ha la firma
Play App Signing e non può ricevere l'APK diretto in-place; un dispositivo
installato dall'APK diretto deve continuare con APK firmati dalla stessa chiave
del repository. `INSTALL_FAILED_UPDATE_INCOMPATIBLE` non va aggirato
disinstallando: la disinstallazione rimuove i dati locali. Il Galaxy S21 di test
usa Todo Test `.dev`; il package Play resta disabilitato.
Procedura e vincoli in [ANDROID_DEV_CHANNEL](ANDROID_DEV_CHANNEL.md).

## Fallimento e recovery

- Un job senza step/log può essere stato rifiutato dalle protezioni prima
  dell'assegnazione del runner. Non attribuirlo a un guasto GitHub senza leggere
  le annotazioni del check-run e la policy dell'environment (procedura sotto).
- Prima di ripetere una pipeline fallita, controllare separatamente Web e APK
  diretti.
- Web fallisce: gli APK diretti non vengono pubblicati.
- Android fallisce dopo il web: incrementare versione/build e ripetere la
  pipeline senza riscrivere release già pubblicate.
- Non cancellare una release usata da dispositivi installati e non fare
  force-push.

### Pages: branch autorizzato e annotazioni

Prima del dispatch controllare che l'esatto branch sorgente sia ammesso:

```sh
gh api repos/gpmerola/deterministic-todo/environments/github-pages
gh api repos/gpmerola/deterministic-todo/environments/github-pages/deployment-branch-policies
```

Con `custom_branch_policies=true` la presenza di un branch `agent/*` nel
repository non implica il permesso di pubblicare: deve corrispondere a una
policy. Usare regole esatte per i branch operativi autorizzati. Conservare
le protezioni e non sostituirle con accesso indiscriminato. Lo stato corrente
e la modifica applicata sono registrati in [STATUS](../../STATUS.md).

Per un run fallito, sostituire RUN_ID e CHECK_RUN_ID con gli identificatori
restituiti da GitHub:

```sh
gh api repos/gpmerola/deterministic-todo/actions/runs/RUN_ID/jobs \
  --jq '.jobs[] | {name,conclusion,check_run_url}'
gh api repos/gpmerola/deterministic-todo/check-runs/CHECK_RUN_ID/annotations
```

`Branch ... is not allowed to deploy ... due to environment protection rules`
identifica un blocco di configurazione del repository. Ripetere il workflow
senza correggere l'autorizzazione genera soltanto altre email di fallimento.
Dopo una correzione autorizzata, riutilizzare l'artefatto verificato e non
scaduto con `gh run rerun RUN_ID --job JOB_ID` sul solo job deploy Web.
Controllare l'esito del job e l'identità HTTPS pubblica, non soltanto il dispatch.

Per una nuova pubblicazione soltanto Web usare `publish-web.yml`, conferma
`PUBBLICA` e branch autorizzato. Il workflow legge versione e build da
`pubspec.yaml`, rifiuta una build non maggiore di quella pubblicata in
`release-info.json` e verifica l'identità pubblica con gli stessi valori:
non servono più guardie fisse per ogni versione.
Le email “Run failed” descrivono l'esito complessivo;
leggere quali job sono riusciti e quali sono falliti prima di agire.
