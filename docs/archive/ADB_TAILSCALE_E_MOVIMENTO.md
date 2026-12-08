# ADB via Tailscale e diagnostica Movimento (archiviati)

Sezioni spostate senza modifiche l'8 dicembre 2026 da
[ADB_WIFI](../operations/ADB_WIFI.md) e
[ANDROID_DEV_CHANNEL](../operations/ANDROID_DEV_CHANNEL.md); solo i link
relativi sono stati adattati. Tailscale è disinstallato dal 19 novembre
2026 e il provider `movement_debug` non esiste più dalla build 190: nessun
comando qui sotto è oggi utilizzabile. Documento storico.

# Da ADB_WIFI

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

## Stato passivo Movimento nelle build release

> **Archiviato dalla build 190:** il provider `movement_debug` non esiste più.
> Codice nel tag `archive/movimento-completo-b189`, vedi
> [Movimento archiviato](MOVIMENTO.md). Sezione storica.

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

# Da ANDROID_DEV_CHANNEL

## Passaggio e rollback

- Prima di attivare il monitor passivo o intensivo in Todo Test, fermarlo nella
  build Play. Due client attivi produrrebbero raccolte e upload concorrenti.
- I report già caricati su Drive e tutti i dati locali della build Play restano
  invariati finché la build Play non riceve una versione ≥ 243, che cancella
  i dati di Movimento archiviato anche lì ([MOVIMENTO](MOVIMENTO.md)).
- Per tornare al canale stabile, fermare i servizi di Todo Test e riaprire la
  build Play. La promozione di una modifica a Play continua a usare il normale
  bundle firmato da Google Play App Signing.

### Disabilitare Play senza perdere dati

Dopo avere fermato monitor passivo e diagnostica intensiva nella build Play:

```sh
adb -s SERIAL shell pm disable-user --user 0 \
  app.deterministic.todo.deterministic_todo
```

Lo stato atteso è `disabled-user` / `enabled=3`. Questo rimuove l'app dal
launcher e impedisce processi e job, ma conserva package e directory dati. Non
usare `adb uninstall`, “Clear data” o la disinstallazione Play.

### Ripristinare temporaneamente Play

Prima fermare ogni raccolta Movimento in Todo Test, quindi:

```sh
adb -s SERIAL shell pm enable app.deterministic.todo.deterministic_todo
```

Aprire la build Play, attendere la convergenza Supabase e usare Movimento in
un solo client. Riabilitare Play non trasferisce automaticamente diagnostica o
chiavi da Todo Test. Per tornare allo sviluppo, fermare nuovamente i servizi
Play e ripetere `pm disable-user`.

## Failure mode

Se ADB segnala `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, non disinstallare: si sta
usando una firma diversa da quella della precedente Todo Test. Ricostruire con
la chiave diretta stabile. Se il login non riallinea le task, lasciare intatta
la build Play e diagnosticare Supabase prima di attivare Movimento.

Controlli rapidi:

```sh
# Todo Test: snapshot passivo e configurazione Drive
adb -s SERIAL shell content query --uri \
  content://app.deterministic.todo.deterministic_todo.dev.movement_debug/status

# Play: deve restare disabled-user
adb -s SERIAL shell dumpsys package \
  app.deterministic.todo.deterministic_todo | grep 'enabled='
```
