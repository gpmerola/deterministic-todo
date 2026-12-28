# Movimento, archiviato

Dalla build 190 (3 ottobre 2026) resta solo il conteggio quotidiano dei passi del
telefono: `LocalStepRecording`, `LocalStepRecordingWorker` e `PhoneDailyMovementGateway`,
con obiettivo giornaliero e anello nell'app. Import dei minuti completi al massimo una
volta al minuto in primo piano e ogni 3 ore in background.

GPS, Amazfit, Health Connect, diagnostica intensiva ed export sono nel tag
`refs/tags/archive/movimento-completo-b189`; esiste un branch con lo stesso nome, quindi
usare il riferimento completo. Dalla build 243 i loro dati sono stati **cancellati** dal
telefono su richiesta dell'utente: ripristinare il codice non li recupera.

Per riattivare una funzione servono anche dipendenze, permessi, manifest, canale
`app.deterministic.todo/run_tracker` e l'aggiornamento di
`MovementArchiveCleanup.ARCHIVED_WORKERS`, altrimenti il worker viene annullato. Elenco dei
file e dettagli nella
[versione integrale](https://github.com/gpmerola/deterministic-todo/blob/505647b/docs/archive/MOVIMENTO.md).
