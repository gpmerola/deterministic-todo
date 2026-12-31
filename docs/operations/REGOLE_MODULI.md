# Regole operative per area

Parte integrante di [AGENTS](../../AGENTS.md). I percorsi sono relativi alla radice del repository.

## Android: leggerezza e aggiornamenti

- Sul Galaxy S21 il canale operativo di sviluppo è **Todo Test**, package
  `.dev`, aggiornato via ADB con firma diretta stabile. La build Google Play
  (canale archiviato dalla build 361, `docs/archive/GOOGLE_PLAY.md`) è
  un fallback installato ma disabilitato e non va riattivato, disinstallato o
  usato per Movimento senza seguire
  `docs/operations/ANDROID_DEV_CHANNEL.md`. Un solo package alla volta può
  eseguire raccolte Movimento.

- Android è il primo canale di collaudo dell'utente: ogni modifica funzionale verificata deve incrementare `version` e `build` in `pubspec.yaml`, essere pubblicata automaticamente come aggiornamento Android e provata sul dispositivo prima di essere considerata conclusa.
- Per consegnare Todo Test usare `make todo-test`: installa via ADB quando un
  dispositivo autorizzato è presente, altrimenti pubblica direttamente dal Mac
  l'APK locale sul manifest rolling. `make todo-test-ci` è solo il fallback
  quando il Mac non può compilare. Non ricreare manualmente questa logica.
- Un push funzionale su un branch `agent/**` avvia il canale rapido Todo Test:
  controlli mirati, APK arm64 `.dev` e manifest rolling dedicato. La release
  stabile coordinata (Web, APK direct e tutte le ABI) è manuale e richiede
  conferma `PUBBLICA`. macOS e Windows nativi non sono target supportati. Non
  riutilizzare mai una versione Android già pubblicata e non affidarsi al solo
  artefatto CI, che non alimenta l'updater.
- Raggruppare modifiche correlate in un incremento Android collaudabile. Non pubblicare commit intermedi incompleti; push ravvicinati annullano la build obsoleta tramite concurrency.
- Android è la piattaforma con priorità massima per dimensione, RAM, CPU, batteria e rapidità percepita. Ogni nuova dipendenza deve essere giustificata e valutata rispetto al costo nell’APK e a runtime.
- Generare sempre APK release separati per ABI con `--split-per-abi`. L’APK universale è ammesso soltanto come fallback di transizione per client vecchi e non deve essere il download normale.
- Il manifest pubblico deve offrire asset `android-arm64-v8a`, `android-armeabi-v7a` e `android-x86_64`, relativi SHA-256 e numeri versione/build monotoni.
- La web app deve mantenere SQLite locale persistente; se Drift seleziona soltanto storage in memoria deve fallire chiaramente. Ogni modifica web va verificata con build release, avvio HTTPS e persistenza dopo refresh.
- Gli aggiornamenti devono essere seamless: controllo non bloccante e limitato nel tempo, download interno all’app, progresso visibile, verifica SHA-256 e una sola conferma Android finale. Non reindirizzare normalmente l’utente a una pagina GitHub.
- Ogni canale deve conservare la propria linea di firma stabile. Google Play App
  Signing e APK diretto non sono intercambiabili in-place: non proporre l'APK
  GitHub a un dispositivo installato da Play. Il canale Play non si
  reintroduce senza una decisione esplicita dell'utente. Prima della pubblicazione
  verificare che CI, manifest, `versionCode`, hash, canale e firma siano coerenti.
- Non aggiungere polling frequente, timer non necessari, inizializzazioni pesanti all’avvio o query che caricano cronologie non visibili. Preferire lavoro differito, stream persistenti e query SQLite filtrate/indicizzate.
- Prima di rendere una release `latest`, verificare che la versione attualmente installata possa raggiungerla. Conservare un fallback universale soltanto quando serve a una transizione.

## Configurazione locale Mac / Galaxy S21

Questa configurazione riguarda la macchina di collaudo, non i requisiti dell’app
né della CI. Dal 19 novembre 2026 Tailscale è disinstallato: non esiste più un
endpoint remoto e non va riproposto. ADB sul Galaxy funziona via USB
autorizzata (seriale mostrato da `adb devices -l`; `make todo-test` lo usa da
solo) oppure via Debug wireless sulla stessa rete Wi-Fi del Mac. Specificare
sempre il target quando sono presenti più trasporti:

