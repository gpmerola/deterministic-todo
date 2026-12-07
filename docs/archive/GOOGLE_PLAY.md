# Distribuzione Google Play (archiviata dalla build 361)

**Stato.** Il 7 dicembre 2026 l'utente ha chiesto di togliere il canale Google
Play, conservando il modo di ripristinarlo. Dalla build 361 (2.144.0) il
repository non compila più il flavor `play`, non genera l'AAB e non carica
nulla su Play. L'ultima versione accettata nel track `internal` è la 2.143.0
(build 359). Il resto di questo documento descrive il canale com'era e resta
valido come riferimento.

Non è stato toccato nulla fuori dal repository: l'app in Play Console, il
track interno, la lista dei tester, Play App Signing, l'account di servizio e
il secret `PLAY_SERVICE_ACCOUNT_JSON` dell'environment GitHub
`android-release` esistono ancora. Sul Galaxy la build Play resta installata e
`disabled-user` ([ANDROID_DEV_CHANNEL](../operations/ANDROID_DEV_CHANNEL.md)):
non riceverà più aggiornamenti, ma conserva i suoi dati e non va disinstallata
senza una decisione esplicita.

## Ripristino

Tutto il codice del canale è nel tag `archive/google-play-b360`.

1. Elencare ciò che è stato tolto:
   `git diff --stat archive/google-play-b360 <commit di rimozione> -- android lib test .github`.
2. Riportare dal tag, adattandoli al codice corrente:
   - `android/app/build.gradle.kts`: il flavor `create("play")` nella
     dimensione `distribution` e la dipendenza
     `"playImplementation"("com.google.android.play:app-update:2.1.0")`;
   - `android/app/src/play/` (manifest che rimuove
     `REQUEST_INSTALL_PACKAGES` e `MainActivity.kt` con il canale
     `app.deterministic.todo/play_update`);
   - `lib/services/play_update_service.dart` e
     `test/play_update_service_test.dart`;
   - in `lib/ui/shell/app_update_flow.dart` la costante `isPlayDistribution`
     (`DISTRIBUTION_CHANNEL == 'play'`), `_checkPlayUpdate` e
     `_openPlayStoreListing`; in `lib/main.dart` l'esclusione del timer di
     aggiornamento; in `lib/ui/settings_view.dart` la voce «Aggiorna da Google
     Play»;
   - in `.github/workflows/publish-android-release.yml` i job `build-play` e
     `publish-google-play`, il passo «Download staged Play bundle» di
     `publish-android` e le due voci nelle liste `needs`; entrambi i job che
     pubblicano devono avere `if: inputs.confirmation == 'PUBBLICA'`.
3. Comando di build: `flutter build appbundle --release --flavor play
   --dart-define=DISTRIBUTION_CHANNEL=play
   --dart-define-from-file=supabase/config.json`.
4. Il `versionCode` deve superare l'ultimo accettato da Play (359 al momento
   dell'archiviazione): Play rifiuta un numero già usato.
5. Verificare che il secret `PLAY_SERVICE_ACCOUNT_JSON` esista ancora e che
   l'account di servizio abbia accesso all'app; provare prima con la conferma
   `PROVA`, che compila senza pubblicare.
6. La firma Play (Play App Signing) è diversa da quella degli APK diretti: non
   sono intercambiabili in-place, come spiegato sotto.

Per chiudere del tutto il canale, invece, servono azioni manuali dell'utente:
eliminare il secret da GitHub, revocare l'account di servizio in Google Cloud e
ritirare l'app da Play Console. Nessuna è stata fatta.


## Stato

- Account sviluppatore: Merola Software, personale.
- App Play Console: `4973696592110383145`.
- Package ID immutabile: `app.deterministic.todo.deterministic_todo`.
- Lingua predefinita: italiano; app gratuita.
- Protezione automatica Play disattivata per conservare il canale APK diretto.
- Test interno attivo dal 5 agosto 2026; lista `Test interno` configurata e
  upload automatico verificato fino alla build 118 (2.25.10) il 19 agosto
  2026. Sul Galaxy resta installata la 117: Play Store ha classificato la 118
  come `unreviewed`, quindi upload accettato e disponibilità al tester non
  devono essere trattati come lo stesso stato.

