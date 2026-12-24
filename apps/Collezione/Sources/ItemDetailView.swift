import SwiftUI
import CollezioneCore

struct ItemDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var page = 0
    @State private var viewer = false
    @State private var lending = false
    @State private var buying = false
    @State private var searching = false
    @State private var confirmDelete = false

    var body: some View {
        ZStack {
            m3.surface.ignoresSafeArea()
            if let it = model.data.item(id) { content(it) } else {
                EmptyStateView(icon: "shippingbox", title: "Pezzo non trovato", message: "Forse è stato eliminato.")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ it: Item) -> some View {
        let c = model.data.category(it.categoryID)
        let t = m3.tones(c?.color ?? Palette.defaultAccent)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                cover(it, c, t)
                VStack(alignment: .leading, spacing: 8) {
                    Text(it.displayTitle).font(.m3HeadlineMedium).foregroundStyle(m3.onSurface).textSelection(.enabled)
                    FlowRow(spacing: 6) {
                        if !it.code.isEmpty { TagLabel(text: it.code, icon: "number", tones: t) }
                        if it.status == .wish { TagLabel(text: "Desiderato", icon: "heart.fill", tones: m3.errorTones) }
                        if let c { TagLabel(text: c.subcategory(it.subcategoryID)?.name ?? c.name, icon: c.icon, tones: m3.neutral) }
                        ForEach(it.tags, id: \.self) { TagLabel(text: $0, icon: "tag.fill", tones: m3.neutral) }
                    }
                }
                if let why = it.toVerify { verify(it, why) }
                if let l = it.openLoan { loanCard(it, l) }
                actions(it, c)
                if let s = model.data.series(it.seriesID) { seriesCard(it, s, c) }
                fields(it, c)
                common(it, c)
                if !it.notes.isEmpty { M3Card { VStack(alignment: .leading, spacing: 6) { Text("Note").font(.m3TitleSmall); Text(it.notes).font(.m3BodyMedium).textSelection(.enabled) } } }
                archived(it)
                history(it)
                Text("Inserito il \(Fmt.day(it.createdAt)), modificato il \(Fmt.day(it.updatedAt))").font(.m3BodySmall).foregroundStyle(m3.outline).padding(.horizontal, 6)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Modifica", systemImage: "pencil") { edit(it) }
                Menu {
                    Button("Duplica", systemImage: "plus.square.on.square") { model.duplicate(it) }
                    if c?.features.online == true { Button("Cerca online", systemImage: "magnifyingglass") { searching = true } }
                    Button("Elimina", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("Altre azioni")
            }
        }
        .fullScreenCover(isPresented: $viewer) { PhotoViewer(names: it.photos, index: min(page, max(0, it.photos.count - 1))) }
        .sheet(isPresented: $lending) { LendSheet(item: it).environment(\.m3, m3) }
        .sheet(isPresented: $buying) { BuySheet(item: it).environment(\.m3, m3) }
        .sheet(isPresented: $searching) {
            OnlineSearchView(choice: CategoryChoice(categoryID: it.categoryID, subcategoryID: it.subcategoryID), initial: OnlineQuery(item: it, in: model.data)) { r, img in enrich(it, r, img) }.environment(\.m3, m3)
        }
        .confirmationDialog("Eliminare «\(it.displayTitle)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) { model.delete([it.id]); dismiss() }
        } message: { Text(it.code.isEmpty ? "" : "Il codice \(it.code) non verrà riusato.") }
    }

    private func edit(_ it: Item) { model.sheet = .editor(ItemDraft(item: it, series: model.data.series(it.seriesID)?.name ?? "")) }

    /// Only what is empty is filled.
    private func enrich(_ it: Item, _ r: OnlineResult, _ img: UIImage?) {
        let photo = it.photos.isEmpty ? img.flatMap { model.savePhoto($0) } : nil
        model.mutate { d in
            var n = Enrichment.fill(it, with: r, in: &d, chosenByUser: true)
            if let photo { n.photos = [photo] }
            d.save(n)
        }
        model.show("Dati aggiunti dove mancavano", icon: "sparkles")
    }

    private func cover(_ it: Item, _ c: Category?, _ t: Tones) -> some View {
        ZStack {
            M3Shape(c?.shape ?? .cookie9, rotation: 14).fill(t.container).frame(width: 330, height: 330)
            if it.photos.isEmpty {
                CoverView(photo: nil, category: c, iconSize: 70).frame(width: 210, height: 296).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            } else {
                TabView(selection: $page) {
                    ForEach(Array(it.photos.enumerated()), id: \.element) { i, n in
                        StoredPhoto(name: n, side: 1000, fill: false)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
                            .padding(.vertical, 16)
                            .onTapGesture { viewer = true }
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: it.photos.count > 1 ? .automatic : .never))
                .accessibilityLabel("Foto del pezzo")
            }
        }
        .frame(height: 350)
        .frame(maxWidth: .infinity)
    }

    private func verify(_ it: Item, _ why: String) -> some View {
        M3Card(color: m3.warningContainer) {
            VStack(alignment: .leading, spacing: 10) {
                Label(why, systemImage: "exclamationmark.triangle.fill").font(.m3TitleSmall).foregroundStyle(m3.onWarningContainer)
                Button("Ho controllato, va bene") { model.update(it.id) { $0.toVerify = nil }; Haptics.success() }.font(.m3LabelLargeEmph).tint(m3.warning)
            }
        }
    }

    private func actions(_ it: Item, _ c: Category?) -> some View {
        HStack(spacing: 10) {
            if it.status == .wish {
                PillButton(title: "L'ho comprato", icon: "cart.fill", tones: m3.primaryTones, height: 54) { buying = true }
            } else {
                PillButton(title: "Modifica", icon: "pencil", tones: m3.primaryTones, height: 54) { edit(it) }
                if c?.features.loans == true, it.openLoan == nil {
                    PillButton(title: "Presta", icon: "person.badge.plus", tones: m3.tertiaryTones, filled: false, height: 54) { lending = true }
                }
            }
        }
    }

    private func loanCard(_ it: Item, _ l: Loan) -> some View {
        M3Card(color: m3.tertiaryContainer) {
            VStack(alignment: .leading, spacing: 10) {
                Label("In prestito a \(l.person)", systemImage: "person.fill").font(.m3TitleMedium)
                Text("Dal \(Fmt.day(l.since))" + (l.remindAt.map { " · promemoria il \(Fmt.day($0))" } ?? "")).font(.m3BodyMedium)
                if !l.note.isEmpty { Text(l.note).font(.m3BodySmall) }
                HStack {
                    Button("È tornato") { model.mutate { $0.returnLoan(it.id) }; Haptics.success(); model.show("Rientrato", icon: "checkmark.seal.fill") }.font(.m3LabelLargeEmph)
                    Spacer()
                    Button("Modifica") { lending = true }.font(.m3LabelLarge)
                }
                .tint(m3.tertiary)
            }
            .foregroundStyle(m3.onTertiaryContainer)
        }
    }

    private func seriesCard(_ it: Item, _ s: Series, _ c: Category?) -> some View {
        let p = SeriesProgress(series: s, items: model.data.items)
        return NavigationLink(value: Route.series(s.id)) {
            M3Card(color: m3.surfaceContainer) {
                HStack(spacing: 14) {
                    ShapeBadge(icon: "books.vertical.fill", tones: m3.tones(c?.color ?? Palette.defaultAccent), shape: .forProgress(p.fraction), filled: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.m3TitleSmall).foregroundStyle(m3.onSurface)
                        Text((it.volume.map { "\(c?.features.volumeLabel ?? "Volume") \($0) · " } ?? "") + "ne hai \(p.owned)" + (s.total.map { " su \($0)" } ?? "")).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(m3.outline)
                }
            }
        }
        .buttonStyle(SquashStyle())
    }

    @ViewBuilder private func fields(_ it: Item, _ c: Category?) -> some View {
        let rows = (c?.activeFields(for: it.subcategoryID) ?? []).compactMap { f in it.values[f.id].map { (f, $0) } }
        if let c, !rows.isEmpty {
            M3Card {
                VStack(spacing: 12) {
                    HStack { Text(c.name).font(.m3TitleSmall); Spacer() }
                    ForEach(rows, id: \.0.id) { f, v in
                        if f.kind == .link, let s = v.text, let u = URL(string: s.contains("://") ? s : "https://\(s)") {
                            HStack { Text(f.name).foregroundStyle(m3.onSurfaceVariant); Spacer(); Link("Apri", destination: u) }.font(.m3BodyMedium)
                        } else { InfoRow(label: f.name, value: f.display(v)) }
                    }
                }
            }
        }
    }

    private func common(_ it: Item, _ c: Category?) -> some View {
        M3Card {
            VStack(spacing: 12) {
                if let v = it.condition { InfoRow(label: "Condizione", value: v) }
                if it.status == .owned { InfoRow(label: "Quantità", value: "\(it.quantity)") }
                if !it.location.isEmpty { InfoRow(label: "Posizione", value: it.location) }
                if let d = it.purchaseDate { InfoRow(label: "Acquistato il", value: Fmt.day(d)) }
                if let v = it.purchasePrice { InfoRow(label: "Prezzo di acquisto", value: Fmt.euro(v)) }
                if let v = it.estimatedValue { InfoRow(label: "Valore stimato", value: Fmt.euro(v)) }
                if c?.features.warranty == true, let w = it.warrantyUntil {
                    InfoRow(label: w < Date() ? "Garanzia scaduta il" : "Garanzia fino al", value: Fmt.day(w))
                }
                if !it.barcode.isEmpty { InfoRow(label: "Codice a barre", value: it.barcode) }
                if it.condition == nil, it.location.isEmpty, it.purchaseDate == nil, it.status == .wish { InfoRow(label: "Stato", value: "Nella lista desideri") }
            }
        }
    }

    @ViewBuilder private func archived(_ it: Item) -> some View {
        let hidden = model.data.hiddenValues(it)
        if !hidden.isEmpty {
            M3Card(color: m3.surfaceContainerLowest) {
                VStack(spacing: 12) {
                    HStack { Label("Campi archiviati", systemImage: "archivebox").font(.m3TitleSmall).foregroundStyle(m3.onSurfaceVariant); Spacer() }
                    ForEach(hidden, id: \.field.id) { InfoRow(label: $0.field.name, value: $0.field.display($0.value)) }
                }
            }
        }
    }

    @ViewBuilder private func history(_ it: Item) -> some View {
        let past = it.loans.filter { !$0.isOpen }
        if !past.isEmpty {
            M3Card {
                VStack(spacing: 12) {
                    HStack { Text("Prestiti passati").font(.m3TitleSmall); Spacer() }
                    ForEach(past) { l in InfoRow(label: l.person, value: "\(Fmt.day(l.since)) – \(l.returnedAt.map(Fmt.day) ?? "")") }
                }
            }
        }
    }
}

struct InfoRow: View {
    @Environment(\.m3) private var m3
    let label: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(m3.onSurfaceVariant)
            Spacer(minLength: 12)
            Text(value).foregroundStyle(m3.onSurface).fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.m3BodyMedium)
    }
}

