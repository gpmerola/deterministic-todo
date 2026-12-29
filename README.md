# Deterministic Todo

Gestore personale di attività Flutter, offline-first e senza pubblicità,
analytics o collaborazione. Android è l’app nativa principale; macOS e Windows
usano la stessa interfaccia dal browser.

Distribuito con licenza [MIT](LICENSE).

Questo file descrive che cosa fa l'app oggi. Versione distribuita e verifiche
sono in [STATUS](STATUS.md), la storia delle versioni in
[CHANGELOG](CHANGELOG.md), i collegamenti con Second Brain e calendari in
[SISTEMA](docs/SISTEMA.md), tutto il resto nella
[mappa della documentazione](docs/README.md).

Per orientarsi nei sorgenti usare `make context` o, per un solo flusso,
`make context FEATURE=calendar-weeks`. Dettagli in [architettura](docs/ARCHITETTURA.md).

## Piattaforme

- **Android 8 o successivo** (minimo API 26): app firmata, aggiornata
  dall'interno tramite il manifest pubblico e APK separati per CPU.
- **Browser desktop:** web app Flutter su GitHub Pages, con un adattamento per
  mouse, tastiera e schermi larghi; conserva un database SQLite locale
  persistente e si sincronizza con Android tramite Supabase.
- **macOS e Windows nativi:** non distribuiti.

Web app: `https://gpmerola.github.io/deterministic-todo/`

Informativa privacy: `https://gpmerola.github.io/deterministic-todo/privacy.html`

Per aprirla a ogni avvio di Chrome: **⋮ → Impostazioni → All’avvio → Apri una
pagina specifica o un insieme di pagine → Aggiungi una nuova pagina** e
incolla l’URL qui sopra.

## Uso quotidiano

Al primo accesso da un nuovo browser vai in **Impostazioni**, inserisci la stessa
email e la stessa password personale usate su Android e premi **Collega**. La
sessione resta memorizzata nel browser; non usare la password GitHub. La
creazione di nuovi account è disabilitata nel progetto Supabase.

SQLite locale è la fonte immediata dell’interfaccia. Supabase replica task,
progetti, sezioni, ricorrenze e tombstone tra dispositivi senza bloccare l’uso
offline. Non aprire la web app in navigazione in incognito e non cancellare i
dati del sito se vuoi conservare la copia offline.

Per togliere la pianificazione, apri l’attività, premi **Senza data** (oppure la
**X** accanto alla data) e **Salva**: un’attività di progetto rimane nel
progetto e non compare più in Oggi o Prossime. Le attività rimaste senza data
e senza progetto si gestiscono da **Impostazioni → Attività → Senza
data**, una per volta o tutte insieme; la cancellazione viene sincronizzata e
resta recuperabile dal Cestino finché questo non viene svuotato.

## Impostazioni

Tocca **Controlla aggiornamenti** in cima alle Impostazioni per verificare
la versione installata. Se la verifica fallisce, tocca di nuovo per riprovare.

Trascina verso il basso una lista di attività o il Calendario per
sincronizzare subito attività, Google Calendar, copia Web e Semble; un breve
messaggio dice com'è andata.

La pagina principale tiene solo le voci di ogni giorno. Account mostra lo
stato della sincronizzazione. Attività raccoglie Completate, Senza data,
Cestino, Routine serale e Obiettivo passi. Calendario ha i Promemoria; Lavoro riunisce Semble e la
stima del lavoro privato dove disponibili. Senza data e Cestino mostrano il numero di elementi solo se positivo.

Tutto il resto è in **Avanzate**, una pagina a sé: Cronologia e link
(Storico, Link salvati), Backup (Backup del Calendario, Backup automatici
del telefono e del cloud, Esporta, Importa backup) e Sistema (Aggiungi alla
schermata Home, Diagnostica con Salute dati, problemi di sincronizzazione,
esportazione e cancellazione locale, Chiavi API AI su Android).
Il comando Svuota compare solo se il Cestino contiene elementi.

## Attività

In Progetti (menu in alto a destra) usa il + in alto per creare un progetto e quello accanto alla
sezione per aggiungere un’attività. Il nome del progetto aperto è nella
barra in alto. Il + flottante aggiunge un’attività al progetto senza sezione. Trascina la maniglia per riordinare
progetti e sezioni. Prossime raggruppa i giorni vuoti consecutivi in una
riga espandibile. Scorrendo in fondo carichi altri 30 giorni, fino a 180.
Usa «Vai a data» per cambiare il punto di partenza. Nell’editor tocca il nome del progetto per cambiare
assegnazione, la catena per inserire un link o la matita per modificare una
nota con link. Il Cestino si trova nel menu ⋮.

