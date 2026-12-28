# Google Play, archiviato

Dal 7 dicembre 2026 (build 361), su richiesta dell'utente, il repository non compila e non
carica più nulla su Play. Ultima versione accettata nel track `internal`: 2.143.0, build
359. Non riattivare senza richiesta esplicita.

Esistono ancora, fuori dal repository: app e track in Play Console, Play App Signing,
account di servizio e secret `PLAY_SERVICE_ACCOUNT_JSON` in GitHub. Sul Galaxy la build
Play è `disabled-user`: conserva i suoi dati e non va disinstallata senza una decisione.

Il codice è nel tag `archive/google-play-b360`. Ripristino passo per passo, firma e
recovery sono nella
[versione integrale](https://github.com/gpmerola/deterministic-todo/blob/505647b/docs/archive/GOOGLE_PLAY.md).
Attenzione: il `versionCode` deve superare 359 e la firma Play non è intercambiabile con
quella degli APK diretti.