```sh
adb devices -l
adb -s <seriale-o-ip:porta> shell
```

Il LaunchAgent locale `local.s21-adb.reconnect` è spento dal 13 dicembre 2026
(plist in `~/Library/LaunchAgents/disabled/`); il comando `s21-adb` prova
ancora gli indirizzi Tailscale e fallisce con timeout: non indica un guasto
del telefono. Dopo reboot Android potrebbe servire riattivare `adb tcpip 5555` da
USB autorizzata o Debug wireless. Non configurare port forwarding o esposizione
Internet e non riavviare indiscriminatamente il server ADB condiviso.
Leggere `docs/operations/ADB_WIFI.md` per configurazione, limiti, recovery e
provenienza dei file locali. Non aggiungere MAC, codici di pairing o credenziali.

## Telecomando TV (H96 Remote)

Il telecomando del TV Box H96 Max, con la sezione Luce per la lampadina WiZ
(UDP locale), resta confinato in `android/h96remote`
(Java puro, senza dipendenze), nel ponte `H96RemoteChannel.java` e in
`lib/features/h96_remote/`, con punto di ingresso solo nelle icone di Oggi
(lampadina e telecomando), e flag `H96_REMOTE`. Non farlo dipendere dal dominio Todo, da SQLite o da
Supabase; nessun lavoro all'avvio o in background, nessun log del testo
digitato, solo rete locale. Procedura di rimozione ed estrazione in
`docs/architecture/H96_REMOTE.md`.

## Semble

Tutto il codice Semble sta in `lib/features/semble/` (dominio, servizi, UI),
con flag `SEMBLE`. Il resto dell'app, Calendario compreso, importa soltanto
`lib/features/semble/semble.dart`: un simbolo nuovo si espone lì, e
`make check` (`tools/check_feature_boundaries.py`) rifiuta ogni altro import.
Non rinominare le chiavi `semble_*` in `app_settings` né la voce del
Keystore; nessuna chiamata a Semble all'avvio o in background, salvo la
lettura dello storico mensile del lavoro privato (build 430), e nessuna
scrittura sul Semble reale nei test. Dettagli in
`docs/architecture/SEMBLE.md`.

## Modulo movimento e Amazfit

Dalla build 190 resta attivo solo il conteggio quotidiano dei passi del
telefono; GPS, Amazfit, Health Connect e diagnostica sono archiviati nel tag
`archive/movimento-completo-b189` (`docs/archive/MOVIMENTO.md`). Non
reintrodurli senza una decisione esplicita dell'utente; le regole sotto valgono
per il contapassi e per un eventuale ripristino.

- Il codice salute/movimento deve restare confinato in `android/runtracker` e
  nel suo sottile canale Flutter. Non mescolare database, permessi, log o sync
  con il dominio Todo o Supabase.
- Distinguere sempre: passi quotidiani del telefono, distanza quotidiana
  stimata, sessioni GPS esplicite e dati sportivi importati dall’orologio. Non
  presentarli come misure equivalenti o fonderli senza provenienza.
- Il GPS in foreground è ammesso soltanto durante una sessione avviata
  esplicitamente. Il conteggio quotidiano non deve mantenere GPS, BLE o polling
  continuo e deve rispettare i vincoli di batteria Android.
- Conservare timestamp UTC e data civile/fuso di attribuzione; gestire reboot,
  reset del contatore hardware, cambio di giorno e cambio di fuso senza creare
  passi negativi o doppi.
- Dati di posizione, attività e battito sono sensibili e solo locali per
  impostazione predefinita. Non inserirli nei log, nel repository o in
  Supabase; export e condivisione devono essere espliciti.
- L’integrazione Amazfit/Huami resta in sola lettura. Sono vietati firmware,
  reset e scritture rischiose. Non copiare codice Gadgetbridge AGPLv3 nel
  progetto MIT: continuare con implementazione indipendente oppure adottare
  AGPLv3 soltanto dopo una decisione esplicita e documentata.
