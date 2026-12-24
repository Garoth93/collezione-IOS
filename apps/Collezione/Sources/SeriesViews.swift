import SwiftUI
import CollezioneCore

struct SeriesListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    private enum Show: Hashable { case all, open, complete }
    @State private var show = Show.all
    @State private var category: UUID?
    @State private var text = ""

    var body: some View {
        let d = model.data
        let pieces = Dictionary(grouping: d.items.filter { $0.seriesID != nil }, by: { $0.seriesID! })
        let all = d.series.map { ($0, SeriesProgress(series: $0, items: pieces[$0.id] ?? [])) }
        let rows = all.filter { s, p in
            (category == nil || s.categoryID == category) && (show == .all || (show == .complete) == p.isComplete) && Search.matches(text, s.name)
        }.sorted { $0.0.name.localizedStandardCompare($1.0.name) == .orderedAscending }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ExpressiveHero(overline: "Volumi e buchi", title: "Serie", subtitle: all.isEmpty ? nil : "\(counted(all.filter(\.1.isComplete).count, "completa", "complete")) su \(all.count)", seedShape: .clover8)
                if all.isEmpty {
                    EmptyStateView(icon: "books.vertical.fill", title: "Nessuna serie", message: "Nascono da sole quando aggiungi un volume, oppure tutte insieme con la raffica.")
                } else {
                    HStack {
                        ConnectedButtonGroup(segments: [.init(id: Show.all, title: "Tutte"), .init(id: .open, title: "Con buchi"), .init(id: .complete, title: "Complete")], selection: show, height: 40) { show = $0 }
                        Spacer(minLength: 0)
                    }
                    let cats = d.categories.filter { c in d.series.contains { $0.categoryID == c.id } }
                    if cats.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(cats) { c in Chip(title: c.name, icon: c.icon, selected: category == c.id) { category = category == c.id ? nil : c.id } }
                            }
                        }
                    }
                    if all.count > 8 { TextField("Cerca una serie", text: $text).padding(.horizontal, 18).frame(height: 48).background(m3.surfaceContainerHigh, in: Capsule()) }
                    if rows.isEmpty { EmptyStateView(icon: "magnifyingglass", title: "Nessuna serie qui", message: show == .complete ? "Una serie è completa quando ne conosci il totale e non mancano volumi." : "Prova a cambiare filtro.") }
                }
                LazyVStack(spacing: 10) {
                    ForEach(rows, id: \.0.id) { s, p in
                        NavigationLink(value: Route.series(s.id)) { SeriesCard(series: s, progress: p, category: d.category(s.categoryID), cover: cover(pieces[s.id])) }.buttonStyle(SquashStyle())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .background(m3.surface)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottomTrailing) {
            if d.categories.contains(where: \.features.series) {
                Button { model.sheet = .bulk(nil) } label: { Label("Raffica", systemImage: "square.stack.3d.up.fill").font(.m3TitleMediumEmph).padding(.horizontal, 24).frame(height: 64) }
                    .buttonStyle(ShapeShiftButtonStyle(restingRadius: 22, fill: m3.primaryContainer, foreground: m3.onPrimaryContainer))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                    .padding(16)
            }
        }
    }

    private func cover(_ items: [Item]?) -> String? { items?.filter { $0.cover != nil }.min { ($0.volume ?? 9999) < ($1.volume ?? 9999) }?.cover }
}

struct SeriesCard: View {
    @Environment(\.m3) private var m3
    let series: Series
    let progress: SeriesProgress
    let category: Category?
    let cover: String?

    var body: some View {
        let t = m3.tones(category?.color ?? Palette.defaultAccent)
        HStack(spacing: 14) {
            CoverView(photo: cover, category: category, side: 260, iconSize: 22).frame(width: 58, height: 82).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(series.name).font(.m3TitleSmall).foregroundStyle(m3.onSurface).lineLimit(2).multilineTextAlignment(.leading)
                ProgressLine(value: progress.fraction, color: t.accent)
                Text(caption).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant).lineLimit(1)
            }
            Spacer(minLength: 4)
            if progress.isComplete { ShapeBadge(icon: "checkmark", tones: m3.successTones, shape: .sunny, size: 36, filled: true).accessibilityLabel("Completa") }
        }
        .padding(12)
        .background(m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var caption: String {
        let n = "\(progress.owned)" + (series.total.map { " di \($0)" } ?? "")
        if progress.isComplete { return "\(n) · completa" }
        return progress.missing.isEmpty ? n : "\(n) · mancano \(Volumes.compact(progress.missing))"
    }
}

