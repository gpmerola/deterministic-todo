# ADB sul telefono di collaudo

ADB serve a installare Todo Test, leggere log e diagnostica del Galaxy S21.
Funziona via **USB autorizzata** oppure via **Debug wireless** sulla stessa
rete Wi-Fi del Mac. Il pairing autorizza il Mac, mentre la connessione è
temporanea: sono due stati distinti.

Non esiste un percorso remoto: Tailscale è disinstallato dal 19 novembre 2026
e non va riproposto. Il comando locale `s21-adb` prova ancora quegli
indirizzi: il suo timeout non indica un guasto del telefono. Il LaunchAgent
`local.s21-adb.reconnect`, che lo lanciava ogni 30 secondi, è spento dal
13 dicembre 2026: il plist è in `~/Library/LaunchAgents/disabled/` e si
ripristina riportandolo in `~/Library/LaunchAgents/` e con
`launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.s21-adb.reconnect.plist`. La vecchia procedura è nella
[cronologia git](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/archive/ADB_TAILSCALE_E_MOVIMENTO.md).

## Regole

ADB serve solo al collaudo: l’app e la CI non lo richiedono. Specificare
sempre il target quando sono presenti più trasporti:

```sh
adb devices -l
adb -s <seriale-o-ip:porta> shell
```

Non riavviare indiscriminatamente il server ADB condiviso (`adb kill-server`)
e non scollegare altri dispositivi. Non configurare port forwarding, Funnel o
esposizione Internet di ADB. Non salvare nel repository indirizzi MAC, codici
di pairing o credenziali; IP e porta sono valori effimeri.

## USB

Con il cavo e il Mac già autorizzato, `adb devices -l` mostra il seriale con
stato `device`: `make todo-test` lo usa da solo. Dopo un riavvio di Android la
porta TCP 5555 può risultare chiusa (`Connection refused`); per riaprirla
senza Debug wireless:

```sh
adb -s <seriale-usb> tcpip 5555
```

Non richiedere root o modifiche a proprietà protette.

## Debug wireless sulla stessa rete

Sul telefono aprire **Settings → Developer options → Wireless debugging** e
leggere il valore corrente di **IP address & port**. Poi sul Mac eseguire:

```sh
adb connect <ip>:<porta>
adb devices -l
```

L'output atteso di `adb devices -l` contiene una riga con lo stesso indirizzo e
stato `device`. Uno stato `offline` o l'assenza della riga non costituiscono una
connessione valida.

Per verificare se Android annuncia automaticamente il servizio sulla rete:

```sh
adb mdns services
```

mDNS è solo una comodità: alcune reti o versioni Samsung non annunciano il
servizio in modo affidabile. In quel caso usare direttamente **IP address &
port** mostrato sul telefono.

## Riconnessione dopo un'interruzione

Allontanarsi dalla rete, disattivare il Wi-Fi, riavviare uno dei dispositivi o
disattivare Wireless debugging interrompe la sessione. Il pairing normalmente
resta valido, ma Android può cambiare indirizzo IP o porta.

Quando il telefono torna sulla stessa rete:

1. controllare che **Wireless debugging** sia ancora attivo;
2. provare `adb connect` con il valore precedente;
3. se fallisce, rileggere il nuovo **IP address & port** e riprovare;
4. ripetere il pairing soltanto se il Mac non compare più in **Paired devices**
   o se ADB risponde con un errore di autenticazione.

La riconnessione automatica non è garantita. Una futura automazione può cercare
il servizio tramite mDNS e chiamare `adb connect`, ma deve prevedere come
fallback l'inserimento della porta corrente.

## Nuovo pairing, solo quando necessario

Sul telefono scegliere **Pair device with pairing code**. Senza chiudere la
finestra, eseguire:

```sh
adb pair <ip>:<porta-pairing>
```

Inserire il codice temporaneo quando richiesto. La porta di pairing non è
necessariamente la stessa porta mostrata nella schermata principale per
`adb connect`. Il codice scade rapidamente e non deve essere annotato o
inserito in log, documentazione o Git.

## Test UI via ADB

Non toccare mai la fascia alta dello schermo, dove compaiono le notifiche:
un tocco lì apre la tendina o una notifica reale. Catturare una schermata
appena prima di ogni tocco e calcolare le coordinate su quella.

## Diagnosi dei problemi comuni

- `adb devices -l` vuoto: nessuna connessione attiva; usare `adb connect`.
- `adb mdns services` vuoto: usare l'indirizzo esplicito; non implica che il
  pairing sia perso.
- `Connection refused` o timeout: controllare porta corrente, stessa rete,
  Wireless debugging e l'eventuale isolamento client della rete guest.
- `unauthorized`: sbloccare il telefono e verificare l'autorizzazione; se
  persiste, rimuovere soltanto il Mac da **Paired devices** e rifare il pairing.
- VPN o rete guest: possono impedire la comunicazione locale. Dal 19 novembre
  2026 non esiste un percorso remoto supportato (Tailscale disinstallato);
  non esporre ADB direttamente su Internet.

Per revocare l'accesso, rimuovere il Mac da **Wireless debugging → Paired
devices** oppure disattivare completamente Wireless debugging.

