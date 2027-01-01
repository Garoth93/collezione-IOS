import SwiftUI
import CollezioneCore

/// "Estrai": choose the pieces (category, filters, one by one), the columns
/// and the format, then share the file.
struct ExtractView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    /// Pieces already selected in the collection; nil = start from everything.
    var ids: Set<UUID>?

    @State private var format = ExtractFormat.excel
    @State private var categories: Set<UUID> = []
    @State private var filter = ItemFilter()
    @State private var excluded: Set<UUID> = []
    @State private var picked: [ExtractFormat: Set<String>] = [:]
    @State private var covers = true
    @State private var sort = ItemSort.title
    @State private var ascending = true
    @State private var showFilter = false
    @State private var working = false
    @State private var file: SharedFile?

    private struct SharedFile: Identifiable { let url: URL; var id: URL { url } }

    var body: some View {
        let d = model.data
        let found = candidates(d), items = found.filter { !excluded.contains($0.id) }
        let all = Extract.columns(items, in: d)
        let wanted = picked[format] ?? Extract.proposed(format, from: all)
        let columns = all.filter { wanted.contains($0.id) }
        NavigationStack {
            Form {
                Group {
                    Section {
                        ConnectedButtonGroup(segments: ExtractFormat.allCases.map { .init(id: $0, title: $0.title) }, selection: format) { format = $0 }
                            .frame(maxWidth: .infinity)
                    } header: { Text("Formato") } footer: { Text(about) }
                    Section {
                        if ids == nil {
                            Picker("Dove", selection: $filter.status) {
                                Text("Collezione").tag(ItemStatus?.some(.owned))
                                Text("Desideri").tag(ItemStatus?.some(.wish))
                                Text("Tutti e due").tag(ItemStatus?.none)
                            }
                        }
                        if d.categories.count > 1 { chips(d) }
                        if ids == nil {
                            Button { showFilter = true } label: {
                                HStack { Label("Filtri", systemImage: "line.3.horizontal.decrease"); Spacer(); Text(filter.activeCount == 0 ? "Nessuno" : "\(filter.activeCount)").foregroundStyle(m3.onSurfaceVariant) }
                            }
                        }
                        NavigationLink { ExtractPicker(items: found, excluded: $excluded) } label: {
                            HStack { Label("Scegli i pezzi", systemImage: "checklist"); Spacer(); Text("\(items.count) di \(found.count)").foregroundStyle(m3.onSurfaceVariant).monospacedDigit() }
                        }
                        .disabled(found.isEmpty)
                    } header: { Text("Pezzi") } footer: { if ids != nil { Text("Parti dai pezzi selezionati nella collezione.") } }
                    Section {
                        NavigationLink { ExtractColumns(all: all, picked: Binding(get: { wanted }, set: { picked[format] = $0 })) } label: {
                            HStack { Label(format.isTable ? "Colonne" : "Dati da scrivere", systemImage: "tablecells"); Spacer(); Text("\(columns.count) di \(all.count)").foregroundStyle(m3.onSurfaceVariant).monospacedDigit() }
                        }
                        if format == .pdf { Toggle("Copertine", isOn: $covers) }
                        Picker("Ordina per", selection: $sort) { ForEach(ItemSort.allCases, id: \.self) { Text($0.title).tag($0) } }
                        Picker("Verso", selection: $ascending) { Text("Crescente").tag(true); Text("Decrescente").tag(false) }
                    } footer: { if !format.isTable { Text("I pezzi sono divisi per categoria.") } }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Estrai")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    if format == .text {
                        PillButton(title: "Copia", icon: "doc.on.doc.fill", tones: m3.primaryTones, filled: false, height: 58) {
                            UIPasteboard.general.string = Extract.text(items, columns: columns, in: d)
                            Haptics.success()
                            model.show("Lista copiata", icon: "doc.on.doc.fill")
                        }
                    }
                    PillButton(title: working ? "Preparo…" : items.isEmpty ? "Nessun pezzo" : "Estrai \(items.count)", icon: "square.and.arrow.up.fill", tones: m3.primaryTones, height: 58) { make(items, columns) }
                }
                .disabled(items.isEmpty || columns.isEmpty || working)
                .opacity(items.isEmpty || columns.isEmpty || working ? 0.5 : 1)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(m3.surface)
            }
            .sheet(isPresented: $showFilter) { FilterView(filter: $filter).environment(\.m3, m3) }
            .sheet(item: $file) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
            // The filters have one category of their own: kept equal to the chips.
            .onChange(of: filter.categoryID) { _, c in if c != only { categories = c.map { [$0] } ?? [] } }
        }
    }

    private var only: UUID? { categories.count == 1 ? categories.first : nil }

    private var about: String {
        switch format {
        case .csv: return "Tabella semplice, si apre ovunque. Separatore punto e virgola, per Excel in italiano."
        case .excel: return "File .xlsx con filtri, prezzi e date già in formato giusto."
        case .pdf: return "Lista da stampare o mandare, con le copertine."
        case .text: return "Lista semplice da incollare in un messaggio."
        }
    }

    private func candidates(_ d: CollectionData) -> [Item] {
        var f = filter
        if ids != nil { f = ItemFilter(); f.status = nil }
        return Query.run(f, sort: sort, ascending: ascending, in: d).filter { (ids?.contains($0.id) ?? true) && (categories.isEmpty || categories.contains($0.categoryID)) }
    }

    private func chips(_ d: CollectionData) -> some View {
        let have = Set(d.items.filter { ids?.contains($0.id) ?? true }.map(\.categoryID))
        return FlowRow(spacing: 8) {
            Chip(title: "Tutte", selected: categories.isEmpty) { choose([]) }
            ForEach(d.categories.filter { have.contains($0.id) }) { c in
                Chip(title: c.name, icon: c.icon, selected: categories.contains(c.id)) { choose(categories.symmetricDifference([c.id])) }
            }
        }
        .padding(.vertical, 4)
    }

    private func choose(_ c: Set<UUID>) {
        Haptics.selection()
        categories = c
        if filter.categoryID != only {
            filter.categoryID = only
            filter.subcategoryIDs = []
            filter.fields = [:]
        }
    }

    private func make(_ items: [Item], _ columns: [ExtractColumn]) {
        working = true
        let d = model.data, format = format, covers = covers
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                let out: Data
                switch format {
                case .csv: out = Extract.csv(items, columns: columns, in: d)
                case .excel: out = Extract.xlsx(items, columns: columns, in: d)
                case .text: out = Data(Extract.text(items, columns: columns, in: d).utf8)
                case .pdf: out = ExtractPDF.make(Extract.groups(items, columns: columns, in: d), summary: Extract.summary(items, columns: columns), covers: covers)
                }
                let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("Estratti", isDirectory: true)
                try? fm.removeItem(at: dir)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let url = dir.appendingPathComponent(BackupFile.fileName("elenco", ext: format.fileExtension))
                return (try? out.write(to: url, options: .atomic)) == nil ? nil : url
            }.value
            working = false
            if let url { file = SharedFile(url: url) } else { model.errorMessage = "Non riesco a preparare il file." }
        }
    }
}

