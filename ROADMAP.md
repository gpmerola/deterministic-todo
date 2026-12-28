# Direzione

Lavoro di medio e lungo termine. Le voci pronte sono in [TODO_NEXT](TODO_NEXT.md),
lo stato reale in [STATUS](STATUS.md).

## Un solo sistema con il Second Brain

Intenzione dell'utente, 28 dicembre 2026: chiudere il cerchio e arrivare, un passo
alla volta, alla fusione completa fra Todo e Second Brain. Ogni aggiornamento
dovrebbe avvicinare a questo risultato.

**Punto di arrivo.** Quello che sai e quello che devi fare si leggono e si
aggiornano come un unico sistema: ogni attività conosce il suo contesto, ogni
scheda conosce le sue attività aperte e concluse, e un fatto cambiato da una
parte arriva all'altra senza ricopiarlo.

**Che cosa non cambia lungo la strada.** Fondere significa collegare, non copiare
tutto ovunque:

- un fatto ha una sola fonte, dichiarata; il resto rimanda o deriva;
- Todo funziona subito e senza rete, con SQLite come fonte delle attività;
- le modifiche alle schede le approva l'utente;
- nessun identificativo di pazienti fuori dai sistemi del Trust;
- ogni passo è utile da solo e si può annullare.

**Passi.** L'ordine può cambiare con l'uso; ogni fase richiede il consenso.

| Passo | Risultato | Stato |
|---|---|---|
| Dal Second Brain a Todo | Bozze, scadenze, schede riunione, proposte | Attivo ([EMAIL_TASKS](docs/architecture/EMAIL_TASKS.md)) |
| Presente di Todo nel Second Brain | Copia oraria | Attivo ([SECOND_BRAIN](docs/operations/SECOND_BRAIN.md)) |
| Passato di Todo nel Second Brain | Archivio mensile | Codice pronto, da attivare ([fase 1](docs/architecture/SECOND_BRAIN_LINK.md)) |
| Collegamento | Ogni attività legata alla sua scheda | Specifica (fase 2) |
| Vista per scheda | Aperte, ferme e concluse di un progetto | Idea (fase 3) |
| Ritorno alla scheda | Aggiornamento approvato e scritto dall'app | Idea |
| Un solo elenco di azioni | DASHBOARD AZIONI e Todo senza doppioni | Decisione aperta |

**Decisione aperta.** Oggi l'elenco ufficiale delle azioni è DASHBOARD AZIONI e
Todo contiene solo i passi di breve periodo (D08 nel REGISTRO DECISIONI). La
fusione completa richiederà di scegliere quale dei due resta la fonte. È una
scelta dell'utente, da fare quando il collegamento sarà in uso: nessun passo
precedente la dà per presa.

**A ogni aggiornamento.** Chi progetta una modifica si chiede se può avvicinare al
punto di arrivo senza allargare il compito, e se crea un doppione o un dato senza
collegamento che lo allontanerebbe. Correzioni e lavori non pertinenti
procedono normalmente.
