# CLAUDE.md: regole di lavoro per questa repo

App iOS **nativa (Swift + SwiftUI)** sviluppata senza Mac: il codice si scrive su Linux e si compila **solo** su GitHub Actions (runner macOS). Arriva sull'iPhone con **TestFlight** (`testflight.yml`); il `.ipa` non firmato (`build-ipa.yml`) è il ripiego. Stessa impostazione di `tessere-IOS`, `Ricette-IOS`, `valigia-IOS`, `Eventi-IOS`.

## Vincoli fissi

- **Niente logica scritta per una categoria specifica.** Categorie, campi, funzioni e fonti sono dati. `Presets.swift` è l'unico file che nomina giochi, carte e simili, ed è solo il contenuto iniziale.
- Il codice articolo si assegna solo in `CollectionData.save` / `takeCode`, non cambia e non si riusa. I contatori possono solo crescere, anche dopo import totale, ripristino o annullamento.
- Nessun dato va perso: un campo tolto o cambiato di tipo si archivia.
- L'import non scrive niente prima della conferma: l'anteprima è l'import eseguito su una copia.
- Le fonti online riempiono solo i campi vuoti.
- Nativo vero, nessun `.xcodeproj` committato (XcodeGen da `apps/Collezione/project.yml`).
- Mai committare segreti, certificati, profili, `.p8`, Team ID, dati personali, backup o foto. Test solo con dati sintetici (`... TEST`).
- Non modificare impostazioni della repo o secrets: spiegare all'utente cosa fare.

## Struttura

| App | Package logica | Bundle ID | Target |
|---|---|---|---|
| Collezione | CollezioneCore | `com.garoth93.collezione` | iOS 26.0 |

Container iCloud `iCloud.com.garoth93.backup`, sottocartella `collezione`. Niente widget, niente App Group.

### `packages/CollezioneCore` (solo Foundation, testato su Linux)

- `Models.swift`: `Category`, `FieldDefinition`, `FieldValue`, `Item`, `Series`, `Loan`, `CollectionData`, formati italiani (`Fmt`), ricerca (`Search`). Decodifica tollerante.
- `DataOps.swift`: tutte le modifiche ai dati, codici, volumi, codici a barre, doppioni.
- `Query.swift`: filtri, ordinamenti, statistiche, promemoria.
- `Online.swift`: richieste e lettura delle fonti (la rete la fa l'app), `Enrichment`.
- `ImportParser.swift`, `ImportPlan.swift`: lettura tollerante e simulazione dell'import, `ImportRecord` per annullarlo.
- `PromptBuilder.swift`: prompt per l'AI generato dalla configurazione; un test reimporta il suo esempio.
- `Backup.swift`: export, piano dei backup iCloud.
- `Extract.swift`: elenchi CSV, Excel (.xlsx scritto a mano, zip senza compressione) e testo; il PDF è in `ExtractPDF.swift` nell'app.

### `apps/Collezione`

- `AppModel.mutate` è l'unico punto di modifica (mai leggere `data` dentro la closure).
- `ItemDraft`: un pezzo non salvato tiene la serie come **nome**; la serie nasce al salvataggio.
- `CoverCropper.swift`: copertine ritagliate dalle foto dell'utente. L'AI scrive solo `foto` e `riquadro` (millesimi), mai immagini; l'app ritaglia e raddrizza in locale (Vision). I file si scrivono solo alla conferma dell'import.
- `OnlineService.swift`: `OnlineClient` (pause tra le richieste), `Online.complete` (catena di fonti), `EnrichmentService` (coda dopo l'import).
- Foto in `Application Support/Collezione/Photos`; le orfane si cancellano solo se non servono ad annullare l'import o alle copie automatiche.

## Fonti online

Tutte gratuite e senza chiave. Google Books è escluso: senza chiave la quota è zero.

## CI

- `screenshots.yml` (a mano, o se cambia `Demo.swift`): apre la build Debug nel simulatore con dati finti (`Demo.swift`) e carica le immagini; fallisce se una schermata va in crash.
- `test-linux.yml` e `build-simulator.yml` a ogni push; `build-ipa.yml` e `testflight.yml` su `main` e `claude/**`.
- Runner `macos-26`, Xcode 26.6. Numero di build = numero del run. `MARKETING_VERSION` si alza a mano.
- Test in locale: `docker run --rm -v "$PWD":/src -w /src swift:6.0-noble swift test --package-path packages/CollezioneCore`

## Regole di lavoro (per Claude)

1. Dopo ogni push controllare la CI e correggere fino al verde. Mai dire "funziona" se non è verde.
2. L'interfaccia si controlla dagli screenshot della CI; fotocamera, iCloud e notifiche solo sul telefono: dire all'utente cosa verificare.
3. Grafica Material 3 Expressive (`Shared/Expressive.swift`, `Shared/Theme.swift`): usare i componenti esistenti, niente `ProgressView`.
4. Testi e permessi in italiano. Nessun identificatore di modello AI nei commit.
