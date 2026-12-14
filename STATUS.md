# Stato corrente

Aggiornato il 13 dicembre 2026. Solo ciò che è vero oggi: le versioni sono in
[CHANGELOG](CHANGELOG.md), le voci aperte in [TODO_NEXT](TODO_NEXT.md), il
dettaglio delle verifiche passate negli archivi in fondo.

## Build 388 in verifica, 14 dicembre 2026

Riorganizzazione interna su main 387. Verificare manifest Todo Test e
collaudo Galaxy separatamente. Le versioni distribuite sotto riportano
le ultime verifiche documentate e non attestano questa build.

## Verifiche del 13 dicembre 2026

Release 2.162.0 (build 380) pubblicata da `main` (PR 39 e 40,
[run 49047046109](https://github.com/gpmerola/deterministic-todo/actions/runs/49047046109)):
tutti i job superati, incluso il confronto di versione, build e commit fra Web
e Android. Via ADB (USB) il Galaxy ha Todo Test 2.162.0-dev, versionCode
2380, aggiornata il 13 dicembre alle 00:33; l'utente l'ha provata e tutto
funziona. Le immagini di riferimento della vista a tre giorni sono state
rigenerate sul Mac (solo ora di inizio nelle celle), 4 test golden su 4.

## Versioni distribuite

| Canale | Versione | Stato |
|---|---|---|
| Stabile (Web e APK diretti) | 2.162.0, build 380 | [release verificata](https://github.com/gpmerola/deterministic-todo/actions/runs/49047046109) il 13 dicembre 2026 da `main` (merge `78b24d4`, PR 40) |
| Todo Test (`.dev`) | 2380 | [manifest pubblicato](https://github.com/gpmerola/deterministic-todo/actions/runs/49045783526) il 13 dicembre 2026 |
| Todo Test installata sul Galaxy | 2380 | verificata via ADB il 13 dicembre 2026, aggiornata dall'app alle 00:33 |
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
Non ancora applicate: `202612130001_agent_proposals.sql` e la nuova API per
agenti 2.0 (sportello «Da approvare»), in attesa dell'accesso dell'utente
([TODO_NEXT](TODO_NEXT.md)).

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