Dalla build 420 apri un’attività da **Oggi**. Sotto il progetto, **Contesto**
suggerisce fino a tre schede del Second Brain in base alle parole del titolo,
anche in Inbox. Tocca un titolo per aprire Google Docs. Se mancano corrispondenze
o l’[indice](docs/architecture/EMAIL_TASKS.md#indice-per-contesto) non è disponibile,
la sezione resta nascosta. La ricerca funziona offline e non usa AI.

Dalla build 419, in **Azioni progetto → Scheda Second Brain** incolla il link
di un documento Google Docs e scegli **Collega**. Aprilo dal progetto oppure
dall’icona del documento accanto al progetto nell’editor dell’attività.
Torna nello stesso menu per cambiare link o scegliere **Scollega**. Todo salva
l’ID del documento nelle preferenze sincronizzate e nel backup JSON. Il
documento e i permessi di accesso restano su Google.

- Oggi, Prossime e Progetti con interfaccia minimale; in Oggi le attività non
  concluse nei giorni precedenti restano in un gruppo Arretrate, senza che la
  loro data venga cambiata;
- date civili senza ora, stabili tra fusi e ora legale;
- inserimento rapido in italiano con evidenziazione (`oggi`, `domani`,
  `ogni martedì`, `ogni 3 giorni`, `ogni terzo martedì`, `tra una settimana`,
  `fra un mese`, date annuali e altre varianti), `#Nome progetto` e `p1`–`p4`;
  anteprima, colore della priorità e menu mostrano gli stessi valori, e
  scegliere un valore dal menu aggiorna il token nel testo;
- le nuove attività del composer nascono con la data di oggi e senza
  priorità. Il selettore mostra il progetto di destinazione prima del salvataggio;
- ricorrenze che generano la prossima occorrenza al completamento;
- priorità P1–P4 con ordinamento automatico;
- Undo e Cestino per attività, progetti e sezioni; la cancellazione con swipe
  richiede un gesto lungo da destra verso sinistra;
- descrizioni e link leggibili senza URL estesi;
- ricerca su attività, progetti e URL, con le attive per prime, fino a 100
  risultati, tollerante a spazi, apostrofi e punteggiatura e con le parole
  trovate evidenziate. La catena apre Link per servizio, dove lo stesso
  indirizzo è una riga sola e si sostituisce ovunque con annullamento.
  Indietro torna dal servizio al riepilogo;
- **Impostazioni → Avanzate → Backup**: Backup automatici (telefono e cloud
  in una pagina), Esporta (Markdown, CSV o JSON) e Importa backup;
- **Impostazioni → Avanzate → Storico**: 90 giorni di revisioni locali,
  consultabili, esportabili e ripristinabili per singola attività;
- «Salute dati» in Diagnostica: «Tutto a posto» oppure solo ciò che richiede
  un'azione; sync, backup, quantità locali e versione sono in «Dettagli»,
  senza contenuto delle attività.

Su desktop selezionare un'attività apre l'editor completo sulla destra; `Esc`
chiude o torna indietro, Invio conferma il titolo e Ctrl+Invio salva. Non ci sono scorciatoie
globali di creazione o ricerca. L'app rispetta testo di sistema, alto
contrasto e navigazione da tastiera; priorità, date e ricorrenze hanno
descrizioni accessibili indipendenti dal colore.

Contratti: [pianificazione e viste](docs/architecture/TODO_PLANNING_MODEL.md),
[editor e interfaccia](docs/architecture/TODO_UX_HARDENING.md).

## Copie di sicurezza

- export e import JSON versionato con attività, progetti, sezioni e
  preferenze; ripristino atomico; export CSV (non è un backup completo);
- su Android, copia automatica settimanale cifrata in Documenti/Todo backup,
  apribile altrove con il codice di ripristino;
- con l'account collegato, copia nel cloud Supabase ripristinabile dalle
  Impostazioni.

Contratto e limiti: [backup e ciclo di vita](docs/architecture/TODO_BACKUP_AND_LIFECYCLE.md),
[recovery](docs/operations/BACKUP_RECOVERY.md).

## Calendario (Android, copia sul Web)

Su Android con sincronizzazione attiva, il backup del Calendario si apre da **Impostazioni → Avanzate → Backup**.

La sezione **Calendario** riunisce i calendari già sincronizzati dal telefono:
Google e gli account Microsoft 365 configurati nelle app di sistema. Todo non
autentica nessun account. Viste: 4 settimane (predefinita), 3 settimane e
2 settimane; toccando un giorno si apre la sua giornata. L'ultima
vista scelta viene ricordata; i filtri («Altro → Calendari e filtri») sono
raggruppati per account richiudibile. Puoi azzerarli quando sono attivi.
Tocca il mese per scegliere la data e vedere il fuso. Tocca di nuovo
Calendario per tornare a oggi. L’ingranaggio apre le Impostazioni.
Nel menu dell’evento, «Crea attività collegata» offre Preparare e Follow-up.

- Nella scheda di un evento restano in vista Partecipa, Modifica ed Elimina;
  nel nuovo evento calendario, ripetizione, fuso, luogo e note sono sotto
  «Altre opzioni». L'editor conserva una bozza locale e rimane aperto se il
  salvataggio fallisce.
- Almeno tre visite consecutive dello stesso calendario, con pause fino a
  15 minuti, diventano un blocco con intervallo e numero di visite; nessun
  evento viene modificato.
- Una copia «solo in Todo» è indipendente dall'originale, che viene nascosto
  soltanto in Todo; gli eventi nascosti restano ripristinabili da «Calendari
  e filtri».
- **Impostazioni → Calendario → Promemoria**: avviso locale 30 minuti prima degli eventi con orario,
  attivo per default ([dettagli](docs/architecture/PROMEMORIA_CALENDARIO.md)).
- **Impostazioni → Avanzate → Aggiungi alla schermata Home** crea un'icona che apre direttamente il
  Calendario.
- Da un'attività, «Salva + calendario» crea un evento giornaliero nel
  calendario Google del telefono: è un export esplicito, solo Android.

Con sincronizzazione attiva il telefono invia a Supabase una copia per il Web;
le modifiche fatte dal Web vengono applicate dal telefono. I calendari esterni
continuano a usare la propria sincronizzazione. Contratto e limiti:
[Calendario unificato](docs/architecture/AGENDA.md).

### Semble

Con **Impostazioni → Semble** la vista Giorno mostra
dietro agli eventi le disponibilità dello studio: verde dove si è prenotabili
e liberi, righe grigie dove l'orario è bloccato. Un evento che non è una
visita ma cade in orario prenotabile ha un bordo ambra e offre «Blocca in
Semble»; se arriva mentre l'app è chiusa lo segnala una notifica. La chiave
API resta nel Keystore del telefono. Comportamento completo, limiti e
interruttore `SEMBLE`: [SEMBLE](docs/architecture/SEMBLE.md).

## Passi (Android)

L'anello nell'AppBar mostra i passi del giorno civile rispetto all'obiettivo
(10.000 se non impostato, da 1.000 a 100.000). Toccandolo si apre un pannello
con il totale, lo stato della raccolta, il pulsante per concedere il permesso
**Attività fisica** quando manca e la modifica dell'obiettivo, disponibile anche
in **Impostazioni**.

I passi vengono dalla Recording API locale di Play Services, senza account,
GPS, Bluetooth o servizi in primo piano. Android importa i minuti completi ogni
3 ore in background; con l'app visibile l'anello si aggiorna una volta al
minuto. I dati restano sul dispositivo nel database `run_tracker.sqlite`,
separato dal dominio Todo e mai sincronizzato con Supabase. Il vecchio modulo
Movimento (GPS, Amazfit, Health Connect) è
[archiviato](docs/archive/MOVIMENTO.md).

## Casa (Android)

Dalle icone in Oggi: telecomando per il TV Box H96 Max (frecce, OK, Home,
Indietro, volume, scorciatoie delle app, testo sul campo attivo della TV) e
luce WiZ (accensione, intensità, colori, «Apri WiZ» fuori casa). Solo Wi-Fi di
casa, modulo isolato e spegnibile con `--dart-define=H96_REMOTE=false`
([architettura](docs/architecture/H96_REMOTE.md)).

## Sincronizzazione Supabase

La configurazione client usa soltanto Project URL e publishable key: valori
pubblici protetti dalle policy RLS. Una `service_role` non deve mai entrare
nel client. Sul progetto personale devono essere applicate, nell’ordine dei
nomi, tutte le migrazioni di `supabase/migrations/`: l'elenco con le impronte
lo dà `python3 tools/supabase_migrations.py list`, il server lo conserva nel
registro `schema_migrations` e l’app lo confronta in Impostazioni → Avanzate → Diagnostica → Salute dati («Funzioni del server»). Applicazione con
[un comando](docs/operations/SERVER_DEPLOY.md), verifica e ritorno indietro: [SUPABASE_MIGRATIONS](docs/operations/SUPABASE_MIGRATIONS.md). Due
sono facoltative per il client, che senza di esse usa la versione precedente:
`202610120001_task_fingerprints_v2.sql` e
`202612060001_todo_cloud_backup_tiers.sql`.

Le modifiche locali vengono inviate appena entrano nell’outbox. Supabase
Realtime avvisa gli altri dispositivi, che aggiornano SQLite e quindi
l’interfaccia senza ricaricare la pagina; un controllo ogni dieci minuti
mentre l'app è visibile resta come recupero dopo assenza di rete o
sospensione. I conflitti si risolvono con versioni Lamport per campo;
l'outbox viene riconosciuta soltanto dopo conferma e un esito incerto
conserva le copie nello storico per una scelta esplicita.

Contratti: [sincronizzazione, preferenze e storico](docs/architecture/TODO_SYNC_AND_HISTORY.md),
[registro delle eliminazioni](docs/operations/SAFE_PURGE.md).

## Aggiornamenti

Ogni modifica funzionale verificata incrementa versione e build. La release
stabile è un solo workflow manuale: verifica, compila Web e APK e pubblica
Android soltanto dopo che il nuovo client web è online; `release-info.json`
sul sito e il manifest Android devono dichiarare la stessa versione, build e
commit ([RELEASE](docs/operations/RELEASE.md)).

L'app Android controlla gli aggiornamenti all’avvio e ogni sei ore mentre è
in primo piano, scarica l'APK dall'interno, ne verifica lo SHA-256 e chiede
una sola conferma di sistema; il controllo manuale è nelle Impostazioni. Il
browser riceve la versione nuova senza installer. Il canale Google Play non è
più pubblicato ([archivio e ripristino](docs/archive/GOOGLE_PLAY.md)).

Per lo sviluppo il flavor Android `dev` appare come **Todo Test**, con
package, database, sessione, Keystore e permessi propri: è il client usato
sul telefono di collaudo
([ANDROID_DEV_CHANNEL](docs/operations/ANDROID_DEV_CHANNEL.md)).

## Sviluppo

Richiede la versione di Flutter stable indicata in `.flutter-version` (unica
fonte, letta anche dalla CI) e Dart 3.12. Controllo locale canonico:

```sh
flutter pub get
make check-generated
make check
```

In locale questi comandi mantengono la suite completa. Per la selezione dei
test nelle pull request e la preparazione anticipata della stabile vedi
[Verifiche e rilascio](docs/operations/RELEASE.md). Per consegnare al Galaxy
e al canale di prova lo stesso APK prima del push vedi
[Todo Test](docs/operations/ANDROID_DEV_CHANNEL.md).

Avvio e build locali:

```sh
flutter run -d chrome --dart-define-from-file=supabase/config.json
flutter run -d <android-device-id> --dart-define-from-file=supabase/config.json
flutter build web --release --dart-define-from-file=supabase/config.json
flutter build apk --release --split-per-abi \
  --dart-define-from-file=supabase/config.json
```

Struttura del codice, regole di consegna e punto di ripresa:
[HANDOFF](docs/HANDOFF.md) e [AGENTS](AGENTS.md); architettura in
[ARCHITETTURA](docs/ARCHITETTURA.md); lavoro residuo in
[TODO_NEXT](TODO_NEXT.md).

## Dati, privacy e limiti

Titoli e note restano nel database locale e, dopo il collegamento, nel progetto
Supabase personale. Non entrano nei log. La diagnostica registra soltanto
conteggi e metriche tecniche in due blocchi rotanti da 512 KiB (file
applicativi su Android, IndexedDB nel browser) e si esporta solo su comando;
su Todo Test un provider ADB protetto espone il riepilogo tecnico del sync
senza aprire SQLite ([ADB_WIFI](docs/operations/ADB_WIFI.md)).

Il Cestino conserva tombstone sincronizzati. La cancellazione simultanea e
definitiva di dispositivo e cloud non è offerta: richiede una funzione
Supabase transazionale. Il reset locale richiede prima di scollegare Supabase,
altrimenti i dati verrebbero scaricati nuovamente.

Segnalazioni di sicurezza: [SECURITY](SECURITY.md).