struct ProgressLine: View {
    @Environment(\.m3) private var m3
    let value: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(m3.surfaceContainerHighest)
                Capsule().fill(color).frame(width: value <= 0 ? 0 : max(8, g.size.width * value))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

struct SeriesDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var covers = true
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        ZStack {
            m3.surface.ignoresSafeArea()
            if let s = model.data.series(id) { content(s) } else { EmptyStateView(icon: "books.vertical", title: "Serie non trovata", message: "Forse è stata eliminata.") }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ s: Series) -> some View {
        let c = model.data.category(s.categoryID)
        let items = Dictionary(model.data.items.filter { $0.seriesID == s.id }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let p = SeriesProgress(series: s, items: Array(items.values))
        let t = m3.tones(c?.color ?? Palette.defaultAccent)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(s, c, p, t)
                if p.cells.isEmpty { EmptyStateView(icon: "square.grid.3x3", title: "Nessun numero", message: "Imposta il totale o aggiungi i volumi con la raffica.") }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: covers ? 78 : 52), spacing: 8)], spacing: 8) {
                    ForEach(p.cells) { cell in cellView(cell, items, s, c, t) }
                }
                if !p.unnumbered.isEmpty {
                    SectionTitle("Senza numero", trailing: "\(p.unnumbered.count)")
                    ItemsView(items: p.unnumbered.compactMap { items[$0] }, grid: false)
                }
                if !s.notes.isEmpty { NoteCard(icon: "note.text", text: s.notes, tones: m3.neutral) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(covers ? "Numeri" : "Copertine", systemImage: covers ? "number.square" : "photo.stack") { withAnimation(.m3Spatial) { covers.toggle() } }
                Menu {
                    Button("Modifica serie", systemImage: "pencil") { editing = true }
                    Button("Aggiungi volumi", systemImage: "square.stack.3d.up.fill") { model.sheet = .bulk(s.id) }
                    if !p.missing.isEmpty {
                        ShareLink(item: "\(s.name): mi mancano \(Volumes.compact(p.missing))") { Label("Condividi i mancanti", systemImage: "square.and.arrow.up") }
                        if c?.features.wishlist == true { Button("Mancanti nei desideri", systemImage: "heart") { wishMissing(s, p) } }
                    }
                    Button("Elimina serie", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("Altre azioni")
            }
        }
        .sheet(isPresented: $editing) { SeriesEditor(series: s).environment(\.m3, m3) }
        .confirmationDialog("Eliminare la serie «\(s.name)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Elimina la serie", role: .destructive) { model.mutate { $0.delete(series: s.id) }; dismiss() }
        } message: { Text("I pezzi restano in collezione, senza serie.") }
    }

    private func header(_ s: Series, _ c: Category?, _ p: SeriesProgress, _ t: Tones) -> some View {
        M3Card(color: t.container, corner: 36) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.name).font(.m3HeadlineSmallEmph)
                        Text([c?.name, c?.subcategory(s.subcategoryID)?.name].compactMap { $0 }.joined(separator: " · ")).font(.m3BodyMedium).opacity(0.8)
                    }
                    Spacer()
                    ShapeBadge(icon: p.isComplete ? "checkmark" : "books.vertical.fill", tones: t, shape: .forProgress(p.fraction), size: 56, filled: true)
                }
                ProgressLine(value: p.fraction, color: t.accent)
                HStack {
                    Text(p.isComplete ? "Completa: \(p.owned) su \(p.owned)" : "Ne hai \(p.owned)" + (s.total.map { " su \($0)" } ?? "")).font(.m3TitleSmall)
                    Spacer()
                    Text("Totale").font(.m3LabelLarge)
                    Button { total(s, -1, p) } label: { Image(systemName: "minus.circle.fill") }.accessibilityLabel("Un volume in meno")
                    Text(s.total.map(String.init) ?? "?").font(.m3TitleMedium).monospacedDigit().contentTransition(.numericText())
                    Button { total(s, 1, p) } label: { Image(systemName: "plus.circle.fill") }.accessibilityLabel("Un volume in più")
                }
                .font(.title3)
                if !p.missing.isEmpty { Text("Mancano: \(Volumes.compact(p.missing))").font(.m3BodyMedium) }
            }
            .foregroundStyle(t.onContainer)
            .tint(t.accent)
        }
    }

    private func total(_ s: Series, _ step: Int, _ p: SeriesProgress) {
        Haptics.selection()
        let n = max(1, (s.total ?? p.cells.last?.volume ?? 0) + (s.total == nil && step > 0 && !p.cells.isEmpty ? 0 : step))
        withAnimation(.m3Spatial) { model.mutate { d in if let i = d.series.firstIndex(where: { $0.id == s.id }) { d.series[i].total = n } } }
    }

    @ViewBuilder private func cellView(_ cell: SeriesProgress.Cell, _ items: [UUID: Item], _ s: Series, _ c: Category?, _ t: Tones) -> some View {
        let mine = cell.itemIDs.compactMap { items[$0] }
        let it = mine.first { $0.status == .owned } ?? mine.first
        if let it, cell.state == .owned {
            NavigationLink(value: Route.item(it.id)) { tile(cell, it, t) }.buttonStyle(SquashStyle())
                .accessibilityLabel("\(cell.volume), ce l'hai")
        } else {
            Menu {
                Button("Ce l'ho", systemImage: "checkmark") { quickAdd(cell.volume, s, .owned) }
                if let it { Button("Apri il desiderio", systemImage: "heart") { model.open(item: it.id) } } else if c?.features.wishlist == true {
                    Button("Nei desideri", systemImage: "heart") { quickAdd(cell.volume, s, .wish) }
                }
            } label: { tile(cell, nil, t) }
            .accessibilityLabel("\(cell.volume), \(cell.state == .wished ? "nei desideri" : "manca")")
        }
    }

    private func tile(_ cell: SeriesProgress.Cell, _ it: Item?, _ t: Tones) -> some View {
        let r = RoundedRectangle(cornerRadius: covers ? 14 : 16, style: .continuous)
        return ZStack(alignment: .bottomTrailing) {
            if covers, let photo = it?.cover {
                r.fill(m3.surfaceContainerHighest)
                StoredPhoto(name: photo, side: 260)
                Text("\(cell.volume)").font(.m3LabelMedium).foregroundStyle(t.onAccent).padding(.horizontal, 7).padding(.vertical, 3).background(t.accent, in: Capsule()).padding(5)
            } else {
                r.fill(cell.state == .owned ? t.accent : Color.clear)
                if cell.state != .owned { r.strokeBorder(cell.state == .wished ? m3.tertiary : m3.outlineVariant, style: StrokeStyle(lineWidth: 2, dash: [6, 5])) }
                VStack(spacing: 3) {
                    Text("\(cell.volume)").font(.m3TitleMediumEmph).foregroundStyle(cell.state == .owned ? t.onAccent : m3.onSurfaceVariant)
                    if cell.state == .wished { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(m3.tertiary) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(covers ? 0.71 : 1, contentMode: .fit)
        .clipShape(r)
        .contentShape(r)
    }

    private func quickAdd(_ v: Int, _ s: Series, _ status: ItemStatus) {
        var t = model.data.newItem(categoryID: s.categoryID, subcategoryID: s.subcategoryID, status: status)
        t.seriesID = s.id
        let template = t
        var added: [Item] = []
        withAnimation(.m3Spatial) { model.mutate { added = $0.addVolumes([v], template: template).added } }
        Haptics.success()
        if model.data.settings.autoEnrich { EnrichmentService.shared.add(added.map(\.id)) }
        model.show(status == .owned ? "Aggiunto \(added.first?.code ?? "")" : "Nei desideri", icon: status == .owned ? "checkmark.circle.fill" : "heart.fill")
    }

    private func wishMissing(_ s: Series, _ p: SeriesProgress) {
        var t = model.data.newItem(categoryID: s.categoryID, subcategoryID: s.subcategoryID, status: .wish)
        t.seriesID = s.id
        let template = t
        var n = 0
        model.mutate { n = $0.addVolumes(p.missing, template: template).added.count }
        model.show("\(counted(n, "volume", "volumi")) nei desideri", icon: "heart.fill")
    }
}

struct SeriesEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @State var series: Series

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Nome", text: $series.name)
                        NumberField(title: "Totale volumi", value: Binding(get: { series.total.map(Double.init) }, set: { series.total = $0.flatMap { $0 >= 1 && $0 <= 5000 ? Int($0) : nil } }))
                        if let c = model.data.category(series.categoryID), !c.subcategories.isEmpty {
                            Picker(c.subcategoryLabel, selection: $series.subcategoryID) {
                                Text("—").tag(UUID?.none)
                                ForEach(c.subcategories) { Text($0.name).tag(Optional($0.id)) }
                            }
                        }
                    } footer: { Text("Lascia vuoto il totale se la serie è in corso.") }
                    Section { TextField("Note", text: $series.notes, axis: .vertical).lineLimit(2...6) }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Serie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        var s = series
                        s.name = s.name.trimmingCharacters(in: .whitespaces)
                        let new = s
                        model.mutate { d in if let i = d.series.firstIndex(where: { $0.id == new.id }) { d.series[i] = new } }
                        dismiss()
                    }
                    .disabled(series.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// "Volumi da 1 a 20" in one go, with the common data written once.
struct BulkVolumesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let seriesID: UUID?
    @State private var categoryID: UUID?
    @State private var subcategoryID: UUID?
    @State private var name = ""
    @State private var numbers = ""
    @State private var total: Double?
    @State private var template = Item(categoryID: UUID())
    @State private var ready = false

    private var usable: [Category] { model.data.categories.filter(\.features.series) }

    var body: some View {
        let d = model.data, c = d.category(categoryID)
        let volumes = Volumes.parse(numbers)
        let s = categoryID.flatMap { d.findSeries(name, categoryID: $0, subcategoryID: subcategoryID) }
        let have = Set(d.items.filter { s != nil && $0.seriesID == s?.id && ($0.status == .owned || template.status == .wish) }.compactMap(\.volume))
        let new = volumes.filter { !have.contains($0) }
        NavigationStack {
            Form {
                Group {
                    Section {
                        CategoryPickers(categories: usable, categoryID: $categoryID, subcategoryID: $subcategoryID)
                        SuggestField(title: c?.features.seriesLabel ?? "Serie", prompt: "Nome senza numero", text: $name, suggestions: d.series.filter { $0.categoryID == categoryID }.map(\.name))
                        HStack {
                            Text("Numeri")
                            TextField("1-20, 23, 25", text: $numbers).multilineTextAlignment(.trailing).autocorrectionDisabled()
                        }
                        NumberField(title: "Totale della serie", value: $total)
                    } footer: {
                        if !volumes.isEmpty {
                            Text(new.isEmpty ? "Li hai già tutti." : "Nuovi: \(Volumes.compact(new)) (\(new.count))." + (new.count < volumes.count ? " Già presenti, saltati: \(Volumes.compact(volumes.filter(have.contains)))." : ""))
                        } else { Text("Scrivi intervalli e numeri: «1-20», «da 1 a 20», «1-5, 8, 10».") }
                    }
                    Section("Uguale per tutti") {
                        Picker("Stato", selection: $template.status) {
                            Text("In collezione").tag(ItemStatus.owned)
                            Text("Desiderati").tag(ItemStatus.wish)
                        }
                        Picker("Condizione", selection: $template.condition) {
                            Text("—").tag(String?.none)
                            ForEach(d.settings.conditions) { Text($0.name).tag(Optional($0.name)) }
                        }
                        SuggestField(title: "Posizione", prompt: "Scaffale, scatola…", text: $template.location, suggestions: d.locations)
                        OptionalDateRow(title: "Acquistati il", date: $template.purchaseDate)
                        NumberField(title: "Prezzo l'uno", value: $template.purchasePrice, suffix: "€")
                        ForEach(c?.activeFields(for: subcategoryID) ?? []) { FieldInput(field: $0, value: $template.values[$0.id]) }
                    }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Raffica di volumi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(new.isEmpty ? "Aggiungi" : "Aggiungi \(new.count)") { add(new) }.disabled(new.isEmpty || categoryID == nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onAppear(perform: start)
        .onChange(of: categoryID) { _, _ in if ready { defaults() } }
        .onChange(of: name) { _, n in
            if let k = categoryID, let f = model.data.findSeries(n, categoryID: k, subcategoryID: subcategoryID), let t = f.total { total = Double(t) }
        }
    }

    private func start() {
        guard !ready else { return }
        if let s = model.data.series(seriesID) {
            categoryID = s.categoryID
            subcategoryID = s.subcategoryID
            name = s.name
            total = s.total.map(Double.init)
        } else {
            let c = usable.first { $0.id == model.choice.categoryID } ?? usable.first
            categoryID = c?.id
            subcategoryID = c?.subcategory(model.choice.subcategoryID)?.id
        }
        defaults()
        ready = true
    }

    private func defaults() {
        guard let categoryID else { return }
        template.categoryID = categoryID
        template.values = model.data.newItem(categoryID: categoryID, subcategoryID: subcategoryID).values
    }

    private func add(_ volumes: [Int]) {
        guard let categoryID else { return }
        var t = template
        t.subcategoryID = subcategoryID
        let (base, n, sub, tot) = (t, name, subcategoryID, total.flatMap { $0 >= 1 && $0 <= 5000 ? Int($0) : nil })
        var added: [Item] = []
        model.mutate { d in
            var it = base
            it.seriesID = d.findOrCreateSeries(n, categoryID: categoryID, subcategoryID: sub, total: tot)
            if let tot, let i = d.series.firstIndex(where: { $0.id == it.seriesID }) { d.series[i].total = tot }
            added = d.addVolumes(volumes, template: it).added
        }
        model.choice = CategoryChoice(categoryID: categoryID, subcategoryID: sub)
        if model.data.settings.autoEnrich { EnrichmentService.shared.add(added.map(\.id)) }
        Haptics.success()
        model.show(added.count == 1 ? "Aggiunto 1 volume" : "Aggiunti \(added.count) volumi", icon: "square.stack.3d.up.fill")
        dismiss()
    }
}
