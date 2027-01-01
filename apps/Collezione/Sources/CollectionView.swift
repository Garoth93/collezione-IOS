import SwiftUI
import CollezioneCore

struct CollectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(EnrichmentService.self) private var enrichment
    @Environment(\.m3) private var m3
    @State private var showFilter = false
    @State private var selection: Set<UUID>?
    @State private var confirmDelete = false
    @State private var deleting = false
    @AppStorage("sort") private var sort = ItemSort.added.rawValue
    @AppStorage("sortUp") private var ascending = false

    var body: some View {
        @Bindable var model = model
        let owned = model.data.items.filter { $0.status == .owned }
        let list = Query.run(model.filter, sort: ItemSort(rawValue: sort) ?? .added, ascending: ascending, in: model.data)
        // Only what is on screen can be deleted: a filter also narrows the choice.
        let chosen = (selection ?? []).intersection(list.map(\.id))
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ExpressiveHero(overline: "La mia", title: "Collezione", subtitle: owned.isEmpty ? nil : pieces(owned.reduce(0) { $0 + $1.quantity }))
                if enrichment.isRunning { progress }
                if !owned.isEmpty {
                    categories(owned)
                    bar(count: list.count)
                }
                if owned.isEmpty {
                    if model.isLoaded {
                        EmptyStateView(icon: "square.grid.2x2.fill", title: "Ancora niente qui", message: "Scansiona un codice a barre, cerca online, scrivi a mano o fotografa lo scaffale: usa il pulsante in basso.")
                    } else { ExpressiveLoader(size: 48).frame(maxWidth: .infinity).padding(60) }
                } else if list.isEmpty {
                    EmptyStateView(icon: "magnifyingglass", title: "Nessun pezzo trovato", message: "Prova a togliere qualche filtro.")
                } else {
                    ItemsView(items: list, grid: model.data.settings.gridView, selection: $selection)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .background(m3.surface)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top) { Color.clear.frame(height: 0) }
        .overlay(alignment: .bottomTrailing) {
            if selection == nil { FABMenu(icon: "plus", title: "Aggiungi", actions: AppSheet.insertActions(model)).padding(16) }
        }
        .safeAreaInset(edge: .bottom) { if selection != nil { selectionBar(chosen, all: Set(list.map(\.id))) } }
        .toolbar(selection == nil ? .visible : .hidden, for: .tabBar)
        .confirmationDialog("Eliminare \(pieces(chosen.count))?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Elimina \(pieces(chosen.count))", role: .destructive) { remove(chosen) }
        } message: { Text(chosen.count > 1 ? "Prima salvo una copia automatica: per tornare indietro vai in Altro › Copie automatiche sul telefono. I codici non verranno riusati." : "Il codice non verrà riusato.") }
        #if DEBUG
        .onChange(of: model.isLoaded, initial: true) { _, on in if on, Demo.screen?.hasPrefix("select") == true { selection = Set(list.prefix(2).map(\.id)) } }
        #endif
        .sheet(isPresented: $showFilter) { FilterView(filter: $model.filter).environment(\.m3, m3) }
    }

    private func selectionBar(_ chosen: Set<UUID>, all: Set<UUID>) -> some View {
        VStack(spacing: 10) {
            HStack {
                Button("Annulla") { withAnimation(.m3Effects) { selection = nil } }
                Spacer()
                Text(counted(chosen.count, "selezionato", "selezionati")).font(.m3TitleSmall).monospacedDigit().foregroundStyle(m3.onSurface)
                Spacer()
                Button(chosen == all ? "Nessuno" : "Tutti (\(all.count))") { Haptics.selection(); selection = chosen == all ? [] : all }
            }
            .font(.m3LabelLarge)
            HStack(spacing: 10) {
                PillButton(title: "Estrai", icon: "square.and.arrow.up.fill", tones: m3.primaryTones, height: 54) { model.sheet = .extract(chosen) }
                PillButton(title: deleting ? "Elimino…" : "Elimina", icon: "trash.fill", tones: m3.errorTones, height: 54) { confirmDelete = true }
            }
                .disabled(chosen.isEmpty || deleting).opacity(chosen.isEmpty || deleting ? 0.5 : 1)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(m3.surfaceContainer)
    }

    private func remove(_ ids: Set<UUID>) {
        deleting = true
        Task {
            if await model.deleteMany(ids) { selection = nil }
            deleting = false
        }
    }

    private var progress: some View {
        HStack(spacing: 12) {
            ExpressiveLoader(size: 26)
            Text("Cerco copertine e dati: \(enrichment.done) di \(enrichment.total)").font(.m3LabelLarge).foregroundStyle(m3.onSecondaryContainer)
            Spacer()
            Button("Ferma") { enrichment.stop() }.font(.m3LabelLarge)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(m3.secondaryContainer, in: Capsule())
    }

    private func categories(_ owned: [Item]) -> some View {
        let counts = Dictionary(grouping: owned, by: \.categoryID).mapValues(\.count)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "Tutto", selected: model.filter.categoryID == nil) { select(nil) }
                ForEach(model.data.categories.filter { counts[$0.id] != nil }) { c in
                    Chip(title: "\(c.name) \(counts[c.id] ?? 0)", icon: c.icon, selected: model.filter.categoryID == c.id) { select(c.id) }
                }
            }
        }
        .scrollClipDisabled()
    }

    private func select(_ id: UUID?) {
        Haptics.selection()
        model.filter.categoryID = model.filter.categoryID == id ? nil : id
        // These depend on the category.
        model.filter.subcategoryIDs = []
        model.filter.fields = [:]
    }

    private func bar(count: Int) -> some View {
        @Bindable var model = model
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(m3.onSurfaceVariant)
                TextField("Cerca titolo, codice, tag, campi…", text: $model.filter.text).autocorrectionDisabled().submitLabel(.search)
                if !model.filter.text.isEmpty {
                    Button { model.filter.text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(m3.outline) }.accessibilityLabel("Cancella")
                }
            }
            .padding(.horizontal, 18).frame(height: 52)
            .background(m3.surfaceContainerHigh, in: Capsule())
            HStack(spacing: 8) {
                Text(counted(count, "titolo", "titoli")).font(.m3LabelLarge).foregroundStyle(m3.onSurfaceVariant)
                Spacer()
                Chip(title: model.filter.activeCount == 0 ? "Filtri" : "Filtri \(model.filter.activeCount)", icon: "line.3.horizontal.decrease", selected: model.filter.activeCount > 0) { showFilter = true }
                Button { Haptics.selection(); withAnimation(.m3Effects) { selection = selection == nil ? [] : nil } } label: {
                    Image(systemName: selection == nil ? "checkmark.circle" : "xmark.circle").font(.system(size: 16, weight: .bold)).foregroundStyle(m3.onSurfaceVariant).frame(width: 36, height: 36)
                }
                .accessibilityLabel(selection == nil ? "Seleziona più pezzi" : "Esci dalla selezione")
                SortMenu(sort: $sort, ascending: $ascending)
                Button { model.updateSettings { $0.gridView.toggle() } } label: {
                    Image(systemName: model.data.settings.gridView ? "list.bullet" : "square.grid.3x3.fill").font(.system(size: 15, weight: .bold))
                        .foregroundStyle(m3.onSurfaceVariant).frame(width: 44, height: 36)
                }
                .accessibilityLabel(model.data.settings.gridView ? "Vista a lista" : "Vista a griglia")
            }
        }
    }
}

