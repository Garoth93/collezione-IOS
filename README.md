# Collezione

App iPhone nativa (Swift, SwiftUI, iOS 26) per gestire collezioni di ogni tipo: giochi, carte, fumetti, manga, fotografia e qualsiasi categoria creata dall'app.

- Anagrafica generica: categorie, sottocategorie, campi extra e funzioni sono dati, non codice.
- Codice univoco `CATEGORIA-SOTTOCATEGORIA-0001`, mai cambiato e mai riusato.
- Scansione dei codici a barre con avviso doppione offline, ricerca online, raffica di volumi.
- Serie con i buchi, desideri, prestiti, garanzie, statistiche.
- Import JSON con anteprima e annullamento, prompt per l'import da foto con l'AI, export JSON.
- Estrazione di elenchi in CSV, Excel, PDF e testo, con filtri, categorie e selezione multipla.
- Dati solo sul telefono, backup in iCloud Drive.

La build si fa solo su GitHub Actions (nessun `.xcodeproj` nella repo). Regole di lavoro, struttura e fonti online: [CLAUDE.md](CLAUDE.md).

## Configurazione (una volta)

1. developer.apple.com › Identifiers: App ID esplicito `com.garoth93.collezione` con iCloud, container `iCloud.com.garoth93.backup`.
2. App Store Connect › App: nuova app iOS con quel bundle ID, SKU `collezione-ios`.
3. GitHub › Settings › Secrets and variables › Actions: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`.

Ogni push su `main` o `claude/**` che tocca l'app parte per TestFlight.
