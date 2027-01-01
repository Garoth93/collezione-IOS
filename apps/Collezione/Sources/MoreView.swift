import SwiftUI
import UniformTypeIdentifiers
import CollezioneCore

struct MoreView: View {
    @Environment(AppModel.self) private var model
    @Environment(CloudBackupService.self) private var cloud
    @Environment(EnrichmentService.self) private var enrichment
    @Environment(\.m3) private var m3
    @State private var photos = true
    @State private var exporting = false
    @State private var document = DataFileDocument(data: Data())
    @State private var type = UTType.json
    @State private var name = ""
    @State private var preparing = false
    @State private var restore = false
    @State private var undo = false
    @State private var copy: URL?

    var body: some View {
        let s = model.data.settings
        Form {
            Group {
                Section {
                    NavigationLink { CategoriesView() } label: { line("Categorie", "square.stack.3d.up.fill", "\(model.data.categories.count)") }
                    NavigationLink { LoansView() } label: { line("Prestiti", "person.2.fill", "\(model.data.items.filter { $0.openLoan != nil }.count)") }
                    NavigationLink { ConditionsEditor() } label: { line("Condizioni", "checkmark.seal.fill", "\(s.conditions.count)") }
                }
                importSection
                onlineSection
                exportSection
                backupSection(s)
                lookSection(s)
                Section { LabeledContent("Versione", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") } footer: { Text("Le ricerche online mandano alle fonti solo il testo o il codice cercato.") }
            }
            .listRowBackground(m3.surfaceContainerLow)
        }
        .m3Form(m3)
        .navigationTitle("Altro")
        .fileExporter(isPresented: $exporting, document: document, contentType: type, defaultFilename: name) { r in
            if case .failure(let e) = r { model.errorMessage = "Export non riuscito: \(e.localizedDescription)" }
            document = DataFileDocument(data: Data())
        }
        .sheet(isPresented: $restore) { CloudRestoreView(firstLaunch: false).environment(\.m3, m3) }
        .confirmationDialog("Annullare l'ultimo import?", isPresented: $undo, titleVisibility: .visible) { Button("Annulla l'import", role: .destructive) { model.undoImport() } } message: {
            Text("I pezzi aggiunti spariscono e quelli aggiornati tornano come prima dell'import, anche se li hai modificati dopo. I pezzi inseriti a mano dopo restano.")
        }
        .confirmationDialog("Tornare a questa copia?", isPresented: Binding(get: { copy != nil }, set: { if !$0 { copy = nil } }), titleVisibility: .visible) {
            Button("Ripristina", role: .destructive) { if let copy { model.restore(copy: copy) } }
        } message: { Text("Sostituisce la collezione attuale. Prima ne salvo un'altra copia.") }
    }

    private func line(_ t: String, _ icon: String, _ n: String) -> some View {
        HStack { Label(t, systemImage: icon); Spacer(); Text(n).foregroundStyle(m3.onSurfaceVariant) }
    }

    private var importSection: some View {
        Section("Importa") {
            Button("Da foto, con l'AI", systemImage: "sparkles") { model.sheet = .prompt }
            Button("JSON da file, appunti o testo", systemImage: "square.and.arrow.down") { model.sheet = .importer("") }
            if let r = model.lastImport {
                Button(role: .destructive) { undo = true } label: {
                    Label { VStack(alignment: .leading) { Text("Annulla ultimo import"); Text("\(r.date.formatted(date: .abbreviated, time: .shortened)) · \(counted(r.added.count, "aggiunto", "aggiunti")), \(counted(r.updated.count, "aggiornato", "aggiornati"))").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant) } } icon: { Image(systemName: "arrow.uturn.backward") }
                }
            }
        }
    }

    private var onlineSection: some View {
        let n = enrichment.isRunning ? 0 : enrichment.waiting.count
        return Section {
            Toggle("Copertine e dati dopo l'import", isOn: Binding(get: { model.data.settings.autoEnrich }, set: { v in model.updateSettings { $0.autoEnrich = v } }))
            if enrichment.isRunning {
                HStack { ExpressiveLoader(size: 22); Text("\(enrichment.done) di \(enrichment.total)"); Spacer(); Button("Ferma") { enrichment.stop() }.buttonStyle(.borderless) }
            } else if n > 0 {
                Button("Completa \(pieces(n)) adesso", systemImage: "wand.and.stars") { enrichment.add(enrichment.waiting) }
            }
        } header: { Text("Ricerca online") } footer: { Text("Riempie solo quello che è vuoto, non sovrascrive niente.") }
    }

    private var exportSection: some View {
        Section {
            Toggle("Con le foto", isOn: $photos)
            Button { exportJSON() } label: { HStack { Label("Esporta JSON completo", systemImage: "square.and.arrow.up"); if preparing { Spacer(); ExpressiveLoader(size: 22) } } }.disabled(preparing)
            Button("Estrai CSV, Excel, PDF o testo", systemImage: "tablecells") { model.sheet = .extract(nil) }.disabled(model.data.items.isEmpty)
        } header: { Text("Esporta") } footer: { Text("Il JSON contiene categorie, campi e pezzi: reimportandolo tornano anche i codici originali. «Estrai» crea invece elenchi da leggere, con i pezzi e le colonne che scegli.") }
    }

    private func backupSection(_ s: AppSettings) -> some View {
        Section {
            Toggle("Backup automatico su iCloud", isOn: Binding(get: { s.cloudBackup }, set: { v in model.updateSettings { $0.cloudBackup = v } }))
            Button {
                Task { if await cloud.backup(force: true) { model.show("Backup salvato", icon: "icloud.fill") } }
            } label: { HStack { Label("Salva adesso", systemImage: "icloud.and.arrow.up"); if cloud.isWorking { Spacer(); ExpressiveLoader(size: 22) } } }
            .disabled(cloud.isWorking || model.data.isEmpty)
            Button("Ripristina da iCloud", systemImage: "icloud.and.arrow.down") { restore = true }
            if !model.safetyCopies.isEmpty {
                Menu {
                    ForEach(model.safetyCopies, id: \.self) { u in Button(model.safetyDate(u).formatted(date: .abbreviated, time: .shortened)) { copy = u } }
                } label: { Label("Copie automatiche sul telefono", systemImage: "clock.arrow.circlepath") }
            }
            if let e = cloud.lastError { Text(e).font(.m3BodySmall).foregroundStyle(m3.error) }
        } header: { Text("Backup") } footer: {
            Text((cloud.lastBackupAt.map { "Ultimo: \($0.formatted(date: .abbreviated, time: .shortened)). " } ?? "") + "Lo trovi in File › iCloud Drive › Backup › collezione.")
        }
    }

    private func lookSection(_ s: AppSettings) -> some View {
        Section("Aspetto") {
            Picker("Tema", selection: Binding(get: { s.appearance }, set: { v in model.updateSettings { $0.appearance = v } })) { ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) } }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Palette.seeds) { seed in
                        let on = seed.hex == s.seed, t = Tones(hex: seed.hex, dark: m3.dark)
                        Button { Haptics.selection(); model.updateSettings { $0.seed = seed.hex } } label: {
                            M3Shape(on ? .sunny : .circle).fill(t.accent).frame(width: 46, height: 46)
                                .overlay { if on { Image(systemName: "checkmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(t.onAccent) } }
                                .animation(.m3FastSpatial, value: on)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(seed.name)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func exportJSON() {
        preparing = true
        Task {
            let d = await model.exportJSON(photos: photos)
            preparing = false
            guard let d else { return model.errorMessage = "Export non riuscito." }
            present(d, .json, BackupFile.fileName(photos ? "export-foto" : "export", ext: "json"))
        }
    }

    private func present(_ d: Data, _ t: UTType, _ n: String) {
        document = DataFileDocument(data: d)
        type = t
        name = n
        exporting = true
    }
}