struct SortMenu: View {
    @Environment(\.m3) private var m3
    @Binding var sort: String
    @Binding var ascending: Bool

    var body: some View {
        Menu {
            Picker("Ordina per", selection: $sort) { ForEach(ItemSort.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }
            Picker("Verso", selection: $ascending) {
                Text("Crescente").tag(true)
                Text("Decrescente").tag(false)
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 15, weight: .bold)).foregroundStyle(m3.onSurfaceVariant).frame(width: 36, height: 36)
        }
        .accessibilityLabel("Ordina")
    }
}

/// Combined filters: common data plus the fields of the chosen category.
struct FilterView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: ItemFilter

    var body: some View {
        let d = model.data, c = d.category(filter.categoryID)
        NavigationStack {
            Form {
                Group {
                    Section {
                        Picker("Categoria", selection: Binding(get: { filter.categoryID }, set: { filter.categoryID = $0; filter.subcategoryIDs = []; filter.fields = [:] })) {
                            Text("Tutte").tag(UUID?.none)
                            ForEach(d.categories) { Text($0.name).tag(Optional($0.id)) }
                        }
                        if let c, !c.subcategories.isEmpty { MultiPick(title: c.subcategoryLabel, options: c.subcategories.map { ($0.id, $0.name) }, picked: $filter.subcategoryIDs) }
                    } footer: { if c == nil { Text("Scegli una categoria per filtrare anche sui suoi campi.") } }
                    if let c {
                        let fields = c.activeFields.filter { $0.filterable && ($0.subcategoryID == nil || filter.subcategoryIDs.contains($0.subcategoryID!)) }
                        if !fields.isEmpty { Section("Campi di \(c.name)") { ForEach(fields) { fieldRow($0) } } }
                    }
                    Section("Dati comuni") {
                        MultiPick(title: "Condizione", options: d.settings.conditions.map { ($0.name, $0.name) }, picked: $filter.conditions)
                        if !d.locations.isEmpty { MultiPick(title: "Posizione", options: d.locations.map { ($0, $0) }, picked: $filter.locations) }
                        if !d.allTags.isEmpty { MultiPick(title: "Tag", options: d.allTags.map { ($0, $0) }, picked: $filter.tags) }
                        NumberField(title: "Valore da", value: $filter.minValue, suffix: "€")
                        NumberField(title: "Valore a", value: $filter.maxValue, suffix: "€")
                    }
                    Section("Solo") {
                        Toggle("In prestito", isOn: $filter.onLoan)
                        Toggle("Più copie", isOn: $filter.multiple)
                        Toggle("Da verificare", isOn: $filter.toVerify)
                        Toggle("Senza foto", isOn: $filter.withoutPhoto)
                    }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Filtri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Azzera") { filter.reset() }.disabled(filter.activeCount == 0) }
                ToolbarItem(placement: .confirmationAction) { Button("Mostra \(Query.run(filter, in: d).count)") { dismiss() } }
            }
        }
    }

    @ViewBuilder private func fieldRow(_ f: FieldDefinition) -> some View {
        switch f.kind {
        case .list:
            MultiPick(title: f.name, options: f.options.map { ($0.name, $0.name) }, picked: Binding(
                get: { if case .options(let s)? = filter.fields[f.id] { return s }; return [] },
                set: { filter.fields[f.id] = $0.isEmpty ? nil : .options($0) }))
        case .bool:
            Picker(f.name, selection: Binding(
                get: { () -> Int in if case .bool(let b)? = filter.fields[f.id] { return b ? 1 : 2 }; return 0 },
                set: { filter.fields[f.id] = $0 == 0 ? nil : .bool($0 == 1) })) {
                Text("Tutti").tag(0)
                Text("Sì").tag(1)
                Text("No").tag(2)
            }
        case .number, .price:
            NumberField(title: "\(f.name) da", value: range(f.id, low: true), suffix: f.kind == .price ? "€" : "")
            NumberField(title: "\(f.name) a", value: range(f.id, low: false), suffix: f.kind == .price ? "€" : "")
        case .date:
            OptionalDateRow(title: "\(f.name) dal", date: dates(f.id, from: true))
            OptionalDateRow(title: "\(f.name) al", date: dates(f.id, from: false))
        case .text, .link:
            HStack {
                Text(f.name)
                TextField("contiene…", text: Binding(
                    get: { if case .contains(let s)? = filter.fields[f.id] { return s }; return "" },
                    set: { filter.fields[f.id] = $0.isEmpty ? nil : .contains($0) })).multilineTextAlignment(.trailing)
            }
        }
    }

    private func range(_ id: UUID, low: Bool) -> Binding<Double?> {
        func now() -> (Double?, Double?) { if case .range(let a, let b)? = filter.fields[id] { return (a, b) }; return (nil, nil) }
        return Binding(get: { low ? now().0 : now().1 }, set: { v in
            let n = now()
            let r = FieldFilter.range(min: low ? v : n.0, max: low ? n.1 : v)
            filter.fields[id] = r.isEmpty ? nil : r
        })
    }

    private func dates(_ id: UUID, from: Bool) -> Binding<Date?> {
        func now() -> (Date?, Date?) { if case .dates(let a, let b)? = filter.fields[id] { return (a, b) }; return (nil, nil) }
        return Binding(get: { from ? now().0 : now().1 }, set: { v in
            let n = now(), day = Calendar.current
            let edge = v.map { from ? day.startOfDay(for: $0) : day.startOfDay(for: $0).addingTimeInterval(86_399) }
            let r = FieldFilter.dates(from: from ? edge : n.0, to: from ? n.1 : edge)
            filter.fields[id] = r.isEmpty ? nil : r
        })
    }
}

/// More values of the same list (any of them matches).
struct MultiPick<ID: Hashable>: View {
    let title: String
    let options: [(ID, String)]
    @Binding var picked: Set<ID>

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Menu {
                if !picked.isEmpty { Button("Tutti", systemImage: "xmark") { picked = [] } }
                ForEach(options, id: \.0) { o in
                    Button { if picked.contains(o.0) { picked.remove(o.0) } else { picked.insert(o.0) } } label: {
                        if picked.contains(o.0) { Label(o.1, systemImage: "checkmark") } else { Text(o.1) }
                    }
                }
            } label: {
                let names = options.filter { picked.contains($0.0) }.map(\.1)
                MenuValue(text: names.isEmpty ? "Tutti" : names.joined(separator: ", "))
            }
            .menuActionDismissBehavior(.disabled)
        }
    }
}
