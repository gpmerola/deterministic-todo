# Stato corrente

Aggiornato il 28 dicembre 2026. Solo ciò che è vero oggi: le versioni sono in
[CHANGELOG](CHANGELOG.md), le voci aperte in [TODO_NEXT](TODO_NEXT.md), il
dettaglio delle verifiche passate negli archivi in fondo.

## Archivio mensile del Second Brain, 28 dicembre 2026

Attivo ([procedura](docs/operations/SECOND_BRAIN_ARCHIVE.md), PR 88). Su richiesta
dell'utente la migrazione `202612280002_second_brain_archive.sql` è stata applicata
dal browser verso le 11:50 UTC: 27 migrazioni registrate, RLS attiva, nessuna
lettura diretta dai client. Chiave valida fino al 28 dicembre 2027. Titoli letti e
approvati dall'utente, nessun filtro aggiunto. Prima copia riuscita alle 12:35 UTC,
da agosto a novembre 2026, con un solo trigger mensile. La prima versione dello
script superava i 6 minuti, perché rileggeva le impostazioni per ogni titolo; ora
l'approvazione dura 2 secondi e la copia 7. Da verificare: la prima esecuzione
automatica, il 2 gennaio 2027.

## Release 2.198.0 (build 418), 28 dicembre 2026

