import SwiftUI
import CollezioneCore

/// One form for every category: it is drawn from the configuration.
/// Also used to correct the rows of an import (`context` is then the
/// simulated collection, and nothing is written here).
struct ItemEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    var context: CollectionData?
    var onSave: ((ItemDraft) -> Void)?

    @State private var draft: ItemDraft
    @State private var tags: String
    @State private var searching = false
    @State private var scanning = false
    @State private var asked = false
    @State private var discard = false
    private let original: ItemDraft

    init(draft: ItemDraft, isNew: Bool, context: CollectionData? = nil, onSave: ((ItemDraft) -> Void)? = nil) {
        self.isNew = isNew
        self.context = context
        self.onSave = onSave
        original = draft
        _draft = State(initialValue: draft)
        _tags = State(initialValue: draft.item.tags.joined(separator: ", "))
    }

    private var data: CollectionData { context ?? model.data }
    private var category: Category? { data.category(draft.item.categoryID) }
    private var changed: Bool { draft.item != original.item || draft.series != original.series || draft.cover != nil || tags != original.item.tags.joined(separator: ", ") }

    var body: some View {
        let c = category
        NavigationStack {
            Form {
                Group {
                    if let why = draft.item.toVerify { verifySection(why) }
                    photoSection
                    if let dup = duplicates.first { duplicateSection(dup) }
                    mainSection(c)
                    if c?.features.series == true { seriesSection(c!) }
                    fieldsSection(c)
                    commonSection
                    purchaseSection(c)
                    notesSection
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? (draft.item.status == .wish ? "Nuovo desiderio" : "Nuovo pezzo") : draft.item.code.isEmpty ? "Modifica" : draft.item.code)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { if changed { discard = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) { Button("Salva") { save() }.disabled(!canSave) }
            }
            .interactiveDismissDisabled(changed)
            .confirmationDialog("Uscire senza salvare?", isPresented: $discard, titleVisibility: .visible) { Button("Esci senza salvare", role: .destructive) { dismiss() } }
            .alert("Campi obbligatori vuoti", isPresented: $asked) {
                Button("Torna al pezzo", role: .cancel) {}
                Button("Salva lo stesso") { commit() }
            } message: { Text(missing.map(\.name).joined(separator: ", ")) }
            .sheet(isPresented: $searching) {
                OnlineSearchView(choice: CategoryChoice(categoryID: draft.item.categoryID, subcategoryID: draft.item.subcategoryID), initial: query, onPick: apply).environment(\.m3, m3)
            }
            .sheet(isPresented: $scanning) {
                CodeScannerSheet { draft.item.barcode = $0 }.environment(\.m3, m3)
            }
        }
    }

    // MARK: Sections

    private func verifySection(_ why: String) -> some View {
        Section {
            Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(m3.warning)
            Button("Ho controllato, va bene", systemImage: "checkmark") { draft.item.toVerify = nil }
        } header: { Text("Da verificare") }
    }

    private var photoSection: some View {
        Section {
            if let cover = draft.cover {
                HStack(spacing: 14) {
                    Image(uiImage: cover).resizable().scaledToFit().frame(width: 90, height: 126).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Copertina trovata online").font(.m3TitleSmall)
                        Button("Non usarla", role: .destructive) { draft.cover = nil }.buttonStyle(.borderless)
                    }
                }
            }
            PhotosEditor(names: $draft.item.photos)
        }
    }

    private func duplicateSection(_ dup: Item) -> some View {
        Section {
            HStack(spacing: 12) {
                CoverView(photo: dup.cover, category: data.category(dup.categoryID), side: 240, iconSize: 18).frame(width: 44, height: 62).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(dup.status == .wish ? "È già nei desideri" : "Ce l'hai già").font(.m3TitleSmall).foregroundStyle(m3.warning)
                    Text([dup.displayTitle, dup.code, dup.location].filter { !$0.isEmpty }.joined(separator: " · ")).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                }
            }
        }
    }

    private func mainSection(_ c: Category?) -> some View {
        Section {
            CategoryPickers(categories: data.categories, categoryID: Binding(get: { draft.item.categoryID }, set: { if let v = $0 { change(category: v) } }), subcategoryID: Binding(get: { draft.item.subcategoryID }, set: { draft.item.subcategoryID = $0; fillDefaults() }))
            TextField(c?.features.series == true ? "Titolo (vuoto = serie e numero)" : "Titolo", text: $draft.item.title, axis: .vertical).font(.m3TitleMedium)
            if c?.features.barcode == true || !draft.item.barcode.isEmpty {
                HStack {
                    Text("Codice a barre")
                    TextField("—", text: $draft.item.barcode).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
                    Button { scanning = true } label: { Image(systemName: "barcode.viewfinder").font(.title3) }.buttonStyle(.borderless).accessibilityLabel("Scansiona il codice")
                }
            }
            if c?.features.online == true, !(c?.sources(for: draft.item.subcategoryID).isEmpty ?? true) {
                Button("Cerca online copertina e dati", systemImage: "magnifyingglass") { searching = true }
            }
        } footer: {
            if !draft.item.code.isEmpty { Text("Codice \(draft.item.code): non cambia, anche se sposti il pezzo.") } else if draft.item.status == .owned, context == nil { Text("Il codice viene assegnato al salvataggio.") }
        }
    }

    private func seriesSection(_ c: Category) -> some View {
        Section(c.features.seriesLabel) {
            SuggestField(title: c.features.seriesLabel, prompt: "Nome senza numero", text: $draft.series, suggestions: data.series.filter { $0.categoryID == c.id }.map(\.name))
            NumberField(title: c.features.volumeLabel, value: Binding(get: { draft.item.volume.map(Double.init) }, set: { draft.item.volume = $0.flatMap { $0 >= 0 && $0 < 100_000 ? Int($0) : nil } }))
        }
    }

    @ViewBuilder private func fieldsSection(_ c: Category?) -> some View {
        let fields = c?.activeFields(for: draft.item.subcategoryID) ?? []
        if let c, !fields.isEmpty {
            Section(c.name) {
                ForEach(fields) { f in
                    FieldInput(field: f, value: $draft.item.values[f.id], onAddOption: context == nil ? { model.addOption($0, to: f.id, of: c.id) } : nil)
                }
            }
        }
    }

    private var commonSection: some View {
        Section {
            Picker("Stato", selection: $draft.item.status) {
                Text("In collezione").tag(ItemStatus.owned)
                Text("Desiderato").tag(ItemStatus.wish)
            }
            .disabled(!original.item.code.isEmpty)
            Picker("Condizione", selection: $draft.item.condition) {
                Text("—").tag(String?.none)
                ForEach(data.settings.conditions) { Text($0.name).tag(Optional($0.name)) }
                if let k = draft.item.condition, !data.settings.conditions.contains(where: { $0.name == k }) { Text(k).tag(Optional(k)) }
            }
            Stepper("Quantità: \(draft.item.quantity)", value: $draft.item.quantity, in: 1...9999)
            SuggestField(title: "Posizione", prompt: "Scaffale, scatola…", text: $draft.item.location, suggestions: data.locations)
        }
    }

    private func purchaseSection(_ c: Category?) -> some View {
        Section {
            OptionalDateRow(title: "Acquistato il", date: $draft.item.purchaseDate)
            NumberField(title: "Prezzo di acquisto", value: $draft.item.purchasePrice, suffix: "€")
            NumberField(title: "Valore stimato", value: $draft.item.estimatedValue, suffix: "€")
            if c?.features.warranty == true {
                OptionalDateRow(title: "Garanzia fino al", date: $draft.item.warrantyUntil)
                if draft.item.warrantyUntil != nil {
                    Picker("Promemoria", selection: $draft.item.warrantyRemindDays) {
                        Text("No").tag(Int?.none)
                        ForEach([7, 15, 30, 60, 90], id: \.self) { Text("\($0) giorni prima").tag(Optional($0)) }
                    }
                }
            }
        } footer: { if draft.item.quantity > 1 { Text("Prezzo e valore sono per un singolo pezzo.") } }
    }

    private var notesSection: some View {
        Section {
            TextField("Tag, separati da virgola", text: $tags).autocorrectionDisabled()
            TextField("Note", text: $draft.item.notes, axis: .vertical).lineLimit(3...10)
        }
    }

    // MARK: Logic

    private var ready: ItemDraft {
        var d = draft
        d.item.tags = CollectionData.cleanTags(tags.split(separator: ",").map(String.init))
        for f in category?.activeFields(for: d.item.subcategoryID) ?? [] where f.kind == .bool && f.required && d.item.values[f.id] == nil { d.item.values[f.id] = .bool(false) }
        return d
    }

    private var missing: [FieldDefinition] { data.missingRequired(ready.item) }

    private var canSave: Bool {
        let usesSeries = category?.features.series == true && !draft.series.trimmingCharacters(in: .whitespaces).isEmpty
        return category != nil && (usesSeries || !draft.item.title.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    private var duplicates: [Item] {
        guard isNew else { return [] }
        var it = draft.item
        it.barcode = Barcode.normalize(it.barcode)
        it.seriesID = data.findSeries(draft.series, categoryID: it.categoryID, subcategoryID: it.subcategoryID)?.id
        if it.title.isEmpty, !draft.series.isEmpty { it.title = Volumes.title(draft.series, it.volume) }
        return Duplicates.find(it, in: data)
    }

    private var query: OnlineQuery {
        var q = OnlineQuery(item: draft.item, in: data)
        if !draft.series.isEmpty { q.text = draft.series; q.volume = draft.item.volume }
        return q
    }

    /// Same-name fields keep their value; a saved piece is converted by the
    /// core when it is saved, without losing anything.
    private func change(category id: UUID) {
        guard id != draft.item.categoryID else { return }
        let old = category
        draft.item.categoryID = id
        draft.item.subcategoryID = nil
        guard isNew, let old, let new = data.category(id) else { return }
        var values: [UUID: FieldValue] = [:]
        for (k, v) in draft.item.values { if let f = old.field(k), let t = new.field(named: f.name), let nv = t.parse(f.plain(v)) { values[t.id] = nv } }
        draft.item.values = values
        fillDefaults()
    }

    private func fillDefaults() {
        guard isNew else { return }
        var it = draft.item
        data.applyDefaults(&it)
        draft.item = it
    }

    private func apply(_ r: OnlineResult, _ cover: UIImage?) {
        var work = data, it = draft.item
        it.seriesID = nil
        if !draft.series.isEmpty { it.seriesID = work.findOrCreateSeries(draft.series, categoryID: it.categoryID, subcategoryID: it.subcategoryID) }
        it = Enrichment.fill(it, with: r, in: &work, chosenByUser: true)
        if let s = work.series(it.seriesID) {
            draft.series = s.name
            draft.seriesTotal = r.seriesTotal
        }
        it.seriesID = draft.item.seriesID
        draft.item = it
        if it.photos.isEmpty, let cover { draft.cover = cover }
    }

    private func save() { if missing.isEmpty { commit() } else { asked = true } }

    private func commit() {
        let d = ready
        if let onSave { onSave(d); dismiss(); return }
        if d.item.warrantyRemindDays != nil, d.item.warrantyUntil != nil { Task { _ = await Reminders.requestPermission() } }
        let saved = model.save(d)
        Haptics.success()
        model.show(isNew ? (saved.code.isEmpty ? "Aggiunto ai desideri" : "Aggiunto: \(saved.code)") : "Salvato")
        dismiss()
    }
}
