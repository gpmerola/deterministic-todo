# Tariffe della Stima lavoro privato

Come aggiornare la [stima](../architecture/AGENDA.md#stima-lavoro-privato)
quando arrivano una tariffa, un contratto, uno statement o un nuovo tipo di
appuntamento.

## Dove sta ogni cosa

Gli importi usati dall'app stanno solo in `PrivateFee`, in
`lib/domain/private_earnings.dart`; `privateFeeFor` decide quale si applica.
Fonti, corrispondenza e statement restano nel Second Brain, scheda
«AREA: carriera». Questo repository è pubblico: non inserire statement, totali
mensili, email, nomi di persone o dati di pazienti, nemmeno nei test.

## Che cosa può arrivare

| Arriva | Che cosa fare |
|---|---|
| Tariffa confermata per iscritto | Aggiornare la scheda, poi il codice con la sua decorrenza |
| Tariffa «in revisione» o solo dedotta | Annotarla nella scheda, nessuna modifica al codice |
| Contratto aggiornato | Confrontare tutte le voci di `PrivateFee`, non solo quella attesa |
| Statement del mese precedente | [Confronto](#confronto-con-lo-statement) con lo stesso mese nell'app |
| Tipo di appuntamento nuovo o rinominato | Appare fra «senza prezzo»: cercare la tariffa, poi aggiungere il riconoscimento |

Se le fonti non concordano, vale ciò che è stato pagato per le visite passate e
l'ultima comunicazione scritta e confermata per quelle future. Il conflitto si
segnala all'utente. Senza una fonte la visita resta senza prezzo.

## Decorrenza

La stima si ricalcola a ogni apertura, anche per i tre mesi precedenti.
Cambiare un importo in `PrivateFee` cambia quindi anche i mesi già pagati.
Lo [storico](../architecture/AGENDA.md#storico-mensile-build-430) conserva invece
la tariffa del momento in cui il mese è stato salvato.

Quando una tariffa cambia, lasciare la voce esistente e aggiungerne una nuova;
`privateFeeFor` sceglie in base a `entry.start`, come già fa per ASD. La voce
vecchia si può togliere quando nessun mese consultabile la usa più.

L'app conosce la data della visita, non quella della prenotazione. Se la
decorrenza dipende dalla prenotazione, serve un segno nel titolo, come «OLD»
per ASD. Senza quel segno la visita resta senza prezzo.

## In attesa: nuovo percorso ASD

Riguarda chi prenota dal 7 dicembre 2026: tre appuntamenti invece di quattro. Prima di
modificare il codice servono importo confermato, ripartizione fra gli
appuntamenti, validità per i minori e decorrenza.

| Risposta | Modifica |
|---|---|
| Un importo per ogni appuntamento | Una voce per fase, riconosciuta da titolo e durata |
| Pagamento in una o due fasi | Voci solo su quelle fasi, come ADHD; le altre a zero, da non elencare fra «senza prezzo» |
| Solo un totale, senza ripartizione | Nessuna modifica: chiedere la ripartizione |
| Importo diverso per i minori | Voce separata, riconosciuta come `childInitial` |
| Cambia anche il vecchio percorso | Nuova voce con decorrenza; £138 resta per le visite precedenti |

I titoli reali del nuovo percorso vanno letti in Semble prima di scrivere il
riconoscimento. Oggi il codice non gestisce una fase inclusa a zero: va aggiunta
se la risposta è la seconda.

## Applicare una tariffa

1. Aggiornare la scheda del Second Brain con importo, decorrenza e fonte.
2. Aggiungere la voce e il riconoscimento, con test su titolo, durata, giorno
   prima e giorno della decorrenza, e un titolo simile che non deve valere.
3. Aggiornare CHANGELOG e, se cambia una regola, questa pagina. Togliere da
   [TODO_NEXT](../../TODO_NEXT.md) la voce risolta.
4. Eseguire `make check` e `make check-timezones`, poi `make todo-test`.
5. Sul telefono controllare il mese corrente e un mese già pagato: il secondo
   non deve cambiare.

## Confronto con lo statement

Va fatto entro tre mesi, perché l'elenco delle singole visite non si conserva:
dei mesi più vecchi restano i totali dello Storico. In **Stima lavoro privato** scegliere il mese e confrontare prima il
numero di visite per tipo, poi gli importi.

| Differenza | Causa da verificare |
|---|---|
| Più visite nell'app | Visita saltata ma non segnata DNA o cancellata in Semble |
| Meno visite nell'app | DNA o cancellazione tardiva pagata, tipo «senza prezzo», visita fuori da Semble |
| Stesso numero, importo diverso | Tariffa o decorrenza da correggere |
| Differenza a cavallo del mese | Lo statement attribuisce la visita a un altro mese |

Non modificare una tariffa per far tornare un totale. Registrare l'esito nel
Second Brain e correggere il codice solo quando la causa è identificata.