Proposte senza ripetizioni ([EMAIL_TASKS](docs/architecture/EMAIL_TASKS.md), PR
85). Pubblicazione autorizzata con `PUBBLICA` dall'utente. Stabile da `main`
(merge `48e746f`,
[run 52273297112](https://github.com/gpmerola/deterministic-todo/actions/runs/52273297112)):
tutti gli otto job superati; manifest Android e `release-info.json` del Web
riportano 2.198.0, build 418. Migrazione `202612280001_ai_topics.sql` applicata
e script Google caricato dall'utente. `provaScadenze` reale: 34 righe lette,
l'unica da proporre riconosciuta come rifiutata. Da verificare: i prossimi giorni
d'uso, il filtro sugli avvisi di Claude con email vere e la build 418 sul
telefono, non provata prima della pubblicazione.

## Release 2.197.0 (build 417), 25 dicembre 2026

Impostazioni → Funzioni AI: interruttore, spesa del mese e credito DeepSeek
([EMAIL_TASKS](docs/architecture/EMAIL_TASKS.md), PR 81). Pubblicazione
autorizzata con `PUBBLICA` dall'utente. Stabile da `main` (merge `3889c54`,
[run 51820712382](https://github.com/gpmerola/deterministic-todo/actions/runs/51820712382)):
tutti gli otto job superati; manifest Android e `release-info.json` del Web
riportano 2.197.0, build 417. Migrazione `202612250002_ai_control.sql` applicata
dall'utente il 25 dicembre 2026; script Google uguale a quello del merge. Da
verificare: spegnimento e riaccensione reali, e credito confrontato con il sito
di DeepSeek.

## Release 2.196.0 (build 416), 25 dicembre 2026

Comprende le build da 412 a 416 (PR 79): «Già fatto» e «Rimanda» aggiornano
DASHBOARD AZIONI, anche senza rete, con registro e «Annulla»
([EMAIL_TASKS](docs/architecture/EMAIL_TASKS.md)); copia del Calendario sul Web
fino a 24 mesi ([AGENDA](docs/architecture/AGENDA.md)). Pubblicazione
autorizzata con `PUBBLICA` dall'utente. Stabile da `main` (merge `c7819a4`,
[run 51785363034](https://github.com/gpmerola/deterministic-todo/actions/runs/51785363034)):
tutti gli otto job superati; manifest Android e `release-info.json` del Web
riportano 2.196.0, build 416. Nessuna migrazione. Provati dall'utente in Todo
Test: chiusura senza rete con dettagli, verificata nel foglio, e copia a 24 mesi
(607 eventi). Da verificare: il permesso Fogli Google nella stabile, che lo
chiede al primo uso, e la conferma esplicita che i pulsanti delle finestre siano
sopra i tasti del telefono.

## Release 2.191.0 (build 411), 24 dicembre 2026

Comprende le build 410 e 411 (PR 77): quattro icone in basso, scadenze di
DASHBOARD AZIONI, schede delle riunioni e righe per il REGISTRO PROVE in
[Proposte](docs/architecture/EMAIL_TASKS.md). Pubblicazione autorizzata con
`PUBBLICA` dall'utente. Stabile da `main` (merge `eadd8ca`,
[run 51678830019](https://github.com/gpmerola/deterministic-todo/actions/runs/51678830019)):
tutti gli otto job superati. Nessuna migrazione. Lo script Google è quello del
merge; l'utente ha concesso i permessi di sola lettura per fogli e calendario ed
eseguito `provaScadenze` e `provaRiunioni`. Da verificare: le prime proposte
vere, le righe del registro, l'esclusione dei promemoria con il modello vero e
la nuova barra sul telefono.

## Release 2.189.0 (build 409), 24 dicembre 2026

Bozza per ogni email scritta da una persona, di norma favorevole; «Scrivi una
risposta» e «Aggiungi a Oggi» (PR 75). Pubblicazione chiesta dall'utente
(«pubblica tutto alla fine»). Stabile da `main` (merge `26deefd`,
[run 51661388376](https://github.com/gpmerola/deterministic-todo/actions/runs/51661388376)):
tutti gli otto job superati; `release-info.json` riporta 2.189.0, build 409.
Nessuna migrazione. Le bozze favorevoli non sono ancora state provate con il
modello vero né sul telefono.

## Release 2.188.0 (build 408), 24 dicembre 2026

Comprende le build 406 a 408 (PR 72 e 73): sezione Proposte, solleciti,
appuntamenti e aggiornamenti del Second Brain
([EMAIL_TASKS](docs/architecture/EMAIL_TASKS.md)). Pubblicazione autorizzata con
`PUBBLICA` dall'utente. Stabile da `main` (merge `6e451f9`,
[run 51600965250](https://github.com/gpmerola/deterministic-todo/actions/runs/51600965250)):
tutti gli otto job superati; `release-info.json` riporta 2.188.0, build 408. Lo
script Google è quello della build 407, identico nella 408. L'utente ha provato
Todo Test 406; i gesti della 407 e le due correzioni della 408 non risultano
ancora provati sul telefono.

## Release 2.185.0 (build 405), 24 dicembre 2026

Comprende le build 402 a 405 (PR 69): [Email e attività](docs/architecture/EMAIL_TASKS.md),
risposta con due parole, invio che completa l'attività. Pubblicazione
autorizzata con `PUBBLICA` dall'utente. Stabile da `main` (merge `9b55bb2`,
[run 51479501944](https://github.com/gpmerola/deterministic-todo/actions/runs/51479501944)):
tutti gli otto job superati; `release-info.json` e manifest Android riportano
2.185.0, build 405. L'utente ha provato il giro reale delle email con Todo Test
404; riscrittura e completamento automatico della 405 non sono ancora stati
provati sul telefono. Il client OAuth della stabile è stato creato dall'utente il
24 dicembre; «Invia» nella stabile è da provare.

## Release 2.183.0 (build 401), 22 dicembre 2026

Comprende le build 397 a 401 (PR 65, 66 e 67): serie ricorrenti che non si
interrompono, Salute dati come riepilogo, invio parallelo, schema SQLite 12,
sportello «Da approvare» archiviato. Pubblicazione autorizzata con `PUBBLICA`
dall'utente. Stabile da `main` (merge `3538b77`,
[run 50924296634](https://github.com/gpmerola/deterministic-todo/actions/runs/50924296634)):
tutti gli otto job superati, incluso il confronto fra Web e Android;
`release-info.json` riporta 2.183.0, build 401, commit `3538b77`. Todo Test
2.183.0 (2401) pubblicata dal Mac; Galaxy non raggiungibile via ADB, non
ancora provata sul telefono né sul Web reale. Prestazioni misurate solo in
simulazione sul Mac. Tornare a una build precedente sugli stessi dati non è
previsto: esportare prima un backup.

## Release 2.178.0 (build 396), 18 dicembre 2026

Nel Giorno le visite consecutive non si raggruppano più e si aprono una per
una; il blocco resta nelle griglie a più settimane (PR 61). Pubblicazione
autorizzata con `PUBBLICA` dall'utente. Stabile da `main` (merge `c053e33`,
[run 50313787142](https://github.com/gpmerola/deterministic-todo/actions/runs/50313787142)):
tutti gli otto job superati, incluso il confronto fra Web e Android;
`release-info.json` riporta 2.178.0, build 396, commit `c053e33`. Todo Test
2.178.0 (2396) pubblicata dal Mac; Galaxy non raggiungibile via ADB, non
ancora provata sul telefono. Notato e non corretto: nel tema scuro il velo
sugli eventi già finiti di oggi (`agendaNowLayer`) scurisce le visite.

## Release 2.177.0 (build 395), 18 dicembre 2026

Calendario con sole viste 2, 3 e 4 settimane più Giorno (tolte 3 giorni e
Settimana, tornata 3 settimane), visite raggruppate solo testo nelle griglie
e con una linea a ogni inizio e fine di visita nel Giorno (PR 59).
Pubblicazione autorizzata con `PUBBLICA` dall'utente. Stabile da `main`
(merge `c1cfb42`,
[run 50305479963](https://github.com/gpmerola/deterministic-todo/actions/runs/50305479963)):
tutti gli otto job superati, incluso il confronto fra Web e Android, prima
release con le azioni GitHub della PR 22; `release-info.json` riporta
2.177.0, build 395, commit `c1cfb42`. Todo Test 2.177.0 (2395) pubblicata
dal Mac sul manifest rolling; Galaxy non raggiungibile via ADB, non ancora
provata sul telefono.

## Release 2.176.0 (build 394), 17 dicembre 2026

Visite raggruppate del Calendario nello stesso verde delle visite singole
(PR 56), insieme alle semplificazioni interne delle build 391 a 393 (PR 55).
Pubblicazione autorizzata con `PUBBLICA` dall'utente. Stabile da `main`
(merge `097bbe6`,
[run 50074376089](https://github.com/gpmerola/deterministic-todo/actions/runs/50074376089)):
tutti gli otto job superati, incluso il confronto fra Web e Android;
`release-info.json` riporta 2.176.0, build 394, commit `097bbe6`. Dopo la
release è stata unita la PR 22 (azioni GitHub aggiornate), non ancora
esercitata da una release. PR 53 (Dependabot pub) non unita: `verify` fallisce
nella risoluzione delle dipendenze (`sqlite3` 3.9.3 incompatibile con
`flutter_test`). Todo Test 2.176.0 (2394) pubblicata dal Mac sul manifest
rolling; Galaxy non raggiungibile via ADB, non ancora provata sul telefono.

## Release 2.172.0 (build 390), 15 dicembre 2026

Ore Semble aperte ma non prenotabili in verde tenue (PR 51, build 389),
sync automatica del Calendario ogni 3 minuti mentre è aperto, trascinamento
che forza la sync con Google e frecce, «Oggi» e tastiera sul Web (PR 52).
Pubblicata come stabile da `main` (merge `a46ed65`,
[run 49536038747](https://github.com/gpmerola/deterministic-todo/actions/runs/49536038747)):
tutti i job superati, incluso il confronto fra Web e Android;
`release-info.json` riporta 2.172.0, build 390, commit `a46ed65`. La 389 è
stata vista sul Galaxy via ADB il 14 dicembre (fasce Semble del 15
dicembre); la 390 non è ancora stata provata sul telefono.

## Release 2.170.0 (build 388), 14 dicembre 2026

Riorganizzazione interna senza cambiamenti visibili (PR 46), pubblicata come
stabile da `main` (merge `6b01376`,
[run 49202737952](https://github.com/gpmerola/deterministic-todo/actions/runs/49202737952)):
`release-info.json` riporta 2.170.0, build 388, commit `6b01376`. Collaudo
sul Galaxy della 388 ancora da confermare.

## Verifiche del 13 dicembre 2026

Release 2.169.0 (build 387) pubblicata da `main` (PR 45, merge `fc90557`,
[run 49181153697](https://github.com/gpmerola/deterministic-todo/actions/runs/49181153697)):
tutti i job superati, incluso il confronto di versione, build e commit fra Web
e Android; `release-info.json` riporta 2.169.0, build 387, commit `fc90557`.
La 2.168.0 (2386) è stata provata dall'utente sul Galaxy.

## Versioni distribuite

| Canale | Versione | Stato |
|---|---|---|
| Stabile (Web e APK diretti) | 2.185.0, build 405 | [release](https://github.com/gpmerola/deterministic-todo/actions/runs/51479501944) del 24 dicembre 2026 da `main` (merge `9b55bb2`, PR 69); la precedente 2.183.0 (401) da `3538b77` |
| Todo Test (`.dev`) | 2.185.0, build 405 | pubblicata il 24 dicembre 2026 da GitHub dal branch della PR 69 |
| Todo Test installata sul Galaxy | 2389 | installata via ADB il 14 dicembre 2026 |
| Google Play | 2.143.0, build 359 | canale archiviato dalla build 361 ([GOOGLE_PLAY](docs/archive/GOOGLE_PLAY.md)) |

## Dispositivo di collaudo

- Galaxy S21 (`arm64-v8a`): Todo Test (`.dev`) è il solo client operativo; la
  build Play 121 resta installata ma `disabled-user`
  ([ANDROID_DEV_CHANNEL](docs/operations/ANDROID_DEV_CHANNEL.md)).
- ADB solo via USB autorizzata o Debug wireless sulla stessa rete: Tailscale
  è disinstallato dal 19 novembre 2026 ([ADB_WIFI](docs/operations/ADB_WIFI.md)).
- Ultimo stato letto a schermo (Todo Test 2359, 7 dicembre): 1318 attività,
  6 progetti, sync «Aggiornata», «Integrità del database: Verificata il
  7 dic, 00:45».

## Server

Supabase ha in produzione tutte le migrazioni del repository fino a
`202612100002_agenda_snapshot_delta.sql` (21 nel registro, ognuna con
l'impronta attesa), applicate a mano su approvazione dell'utente con la
procedura di [SUPABASE_MIGRATIONS](docs/operations/SUPABASE_MIGRATIONS.md);
date e verifiche di ciascuna sono nella cronologia git di questo file. Le
copie nel cloud usano gli scaglioni 7 giornaliere, 4 settimanali, 6 mensili.
`202612250001_ai_proposals.sql` è stata eseguita dall'utente il 24 dicembre 2026,
senza errori (stato `proposed` e proposte dell'AI).
`202612240001_email_tasks.sql` è stata eseguita dall'utente il 24 dicembre 2026:
tabelle e funzioni viste nel pannello, impronta nel registro non ancora letta
([EMAIL_TASKS](docs/architecture/EMAIL_TASKS.md)). Sportello «Da approvare» e API agenti 2.0 sono
archiviati, mai attivati sul server
([AGENT_PROPOSALS](docs/architecture/AGENT_PROPOSALS.md)).

## Scelte in vigore

- Le tre copie di sicurezza (locale settimanale, cloud, export JSON) restano
  tutte: scelta dell'utente del 7 dicembre 2026.
- Semble: chiave API del 2 novembre 2026 accettata in Todo Test; link iCal e
  calendario Google «Semble» restano come riserva.
- Rimossi nella 360–361: importazione da Todoist (tag
  `archive/todoist-import-b359`) e cattura con AI (tag
  `archive/ai-capture-b360`); chiave AI, client e API per agenti restano.

## Esiti precedenti

I registri mensili fino al 7 dicembre 2026 sono stati tolti il 13 dicembre
2026; restano nella cronologia git ([archivio al commit `258e1a5`](https://github.com/gpmerola/deterministic-todo/tree/258e1a5/docs/archive/status)).
