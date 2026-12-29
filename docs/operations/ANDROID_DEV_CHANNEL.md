# Canale Android rapido di collaudo

## Regola operativa corrente

Sul Galaxy S21 esistono intenzionalmente **due installazioni diverse**. Non
sono due versioni aggiornabili l'una sopra l'altra e non condividono il sandbox
Android.

| Ruolo | Nome nel launcher | Application ID | Firma/aggiornamento | Stato d'uso |
|---|---|---|---|---|
| sviluppo quotidiano | **Todo Test** | `app.deterministic.todo.deterministic_todo.dev` | firma diretta stabile; `adb install -r` | **unico client attivo** |
| fallback stabile | **Deterministic Todo** | `app.deterministic.todo.deterministic_todo` | Google Play App Signing; Play Store | installato ma `disabled-user` |

Dal 21 agosto 2026 Todo Test è l'unica app da aprire. Dalla build 361 il
canale Play non riceve più versioni ([archivio](../archive/GOOGLE_PLAY.md)):
la build installata resta ferma alla sua versione. Non va disinstallata né
riattivata: conserva database, configurazione e Keystore storici ed è un
rollback recuperabile. Del modulo Movimento resta solo il contapassi
([archivio](../archive/MOVIMENTO.md)), che usa un abbonamento Recording API
per package: va tenuto attivo in un solo client.

## Scopo

Il flavor `dev` produce **Todo Test** con application ID
`app.deterministic.todo.deterministic_todo.dev`. Convive con la build Google
Play rimasta sul telefono e viene sostituito in-place via ADB usando la linea
di firma diretta stabile.

I sandbox Android sono intenzionalmente separati. Database Todo e Movimento,
sessione Supabase, Android Keystore, permessi, notifiche e diagnostica di Todo
Test non leggono né modificano quelli della build Play. Disinstallare Todo Test
non elimina i dati della build Play.

La parola “allineate” ha una semantica precisa: le attività Todo convergono
attraverso Supabase quando ciascun client è abilitato, aperto e autenticato; i
database SQLite non sono condivisi. Passi, permessi e chiavi Keystore (comprese
la chiave del fornitore AI e quella Semble) **non vengono sincronizzati** fra
le app.

## Prima installazione

1. Costruire il flavor con la configurazione Supabase client e la chiave di
   firma diretta locale, entrambe fuori dal repository:

   ```sh
   flutter build apk --release --flavor dev --split-per-abi \
     --dart-define=DISTRIBUTION_CHANNEL=dev \
     --dart-define-from-file=supabase/config.json
   ```

2. Installare sull'arm64 del Galaxy S21:

   ```sh
   adb -s SERIAL install -r \
     build/app/outputs/flutter-apk/app-arm64-v8a-dev-release.apk
   ```

3. Aprire **Todo Test**, autenticarsi a Supabase e attendere il riallineamento
   delle task. Concedere attività fisica solo per il contapassi.

## Aggiornamenti successivi

### Comando canonico adattivo

Usare dalla radice del repository:

```sh
make todo-test
```

Il comando costruisce localmente un APK release arm64 firmato, applica
automaticamente `versionCode = 2000 + build` e ne verifica package e numero.
Poi sceglie il percorso più rapido disponibile:

- con almeno un dispositivo ADB autorizzato: `adb install -r`, apertura e
  verifica in-place, conservando i dati. Se il trasferimento in streaming cade,
  riprova una sola volta con `--no-streaming`; se fallisce anche
  questo tentativo, in modalità automatica pubblica sul manifest rolling come
  senza dispositivo, così la build non resta mai non consegnata;
- senza dispositivo ADB: upload diretto dal Mac nella prerelease
  `todo-test-latest`, prima l'APK e poi il manifest; il telefono può quindi
  usare **Controlla aggiornamenti** senza attendere GitHub Actions.

Per il canale remoto occorre un commit locale pulito prima e dopo la
compilazione. Se ci sono modifiche da conservare senza pubblicarle usare
`make todo-test-adb` per il solo Galaxy. Per evitare la seconda compilazione
su GitHub, dopo i controlli e il commit, prima del push, usare
`make todo-test ROLLING=1`. Con ADB disponibile questa variante invia
lo stesso APK al Galaxy e al canale di prova. Senza ADB basta il comando
ordinario. Attendere la conferma di caricamento prima del push.

Varianti esplicite:

```sh
make todo-test-adb       # fallisce se ADB non è disponibile
make todo-test-remote    # forza la pubblicazione per il telefono scollegato
make todo-test-ci        # fallback: compila sui runner GitHub
python3 tools/todo_test_fast.py --mode build  # verifica locale, senza consegna
```

