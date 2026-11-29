# ADB wireless sul telefono di collaudo

Questa procedura consente di leggere log e diagnostica del Galaxy S21 senza
lasciare il telefono collegato via USB. Il pairing autorizza il Mac, mentre la
connessione ADB è temporanea: sono due stati distinti.

> **19 novembre 2026: Tailscale disinstallato dall'utente.** Il percorso
> remoto descritto sotto (tailnet, indirizzi IPv6/IPv4 Tailscale, Debug
> wireless via Tailscale) non è più disponibile ed è conservato solo come
> storia. Oggi ADB funziona via USB autorizzata oppure via Debug wireless
> sulla stessa rete Wi-Fi del Mac (sezione «In alternativa usare Debug
> wireless»). `s21-adb` e il LaunchAgent `local.s21-adb.reconnect` provano
> ancora gli indirizzi Tailscale: i loro timeout non indicano un guasto del
> telefono. Il provider `todo_sync_debug` si legge allo stesso modo con
> `adb -s <seriale> shell content query --uri ...`.

## Requisiti generali del progetto

ADB serve solo al collaudo: l’app e la CI non richiedono Tailscale, un Mac o un
LaunchAgent. Usare un dispositivo autorizzato e specificare sempre il target
quando sono presenti più trasporti. Non riavviare indiscriminatamente il server
ADB condiviso (`adb kill-server`) e non scollegare altri dispositivi.
Non configurare port forwarding, Funnel o esposizione Internet di ADB.

## Configurazione locale Mac / Samsung S21 (storica, fino al 19 novembre 2026)

Configurazione del 12 settembre 2026, fornita e collaudata dall’utente.
Sul Mac eseguire:

```sh
s21-adb
adb -s '[fd7a:115c:a1e0::e736:ed30]:5555' shell
```

`s21-adb` verifica una risposta reale del modello SM-G991N e riconnette con
timeout e fino a tre tentativi. Un lock impedisce esecuzioni simultanee; il
comando ricicla soltanto il trasporto del telefono, senza riavviare il server
ADB o scollegare altri dispositivi. `s21-adb --watch` è il controllo opzionale
in primo piano; normalmente basta il LaunchAgent.

Il LaunchAgent utente `local.s21-adb.reconnect` esegue un controllo ogni
30 secondi (`StartInterval=30`) e all’accesso (`RunAtLoad=true`). Non opera
mentre il Mac è spento o sospeso; lo stato `not running` tra due controlli è
normale. Per verificare installazione e ultimo esito:

```sh
plutil -lint "$HOME/Library/LaunchAgents/local.s21-adb.reconnect.plist"
launchctl print "gui/$(id -u)/local.s21-adb.reconnect"
```

Mac e telefono appartengono alla stessa tailnet. Sul Galaxy Tailscale usa
**VPN sempre attiva** ed è esente dall’ottimizzazione batteria. Preferire
l’IPv6 privato sopra: TCP IPv4 Tailscale presenta timeout, la cui causa precisa
non è stata risolta. Il comando locale conserva IPv4 come alternativa.
Collegamento e riconnessione manuale e automatica sono stati collaudati anche
su rete mobile, con Wi-Fi spento. Una diversa VPN Android può interrompere
Tailscale. L’endpoint è riportato su richiesta esplicita dell’utente; non
aggiungere al repository account, altri identificatori della tailnet o segreti.

ADB TCP ascolta sulla porta 5555. Il listener legacy è su tutte le interfacce:
con Wi-Fi acceso può essere raggiungibile anche dalla LAN, non soltanto dalla
VPN. La vecchia procedura LAN `adbtodo` non è più il percorso preferito;
usare l’indirizzo LAN corrente soltanto come fallback autorizzato.

### Provenienza e gestione dei file locali

Fonte della configurazione: `LEGGIMI-ADB.md` nella cartella locale
`~/Documents/Codex/2026-09-12/referenced-chatgpt-conversation-this-is-an/outputs/`.
`/opt/homebrew/bin/s21-adb` e
`~/Library/LaunchAgents/local.s21-adb.reconnect.plist` sono collegamenti ai file
in quella cartella: non spostarla o cancellarla mentre vengono usati. Python
3.13 e ADB sono dipendenze già installate sul Mac, non nuove dipendenze Todo.
Gli script e il plist restano configurazione locale esterna al repository;
questa procedura ne documenta l’uso, senza introdurre copie operative.

Per sospendere e ripristinare l’automazione, solo quando richiesto:

```sh
launchctl bootout "gui/$(id -u)/local.s21-adb.reconnect"
launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/local.s21-adb.reconnect.plist"
```

### Dopo un riavvio Android

VPN sempre attiva e LaunchAgent non possono riabilitare da soli ADB TCP.
`persist.adb.tcp.port` era vuota al collaudo: la porta 5555 potrebbe richiedere
riattivazione dopo reboot. Non è stata verificata persistenza attraverso un
riavvio. Con USB già autorizzata:

