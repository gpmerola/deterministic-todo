# Stato corrente

Aggiornato il 30 dicembre 2026. Solo ciò che è vero oggi: le versioni sono in
[CHANGELOG](CHANGELOG.md), le voci aperte in [TODO_NEXT](TODO_NEXT.md), il quadro
d'insieme in [SISTEMA](docs/SISTEMA.md).

## Versioni distribuite

| Canale | Versione | Stato |
|---|---|---|
| Stabile (Web e APK diretti) | 2.198.0, build 418 | Merge `48e746f`, [run 52273297112](https://github.com/gpmerola/deterministic-todo/actions/runs/52273297112), 28 dicembre 2026; `release-info.json` riletto lo stesso giorno |
| Todo Test (`.dev`) | 2.203.0, build 425 | [Canale di prova](https://github.com/gpmerola/deterministic-todo-releases/releases/tag/todo-test-latest). Stima lavoro privato semplificata. |
| Ultima verifica di Todo Test sul Galaxy S21 | 2.203.0-dev, codice Android 2425 | Installazione, avvio e Stima lavoro privato con dati reali verificati via ADB il 30 dicembre 2026. Dati conservati. |
| Google Play | 2.143.0, build 359 | [Archiviato](docs/archive/GOOGLE_PLAY.md) |

Le build 419 e 420 sono confluite in `main` con la [PR 92](https://github.com/gpmerola/deterministic-todo/pull/92).
Sul Galaxy, Todo Validation ha verificato i collegamenti manuali e i suggerimenti
da Oggi senza progetto usando dati sintetici e intercettando il link prima
dell’apertura. Sul Web locale la build release ha conservato i dati dopo il
refresh HTTPS. Il Web pubblico resta alla versione stabile.

La build 418 non era stata provata sul telefono prima della pubblicazione.
Il ritorno a una build precedente alla 401 sugli stessi dati non è supportato.
Esportare prima un backup.

## Server

Il 28 dicembre 2026 la prima [pubblicazione server](docs/operations/SERVER_DEPLOY.md)
con `make server-deploy` ha applicato la migrazione dell’indice e aggiornato
`email-tasks`. Il successivo `make server-plan` ha confermato tutte le 28
migrazioni Supabase e i tre script Google allineati a `main` (`349a43c`).

| Funzione | Stato |
|---|---|
| [Contesto](docs/architecture/EMAIL_TASKS.md#indice-per-contesto) | Attivo. Il primo ciclo automatico ha prodotto un indice valido di 20 schede il 28 dicembre 2026. Verificato il conteggio sul server. |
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
