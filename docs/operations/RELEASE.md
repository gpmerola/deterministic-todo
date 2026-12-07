# Release coordinata Android e browser

## Prerequisiti

- versione `x.y.z+build` monotona in `pubspec.yaml`;
- branch `agent/**` autorizzato negli environment `android-release` e
  `github-pages`;
- secret Android e `RELEASE_REPO_TOKEN` configurati;
- working tree senza segreti o artefatti generati.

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
   controlla solo versione e build (pochi secondi), poi partono insieme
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
   comunque una volta. Prove a vuoto con la pipeline nuova: 7,8 minuti a cache
   fredda, 4,2 a cache calda, contro circa 11 prima. Prima release reale
   (build 354): 8,1 minuti, con le cache di `main` ancora fredde.
   Prima della build 354 la pubblicazione durava circa 11 minuti (verifica
   3,7, poi compilazioni circa 6, poi pubblicazione circa 1).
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
