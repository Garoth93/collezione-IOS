import SwiftUI
import CollezioneCore

/// Continuous scan. First the check against the collection, which needs no
/// network (in a shop: "ce l'hai già"), then the online sources.
struct ScanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case ready
        case owned(code: String, items: [Item])
        case issue(code: String, known: Item?)
        case searching(String)
        case found(ItemDraft, same: Item?)
        case unknown(code: String, error: String?)
    }

    @State private var phase = Phase.ready
    @State private var fast = false
    @State private var issue = ""
    @State private var editing: ItemDraft?
    @State private var buying: Item?
    @State private var added = 0
    @State private var task: Task<Void, Never>?

    private var usable: [Category] { model.data.categories.filter(\.features.barcode) }
    private var isReady: Bool { if case .ready = phase { return true }; return false }

    var body: some View {
        ScannerSurface(paused: !isReady || editing != nil || buying != nil, onFound: handle) { panel }
            .overlay(alignment: .topTrailing) {
                Button("Fine") { dismiss() }.font(.headline).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 44).glassEffect(.regular.interactive(), in: Capsule()).padding(16)
            }
            .onAppear { if !usable.contains(where: { $0.id == model.choice.categoryID }), let f = usable.first { model.choice = CategoryChoice(categoryID: f.id) } }
            .onDisappear { task?.cancel() }
            .sheet(item: Binding(get: { editing.map(DraftBox.init) }, set: { editing = $0?.draft }), onDismiss: next) { ItemEditorView(draft: $0.draft, isNew: true).environment(\.m3, m3) }
            .sheet(item: $buying, onDismiss: next) { BuySheet(item: $0).environment(\.m3, m3) }
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch phase {
            case .ready: readyPanel
            case .owned(let code, let items): ownedPanel(code, items)
            case .issue(let code, let known): issuePanel(code, known)
            case .searching(let code):
                HStack(spacing: 14) { ExpressiveLoader(size: 34); VStack(alignment: .leading) { Text("Non ce l'hai").font(.m3TitleMedium); Text("Cerco \(code) online…").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant) } }
                Button("Salta la ricerca") { task?.cancel(); phase = .unknown(code: code, error: nil) }
            case .found(let d, let same): foundPanel(d, same)
            case .unknown(let code, let error): unknownPanel(code, error)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(m3.surface, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .foregroundStyle(m3.onSurface)
    }

    @ViewBuilder private var readyPanel: some View {
        @Bindable var model = model
        Text(added == 0 ? "Inquadra un codice a barre" : "Aggiunti \(added). Avanti il prossimo").font(.m3TitleMedium)
        if usable.isEmpty { Text("Nessuna categoria usa i codici a barre: attivali da Altro › Categorie.").font(.m3BodySmall) } else {
            CategoryPickers(categories: usable, categoryID: $model.choice.categoryID, subcategoryID: $model.choice.subcategoryID).font(.m3BodyMedium)
            Toggle("Raffica: aggiungi subito se lo trova", isOn: $fast).font(.m3BodyMedium)
        }
    }

    @ViewBuilder private func ownedPanel(_ code: String, _ items: [Item]) -> some View {
        let it = items.first { $0.status == .owned } ?? items[0]
        let wish = it.status == .wish
        HStack(spacing: 10) {
            ShapeBadge(icon: wish ? "heart.fill" : "exclamationmark", tones: wish ? m3.tertiaryTones : m3.warningTones, shape: .sunny, size: 44, filled: true)
            Text(wish ? "È nei tuoi desideri" : it.quantity > 1 ? "Ne hai già \(it.quantity)" : "Ce l'hai già").font(.m3HeadlineSmall)
        }
        pieceRow(it)
        HStack(spacing: 10) {
            if wish { PillButton(title: "Comprato", icon: "cart.fill", tones: m3.primaryTones, height: 50) { buying = it } } else {
                PillButton(title: "+1 copia", icon: "plus", tones: m3.primaryTones, filled: false, height: 50) {
                    model.update(it.id) { $0.quantity += 1 }
                    model.show("Ora ne hai \(it.quantity + 1)")
                    next()
                }
            }
            PillButton(title: "Avanti", icon: "arrow.right", tones: m3.primaryTones, filled: !wish, height: 50, action: next)
        }
        HStack {
            Button("Apri la scheda") { model.open(item: it.id) }
            Spacer()
            Button("È un altro pezzo") { lookUp(code) }
        }
        .font(.m3LabelLarge)
    }

    private func pieceRow(_ it: Item) -> some View {
        let c = model.data.category(it.categoryID)
        return HStack(spacing: 14) {
            CoverView(photo: it.cover, category: c, side: 300, iconSize: 22).frame(width: 62, height: 87).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(it.displayTitle).font(.m3TitleSmall).lineLimit(2)
                Text([it.code, it.location, it.condition ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                if let l = it.openLoan { Text("In prestito a \(l.person)").font(.m3BodySmall).foregroundStyle(m3.tertiary) }
            }
        }
    }

    @ViewBuilder private func issuePanel(_ code: String, _ known: Item?) -> some View {
        let name = known.flatMap { model.data.series($0.seriesID)?.name }
        Text(name ?? "Periodico da edicola").font(.m3TitleMedium)
        Text("Il codice di un periodico è uguale per tutti i numeri. Che numero è?").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
        HStack {
            TextField("Numero", text: $issue).keyboardType(.numberPad).font(.m3TitleLarge).padding(.horizontal, 16).frame(height: 50).background(m3.surfaceContainerHigh, in: Capsule())
            PillButton(title: "Controlla", icon: "checkmark", tones: m3.primaryTones, height: 50) { check(issue: Int(issue), code, known) }.disabled(Int(issue) == nil)
        }
        Button("Annulla", action: next).font(.m3LabelLarge)
    }

    @ViewBuilder private func foundPanel(_ d: ItemDraft, _ same: Item?) -> some View {
        if let same { NoteCard(icon: "exclamationmark.triangle.fill", text: "Sembra uguale a «\(same.displayTitle)» \(same.code) che hai già.", tones: m3.warningTones) }
        HStack(spacing: 14) {
            Group {
                if let c = d.cover { Image(uiImage: c).resizable().scaledToFit() } else { CoverView(photo: d.item.cover, category: model.data.category(d.item.categoryID), side: 300, iconSize: 26) }
            }
            .frame(width: 78, height: 110).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(nameless(d) ? "Volume \(d.item.volume.map(String.init) ?? "?")" : d.item.title.isEmpty ? Volumes.title(d.series, d.item.volume) : d.item.title).font(.m3TitleMedium).lineLimit(3)
                Text(ItemInfo.subtitle(d.item, model.data.category(d.item.categoryID))).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                if d.cover == nil, d.item.photos.isEmpty { Text("Copertina non trovata").font(.m3BodySmall).foregroundStyle(m3.outline) }
            }
        }
        if nameless(d) { NoteCard(icon: "pencil", text: "La fonte conosce il volume ma non il nome della serie: scrivilo tu.", tones: m3.warningTones) }
        HStack(spacing: 10) {
            if !nameless(d) { PillButton(title: "Aggiungi", icon: "plus", tones: m3.primaryTones, height: 52) { add(d) } }
            PillButton(title: nameless(d) ? "Completa" : "Modifica", icon: "pencil", tones: m3.primaryTones, filled: false, height: 52) { editing = d }
        }
        HStack {
            if !nameless(d) { Button("Nei desideri") { var w = d; w.item.status = .wish; add(w) } }
            Spacer()
            Button("Scarta", action: next)
        }
        .font(.m3LabelLarge)
    }

    @ViewBuilder private func unknownPanel(_ code: String, _ error: String?) -> some View {
        Text(error == nil ? "Non trovato online" : "Ricerca non riuscita").font(.m3TitleMedium)
        Text(error.map { "Nella collezione non c'è. Online: \($0)." } ?? "Nella collezione non c'è e le fonti non conoscono \(code).").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
        HStack(spacing: 10) {
            PillButton(title: "A mano", icon: "square.and.pencil", tones: m3.primaryTones, height: 52) { editing = model.newDraft(barcode: code) }
            PillButton(title: "Avanti", icon: "arrow.right", tones: m3.primaryTones, filled: false, height: 52, action: next)
        }
        if error != nil { Button("Riprova") { lookUp(code) }.font(.m3LabelLarge) }
    }

    // MARK: Logic

    private func nameless(_ d: ItemDraft) -> Bool { d.item.title.isEmpty && d.series.isEmpty }

    private func next() { issue = ""; phase = .ready }

    private func handle(_ code: String) {
        guard isReady else { return }
        let hits = Duplicates.find(barcode: code, in: model.data)
        if Barcode.isPeriodical(code) {
            Haptics.selection()
            phase = .issue(code: code, known: hits.first)
        } else if !hits.isEmpty {
            Haptics.warning()
            phase = .owned(code: code, items: hits)
        } else {
            Haptics.success()
            lookUp(code)
        }
    }

    private func check(issue n: Int?, _ code: String, _ known: Item?) {
        guard let n else { return }
        if let known, let s = known.seriesID {
            if let it = model.data.items.first(where: { $0.seriesID == s && $0.volume == n }) {
                Haptics.warning()
                phase = .owned(code: code, items: [it])
                return
            }
            // Same magazine, new issue: everything but the number is known.
            var it = model.data.newItem(categoryID: known.categoryID, subcategoryID: known.subcategoryID)
            it.barcode = code
            it.volume = n
            let name = model.data.series(s)?.name ?? ""
            it.title = Volumes.title(name, n)
            phase = .found(ItemDraft(item: it, series: name), same: nil)
        } else if var d = model.newDraft(barcode: code) {
            d.item.volume = n
            editing = d
        }
    }

    private func lookUp(_ code: String) {
        guard let d = model.newDraft(barcode: code), let c = model.data.category(d.item.categoryID) else { return }
        guard c.sources(for: d.item.subcategoryID).contains(where: \.supportsBarcode) else { phase = .unknown(code: code, error: nil); return }
        phase = .searching(code)
        task?.cancel()
        let snapshot = model.data
        task = Task {
            let r = await Online.complete(d.item, in: snapshot, needsCover: true)
            if Task.isCancelled { return }
            guard !r.results.isEmpty else { phase = .unknown(code: code, error: r.error); Haptics.warning(); return }
            var work = snapshot, it = d.item
            for x in r.results { it = Enrichment.fill(it, with: x, in: &work) }
            let s = work.series(it.seriesID)
            let same = Duplicates.find(it, in: work).first
            it.seriesID = nil
            let draft = ItemDraft(item: it, series: s?.name ?? "", seriesTotal: s?.total, cover: r.cover)
            if fast, same == nil, !nameless(draft) { add(draft) } else {
                if same != nil { Haptics.warning() }
                phase = .found(draft, same: same)
            }
        }
    }

    private func add(_ d: ItemDraft) {
        let s = model.save(d)
        added += 1
        Haptics.success()
        model.show(s.code.isEmpty ? "Nei desideri: \(s.displayTitle)" : "\(s.code) · \(s.displayTitle)")
        next()
    }
}
