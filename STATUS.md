# Stato corrente

Aggiornato il 28 dicembre 2026. Solo ciò che è vero oggi: le versioni sono in
[CHANGELOG](CHANGELOG.md), le voci aperte in [TODO_NEXT](TODO_NEXT.md), il quadro
d'insieme in [SISTEMA](docs/SISTEMA.md).

## Versioni distribuite

| Canale | Versione | Stato |
|---|---|---|
| Stabile (Web e APK diretti) | 2.198.0, build 418 | Merge `48e746f`, [run 52273297112](https://github.com/gpmerola/deterministic-todo/actions/runs/52273297112), 28 dicembre 2026; `release-info.json` riletto lo stesso giorno |
| Todo Test (`.dev`) | 2.198.0, build 418 | Pubblicata da GitHub il 28 dicembre 2026 |
| Todo Test sul Galaxy | 2389 | Ultima installazione verificata via ADB, 14 dicembre 2026; quella attuale non è stata riletta |
| Google Play | 2.143.0, build 359 | [Archiviato](docs/archive/GOOGLE_PLAY.md) |

La build 418 non è stata provata sul telefono prima della pubblicazione. Tornare a una
build precedente alla 401 sugli stessi dati non è previsto: esportare prima un backup.

## Server

Supabase ha tutte le 27 migrazioni del repository, con l'impronta attesa, e i tre script
Google coincidono con `main`: verificato con `make server-plan` il 28 dicembre 2026
([procedura](docs/operations/SERVER_DEPLOY.md)). La prima pubblicazione con
`make server-deploy` è ancora da fare.

| Funzione | Stato |
|---|---|
| [Email e proposte](docs/architecture/EMAIL_TASKS.md) | Attive dal 24 dicembre 2026 |
| [Copia oraria](docs/operations/SECOND_BRAIN.md) | Attiva; chiave valida un anno dal 6 ottobre 2026 |
| [Archivio mensile](docs/operations/SECOND_BRAIN.md) | Attivo; prima copia riuscita il 28 dicembre 2026, chiave fino al 28 dicembre 2027 |
| Copie di Todo nel cloud | 7 giornaliere, 4 settimanali, 6 mensili |
| [Da approvare](docs/architecture/AGENT_PROPOSALS.md) e API agenti 2.0 | Archiviati, mai attivati |

## Dispositivo di collaudo

Galaxy S21 (`arm64-v8a`): Todo Test è il solo client operativo; la build Play 121 resta
installata ma `disabled-user` ([canale](docs/operations/ANDROID_DEV_CHANNEL.md)). ADB solo
via USB autorizzata o Debug wireless sulla stessa rete ([ADB](docs/operations/ADB_WIFI.md)).

## Scelte in vigore

Le tre copie di sicurezza (locale settimanale, cloud, export JSON) restano tutte. Per
Semble la chiave API del 2 novembre 2026 è in uso; iCal e calendario Google restano come
riserva. Importazione da Todoist e cattura con AI sono state rimosse (tag
`archive/todoist-import-b359` e `archive/ai-capture-b360`).

Gli esiti delle release precedenti sono nella cronologia git
([al commit `505647b`](https://github.com/gpmerola/deterministic-todo/blob/505647b/STATUS.md)).
