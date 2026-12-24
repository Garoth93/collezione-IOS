import SwiftUI
import CollezioneCore

/// Search by name, set + number or code in the sources of the category.
/// With `onPick` it fills an existing piece; without, it adds new ones.
struct OnlineSearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @State var choice: CategoryChoice
    var initial: OnlineQuery?
    var onPick: ((OnlineResult, UIImage?) -> Void)?

    @State private var text = ""
    @State private var volume: Double?
    @State private var results: [OnlineResult] = []
    @State private var errors: [String] = []
    @State private var searching = false
    @State private var searched = false
    @State private var busy: String?
    @State private var asWish = false
    @State private var duplicate: Pending?
    @State private var editing: ItemDraft?
    @State private var task: Task<Void, Never>?

    private struct Pending { var draft: ItemDraft; var old: Item }
    private var category: Category? { model.data.category(choice.categoryID) }
    private var sources: [OnlineSource] { category?.sources(for: choice.subcategoryID) ?? [] }

    var body: some View {
        let searchable = model.data.categories.filter(\.features.online)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if onPick == nil {
                        M3Card(padding: 16, corner: 24) {
                            VStack(spacing: 14) {
                                CategoryPickers(categories: searchable, categoryID: $choice.categoryID, subcategoryID: $choice.subcategoryID)
                                if category?.features.wishlist == true { Toggle("Metti nei desideri", isOn: $asWish) }
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(m3.onSurfaceVariant)
                        TextField("Nome, set e numero, codice…", text: $text).autocorrectionDisabled().submitLabel(.search).onSubmit(search)
                        if searching { ExpressiveLoader(size: 24) } else { Button("Cerca", action: search).font(.m3LabelLargeEmph).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty) }
                    }
                    .padding(.horizontal, 18).frame(height: 54).background(m3.surfaceContainerHigh, in: Capsule())
                    if category?.features.series == true { NumberField(title: category?.features.volumeLabel ?? "Volume", value: $volume).padding(.horizontal, 18) }
                    if sources.isEmpty { NoteCard(icon: "info.circle.fill", text: "Per questa categoria non c'è nessuna fonte. Sceglila da Altro › Categorie.", tones: m3.neutral) }
                    ForEach(errors, id: \.self) { NoteCard(icon: "wifi.exclamationmark", text: $0, tones: m3.warningTones) }
                    if searched, !searching, results.isEmpty, errors.isEmpty {
                        EmptyStateView(icon: "questionmark", title: "Nessun risultato", message: onPick == nil ? "Prova con meno parole, oppure inseriscilo a mano." : "Prova con meno parole.")
                    }
                    if searched, !searching, onPick == nil {
                        Button("Inserisci a mano", systemImage: "square.and.pencil", action: byHand).font(.m3LabelLarge).padding(.horizontal, 6)
                    }
                    LazyVStack(spacing: 8) { ForEach(Array(results.enumerated()), id: \.offset) { _, r in row(r) } }
                }
                .padding(16)
            }
            .background(m3.surface)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Cerca online")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
            .confirmationDialog("Ce l'hai già", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }), titleVisibility: .visible, presenting: duplicate) { p in
                Button("Aggiungi una copia (×\(p.old.quantity + 1))") { model.update(p.old.id) { $0.quantity += 1 }; model.show("Ora ne hai \(p.old.quantity + 1)") }
                Button("Crea comunque un pezzo nuovo") { add(p.draft) }
            } message: { p in Text([p.old.displayTitle, p.old.code, p.old.location].filter { !$0.isEmpty }.joined(separator: " · ")) }
            .sheet(item: Binding(get: { editing.map(DraftBox.init) }, set: { editing = $0?.draft })) { ItemEditorView(draft: $0.draft, isNew: true).environment(\.m3, m3) }
        }
        .onAppear {
            if choice.categoryID == nil || category?.features.online != true, let f = searchable.first { choice = CategoryChoice(categoryID: f.id) }
            guard let q = initial, !searched else { return }
            text = q.barcode.isEmpty || !q.text.isEmpty ? [q.text, q.number].filter { !$0.isEmpty }.joined(separator: " ") : q.barcode
            volume = q.volume.map(Double.init)
            if !text.isEmpty { search(first: q) }
        }
        .onChange(of: choice) { _, _ in results = []; searched = false }
        .onDisappear { task?.cancel() }
    }

    private func row(_ r: OnlineResult) -> some View {
        HStack(spacing: 14) {
            RemoteCover(url: r.coverURL).frame(width: 58, height: 82).background(m3.surfaceContainerHighest).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(r.title).font(.m3TitleSmall).foregroundStyle(m3.onSurface).lineLimit(2)
                if !r.subtitle.isEmpty { Text(r.subtitle).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant).lineLimit(2) }
                Text(r.source.title + (r.price.map { " · circa \(Fmt.euro($0))" } ?? "")).font(.m3LabelSmall).foregroundStyle(m3.outline)
            }
            Spacer(minLength: 4)
            if busy == r.id { ExpressiveLoader(size: 30) } else {
                Button { pick(r, quick: onPick == nil) } label: {
                    Image(systemName: onPick == nil ? "plus" : "checkmark").font(.system(size: 17, weight: .heavy)).foregroundStyle(m3.onPrimaryContainer)
                        .frame(width: 44, height: 44).background(m3.primaryContainer, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(SquashStyle())
                .accessibilityLabel(onPick == nil ? "Aggiungi subito" : "Usa questi dati")
            }
        }
        .padding(12)
        .background(m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { pick(r, quick: false) }
        .disabled(busy != nil)
    }

    private func search() { search(first: nil) }

    private func search(first: OnlineQuery?) {
        var q = first ?? OnlineQuery(freeText: text)
        if let v = volume { q.volume = Int(v) }
        let ready = q, list = sources
        guard !list.isEmpty else { return }
        task?.cancel()
        results = []
        errors = []
        searching = true
        task = Task {
            for s in list {
                var a = await Online.search(s, ready)
                // A known code the source does not have: by name.
                if a.results.isEmpty, a.error == nil, !ready.barcode.isEmpty, !ready.text.isEmpty {
                    var t = ready
                    t.barcode = ""
                    a = await Online.search(s, t)
                }
                if Task.isCancelled { return }
                results += a.results
                if let e = a.error { errors.append("\(s.title): \(e).") }
            }
            searching = false
            searched = true
        }
    }

    private func pick(_ r: OnlineResult, quick: Bool) {
        guard busy == nil else { return }
        busy = r.id
        Task {
            defer { busy = nil }
            let full = await Online.detailed(r)
            if let onPick {
                onPick(full, await OnlineClient.shared.image(full.cover(for: volume.map { Int($0) } ?? full.volume)))
                dismiss()
                return
            }
            guard let c = category else { return }
            var work = model.data
            var it = work.newItem(categoryID: c.id, subcategoryID: choice.subcategoryID, status: asWish ? .wish : .owned)
            it.volume = volume.map { Int($0) }
            it = Enrichment.fill(it, with: full, in: &work, chosenByUser: true)
            let s = work.series(it.seriesID)
            let found = Duplicates.find(it, in: work).first
            it.seriesID = nil
            let d = ItemDraft(item: it, series: s?.name ?? "", seriesTotal: s?.total, cover: await OnlineClient.shared.image(full.cover(for: it.volume)))
            if !quick { editing = d } else if let old = found { Haptics.warning(); duplicate = Pending(draft: d, old: old) } else { add(d) }
        }
    }

    private func add(_ d: ItemDraft) {
        let saved = model.save(d)
        Haptics.success()
        model.show(saved.code.isEmpty ? "Aggiunto ai desideri" : "Aggiunto: \(saved.code)")
    }

    private func byHand() {
        model.choice = choice
        guard var d = model.newDraft(status: asWish ? .wish : .owned) else { return }
        let q = OnlineQuery(freeText: text)
        d.item.barcode = q.barcode
        d.item.title = q.barcode.isEmpty ? text.trimmingCharacters(in: .whitespaces) : ""
        editing = d
    }
}

struct DraftBox: Identifiable {
    let draft: ItemDraft
    var id: UUID { draft.item.id }
}
