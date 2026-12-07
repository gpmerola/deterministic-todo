# Mappa della documentazione

Questo indice instrada verso la fonte autorevole senza duplicarne lo stato.

## Orientamento

- [README del prodotto](../README.md): scopo, uso e sviluppo essenziale.
- [Stato corrente](../STATUS.md): versione distribuita, verifiche e limiti.
- [Prossime attività](../TODO_NEXT.md): checklist operativa ordinata per priorità.
- [Handoff tecnico](HANDOFF.md): contesto necessario per riprendere il lavoro.
- [Changelog](../CHANGELOG.md): comportamento distribuito per versione.
- Archivi mensili di [stato](archive/status/2026-10.md) e
  [changelog](archive/changelog/2026-10.md): esiti e versioni precedenti,
  storici e non fonte dello stato corrente.

## Architettura

- [Architettura applicativa](ARCHITETTURA.md): dominio Todo, persistenza,
  sincronizzazione, confini e invarianti.
- [API per agenti esterni](architecture/AGENT_API.md): token revocabili,
  attività, calendario Google e fasce Semble via REST e MCP.
- [Assistente AI](architecture/AI_ASSISTANT.md): chiave API nel Keystore,
  verifica senza contenuti, regole per le funzioni future.
- [Tappe di comportamento per build](architecture/BUILD_MILESTONES.md):
  paragrafi storici spostati dal README.
- [Agenda unificata](architecture/AGENDA.md): calendari di sistema Android
  in sola lettura, duplicati, link riunioni, privacy.
- [Movimento archiviato](archive/MOVIMENTO.md): cosa resta del modulo Android
  (solo passi), cosa è archiviato nel tag `archive/movimento-completo-b189` e
  come ripristinarlo. Documenti storici GPS/Amazfit in `archive/`, insieme
  all'[handoff storico](archive/HANDOFF_2026-08.md) e alla
  [cronologia performance Movimento](archive/MOVIMENTO_PERFORMANCE.md).

L'hotspot noto è `lib/data/sync/sync_service.dart`; dalla build 189 viste,
ricerca, composer e aggiornamenti sono stati estratti da `lib/main.dart`
([struttura della shell](architecture/TODO_PLANNING_MODEL.md#struttura-della-shell)). La sua dimensione è debito
tecnico registrato, non autorizzazione a dividerlo durante un fix non correlato.
Ogni estrazione futura deve preservare test e comportamento pubblico.

## Operazioni

- [Release coordinata](operations/RELEASE.md)
- [Google Play, canale archiviato dalla build 361](archive/GOOGLE_PLAY.md)
- [ADB (USB e Debug wireless) e diagnostica Movimento](operations/ADB_WIFI.md)
- [Web](operations/WEB.md)
- [Backup e recovery](operations/BACKUP_RECOVERY.md)
- [Performance e aggiornamenti Android](ANDROID_PERFORMANCE_E_AGGIORNAMENTI.md)

## Evidenze

- [Baseline diagnostica Web/Android 8 agosto 2026](diagnostics/2026-08-08-web-android.md)

I report datati sono evidenze immutabili, non fonti dello stato corrente. Se un
fatto cambia, aggiornare `STATUS.md`, `TODO_NEXT.md` o il runbook pertinente e
lasciare il report storico invariato.