```sh
adb devices -l
adb -s SERIAL_USB tcpip 5555
s21-adb
```

In alternativa usare Debug wireless sul Wi-Fi: recuperare **IP address & port**
corrente dalla schermata Android o da `adb mdns services`, poi:

```sh
adb connect IP_LOCALE:PORTA
adb -s IP_LOCALE:PORTA tcpip 5555
s21-adb
```

Verificato il 3 ottobre 2026: anche Debug wireless funziona **via Tailscale**,
senza mDNS né stessa LAN. Il telefono deve comunque essere su una rete Wi-Fi
qualsiasi, perché Android disattiva Debug wireless su rete mobile. Sintomo del
riavvio: `s21-adb` riporta `Connection refused` (tailnet raggiungibile, porta
5555 chiusa). Procedura usata:

1. trovare le porte aperte del telefono sull'IP Tailscale con una scansione TCP
   delle porte 30000–49999 (porta di connessione e, con la finestra di
   associazione aperta, porta di pairing);
2. se `adb connect` resta `offline`, il Mac non è più associato: aprire
   **Associa dispositivo con codice di accoppiamento** e lanciare
   `adb pair <ip-tailscale>:<porta-pairing> <codice>` (codice mai salvato);
3. `adb connect <ip-tailscale>:<porta>`, poi
   `adb -s <ip-tailscale>:<porta> tcpip 5555` e `s21-adb`.

Dopo il passo 3 si può tornare su rete mobile: la 5555 resta attiva fino al
prossimo riavvio.

Per il fallback su LAN Mac e telefono devono essere sulla stessa rete, Debug
wireless attivo e il Mac già associato. Ripetere il pairing solo se richiesto, senza
salvare il codice temporaneo. Non richiedere root o modifiche a proprietà protette.

## Fallback: connessione Debug wireless sulla LAN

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

## Stato passivo Movimento nelle build release

> **Archiviato dalla build 190:** il provider `movement_debug` non esiste più.
> Codice nel tag `archive/movimento-completo-b189`, vedi
> [Movimento archiviato](../archive/MOVIMENTO.md). Sezione storica.

Dalla build 114 l'ultimo tentativo orario è leggibile senza aprire l'app e
senza abilitare `run-as`:

```sh
adb shell content query --uri content://app.deterministic.todo.deterministic_todo.movement_debug/status
```

Solo sul canale Todo Test, la shell autorizzata può programmare lo stesso
upload completo del pulsante nell'interfaccia, senza sbloccare il telefono:

```sh
adb shell content call \
  --uri content://app.deterministic.todo.deterministic_todo.dev.movement_debug/status \
  --method export_now
```

Il provider resta protetto dal permesso Android `DUMP`; l'operazione non è
accessibile ad app ordinarie e non avvia GPS o BLE.

L'output atteso contiene una sola riga con `phase`, `result_code`, timestamp,
nome dello snapshot, stato Drive, passi classificati e aggregati Todo/Google
Fit. Dalla build 116 include anche finestra misurata, quantità e somma dei
record grezzi, intervalli invalidi, fattore di riconciliazione e millisecondi
impiegati da Health Connect e dalla scrittura Drive. `phase=success` e
`result_code=ok` confermano lettura Health Connect e
scrittura Drive; `health_connect_error` o `drive_error` identificano il confine
del problema. `next_expected_ms` è una previsione: Android può differire il
job. Il provider è in sola lettura e richiede il permesso di sistema `DUMP`,
posseduto dalla shell ADB ma non dalle normali app. Non espone GPX, coordinate,
database Todo o preferenze complete.

Dalla build 135 la stessa riga espone campi `bip_sync_*` per l’ultimo recupero
orologio e `intensive_*gap*` per la copertura della diagnostica. Un sync Bip
riuscito termina con `bip_sync_phase=success`, esito
`activity_sync_success` e `bip_sync_drive_result=ok`; `running` persistente o
`drive_error` localizzano il confine senza dover interpretare uno screenshot.

## Stato sincronizzazione Todo dalla build 154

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
adb -s '[fd7a:115c:a1e0::e736:ed30]:5555' shell dumpsys package app.deterministic.todo.deterministic_todo.dev
```

Play e APK diretto dello stesso package non sono intercambiabili in-place.
`INSTALL_FAILED_UPDATE_INCOMPATIBLE` richiede di verificare canale e firma,
non di disinstallare l’app. Seguire [ANDROID_DEV_CHANNEL](ANDROID_DEV_CHANNEL.md);
non riattivare il fallback Play per questo collaudo.

## Ambito e sicurezza

ADB wireless è uno strumento di sviluppo, non una funzione necessaria al
funzionamento dell'app. Tenerlo attivo solo durante il collaudo. Usarlo per log,
stato del processo, versione installata e misure tecniche; non estrarre GPX,
database o altri dati personali senza una richiesta esplicita. Qualunque log
destinato al repository deve essere prima minimizzato e privato di coordinate,
identificatori e contenuti dell'utente.