## Stato sincronizzazione Todo

Todo Test espone un provider distinto, in sola lettura e protetto dallo stesso
permesso Android `DUMP`:

```sh
adb shell content query --uri \
  content://app.deterministic.todo.deterministic_todo.dev.todo_sync_debug/status
```

`state` distingue `healthy`, `recovered`, `error` e `unknown`. Gli altri campi
riportano ultimo successo, fallimento e recupero, fase, classe tecnica, stato
rete/sessione, quantità in attesa e retry. Il provider legge esclusivamente il
giornale diagnostico minimizzato: non apre SQLite e non espone attività,
progetti, titoli, note, email, URL, token o messaggi restituiti dal server.

Dalla build 309 lo stesso provider riporta anche, senza contenuti:
`downloaded_apk_files`/`downloaded_apk_bytes` (APK dell'updater ancora in
`files/ota_update`), `apk_cleanup_last_*` e `apk_cleanup_total_deleted_bytes`
(ultima pulizia all'avvio o dopo un aggiornamento), e per il job Calendario in
background `agenda_bg_last_retry_cause`/`_reason`/`_at`, `agenda_bg_retries`
(fallimenti consecutivi), `agenda_bg_retry_causes` (conteggio per causa, per
esempio `mirror_error_network=2`) e `agenda_bg_joined_runs` (job uniti a un
lavoro identico già in corso).

Dalla build 363 `agenda_cloud_sync_last_at` (ms epoch),
`agenda_cloud_sync_last_result` (`requested` o `refused_<classe>`),
`agenda_cloud_sync_requested` e `agenda_cloud_sync_throttled` descrivono le
richieste di sync urgente del calendario. Che Android le abbia eseguite si
vede in `adb shell dumpsys content` (righe `USER` su `com.android.calendar`,
oscurare gli indirizzi prima di condividerle).

Dalla build 328 i campi `remote_latency_at`, `remote_latency_path`
(`realtime` o `full`), `remote_latency_count`, `remote_latency_median_ms`,
`remote_latency_max_ms` e `remote_latency_ignored` riportano l'ultimo evento
`remote_change_latency` con almeno un campione: ritardo tra l'invio di una
modifica da un altro dispositivo e il suo arrivo qui, senza contenuti.
Dalla build 329 `remote_latency_reopen_count` e
`remote_latency_reopen_median_ms` contano a parte le modifiche fatte mentre
l'app era chiusa e quanto dopo la riapertura sono comparse; gli altri campi
riguardano solo le modifiche arrivate con l'app aperta.
Dalla build 343 `resume_check_at` e `resume_check_total_ms` riportano il
tempo dal ritorno in primo piano alla fine dei controlli di riapertura,
compreso quello che parte quando il canale live torna attivo. Dalla build
344 `resume_check_first_ms` è il tempo fino al primo controllo completo
riuscito (dati remoti a schermo, mostrato anche in Salute dati come «Ultima
riapertura») e `resume_check_realtime` lo stato del canale live a fine
riapertura. Dalla build 345 il percorso `.../todo_sync_debug/timeline`
restituisce gli ultimi 200 eventi di sincronizzazione, canale live e
riapertura, uno per riga, con sole colonne di tempi e stati
(`timestamp`, `event`, `cycle_id`, `sync_stage`, `request_count`,
`network_ms`, `duration_ms`, `remote_rows`, `status`, `first_ms`,
`total_ms`, ...): serve a ricostruire una riapertura lenta passo per passo.
Con il download parallelo dei gruppi (build 347) `network_ms` somma
richieste sovrapposte e può superare `duration_ms`. Misure del
28 novembre 2026 sul Galaxy in Wi-Fi: riapertura 0,4–0,6 s complessivi con
0,1 s di rete; una modifica fatta dal computer ad app chiusa compare 0,3 s
dopo la riapertura; avvio a freddo con primo controllo concluso entro 0,9 s.

## Aggiornamenti e firma del dispositivo di test

Il canale operativo del Galaxy è **Todo Test**, package `.dev`, con firma
diretta stabile. Per consegnare usare `make todo-test`; per controllare la
versione senza modificare dati:

```sh
adb -s <seriale-o-ip:porta> shell dumpsys package \
  app.deterministic.todo.deterministic_todo.dev | grep version
```

Play e APK diretto dello stesso package non sono intercambiabili in-place.
`INSTALL_FAILED_UPDATE_INCOMPATIBLE` richiede di verificare canale e firma,
non di disinstallare l’app. Seguire [ANDROID_DEV_CHANNEL](ANDROID_DEV_CHANNEL.md);
non riattivare il fallback Play per questo collaudo.

## Ambito e sicurezza

ADB wireless è uno strumento di sviluppo, non una funzione necessaria al
funzionamento dell'app. Tenerlo attivo solo durante il collaudo. Usarlo per log,
stato del processo, versione installata e misure tecniche; non estrarre
database o altri dati personali senza una richiesta esplicita. Qualunque log
destinato al repository deve essere prima minimizzato e privato di coordinate,
identificatori e contenuti dell'utente.
