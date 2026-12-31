# Backup Todo e ciclo di vita della sincronizzazione

Come funzionano oggi le tre copie di sicurezza (scelta dell'utente del
7 dicembre 2026: restano tutte) e la chiusura delle richieste di sync. La
storia per build è nel [CHANGELOG](../../CHANGELOG.md) e nella cronologia git.

## Backup JSON 2

`ExportService` esporta in una sola transazione SQLite attività (completate e
cestino comprese), progetti, sezioni e preferenze trasferibili (orario e voci
della Routine serale, record delle serie ricorrenti, mesi dello
[storico lavoro privato](AGENDA.md#storico-mensile-build-430)), ordinati per ID e chiave. Il formato 1 resta
importabile, con avviso. Non sono inclusi identità del dispositivo, sessioni,
contatori Lamport, ricevute, associazioni al calendario, bozze, storico
locale, outbox e registro delle eliminazioni. Il file manuale contiene titoli
e note in chiaro: solo su richiesta esplicita.

**Import.** Prima di scrivere decodifica e valida tutto (formato, campi, ID
duplicati) e mostra un'anteprima: nuove, aggiornate, progetti, sezioni,
preferenze ed elementi esclusi perché già eliminati definitivamente. Il
ripristino è una sola transazione; le righe locali con versione uguale o
superiore restano, le altre diventano intenti `replace` (provenienza
`backup_import`). Reimportare lo stesso file non duplica nulla. Le preferenze condivise ripristinate raggiungono gli altri
dispositivi; un record di serie già presente non è sostituito. I marker di
eliminazione definitiva prevalgono sul backup; ripristinare non ricollega
account o calendari.

## Copia cifrata sul telefono (Android)

Attivata da Impostazioni → Backup → Backup automatici. Una volta a settimana,
controllata solo all'apertura e al ritorno in primo piano (nessun timer o
job), il telefono salva il backup JSON 2 in `Documenti/Todo backup` via
MediaStore: i file restano dopo una disinstallazione e si copiano con l'app
File. Senza cambi di contenuto (escluso `exported_at`) non riscrive; tiene
le ultime sei copie `todo-AAAAMMGGTHHMMSSZ.tdb`. Un errore si ritenta al più
una volta al giorno.

**Cifratura** `TDB2`: intestazione di 24 byte (magic, id della chiave, IV)
come AAD, poi AES-256-GCM del JSON compresso con gzip. La chiave dati, casuale,
è protetta da una chiave Android Keystore non esportabile; il **codice di
ripristino** (52 caratteri base32 Crockford) mostrato all'attivazione è l'unico
modo per aprire le copie su un altro telefono e va tenuto nel gestore
password. Il JSON in chiaro passa nel canale nativo solo in memoria. Codice
Java: `TodoBackupCipher`, `TodoBackupFiles`, `TodoBackupMediaStore`,
`TodoBackupChannel`, senza dipendenze.

**Ripristino**: una copia di questa installazione o «Ripristina da file .tdb»
(con chiave diversa chiede il codice), poi la stessa anteprima e importazione
del JSON. Salute dati considera il backup a posto con un'esportazione manuale
o con un controllo riuscito nelle ultime due settimane la cui ultima copia
esiste ancora (`auto_backup_last_at`, `auto_backup_created_at`,
`auto_backup_file`, `auto_backup_failed_at`); se MediaStore non risponde lo
stato è sconosciuto. Non disponibile sul Web.

## Copia nel cloud (Android con account)

Una volta al giorno, dal lavoro di avvio e primo piano, `CloudBackupService`
legge l'hash dell'ultima copia e carica il backup JSON 2 (gzip, base64 in un
isolate oltre 64 KB) solo se il contenuto è cambiato; un errore si ritenta
dopo 6 ore. Non è cifrata con una chiave del telefono, che andrebbe persa
proprio con il telefono: la proteggono RLS, TLS e la cifratura a riposo di
Supabase. Non protegge dalla perdita dell'account.

Server: tabella `todo_cloud_backups` (migrazione `202611190001`), RLS in sola
lettura, scrittura solo con `save_todo_cloud_backup_v2` (migrazione
`202612060001`, ripiego sulla v1 se manca): validazione, advisory lock per
utente, `unchanged` con lo stesso hash, massimo 20 MB compressi, e
conservazione della copia più recente di ciascuno degli ultimi 7 giorni,
4 settimane ISO e 6 mesi che hanno una copia. Ripristino da Backup
automatici su qualsiasi Android collegato allo stesso account, con anteprima e
conferma.

## Controllo di integrità

Prima di ogni copia, locale o cloud, `BackupIntegrityGate`
(`data/local/integrity_check.dart`) esegue `PRAGMA quick_check`: se fallisce
non esporta, scrive, carica né ruota nulla, registra `db_integrity_failed_at`
e Salute dati mostra «Database locale da controllare». «Verifica ora» in
Salute dati ripete il controllo senza creare copie. Sul Web è saltato in modo
esplicito.

## Diagnostica della coda

Impostazioni → Avanzate → Diagnostica: Salute dati usa conteggi SQL;
Problemi sync raggruppa in SQLite l'ultima operazione per entità, 50 alla
volta, senza payload, e non modifica né elimina operazioni.

## Richieste e chiusura del sync

Ogni ciclo, pull Realtime e purge ha uno `SyncRequestScope` legato
all'account iniziale, passato anche a writer e paginazione. Logout, cambio
account e `dispose` invalidano gli scope e interrompono le richieste PostgREST
(`abortSignal`); ogni richiesta ha timeout di 20 secondi e nessun retry HTTP
interno. Un invio forse accettato non perde intento né preimage: il ciclo
successivo riconcilia con CAS. Dopo `dispose` nulla riparte; un
`purgeRemoteTrash` annullato fallisce invece di lasciare procedere la
cancellazione locale.

Lo stream che rileva nuovo lavoro nell'outbox legge solo `operation_id`;
l'indice `outbox_entity_operation_idx(entity_id, operation)` serve le
ricerche per entità.

## Verifica

`export_service_test.dart`, `sync_lifecycle_test.dart`,
`outbox_efficiency_test.dart`, `auto_backup_service_test.dart`,
`cloud_backup_service_test.dart`, `TodoBackupTest.java`,
`tools/sql-tests/todo_cloud_backups.mjs` e `todo_cloud_backup_tiers.mjs`.
Sul telefono `integration_test/auto_backup_smoke.dart` prova Keystore e
MediaStore reali nel package `.dev.validation` con soli byte sintetici
(compilare in release con `-t` e firma Todo Test, leggere l'esito con
`adb logcat -s flutter:V`).

## Pianificazione condivisa

`BackupSchedule` accorpa richieste automatiche concorrenti per destinazione
e calcola le soglie di intervallo e ritentativo. Telefono e cloud mantengono
istanze, chiavi, cifratura, formati e criteri di conservazione indipendenti.
Un backup manuale continua a ignorare la scadenza automatica.

## Implementazione della build 393

Le due destinazioni usano `BackupSettings` per leggere le scadenze,
registrare gli errori e controllare l’integrità prima di esportare.
`LocalSettings.writeAll` salva insieme i metadati di successo. La verifica
della copia cifrata resta locale e la compressione resta nel servizio cloud.