/// Chips that wrap on more lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = arrange(proposal.width ?? 320, subviews)
        return CGSize(width: proposal.width ?? r.width, height: r.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in arrange(bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        var points: [CGPoint] = []
        for s in subviews {
            let z = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + z.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += z.width + spacing
            line = max(line, z.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + line)
    }
}

// MARK: - Loans

struct LendSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let item: Item
    @State private var loan: Loan
    @State private var remind: Bool
    @State private var date: Date

    init(item: Item) {
        self.item = item
        let l = item.openLoan ?? Loan(person: "")
        _loan = State(initialValue: l)
        _remind = State(initialValue: l.remindAt != nil || item.openLoan == nil)
        let month = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
        _date = State(initialValue: l.remindAt ?? Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: month) ?? month)
    }

    var body: some View {
        let people = Set(model.data.items.flatMap { $0.loans.map(\.person) }).sorted()
        NavigationStack {
            Form {
                Group {
                    Section { SuggestField(title: "A chi", prompt: "Nome", text: $loan.person, suggestions: people) }
                    Section {
                        DatePicker("Dal", selection: $loan.since, in: ...Date(), displayedComponents: .date)
                        Toggle("Ricordamelo", isOn: $remind)
                        if remind { DatePicker("Quando", selection: $date, in: Date()...) }
                    }
                    Section { TextField("Nota", text: $loan.note, axis: .vertical) }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Presta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") { save() }.disabled(loan.person.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        var l = loan
        l.person = l.person.trimmingCharacters(in: .whitespaces)
        l.remindAt = remind ? date : nil
        let ready = l
        model.mutate { $0.lend(item.id, ready) }
        dismiss()
        Task {
            if remind, await !Reminders.requestPermission() {
                model.show("Prestito salvato, ma le notifiche sono spente", icon: "bell.slash.fill", style: .info)
            } else {
                Reminders.sync(model.data)
                model.show("In prestito a \(ready.person)", icon: "person.fill")
            }
        }
    }
}

struct LoansView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3

    var body: some View {
        let open = model.data.items.filter { $0.openLoan != nil }
        let people = Dictionary(grouping: open, by: { $0.openLoan!.person }).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if open.isEmpty { EmptyStateView(icon: "person.2.fill", title: "Niente in prestito", message: "Apri un pezzo e premi «Presta».") }
                ForEach(people, id: \.key) { person, items in
                    SectionTitle(person, trailing: "\(items.count)")
                    ForEach(items.sorted { $0.openLoan!.since < $1.openLoan!.since }) { it in
                        NavigationLink(value: Route.item(it.id)) {
                            HStack(spacing: 14) {
                                CoverView(photo: it.cover, category: model.data.category(it.categoryID), side: 240, iconSize: 18).frame(width: 46, height: 64).clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(it.displayTitle).font(.m3TitleSmall).foregroundStyle(m3.onSurface).lineLimit(2).multilineTextAlignment(.leading)
                                    Text("Dal \(Fmt.day(it.openLoan!.since))").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                                }
                                Spacer()
                                Button("Tornato") { model.mutate { $0.returnLoan(it.id) }; Haptics.success() }.buttonStyle(.bordered).buttonBorderShape(.capsule).font(.m3LabelMedium)
                            }
                            .padding(12)
                            .background(m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(m3.surface)
        .navigationTitle("Prestiti")
    }
}

// MARK: - Wishes

/// "Comprato": the piece goes into the collection and gets its code.
struct BuySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let item: Item
    @State private var price: Double?
    @State private var date: Date? = Fmt.parseDay(Fmt.isoDay(Date()))
    @State private var location = ""

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section(item.displayTitle) {
                        NumberField(title: "Prezzo", value: $price, suffix: "€")
                        OptionalDateRow(title: "Acquistato il", date: $date)
                        SuggestField(title: "Posizione", prompt: "Scaffale, scatola…", text: $location, suggestions: model.data.locations)
                    }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Comprato!")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("In collezione") {
                        var saved: Item?
                        let (p, d, l) = (price, date, location)
                        model.mutate { saved = $0.markBought(item.id, price: p, date: d, location: l) }
                        Haptics.success()
                        model.show("In collezione: \(saved?.code ?? "")", icon: "sparkles")
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct WishesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @State private var category: UUID?
    @State private var buying: Item?

    var body: some View {
        let wishes = model.data.items.filter { $0.status == .wish }
        let shown = Query.sorted(wishes.filter { category == nil || $0.categoryID == category }, by: .added, ascending: false)
        let cost = wishes.reduce(0) { $0 + ($1.estimatedValue ?? $1.purchasePrice ?? 0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ExpressiveHero(overline: "Lista", title: "Desideri", subtitle: wishes.isEmpty ? nil : "\(wishes.count) pezzi" + (cost > 0 ? " · circa \(Fmt.euro(cost))" : ""), seedShape: .flower)
                let cats = model.data.categories.filter { c in wishes.contains { $0.categoryID == c.id } }
                if cats.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Chip(title: "Tutto", selected: category == nil) { category = nil }
                            ForEach(cats) { c in Chip(title: c.name, icon: c.icon, selected: category == c.id) { category = c.id } }
                        }
                    }
                }
                if wishes.isEmpty { EmptyStateView(icon: "heart.fill", title: "Nessun desiderio", message: "Aggiungi quello che cerchi: quando lo compri passa in collezione con un tocco.") }
                LazyVStack(spacing: 8) {
                    ForEach(shown) { it in
                        NavigationLink(value: Route.item(it.id)) {
                            ItemRow(item: it, category: model.data.category(it.categoryID))
                                .overlay(alignment: .bottomTrailing) {
                                    Button { buying = it } label: {
                                        Label("Comprato", systemImage: "cart.fill").font(.m3LabelMedium).foregroundStyle(m3.onPrimary)
                                            .padding(.horizontal, 12).frame(height: 34).background(m3.primary, in: Capsule())
                                    }
                                    .buttonStyle(SquashStyle())
                                    .padding(10)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .background(m3.surface)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottomTrailing) { FABMenu(icon: "heart", title: "Aggiungi", actions: AppSheet.insertActions(model, status: .wish)).padding(16) }
        .sheet(item: $buying) { BuySheet(item: $0).environment(\.m3, m3) }
    }
}