## Firma e transizione

La pipeline coordinata genera APK e AAB dallo stesso commit. Entrambi sono
firmati con la chiave Android conservata nell'environment GitHub
`android-release`; per Play questa è la chiave di upload.

Il flavor `direct` conserva aggiornamento OTA e permesso
`REQUEST_INSTALL_PACKAGES`. Il flavor `play` rimuove quel permesso dal manifest
e disattiva timer e controllo degli aggiornamenti GitHub. La build Play usa
invece l'API ufficiale In-App Updates all'avvio e alla ripresa (al massimo ogni
sei ore nella stessa sessione), mostrando il flusso flessibile solo se
necessario. Nelle Impostazioni
espone `Aggiorna da Google Play`; la scheda ufficiale viene aperta solo come
fallback se l'API nativa non è disponibile. L'integrazione è confinata al
source set `android/app/src/play` e alla dipendenza `playImplementation`; non
apre mai lo Store automaticamente. Il fallback manuale usa `market://` e poi
HTTPS. Non caricare mai su Play il flavor `direct`.

La chiave privata non è disponibile localmente e non è esportabile dai secret
GitHub. Alla prima configurazione Play App Signing usare quindi la chiave
generata da Google per la distribuzione. La firma Play sarà diversa da quella
degli APK diretti: per passare dall'APK già installato alla build Play occorre
sincronizzare, disinstallare una sola volta e reinstallare dal link di test.
Non tentare un aggiornamento in-place tra i due canali.

## Pubblicazione automatica

La pipeline pubblica automaticamente l'AAB firmato nel track `internal` appena
sono riusciti i test e la build Play. La generazione degli APK diretti e il
deploy Web proseguono in parallelo, quindi non ritardano la disponibilità del
test interno. L'identità dedicata
`deterministic-todo-play-publis@deterministic-todo-play-api.iam.gserviceaccount.com`
ha accesso esclusivamente a Deterministic Todo e alle release dei canali di
test: non possiede autorizzazioni di produzione o finanziarie. La credenziale è
conservata soltanto nel secret `PLAY_SERVICE_ACCOUNT_JSON` dell'environment
GitHub `android-release`.

Il job `publish-google-play` è una dipendenza obbligatoria del controllo finale
di parità: una release non risulta completata se Play rifiuta l'AAB. La
produzione resta sempre manuale.

Non usare **Internal App Sharing** per aggiornare un'installazione proveniente
dal normale track Play: Google rifirma quegli artefatti con un certificato di
test dedicato. La corsia rapida canonica è il track `internal`, che conserva la
firma Play App Signing e i dati dell'app installata.

## Procedura di release

1. Incrementare versione e build in `pubspec.yaml`.
2. Commit e push avviano `.github/workflows/publish-android-release.yml`.
3. Verificare test, deploy web e parità pubblica.
4. La pipeline carica automaticamente `DeterministicTodo-Android.aab` nel test
   interno appena il bundle è pronto e verifica che Google Play lo accetti,
   senza attendere APK diretti o Web.
5. Verificare la disponibilità ai tester prima di promuovere manualmente verso
   un altro canale.

Un job verde dimostra che Play Developer API ha accettato la release, non che
la propagazione al singolo tester sia terminata. Verificare separatamente sul
dispositivo. Se Play mostra `unreviewed`, attendere: non sostituire l'app con
un APK diretto e non disinstallarla per cambiare linea di firma.

## Vincolo nuovo account personale

Prima dell'accesso alla produzione Google richiede un test chiuso con almeno
12 tester aderenti per 14 giorni consecutivi. Il test interno è disponibile
subito ma non sostituisce questo requisito. Conservare in Play Console evidenza
dei tester, delle date e del feedback usato nella richiesta di produzione.

## Recovery

Il canale GitHub resta operativo finché la versione Play non è stata collaudata.
In caso di errore Play, non cambiare package ID e non rigenerare la chiave di
upload: correggere l'app, incrementare la build e caricare un nuovo AAB.
