# Stato corrente

Aggiornato il 7 dicembre 2026. Solo esiti validi oggi; la cronologia delle
versioni è in [CHANGELOG](CHANGELOG.md), gli esiti più vecchi negli archivi in
fondo.

- 7 dicembre 2026, build 361 (2.145.0), **stabile pubblicata** da `main`
  (commit `e828bf5`, PR 25 unita) su conferma `PUBBLICA` dell'utente, prima
  release senza Google Play. Release
  [47735487240](https://github.com/gpmerola/deterministic-todo/actions/runs/47735487240)
  verde in ogni job. Disponibile: `release-info.json` Web e manifest Android
  `v2.145.0` riportano versione 2.145.0, build 361 e lo stesso commit; i
  quattro APK del manifest hanno SHA-256 uguale al digest degli asset
  pubblicati. Non installato né provato a schermo su alcun dispositivo: il
  Galaxy era senza ADB, quindi né Todo Test 2361 né l'APK stabile sono stati
  verificati sul telefono. Contenuto: rimossi cattura con AI (chiave, client e API per agenti restano),
  canale Google Play (archiviato in `docs/archive/GOOGLE_PLAY.md`) e voci
  separate di manutenzione, ora riunite in **Impostazioni → Manutenzione**.
  Sul server non esiste una funzione Todoist da eliminare: la migrazione
  `202608040002_todoist_import.sql` crea progetti, sezioni e funzioni di
  merge in uso. Le tre copie di sicurezza (locale settimanale, cloud, export
  JSON) restano tutte: scelta dell'utente riferita il 7 dicembre. `make check` verde con 779 test,
  `make check-generated` e `make check-flags-off` verdi. Prova a vuoto
  della release senza Play verde
  ([47732414754](https://github.com/gpmerola/deterministic-todo/actions/runs/47732414754)).
  Todo Test 2361 pubblicato sul manifest rolling: non installato né provato
  sul dispositivo (Galaxy senza ADB).
- 7 dicembre 2026, branch `agent/remove-unused`, build 360 (2.144.0), non
  stabile: rimossa l'importazione da Todoist con la relativa verifica (codice
  nel tag `archive/todoist-import-b359`); dati, schema e server invariati.
  `make check` verde con 789 test, `make check-generated` verde. Todo Test
  2360 pubblicato sul manifest rolling con `make todo-test` (Galaxy non
  collegato): non ancora installato né provato sul dispositivo. PR 25 aperta.
- 7 dicembre 2026, build 359 (2.143.0), **stabile pubblicata** da `main`
  (commit `0897582`, PR 21 unita): «Verifica ora» per l'integrità in Salute
  dati, actionlint e prova con Semble e Telecomando spenti in CI, prova a
  vuoto `PROVA` della release. Controlli: `make check` verde con 800 test,
  `make check-generated` e `make check-flags-off` verdi, CI Verify e
  actionlint verdi su `26440d1`, prova a vuoto verde due volte con tutti i
  job di pubblicazione saltati. Release
  [47725549592](https://github.com/gpmerola/deterministic-todo/actions/runs/47725549592)
  verde in ogni job. Disponibile: `release-info.json` Web e manifest Android
  `v2.143.0` riportano versione 2.143.0, build 359 e lo stesso commit; i
  quattro APK del manifest hanno SHA-256 uguale al digest degli asset
  pubblicati; Play ha accettato il bundle nel track interno. Installato e
  provato: solo Todo Test 2359 sul Galaxy via ADB, dati preservati (1318
  attività, 6 progetti), «Integrità del database» passata da «Non ancora
  verificata» a «Verificata il 7 dic, 00:45». Non provati su dispositivo:
  l'aggiornamento dell'APK diretto stabile e della build Play (sul Galaxy la
  build Play resta disabilitata), la Web pubblicata oltre a
  `release-info.json`.
- 6 dicembre 2026, branch `agent/audit-hardening`, build 358 (2.142.0), non
  ancora stabile, nessun cambiamento di comportamento salvo la riga «Funzioni
  del server» in Salute dati: storico degli schemi Drift 1–11 con test di
  migrazione, registro delle migrazioni Supabase (non applicato), sync come
  macchina a stati (`sync_machine.dart`), radice di composizione
  (`AppServices`), Semble in `lib/features/semble` con controllo dei confini.
  `make check` verde con 796 test, `make check-generated` verde. Todo Test
  2358 installato via ADB (USB) sul Galaxy con dati preservati e verificato a
  schermo: 1318 attività, 6 progetti, 0 modifiche in attesa, sync
  «Aggiornata», Salute dati mostra «Funzioni del server: Aggiornate (19
  migrazioni)» e «Ultima chiusura dell'app», pagina Semble e Calendario
  aperti senza errori (sola lettura). Build Web release compilata; prova
  sintetica di persistenza (`tools/web_persistence.mjs`, un giro): nessuna
  modifica persa alla chiusura normale; avvio Web a freddo circa 410 ms.
  Avvio Android, confronto nelle stesse condizioni fra il commit prima della
  radice di composizione (`096a403`) e quello corrente, stessa versione,
  installati uno dopo l'altro: a freddo mediana 310 ms prima (9 campioni,
  249–403) e 291 ms dopo (15 campioni, 184–448); ripresa mediana 76 ms prima
  e 75 ms dopo. Nessun peggioramento. I valori assoluti sono più alti di
  quelli della 357 (142–230 ms) perché il telefono era in stato termico 3
  con la batteria a 41,5 °C.
- 6 dicembre 2026, branch `agent/audit-hardening`, build 357 (2.141.0), non
  ancora stabile: gestori globali degli errori, «Ultima chiusura dell'app» in
  Salute dati, registrazione di classe e codice nei `catch` del Calendario,
  `PRAGMA quick_check` prima delle copie automatiche, orologio unico
  (`AppClock`) con test su tre fusi, versione di Flutter in `.flutter-version`,
  azioni fissate per SHA e Dependabot. `make check` verde con 735 test (più
  due ripetizioni complete con i fusi di New York e Sydney). Todo Test 2357
  installato via ADB (USB) sul Galaxy: dati intatti (1318 attività, 6
  progetti, 0 modifiche in attesa, sync «Aggiornata»), Salute dati mostra
  «Ultima chiusura dell'app: Aggiornamento dell'app», Calendario caricato
  senza errori, Semble letto (49 regole, 24 prenotazioni). Non verificato a
  schermo: la riga «Integrità del database», che compare solo dopo la
  prossima copia automatica (nessuna copia forzata sui dati reali). Avvio
  misurato con `tools/device_startup.py`: a freddo 142–230 ms, ripresa
  51–67 ms.
- Migrazioni Supabase del 6 dicembre 2026 applicate in produzione
  dall'utente, prima `202612060001_todo_cloud_backup_tiers.sql` (SHA-256
  `98e873cc188c4a484702eee0881667d220684310022d516b85995480470699fd`) poi
  `202612060002_schema_migrations.sql` (SHA-256 del file
  `28f1c35e3b051cbb8851d1c22dc28bd662675edc584750c6d64fd1951fbea600`).
  Verifica: il client 2358 legge dal registro 19 migrazioni, tutte con
  l'impronta attesa (6 dicembre, 23:32 ora locale). Da qui le copie nel cloud
  usano gli scaglioni 7 giornaliere, 4 settimanali, 6 mensili.
- Stabile: 2.139.0 / 354 (Web, APK diretti, Play interno), 1 dicembre 2026. Todo Test: 2354
  pubblicato sul manifest rolling (telefono non collegato via ADB). Backup giornaliero nel cloud Supabase
  (ultime 14 copie, ripristino da Impostazioni), migrazione applicata in
  produzione. Tailscale disinstallato: ADB solo via USB o Debug wireless.
- 30 novembre 2026: build 352 con preferenze condivise
  ([USER_PREFERENCES_SYNC](docs/architecture/USER_PREFERENCES_SYNC.md)).
  Migrazione `202611300001_user_preferences.sql` (SHA-256
  `9752dc3234ae97c766743c9f1636e3b04159d167644ad070e4ea26daf6302a47`) da
  applicata dall'utente nel SQL Editor di produzione il 30 novembre alle
  20:11 UTC («Success. No rows returned»). Prima sincronizzazione del
  Galaxy: 97 preferenze caricate (`preference_sync`, pushed=97).
- 24 novembre 2026, branch `agent/h96-remote`: telecomando TV H96 Max
  ([H96_REMOTE](docs/architecture/H96_REMOTE.md)). Todo Test 2336 installato
  via ADB (USB): schermata essenziale con scorciatoie app, icona in Oggi,
  crash all'uscita corretto. Abbinamento e comandi Wi-Fi provati sul Galaxy
  con la 332–333 («molto migliorato»); Bluetooth provato e scartato (il box
  non accetta l'abbinamento). Link delle scorciatoie da confermare a vista.
  `semble_fallback_test.dart` dipendeva dalla data reale: corretto nella 344.
  Build 2337: icona ✨ tolta dalla barra e Impostazioni snellite, installata
  via ADB e controllata a schermo. Build 2338–2340: luce WiZ in LAN (l'utente
  conferma che funziona), icona lampadina in Oggi e «Apri WiZ» fuori casa
  (verificato in rete mobile). Build 2341 (meno testo in Stima, backup,
  storico, account) pubblicata sul manifest rolling, non controllata a
  schermo: il Galaxy non era collegato via ADB. Build 2342–2344 installate
  via ADB: Impostazioni essenziali, riapertura senza attese, fuso discreto
  («UTC») e «Ultima riapertura» in Salute dati (873 ms misurati a schermo);
  `make check` completamente verde.
- 2 novembre 2026: nuova chiave API Semble inserita in Todo Test e accettata
  (Impostazioni → Semble sul Galaxy: 36 regole dal 26 ottobre al 2 febbraio,
  20 prenotazioni nelle prossime 4 settimane). La chiave precedente era
  rifiutata dal 30 ottobre; link iCal e calendario Google «Semble» restano
  come riserva. Blocchi (scrittura) e sedi non verificati.
- Galaxy S21: Todo Test (`.dev`) è il solo client operativo; la build Play
  121 resta installata ma `disabled-user`.
- Voci aperte e collaudi con l'utente: [TODO_NEXT](TODO_NEXT.md).

## Release stabile 2.139.0 / 354: Calendario mese per mese, 1 dicembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 15:02
UTC). `make check` verde; `main` in fast-forward a
`a0f350a8fb64da5cad0816bc5cec751c23ee143a`. Prima release con la pipeline
nuova: run
[46675399497](https://github.com/gpmerola/deterministic-todo/actions/runs/46675399497)
riuscito al primo tentativo in 8,1 minuti (verifica e test JVM 4,4, bundle
Play 6,1, APK diretti 6,9, pubblicazione circa 1), contro circa 11 prima.
Nessun download SQLite ritentato. Cache Gradle e pub ancora fredde su `main`
(le cache dei branch `agent/*` non sono visibili da `main`): le prove a vuoto
a cache calda stavano sotto i 5 minuti. Web `release-info.json` 2.139.0 /
354 con lo stesso commit; release v2.139.0 latest; Play interno caricato,
propagazione non verificata.

## Release stabile 2.138.0 / 353: eventi evidenziati, 1 dicembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 11:24
UTC). `make check` verde; `main` in fast-forward a
`36c4ce3673d8bf3ebed796c4ffd75b584ac2e74f`
([PR 16](https://github.com/gpmerola/deterministic-todo/pull/16)). Run
[46636245595](https://github.com/gpmerola/deterministic-todo/actions/runs/46636245595):
al primo tentativo `build-android` si è fermato sul controllo di integrità
dell'hook `sqlite3` 3.5.2 (`libsqlite3.x64.android.so` scaricato con hash
diverso dall'atteso); l'asset su GitHub e la copia locale hanno l'hash atteso
`949965f0…`, quindi download corrotto sul runner. Rilanciati solo i job
falliti: tutti riusciti. Web `release-info.json` 2.138.0 / 353 con lo stesso
commit;
[release v2.138.0](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.138.0)
latest con quattro APK, bundle e manifest. Play interno: 353 caricata,
propagazione non verificata.

## Release stabile 2.137.0 / 352: preferenze condivise, 30 novembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 20:14
UTC), dopo l'applicazione della migrazione `202611300001_user_preferences.sql`.
`make check` verde; `main` in fast-forward a
`b72f566b536eb19398829bd606e19115ecdd0ff3`
([PR 15](https://github.com/gpmerola/deterministic-todo/pull/15)). Run
[46504108319](https://github.com/gpmerola/deterministic-todo/actions/runs/46504108319)
riuscito. Web `release-info.json` riporta 2.137.0 / 352 con lo stesso commit;
[release v2.137.0](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.137.0)
latest con quattro APK, bundle e manifest. Play interno: 352 caricata,
propagazione non verificata. Prova incrociata telefono ↔ Web da fare con
l'utente.

## Release stabile 2.136.1 / 351: leggibilità, date relative, link corti, 29 novembre 2026

Pubblicazione chiesta dall'utente («ok vai e poi pubblica», 21:36 UTC) dopo
la conferma PUBBLICA del pomeriggio sulla stessa serie di modifiche.
`make check` verde; `main` in fast-forward a
`7813308169b752127df9a136b8fcc654c125e811`
([PR 14](https://github.com/gpmerola/deterministic-todo/pull/14)). Run
[46313482211](https://github.com/gpmerola/deterministic-todo/actions/runs/46313482211)
riuscito. Web `release-info.json` riporta 2.136.1 / 351 con lo stesso commit;
[release v2.136.1](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.136.1)
latest con quattro APK, bundle e manifest. Play interno: 351 caricata,
propagazione non verificata. Contenuto nel [CHANGELOG](CHANGELOG.md) (build
349–351). Build 351 installata via ADB; l'icona «Vai a data» verificata dai
test, non a schermo (telefono bloccato).

## Release stabile 2.135.4 / 348: righe, account, editor e download parallelo, 29 novembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 12:42
UTC). `make check` verde; `main` in fast-forward a
`0bba8daaafbe44e90c752db76e3a95e68e915be2`
([PR 13](https://github.com/gpmerola/deterministic-todo/pull/13)). Run
[46263732017](https://github.com/gpmerola/deterministic-todo/actions/runs/46263732017)
riuscito in tutti gli otto job. Web `release-info.json` riporta 2.135.4 / 348
con lo stesso commit;
[release v2.135.4](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.135.4)
latest con quattro APK, bundle e manifest. Play interno: 348 caricata dal
workflow, propagazione non verificata. Contenuto nel [CHANGELOG](CHANGELOG.md)
(build 345–348).

## Release stabile 2.135.0 / 344: telecomando, luce e Impostazioni essenziali, 28 novembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 15:39
UTC). `main` in fast-forward a `f29f8b30f06daedf6934633fdf22ae98809122cb`
([PR 12](https://github.com/gpmerola/deterministic-todo/pull/12)). Run
[46161043921](https://github.com/gpmerola/deterministic-todo/actions/runs/46161043921)
riuscito in tutti gli otto job. Web `release-info.json` riporta 2.135.0 / 344
con lo stesso commit;
[release v2.135.0](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.135.0)
latest con quattro APK, bundle e manifest. Play interno: 344 caricata dal
workflow, propagazione non verificata. Contenuto rispetto alla 330 nel
[CHANGELOG](CHANGELOG.md) (build 331–344).

## Release stabile 2.130.0 / 330: backup nel cloud, 19 novembre 2026

`main` in fast-forward a `02388a0ba5f10bccc1748805a4ef4aa9d45669f9`
([PR 11](https://github.com/gpmerola/deterministic-todo/pull/11)). Run
[44544776040](https://github.com/gpmerola/deterministic-todo/actions/runs/44544776040)
riuscito in tutti gli otto job. Web `release-info.json` e manifest APK
riportano 2.130.0 / 330 con lo stesso commit;
[release v2.130.0](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.130.0)
latest con quattro APK, bundle e manifest. Play interno: 330 caricata dal
workflow, propagazione non verificata.

Chiesto dall'utente con «Sì, procedi» al backup automatico su Supabase
(modifica del database di produzione). Branch `agent/cloud-backup`. Copia
giornaliera del backup JSON 2 nell'account (ultime 14, solo se cambiata),
ripristino da Impostazioni con anteprima e conferma;
[contratto](docs/architecture/TODO_BACKUP_AND_LIFECYCLE.md#backup-nel-cloud-android-con-account-build-330).
Migrazione additiva `202611190001_todo_cloud_backups.sql` (SHA-256
`e6590e8797bf091efd5b677598040cdaca25aa9ebca3a4a9f7834d04905fedc6`, nessun
drop o alter su oggetti esistenti, verificato da
`tools/sql-tests/todo_cloud_backups.mjs`) applicata dall'utente nel SQL Editor
di produzione il 19 novembre 2026 alle 14:26 UTC: «Success. No rows returned».
Superati `make check-generated` e `make check` (673 test Flutter, 3 saltati,
SQL incluso il nuovo test). Todo Test 2330 installato via USB, dati
conservati: dopo il ritorno in primo piano la prima copia è arrivata nel
cloud alle 14:30 (966 KB non compressi, da questo dispositivo). Anteprima di
ripristino dell'ultima copia aperta e annullata: 1134 attività invariate,
nessuna da aggiungere o aggiornare; nessuna attività di prova scritta.

## Release stabile 2.129.0 / 329: ritardo misurato onestamente, 19 novembre 2026

Pubblicazione chiesta dall'utente («fai tutto poi pubblish e push», messaggio
delle 11:09 UTC). `main` in fast-forward a
`4df9759b7abeffe64c2c9f188930580fef25a2a5`
([PR 10](https://github.com/gpmerola/deterministic-todo/pull/10)). Run
[44513008359](https://github.com/gpmerola/deterministic-todo/actions/runs/44513008359)
riuscito in tutti gli otto job. Web `release-info.json` e manifest APK
riportano 2.129.0 / 329 con lo stesso commit;
[release v2.129.0](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.129.0)
latest con quattro APK, bundle e manifest. Play interno: 329 caricata dal
workflow, propagazione non verificata. Superati `make check-generated` e
`make check` (667 test Flutter, 3 saltati). Todo Test 2329 installato via USB:
provider `healthy`, Realtime `subscribed`, nuovi campi presenti; la
distinzione su una modifica reale non è ancora stata osservata.

Branch `agent/sync-latency-reopen`, da `main`. Salute dati separa le modifiche
arrivate con l'app aperta da quelle trovate alla riapertura; campi
`reopen_count`/`reopen_median_ms` nell'evento e nel provider ADB. Tailscale
disinstallato dall'utente: AGENTS.md e
[ADB_WIFI](docs/operations/ADB_WIFI.md) indicano ora solo USB e Debug wireless.

## Release stabile 2.128.0 / 328: Sincronizzazione più pronta, 19 novembre 2026

Pubblicazione chiesta dall'utente dopo la verifica («poi pubblica e pusha»,
messaggio delle 10:41 UTC). `main` in fast-forward a
`73b94370d2950b4a13b33d42c857d161d25d7137` (PR 9 e commit di documentazione
della 2.127.0 da `agent/semble-fallback`). Run
[44508645433](https://github.com/gpmerola/deterministic-todo/actions/runs/44508645433)
riuscito in tutti gli otto job.

- Web: `release-info.json` 2.128.0 / 328 con lo stesso commit.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.128.0):
  `v2.128.0` latest, quattro APK più bundle e manifest con gli stessi
  identificativi.
- Google Play interno: 328 caricata dal workflow; propagazione non verificata.

Branch `agent/sync-fast-recovery`, da `main`. Finestra di recupero rapido di
20 s (retry ogni 1 s) dopo ripresa, cambio di rete e avvio; «tira giù per
aggiornare» sulle liste attività; stato «Live» del canale Realtime in
Impostazioni e Salute dati; evento `remote_change_latency` e campi
`remote_latency_*` nel provider ADB. Contratto in
[TODO_SYNC_AND_HISTORY](docs/architecture/TODO_SYNC_AND_HISTORY.md), PR #9.

Superati `make check-generated` e `make check` (665 test Flutter, 3 saltati).
`make todo-test`: Todo Test 2.128.0 / 2328 installato via ADB sul Galaxy
senza perdita di dati e aperto.

Collaudo sul Galaxy (ADB via USB, 19 novembre, senza leggere contenuti dal
provider): l'utente ha modificato un'attività dal Web e ha visto 3.562 ms in
Salute dati. Il provider riporta `remote_latency_path=full`, un campione:
la modifica è arrivata con il controllo completo alla ripresa dell'app
(ferma dalle 10:36:18, ripresa alle 10:40:58; canale `subscribed` alle
10:40:57,66, misura alle 10:40:57,87, controllo concluso alle 10:40:58,12).
Quei 3,5 s comprendono quindi il tempo in cui l'app era chiusa, non un ritardo
della sincronizzazione, che a ripresa ha impiegato circa mezzo secondo.
Orologio del Galaxy avanti di circa 0,3 s rispetto al Mac. Riga «Live ·
aggiornato X fa» visibile in Impostazioni e Salute dati; «tira giù» in Oggi
ha avviato un controllo (una richiesta, 1.038 ms). Il percorso Realtime con
l'app aperta non è ancora stato misurato su modifica reale.

## Release stabile 2.127.0 / 327: Routine serale, 11 novembre 2026

Pubblicazione e fast-forward di `main` confermati esplicitamente dall'utente.
Commit sorgente `814562a43e99420bef49c5285188ffc1d08e9ec5`,
[PR 7](https://github.com/gpmerola/deterministic-todo/pull/7) integrata.
Run [43047387138](https://github.com/gpmerola/deterministic-todo/actions/runs/43047387138)
riuscito in tutti gli otto job. Web HTTPS e manifest APK confermano versione,
build e commit; la verifica CI conferma parità e hash degli asset.
[Release v2.127.0](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.127.0)
con APK separati per ABI, fallback universale e bundle. Play interno ha accettato
la build 327; propagazione al singolo tester non verificata.

Todo Test consegnato con `make todo-test` sul manifest rolling e poi dalla
pipeline rapida [43047101602](https://github.com/gpmerola/deterministic-todo/actions/runs/43047101602),
riuscita. Manifest dev verificato con build 327 e lo stesso commit sorgente.
Galaxy non raggiungibile tramite `s21-adb` (timeout su entrambi i trasporti):
installazione e collaudo fisico ancora da eseguire.

Superati `make check-generated`, `make check` (652 test Flutter, 3 saltati),
formattazione, controllo dei segreti nei file modificati e build Web release.
CI Verify [43047163833](https://github.com/gpmerola/deterministic-todo/actions/runs/43047163833)
riuscita. In Chrome con profilo temporaneo, rete limitata e dati sintetici:
creazione/modifica persistono dopo chiusura normale e forzata; sul sito HTTPS
pubblicato spunta, raggruppamento, espansione, riapertura di Chrome e refresh
conservano la routine. Nessun account o dato reale usato nel collaudo.

Il caricamento iniziale delle preferenze mostra un indicatore; i test UI
attendono la lettura asincrona. Preferenza locale per attività/serie, inclusa
nel backup JSON; nessuna modifica allo schema. Contratto in
[TODO_PLANNING_MODEL](docs/architecture/TODO_PLANNING_MODEL.md).

## Release stabile 2.126.0 / 326 — 7 novembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 15:55
UTC). `main` in fast-forward a `a811d3faf1c37acede76d5bef12f9d4dfa82da4c`,
run [42388757676](https://github.com/gpmerola/deterministic-todo/actions/runs/42388757676)
verde in tutti gli otto job.

- Web: `release-info.json` 2.126.0 / 326 con lo stesso commit.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.126.0):
  `v2.126.0` `Latest`, quattro APK più bundle e manifest.
- Google Play interno: 326 caricata dal workflow; propagazione non verificata.
- Contenuto rispetto alla 325: Semble nel browser con chiave salvata solo nel
  browser. Provato su build web locale con chiave sintetica (salvataggio,
  maschera, nessun testo in chiaro nel browser); non con la chiave reale.

## Release stabile 2.125.2 / 325 — 7 novembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 15:31
UTC). `main` in fast-forward a `7d1e029024e043878da466537a4e69fb307f04d3`,
run [42386834411](https://github.com/gpmerola/deterministic-todo/actions/runs/42386834411)
verde in tutti gli otto job.

- Web: `release-info.json` 2.125.2 / 325 con lo stesso commit.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.125.2):
  `v2.125.2` `Latest`, quattro APK più bundle e manifest.
- Google Play interno: 325 caricata dal workflow; propagazione non verificata.
- Contenuto rispetto alla 324: descrizioni più lunghe e link conservati
  quando la tastiera riscrive la parola (vedi `CHANGELOG.md`). Collaudo sul
  Galaxy non ancora eseguito: ADB non raggiungibile il 7 novembre.

## Release stabile 2.125.1 / 324 — 6 novembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 16:07
UTC). Primo tentativo con 2.125.0 / 323, run
[42249404244](https://github.com/gpmerola/deterministic-todo/actions/runs/42249404244):
Play interno ha accettato la 323, poi `deploy-web` è scaduto su GitHub Pages
(`updating_pages` per 10 minuti, deploy annullato); APK diretti non
pubblicati. Il rerun dei job falliti è stato annullato da Pages perché lo
stesso commit era già stato annullato. Ripartito, come da runbook, con
2.125.1 / 324 senza modifiche funzionali: `main` in fast-forward a
`d6faa65b7687b06c75e7d8f145d5028abb6661b7`, run
[42252890175](https://github.com/gpmerola/deterministic-todo/actions/runs/42252890175)
verde in tutti gli otto job.

- Web: `release-info.json` 2.125.1 / 324 con lo stesso commit.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.125.1):
  `v2.125.1` `Latest`; manifest con quattro APK e SHA-256 identici ai
  digest degli asset.
- Google Play interno: 323 e poi 324 accettate; propagazione non verificata.
- Contenuto rispetto alla 321: bordo ambra tolto stabile (322),
  disponibilità e blocchi singoli Semble dall'app (323).

## Release stabile 2.124.3 / 321 — 3 novembre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 11:19
UTC). `main` avanzato in fast-forward, senza riscritture, al commit
`00d34864b15d43bc8c85ce78967e37975cd86c61` di `agent/semble-fallback`
(build 312–321: riserva Semble senza chiave, link iCal, blocchi
rimovibili, slot liberi, Stima dei mesi passati, barra Calendario di Oggi
compatta). Run coordinato
[41627024636](https://github.com/gpmerola/deterministic-todo/actions/runs/41627024636)
verde in tutti gli otto job.

- [Web](https://gpmerola.github.io/deterministic-todo/): `release-info.json`
  2.124.3 / 321 con lo stesso commit.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.124.3):
  `v2.124.3` `Latest`; manifest con quattro APK e SHA-256 identici ai
  digest degli asset.
- Google Play: `publish-google-play` riuscito (track `internal`);
  propagazione non verificata. Il Galaxy usa Todo Test 2321.

## Release stabile 2.121.2 / 311 — 25 ottobre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 17:08
UTC). `main` avanzato in fast-forward, senza riscritture, al commit
`29c580c33ff3f789b6d61a845d63b304badd060b` di
`agent/storage-calendar-hardening` (build 309–311). Run coordinato
[40215087202](https://github.com/gpmerola/deterministic-todo/actions/runs/40215087202)
verde in tutti gli otto job.

- [Web](https://gpmerola.github.io/deterministic-todo/): `release-info.json`
  2.121.2 / 311 con lo stesso commit. Profilo Chrome usa e getta, rete
  limitata al sito e a CanvasKit: completa → Annulla → completa di nuovo
  lascia una sola occorrenza il giorno dopo.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.121.2):
  `v2.121.2` `latest`, non prerelease; manifest con quattro APK e SHA-256
  identici ai digest degli asset.
- Google Play: `publish-google-play` riuscito (track `internal`);
  propagazione non verificata.
- Galaxy: Todo Test 2311 già installata; nessun APK dell'updater presente,
  nessun nuovo tentativo del Calendario, spazio libero 142.795.240 KB.

## Build 311 — nessun doppione dal Cestino dopo Annulla (25 ottobre 2026)

`watchTrash` esclude un'occorrenza aperta cancellata quando la serie ha
un'altra occorrenza aperta (la copia lasciata dall'Annulla); `restore`
rifiuta lo stesso caso con un messaggio. Test in `test/database_test.dart`,
che fallisce senza la correzione. `make check-generated` e `make check`
verdi (618 test, 3 saltati). `make todo-test`: Todo Test 2.121.2 / 2311 via
ADB USB, dati conservati, sync con build 2311, Realtime `subscribed`, coda
vuota, nessun nuovo tentativo del Calendario. Suite
`integration_test/todo_validation_test.dart` sul Galaxy: 40 passati, 1
saltato, nessun overflow (un primo avvio si era interrotto per una
connessione del tool di test persa, senza crash dell'app). Indietro
predittivo verificato in sola lettura su Todo Test: dettaglio evento e foglio
Backup del Calendario si chiudono restando nel Calendario. Nessuna release
stabile.

## Build 309–310 — spazio, Calendario in background, manifest (25 ottobre 2026)

Analisi ADB in sola lettura: Todo Test occupava 1,46 GB di dati con un APK da
24 MB. Causa confermata sul Galaxy: l'updater conservava ogni APK scaricato.
La pulizia (`DownloadedApkCleanup`) ha cancellato 1.416.241.004 byte al primo
avvio della 309 e altri 68.149.090 byte di APK con il nome di agosto nella
310: totale 1.484.390.094 byte, nessun APK rimasto. Spazio libero del
telefono da 141.111.176 KB a 142.828.440 KB (`dumpsys diskstats`; il valore
per app è in cache e si aggiorna una volta al giorno).

Calendario in background: il 25 ottobre il contatore dei fallimenti era a 2
con nuovo tentativo a 8 minuti e tre job avviati nello stesso istante.
Ipotesi corretta nella 309: `AgendaMirror.upload()` rispondeva `false` se un
altro invio era in corso. Ora aspetta e ripete; i job con la stessa impronta
del calendario si uniscono (`agenda_bg_joined_runs` già a 1 dopo
l'installazione) e i motivi dei nuovi tentativi sono registrati senza
contenuti. Primo controllo dopo la 310: nessun nuovo tentativo, contatore a 0.
Voce di osservazione in [TODO_NEXT](TODO_NEXT.md).

Manifest: tolti `INSTALL_PACKAGES`, `WRITE_EXTERNAL_STORAGE`,
`ACCESS_WIFI_STATE`. Indietro predittivo attivo: sequenza a freddo (composer,
editor, Esc, schede, Impostazioni, uscita dalla radice) identica con e senza,
due giri ciascuna, sul pacchetto di validazione. Non provati con questo
confronto: editor eventi e foglio backup del Calendario (assenti nel
pacchetto di validazione).

`make check-generated` e `make check` verdi (617 test, 3 saltati); test JVM
`DownloadedApkCleanupTest` e `AgendaBackgroundTest` verdi. `make todo-test`:
Todo Test 2.121.1 / 2310 installata via ADB USB, dati conservati, sync con
build 2310, Realtime `subscribed`, coda vuota, logcat senza errori. Nessuna
release stabile.

## Release stabile 2.120.1 / 308 — 25 ottobre 2026

Pubblicazione autorizzata con `PUBBLICA` (messaggio dell'utente delle 15:36
UTC). `main` avanzato in fast-forward, senza riscritture, al commit
`2d495ad8c4f075f60317809496d6c8d908bf4af7` di `agent/lighter-docs-device-test`
(contiene tutta `agent/semble-availability`, PR #6). Run coordinato
[40207768802](https://github.com/gpmerola/deterministic-todo/actions/runs/40207768802)
verde in tutti gli otto job.

- [Web](https://gpmerola.github.io/deterministic-todo/): `release-info.json`
  2.120.1 / 308 con lo stesso commit. Profilo Chrome usa e getta, rete
  limitata al sito e a CanvasKit, attività sintetica: completa → Annulla →
  completa di nuovo lascia una sola occorrenza il giorno dopo in Prossime.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.120.1):
  `v2.120.1` `latest`, non prerelease; manifest con quattro APK e SHA-256
  identici ai digest degli asset.
- Google Play: `publish-google-play` riuscito (track `internal`);
  propagazione non verificata.
- Galaxy: Todo Test 2308 già installata via ADB USB.

## Build 308 — ricorrenti dopo Annulla e collaudo del 25 ottobre

Difetto trovato nel collaudo sul Galaxy (pacchetto `.dev.validation`, dati
sintetici): completa → Annulla → completa di nuovo lasciava la prossima
occorrenza come tombstone, perché `_insertOccurrence` usa `insertOrIgnore`
sull'ID deterministico. Ora un tombstone con quella chiave viene ripristinato
con patch Lamport; test in `test/database_test.dart`.
Verificata anche sul Galaxy nel pacchetto di validazione ricompilato.
`make check-generated` e `make check` verdi (614 test, 3 saltati). `make
todo-test`: Todo Test 2.120.1 / 2308 installata via ADB USB, dati
conservati, primo ciclo sync riuscito con build 2308, Realtime `subscribed`,
coda vuota. Nessuna release stabile.

Collaudo dello stesso giorno: suite `integration_test/todo_validation_test.dart`
sul Galaxy 40 passati, 1 saltato (prima della correzione del test falliva per
la tastiera reale su vista finta 400×800). Todo Test 2307 in sola lettura:
avvio a freddo 199–408 ms e a caldo 69–73 ms (`am start -W`), Oggi, Prossime,
Progetti, Calendario 3 giorni/Settimana/2 e 4 settimane, ricerca,
Impostazioni e ritorno da background senza eccezioni né overflow in logcat;
sync `healthy`, Realtime `subscribed`, coda vuota. Non provati per non
modificare impostazioni di sistema: rotazione, testo grande, modalità aereo.

## Build 307 — inviti senza risposta e bordo ambra per singolo evento (in collaudo)

Il 4 novembre un invito Teams non accettato in una disponibilità
straordinaria 10:00–16:45 non aveva bordo: `sembleOverlaps` usava
`agendaBusyMinutes`, che esclude `unanswered`. Ora
`agendaBusyMinutes(unanswered: true)` per bordo e notifica; le fasce libere
restano come prima. Eccezioni a mano: `sembleOverlapKey` (instanceId|inizio)
→ fine, in `SembleSettings.ignoredOverlaps` (Keystore, scadono a fine
evento), lette da `SembleLayer` e da `SembleConflicts`. Voci nel menu ⋯
della scheda. ADB dal Mac ancora irraggiungibile (porta 5555 rifiutata).

## Build 306 — notifica verso il blocco, intestazione e Impostazioni (in collaudo)

La notifica dei conflitti mette nell'intent solo l'inizio del primo evento e
se è unico (`CalendarLaunchRequest`, extra `semble_event_start`/`_single`);
`consumeLaunch` restituisce false, true o `{start, single}` e
`AgendaView.launch` apre la scheda dell'evento (dopo `SembleLayer.refresh`,
così «Blocca in Semble» c'è) o il giorno. Intestazione senza Oggi né
contatore; Impostazioni in sezioni. Refactoring: viste Mese/Elenco/3
settimane e `agenda_list_widgets.dart` eliminati, `AgendaViewMode.parse`,
loader senza giorni, `semble_service.dart` diviso (barrel), `semble_time.dart`,
`AgendaEntry.copyWith`, `NotificationLedger.java`. Da provare sul Galaxy.

## Build 305 — controllo Semble anche all'uscita dall'app (collaudata: la notifica arriva)

L'utente ha creato «Test» e non ha avuto notifica: probabilmente creato in
Todo in primo piano, dove il controllo salta, e nessun altro trigger era
seguito. Ora `didChangeAppLifecycleState` lancia `SembleConflicts.check()`
alla prima transizione in background (insieme allo snapshot). ADB non
raggiungibile al momento: diagnosi sul telefono non fatta.

## Build 304 — notifica per eventi in orario Semble

`SembleConflicts.check` gira con il refresh dei promemoria (trigger del
provider calendario e job giornaliero di `AgendaReminderJob`), headless o
nell'engine dell'app se non è in primo piano. Regole dalla cache
`SembleSettings.saveRules` (Keystore, scritta a ogni lettura riuscita),
`sembleConflicts` sui prossimi 14 giorni, `notifySembleConflicts` →
`AgendaSembleConflicts.java` (canale `calendar_semble_conflicts`, registro
di hash con scadenza). Limite: richiede i promemoria del Calendario attivi.
Da provare sul Galaxy creando un evento in una fascia da un'altra app.

## Build 303 — proposta di blocco alla creazione, visite annullate

Dopo `create()` un evento con `_canSembleBlock` mostra lo snackbar
`agenda-offer-semble-block` con l'azione che chiama
`perform(sembleBlock)`. `sembleAdjustEntries(now:)` aggiunge le prenotazioni
cancellate non ancora finite come `sembleCancelledPrefix` («Annullata ·
tipo»), escluse da occupato, gruppi e conflitti. Prossimo passo richiesto:
notifica per gli eventi arrivati in background in orario prenotabile.

## Build 302 — bordo ambra solo sugli eventi non finiti

`sembleOverlaps(now:)`: `SembleLayer.overlapsFor` esclude gli eventi già
finiti. Da provare sul Galaxy.

## Build 301 — blocco dagli eventi ambra, niente barretta

Pulsante «Blocca in Semble» nella scheda degli eventi ambra (intero
orario dell'evento) e rimozione di `AgendaSembleStrip` dalle griglie. Da
provare sul Galaxy.

## Build 300 — ritocchi Semble (pubblicata su Todo Test)

Richieste dell'utente del 23 ottobre: tocco sui gruppi nelle griglie apre
il giorno (`CalendarVisitGroup.onTap`); blocco sempre `other` senza
`comment`; snackbar con `persist: false`; `SembleLayer.overlapsFor` /
`sembleOverlaps` per il bordo ambra sugli eventi non visite in orario
prenotabile; `SemblePalette` verde per visite (colore del calendario
Semble), disponibilità e indisponibilità. Da provare sul Galaxy; il primo
blocco reale conferma che Semble accetta l'assenza di commento.

## Build 299 — Calendario più semplice (pubblicata su Todo Test)

Su richiesta dell'utente: viste ridotte a 4 settimane, 2 settimane,
Settimana, 3 giorni (migrazione una tantum alla chiave v4), Assistente nel
menu Altro, azioni secondarie della scheda evento sotto «⋯», campi
secondari del nuovo evento sotto «Altre opzioni». Dettagli in
`docs/architecture/AGENDA.md`. Da provare sul Galaxy.

## Build 298 — blocco Semble più semplice (pubblicata su Todo Test)

L'utente non trovava l'icona della build 297. Il nuovo evento ha un
`SegmentedButton` «Evento | Blocco Semble»; in modalità blocco il modulo
mostra solo giorno, orari e tipi (4 rapidi più «Altri tipi») e «Blocca»
chiama `createSembleBlock` direttamente (la scheda di conferma è stata
tolta: il tocco su «Blocca» è la conferma esplicita). Errori Semble
mostrati nel modulo. Da provare sul Galaxy.

## Build 297 — blocchi Semble dal Calendario

Richiesta dell'utente del 23 ottobre 2026 («un metodo veloce e comodo per
aggiungere indisponibilità su Semble»). `SembleClient.createUnavailability`
e `deleteUnavailability` (solo l'id appena creato, per «Annulla»); scheda
`showSembleBlockSheet` aperta dall'icona del nuovo evento quando
`SembleLayer.canBlock`; ID stanza in Impostazioni. Test con fusi UTC, Londra
e Roma; da provare sul Galaxy.
## Prova di scrittura Semble — 23 ottobre 2026

Su richiesta esplicita dell'utente, dal Mac: una sola indisponibilità di
prova (23/10/2026, 23:00–23:15 ora di Londra, tipo `other`, commento di test,
stanza `6a5116a7c2ac13bafdfe9cf1`) creata con `createAvailability`, riletta
con `availabilityRule` e cancellata con `deleteAvailability`; la rilettura
finale risponde «not found». Prima verificato che nessuna regola né
prenotazione occupasse la fascia. La chiave **può scrivere** disponibilità.
Per un solo giorno senza ricorrenza `endDate` va omesso (altrimenti l'API
rifiuta). `createdAt` è un vero UTC, mentre `start`/`end` delle prenotazioni
sono ora di Londra con `Z`. L'app non scrive verso Semble.
## Build 296 — Semble in ora legale, solare e in Italia

Cifre dell'API lette come Europe/London (`londonWallClock`, regole BST) e
convertite nel fuso del telefono; disponibilità spostate con
`sembleZoneShift`. Test superati con `TZ` UTC, Europe/London ed Europe/Rome,
compresi i giorni del cambio d'ora del 25 ottobre 2026 e del 28 marzo 2027.

## Build 295 — orari API come ora di Londra

Lo screenshot di Semble dell'utente del 23 ottobre 2026 (visite alle 10:00,
10:30, 11:00, linea dell'ora alle 11:3x BST) e l'API (`10:00:00.000Z`, …)
mostrano che la `Z` dell'API è l'ora di Londra: le build 291–294 erano
sbagliate e il calendario iCal era giusto. Tolto lo spostamento, cifre lette
come ora locale; durata delle visite dal titolo (pausa di 15 minuti esclusa).
Test superati su Linux anche con `TZ=Europe/London`; da provare sul Galaxy.

## Build 294 — spostamento per giornata

Il 23 ottobre 2026 l'utente ha segnalato visite non coincidenti con Semble:
con prenotazioni alle 11:00, 11:30 e 12:00 le copie iCal (10:00, 10:30, 11:00)
cadevano su un'altra prenotazione e il controllo per singola visita le
lasciava ferme. Ora si decide per giornata (test con la giornata reale, solo
orari). Da provare sul Galaxy.

## Build 293 — stima dalle prenotazioni Semble

La Stima lavoro privato usa le prenotazioni del mese come fonte delle visite
Semble (`estimateWithSembleBookings`). Classificatore verificato sui tipi
reali in inglese («Follow-up Consultation (15 min)», «Initial Consultation
(Adult) (60 min)», «… - 30 min (PLE)», «… - Insurance»). Test superati su
Linux anche con `TZ=Europe/London`; da confrontare sul Galaxy con Semble.

## Build 292 — visite iCal Semble riportate all'ora giusta

Lettura dal Mac del 22 ottobre 2026 (solo orari e tipo di visita): le
prenotazioni API sono corrette in UTC con `Z`, mentre le copie iCal nel
calendario del telefono sono un'ora prima in BST. Nelle build 289–291 le copie
dirette (titoli in inglese) erano all'ora giusta e quelle iCal (titoli in
italiano) no. Ora l'Agenda sposta solo in visualizzazione le visite del
calendario Semble che coincidono con una prenotazione spostata dello scarto
UTC. Test superati su Linux anche con `TZ=Europe/London`; da provare sul
Galaxy.

## Build 291 — orari Semble in UTC

Lo screenshot dell'utente del 22 ottobre 2026 mostrava le copie dirette
un'ora prima delle visite iCal: Semble manda `start`/`end` in UTC senza `Z`.
Ora un orario senza fuso è letto come UTC. Test superati su Linux; da
provare sul Galaxy.

## Build 290 — niente doppioni Semble

Nella 289 le prenotazioni dirette comparivano accanto alla copia iCal
(segnalato dall'utente il 22 ottobre 2026). Ora le nasconde qualsiasi
evento con orario nello stesso minuto. Test superati su Linux; da provare
sul Galaxy.

## Build 289 — prenotazioni Semble dirette nel Calendario

Le prenotazioni con il proprio cognome da ieri a 4 settimane compaiono nel
Calendario dall'API e spariscono quando la copia iCal inizia nello stesso
minuto. `flutter analyze` e `flutter test` superati su Linux; da provare sul
Galaxy dopo aver scritto il cognome in Impostazioni → Semble.

## Build 288 — DNA e cancellazioni da Semble nella stima

Esplorazione dell'API Semble dal Mac il 22 ottobre 2026, con chiave in
`~/.semble_api_key` e risultati solo in `temp/semble_api/` (ignorata da git):
query `bookings` per intervallo di date senza filtro per medico; `doctor`
vietato (`settingsSeeUsers`), `doctorName` leggibile; nessuno stato di
presenza, ma `bookingJourney` con `arrived`, `consultation`, `departed`,
`dna` (date ISO in UTC); la chiave può leggere anche i pazienti collegati,
che l'app non seleziona mai. Prova di scrittura innocua:
`deleteAvailability` con ID tutto zeri ha risposto «not found», non
FORBIDDEN, quindi la chiave va considerata capace di scrivere disponibilità.
`flutter analyze` e `flutter test` superati su Linux; da provare sul Galaxy.

## Build 287 — verde Semble solo sugli spazi liberi

Le fasce e la barretta Semble escludono il tempo già occupato da eventi con
orario. `flutter analyze` e `flutter test` superati su Linux; da provare sul
Galaxy.

## Build 286 — barretta Semble in 4 settimane e Mese

Barretta di disponibilità sotto la data nelle griglie 4 settimane e Mese.
`flutter analyze` e `flutter test` superati su Linux; da provare sul Galaxy.

## Build 285 — disponibilità Semble nel Calendario

Livello di sola lettura con le regole di disponibilità Semble nelle viste
Giorno, 3 giorni e Settimana; chiave in Impostazioni → Semble
([contratto](docs/architecture/AGENDA.md)).

- `flutter analyze` e `flutter test` superati in un ambiente Linux con
  Flutter 3.47.7 (test golden saltati come in CI).
- Non ancora verificato con la chiave reale: forma effettiva di `startDate`,
  `exclusions` e `daysOfTheWeek` nel tenant; il parser accetta date ISO e
  ripete la lettura senza `exclusions` se lo schema la rifiuta.
- Galaxy, 22 ottobre 2026: chiave e User ID salvati, 34 regole lette (15
  ottobre – 22 gennaio); in vista Settimana giovedì 22 verde 10–18 con la
  fascia bloccata delle 14, come in Semble.

## Build 284 — istruzioni diagnostiche agnostiche

Il dialogo prestazioni propone «un assistente AI a tua scelta». Prompt copiato,
esportazione manuale e provider dell'assistente integrato restano invariati.

- `make check`: analisi statica, strumenti, SQL e 571 test Flutter superati
  (3 test saltati).
- `make check-generated`: superato, nessuna differenza nel database generato.
- `make build-web`: build release locale riuscita; nessuna pubblicazione Web.
- `make todo-test`: APK firmato verificato, installato in-place e avviato sul
  Galaxy S21. Verifica successiva del package: `2.103.1-dev`, `versionCode 2284`;
  dati conservati. Il dialogo diagnostico non è stato ispezionato sul telefono.
- Nessuna nuova pubblicazione stabile Web/Play autorizzata da questa modifica.

## Release stabile 2.109.0 / 296 — 23 ottobre 2026

Pubblicazione autorizzata con `PUBBLICA` e scelta "B" (merge in `main`) dei
messaggi dell'utente delle 11:12 e 12:49 UTC. `main` avanzato in fast-forward,
senza riscritture, al commit `2a22ff74a2435763feccea54fafe71446457667b`
(`agent/semble-availability`). Un primo run dal branch
([39949008302](https://github.com/gpmerola/deterministic-todo/actions/runs/39949008302))
è stato annullato in `verify`, senza pubblicare nulla: `github-pages` non
ammette quel branch. Run coordinato da `main`
[39956436806](https://github.com/gpmerola/deterministic-todo/actions/runs/39956436806)
verde in tutti gli otto job.

- [Web](https://gpmerola.github.io/deterministic-todo/): `release-info.json`
  2.109.0 / 296 con lo stesso commit.
- [APK diretti](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/v2.109.0):
  `v2.109.0` `latest`, non prerelease; manifest con quattro APK e SHA-256
  identici ai digest degli asset.
- Google Play: `publish-google-play` riuscito (track `internal`);
  propagazione non verificata.
- Galaxy: ADB non raggiungibile (porta 5555 rifiutata dopo il riavvio); nessuna
  verifica sul dispositivo per questa release.

## Esiti precedenti

Archivio per mese, superato dalle sezioni sopra:
[ottobre 2026, build 190–283](docs/archive/status/2026-10.md),
[settembre 2026, build 168–189](docs/archive/status/2026-09.md),
[agosto 2026 e sintesi iniziali](docs/archive/status/2026-08.md).
