# Galaxy S21, misure del 10 dicembre 2026, build 364

Todo Test 2.148.0-dev (versionCode 2364) installata in place con
`make todo-test` via USB, dati conservati. Nessuna scrittura su dati reali:
avvio e RAM sul package operativo solo leggendo, scorrimento nel package
separato `.dev.validation` con fixture sintetiche. Esiti grezzi:
[JSONL](2026-12-10-galaxy-performance-364.jsonl).

Condizioni: telefono in carica via USB, batteria 41,7 °C, stato termico
Android 2 (throttled). Le misure del 13 ottobre erano a freddo e senza
throttling: i confronti sotto sono indicativi, non prove di regressione o
miglioramento.

## Avvio

`python3 tools/device_startup.py --serial SERIAL`, `am start -W`, `TotalTime`
in ms (visualizzazione dell'Activity, non caricamento completo dei dati):

| Condizione | Build 364 | Build 263 (13 ottobre) | Build 260 |
| --- | --- | --- | --- |
| Processo chiuso | 341 / 294 / 319 (mediana 319) | 319 / 266 / 316 (316) | 428 / 322 / 314 (322) |
| Ripresa dall'Home | 73 / 67 / 69 (69) | 54 / 63 / 56 (56) | non misurata |

Due avvii a freddo aggiuntivi per RAM e jobscheduler: 409 e 358 ms. L'avvio
a freddo è stabile in cento build; la ripresa è circa 13 ms più lenta, entro
quanto il throttling può spiegare.

## RAM (dumpsys meminfo, KB)

| Momento | PSS totale | Java | Native | Code | Grafica | RSS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 12 s dopo un avvio a freddo, Oggi visibile | 170.656 | 22.748 | 51.416 | 44.892 | 22.391 | 287.087 |
| 20 s dopo Home | 132.727 | 4.176 | 44.276 | 52.448 | 1.552 | 244.172 |

In background la grafica scende da 22 a 1,5 MB e lo heap Java da 23 a 4 MB,
come previsto dalla pulizia della cache immagini (2.24.1). Build 260: PSS
185.377 / 165.259 KB in condizioni non equivalenti. Le parti più grandi
restano native heap (circa 44–51 MB) e codice mappato (45–52 MB).

## Scorrimento della Settimana

`python3 tools/device_performance.py --serial SERIAL --scenario calendar`:
vera `AgendaWeekView`, 12 eventi al giorno, dieci campioni da sei cambi di
pagina animati. Build p95 per campione (ms): 31,4 / 75,7 / 45,6 / 36,2 /
56,9 / 59,5 / 56,6 / 54,7 / 58,8 / 58,2, **mediana 56,8**; massimo 52,7–169,8.
Raster p95 8,3–19,5. Frame in 1,8 s: 75–93; oltre 16,7 ms: 7–16 per campione.

Riferimenti: build 263 a freddo 41,4 / 79,4 / 77,0; build 267 con stato
termico 3 mediana 102,9; build 269 (ritirata) 41,5
([calendar-week-build](2026-10-13-calendar-week-build.md)). Ogni cambio di
pagina resta sopra il budget di un frame: è il collo di bottiglia percepibile
più chiaro. È la prima misura sul Galaxy dopo gli a capo memorizzati della
build 278 ([nota](2026-10-16-backup-isolate-and-week-wrap.md)): i titoli
sintetici si ripetono fra i campioni, quindi la cache è calda, eppure la
mediana resta vicina a quella della 263. Il costo residuo è la costruzione
dei widget, non il calcolo degli a capo. L'elenco e il mese del Calendario non hanno un harness e non sono
stati misurati.

## Job dei promemoria

`dumpsys jobscheduler` dopo l'installazione: il job 7310 (trigger sul
provider) riporta `Trigger update delay: +30s0ms` e `Trigger max delay:
+2m0s0ms`. La prima installazione aveva lasciato in coda il job della 363
(+1 s / +5 s): corretto nella stessa build, `schedule` lo sostituisce quando
i ritardi differiscono.

Osservazione: `am force-stop` cancella i job del package (2 job in coda prima,
0 dopo). Al riavvio l'app li riprogramma e il job giornaliero periodico parte
subito (flex uguale all'intervallo di un giorno), seguito da un REFRESH,
mentre l'app ha già aggiornato i promemoria in primo piano. Nell'uso normale
il force-stop è raro; nelle misure ha prodotto cinque esecuzioni giornaliere
in cinque minuti, ciascuna sotto 1 s.

## Ottimizzazioni proposte, per impatto (non implementate)

Aggiornamento: le prime due sono nella build 365
([misure](2026-12-10-week-page-365.md)).

1. **Cambio pagina della Settimana.** Mediana build p95 57 ms, tre o più
   frame persi a ogni cambio. Ritentare il disegno di ogni evento in un solo
   elemento della build 269 (circa il 60% in meno) misurando le parole con lo
   stesso stile, temi compresi, usato dalla 268 per gli a capo, e accettarlo
   solo se le quattro immagini di riferimento di
   `test/agenda_week_golden_test.dart` restano identiche.
2. **Impaginazione della settimana fuori dall'animazione.** Calcolare
   l'impaginazione dei giorni adiacenti prima del gesto e riusarla, così il
   frame dell'animazione costruisce soltanto widget già impaginati. Va
   misurato con lo stesso harness nello stesso processo.
3. **Misura del tempo al contenuto.** `TotalTime` misura solo l'Activity.
   Un `reportFullyDrawn` quando Oggi mostra le attività da SQLite darebbe il
   tempo percepito reale e una base per decidere se ottimizzare l'avvio;
   oggi i numeri non lo giustificano.
4. **Job giornaliero ridondante dopo riprogrammazione.** Saltare l'esecuzione
   giornaliera e il REFRESH quando l'impronta dei prossimi otto giorni è
   uguale a quella dell'ultimo piano riuscito (come già fa il trigger) o
   quando un piano in primo piano è appena terminato. Impatto piccolo su
   batteria e CPU.
5. **Native heap.** 44–51 MB anche in background: una ripartizione
   (cache SQLite, isolate Drift, motore) direbbe se vale ridurre
   `cache_size` o chiudere risorse in background. Nessun intervento senza
   questa misura.