Il percorso remoto locale richiede `gh` autenticato. Firma e password vengono
lette soltanto da `private_release_keys/`, mai stampate, caricate o inserite nel
repository. Da una copia di lavoro separata (`git worktree add`) il comando
le cerca da solo nella cartella principale del clone, senza collegamenti né
copie; `TODO_TEST_KEY_DIR` indica una cartella diversa (build 382). La versione in `pubspec.yaml` deve essere già stata incrementata:
il comando non modifica sorgenti né inventa numeri di release.

Il manifest pubblico contiene asset `android-dev-*` firmati e
con package `.dev`. L'updater di Todo Test seleziona esclusivamente questi
asset e rifiuta implicitamente il fallback `android-*` della linea principale:
questo evita l'errore Android “package conflicts with an existing package”.

L'aggiornamento in-app è il percorso normale e conserva dati, login,
autorizzazioni e chiave Keystore. `adb install -r` con l'APK `dev` resta un
fallback rapido. Non usare `adb uninstall` e non tentare di installare un APK
`DeterministicTodo-Android-*` dentro Todo Test.

Todo Test usa il manifest rolling dedicato:

`releases/download/todo-test-latest/manifest.json`

Su `agent/**` le modifiche a sorgenti Android o Flutter, asset, dipendenze
o configurazione dell'app attivano il canale. I soli test e workflow non
producono un APK. Le verifiche rapide restano attive anche quando il manifest
pubblico identifica già versione, build, commit, canale e hash dell'APK
arm64 atteso. In tal caso la CI salta compilazione e upload. Altrimenti
compila in parallelo ai controlli e pubblica soltanto se entrambi riescono.
Un numero già usato con identità diversa o una build più vecchia blocca
l'operazione. Verificare il manifest e incrementare la versione se necessario.
Se mancano prerelease o manifest, fermarsi e ripristinare il canale verificato
prima di riprovare. La [stabile](RELEASE.md) richiede sempre `PUBBLICA`.

Il numero Android di Todo Test è sempre `2000 + build` (per esempio build 130
→ `versionCode 2130`). Non costruire né pubblicare il flavor dev senza questo
offset: Android lo rifiuterebbe come downgrade rispetto ai Todo Test esistenti.

### Memoria delle build Android

Da build 399, `android/gradle.properties` disattiva il riuso del daemon
per le compilazioni da terminale di questo progetto. Gradle può creare
una JVM temporanea che esce alla fine della build. Heap massimo 3 GiB,
metaspace 1 GiB, code cache 256 MiB, tre worker e compilatore Kotlin nello
stesso processo. Sono limiti dei singoli componenti, non della RAM totale.
La cache degli output su disco resta attiva. Le build ripetute possono
richiedere più tempo per l'avvio della JVM.

Verificare con `cd android && ./gradlew --status` prima e dopo una build.
Attendere qualche secondo per la chiusura. Nessun nuovo daemon deve restare
IDLE. Se resta attivo, controllare gli override in ~/.gradle/gradle.properties,
le opzioni da terminale e l'eventuale uso dell'IDE. Il comando
`./gradlew --stop` coinvolge tutti i daemon della stessa versione, anche di
altri progetti. Usarlo solo se si è verificato che siano tutti inattivi e
che si possano arrestare. In caso di memoria insufficiente in build, provare
prima meno worker e poi rivalutare l'heap, mantenendo il daemon disattivato.

## Build Play di riserva

Stato atteso sul Galaxy: `disabled-user` / `enabled=3`, cioè fuori dal
launcher e senza processi o job, con package e directory dati conservati.
Controllo, senza modificare nulla:

```sh
adb -s SERIAL shell dumpsys package \
  app.deterministic.todo.deterministic_todo | grep 'enabled='
```

Se risultasse riabilitata per errore:

```sh
adb -s SERIAL shell pm disable-user --user 0 \
  app.deterministic.todo.deterministic_todo
```

Non usare `adb uninstall`, «Clear data» o la disinstallazione dal Play Store.
Riattivarla (`pm enable`) è un rollback che richiede una decisione esplicita
dell'utente: prima va fermato il contapassi in Todo Test, e la riattivazione
non trasferisce diagnostica o chiavi da Todo Test.

## Failure mode

Se ADB segnala `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, non disinstallare: si sta
usando una firma diversa da quella della precedente Todo Test. Ricostruire con
la chiave diretta stabile. Se il login non riallinea le task, lasciare intatta
la build Play e diagnosticare Supabase leggendo il provider `todo_sync_debug`
([ADB_WIFI](ADB_WIFI.md#stato-sincronizzazione-todo)).

Le procedure del periodo con monitor passivo, Drive e Movimento su due client
sono nella [cronologia git](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/archive/ADB_TAILSCALE_E_MOVIMENTO.md).