/// Pieces to leave in or out, one by one.
private struct ExtractPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    let items: [Item]
    @Binding var excluded: Set<UUID>
    @State private var text = ""

    var body: some View {
        let shown = text.isEmpty ? items : items.filter { Search.matches(text, "\($0.title) \($0.code)") }
        let ids = Set(shown.map(\.id)), allOn = excluded.isDisjoint(with: ids)
        List(shown) { it in
            let on = !excluded.contains(it.id)
            Button { Haptics.selection(); if on { excluded.insert(it.id) } else { excluded.remove(it.id) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? m3.primary : m3.outline)
                    CoverView(photo: it.cover, category: model.data.category(it.categoryID), side: 160, iconSize: 14).frame(width: 34, height: 48).clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.displayTitle).font(.m3TitleSmall).foregroundStyle(m3.onSurface)
                        if !it.code.isEmpty { Text(it.code).font(.m3LabelSmall.monospaced()).foregroundStyle(m3.onSurfaceVariant) }
                    }
                }
            }
            .accessibilityAddTraits(on ? .isSelected : [])
            .listRowBackground(m3.surfaceContainerLow)
        }
        .m3Form(m3)
        .searchable(text: $text, prompt: "Cerca")
        .navigationTitle("Pezzi")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(allOn ? "Nessuno" : "Tutti") { if allOn { excluded.formUnion(ids) } else { excluded.subtract(ids) } } } }
    }
}

private struct ExtractColumns: View {
    @Environment(\.m3) private var m3
    let all: [ExtractColumn]
    @Binding var picked: Set<String>

    var body: some View {
        List(all) { c in
            Toggle(c.name, isOn: Binding(get: { picked.contains(c.id) }, set: { if $0 { picked.insert(c.id) } else { picked.remove(c.id) } }))
                .disabled(c.id == "title")
                .listRowBackground(m3.surfaceContainerLow)
        }
        .m3Form(m3)
        .navigationTitle("Dati")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                let full = picked.isSuperset(of: all.map(\.id))
                Button(full ? "Solo titolo" : "Tutti") { picked = full ? ["title"] : Set(all.map(\.id)) }
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
