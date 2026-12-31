import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import CollezioneCore

/// Import in two steps: text (pasted, clipboard or file) → preview. The
/// preview is the import run on a copy; nothing is written before "Importa".
struct ImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    var initialText = ""

    @State private var text = ""
    @State private var error: String?
    @State private var picking = false
    @State private var reading = false
    @State private var plan: ImportPlan?
    @State private var result: ImportResult?
    @State private var base = CollectionData()
    @State private var editing: EvaluatedRow?
    @State private var confirmReplace = false
    @State private var writing = false
    @State private var work: Task<Void, Never>?
    @State private var picked: [PhotosPickerItem] = []
    @State private var thumbs: [UIImage] = []
    @State private var crops: [String: UIImage] = [:]
    @State private var cutting = false
    @State private var cropWork: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Group {
                if plan != nil { preview } else { input }
            }
            .background(m3.surface)
            .navigationTitle(plan == nil ? "Importa" : "Anteprima")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if plan == nil { Button("Chiudi") { dismiss() } } else { Button("Indietro") { work?.cancel(); resetCrops(); plan = nil; result = nil }.disabled(writing) }
                }
            }
            .interactiveDismissDisabled(plan != nil)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText, .text, .data]) { r in
                guard case .success(let u) = r else { return }
                switch FileText.read(u) {
                case .success(let s): read(s)
                case .failure: error = "Non riesco a leggere il file."
                }
            }
        }
        .onAppear { if plan == nil, text.isEmpty, !initialText.isEmpty { read(initialText) } }
        .onDisappear { work?.cancel(); cropWork?.cancel() }
        .onChange(of: picked) { _, items in if !items.isEmpty { load(items) } }
    }

    // MARK: Step 1

    private var input: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Incolla la risposta dell'AI così com'è, oppure scegli un file JSON o un export di Collezione.").font(.m3BodyLarge).foregroundStyle(m3.onSurfaceVariant)
                HStack(spacing: 10) {
                    PasteButton(payloadType: String.self) { s in Task { @MainActor in if let t = s.first { read(t) } } }.buttonBorderShape(.capsule).tint(m3.primary)
                    Button { picking = true } label: { Label("Scegli un file", systemImage: "folder") }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    if reading { ExpressiveLoader(size: 28) }
                }
                .controlSize(.large)
                if let error { NoteCard(icon: "exclamationmark.triangle.fill", text: error, tones: m3.errorTones) }
                TextEditor(text: $text)
                    .font(.system(.footnote, design: .monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden).padding(12).frame(minHeight: 220)
                    .background(m3.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .topLeading) { if text.isEmpty { Text("…o scrivi e incolla qui il testo").font(.footnote).foregroundStyle(m3.outline).padding(20).allowsHitTesting(false) } }
                PillButton(title: "Mostra l'anteprima", icon: "eye.fill", tones: m3.primaryTones, height: 56) { read(text) }.disabled(text.isEmpty || reading).opacity(text.isEmpty ? 0.5 : 1)
                Button("Non hai il JSON? Prepara il prompt per la foto", systemImage: "sparkles") { model.sheet = .prompt }.font(.m3LabelLarge)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func read(_ s: String) {
        error = nil
        reading = true
        // Very long texts (exports with photos) would freeze the editor.
        text = s.count < 60_000 ? s : ""
        work?.cancel()
        work = Task {
            let r = await Task.detached(priority: .userInitiated) { Result { try ImportParser.parse(s) } }.value
            reading = false
            if Task.isCancelled { return }
            switch r {
            case .success(let d):
                base = model.data
                resetCrops()
                plan = ImportPlan(draft: d)
                evaluate()
                #if DEBUG
                if let p = Demo.photo { cut([p]) }
                #endif
            case .failure(let e): error = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
            }
        }
    }

    // MARK: Step 2

    private func evaluate() {
        guard let p = plan else { return }
        let b = base
        work?.cancel()
        work = Task {
            let r = await Task.detached(priority: .userInitiated) { p.evaluate(on: b) }.value
            if !Task.isCancelled { withAnimation(.m3Effects) { result = r } }
        }
    }

    private func change(_ f: (inout ImportPlan) -> Void) {
        guard var p = plan else { return }
        f(&p)
        plan = p
        evaluate()
    }

    private func edit(row id: UUID, _ f: (inout ImportRow) -> Void) {
        change { p in if let i = p.draft.rows.firstIndex(where: { $0.id == id }) { f(&p.draft.rows[i]) } }
    }

    @ViewBuilder private var preview: some View {
        if let plan, let r = result {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    modeCard(plan, r)
                    counts(r)
                    if plan.draft.photosNeeded > 0 { photosCard(plan) }
                    if !r.unknown.isEmpty { unknownCard(plan, r) }
                    if r.duplicateCount > 0 { duplicateCard(plan, r) }
                    SectionTitle("Pezzi", trailing: "\(r.rows.count)")
                    LazyVStack(spacing: 8) { ForEach(r.sortedRows) { row($0, r) } }
                }
                .padding(16)
                .padding(.bottom, 90)
            }
            .safeAreaInset(edge: .bottom) { confirmBar(plan, r) }
            .sheet(item: $editing) { e in rowEditor(e, r).environment(\.m3, m3) }
            .confirmationDialog("Sostituire tutta la collezione?", isPresented: $confirmReplace, titleVisibility: .visible) {
                Button("Sostituisci \(pieces(base.items.count)) con \(r.data.items.count)", role: .destructive) { commit(plan, r) }
            } message: { Text("Prima salvo una copia automatica sul telefono. Puoi anche annullare l'import dopo.") }
        } else {
            ExpressiveLoader(size: 56, contained: true).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func modeCard(_ plan: ImportPlan, _ r: ImportResult) -> some View {
        M3Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                ConnectedButtonGroup(segments: ImportMode.allCases.map { .init(id: $0, title: $0.title, icon: $0 == .add ? "plus" : "arrow.triangle.2.circlepath") }, selection: plan.mode) { m in change { $0.mode = m } }
                Text(explain(plan)).font(.m3BodyMedium).foregroundStyle(m3.onSurfaceVariant)
            }
        }
    }

    private func explain(_ p: ImportPlan) -> String {
        switch (p.mode, p.draft.isExport) {
        case (.add, false): return "Aggiunge i pezzi nuovi a quelli che hai. I codici li assegna l'app."
        case (.add, true): return "È un export di Collezione: aggiunge i pezzi con i loro codici originali."
        case (.replace, false): return "Toglie quello che hai (\(pieces(base.items.count))) e mette questi. Categorie e impostazioni restano."
        case (.replace, true): return "Ripristina l'export: categorie, campi, pezzi e codici tornano come erano."
        }
    }

    private func counts(_ r: ImportResult) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            count(r.newCount, "Nuovi", "plus", m3.successTones)
            count(r.duplicateCount, "Doppioni", "square.on.square", m3.tertiaryTones)
            count(r.verifyCount, "Da verificare", "exclamationmark.triangle.fill", m3.warningTones)
            count(r.errorCount, "Errori", "xmark", m3.errorTones)
        }
    }

    private func count(_ n: Int, _ label: String, _ icon: String, _ t: Tones) -> some View {
        let tones = n == 0 ? m3.neutral : t
        return HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .heavy)).foregroundStyle(tones.accent)
            Text("\(n)").font(.m3TitleLargeEmph).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.m3LabelMedium).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(tones.onContainer)
        .padding(.horizontal, 14).frame(height: 54)
        .background(tones.container, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Covers from the photos

    private func photosCard(_ plan: ImportPlan) -> some View {
        let need = plan.draft.photosNeeded, boxes = plan.draft.rows.filter { $0.raw.box != nil }.count
        let done = plan.draft.rows.filter { $0.crop != nil }.count
        return M3Card(color: m3.tertiaryContainer, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Copertine dalle foto", systemImage: "crop").font(.m3TitleMedium)
                Text(thumbs.isEmpty
                     ? "L'AI ha segnato \(pieces(boxes)) da ritagliare. Scegli \(need == 1 ? "la stessa foto che le hai dato" : "le stesse \(need) foto, nello stesso ordine in cui le hai allegate")."
                     : "Ritagli riusciti: \(done) su \(boxes). Se le copertine non corrispondono, riscegli le foto nell'ordine giusto.").font(.m3BodyMedium)
                if !thumbs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(thumbs.enumerated()), id: \.offset) { i, t in
                                Image(uiImage: t).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(alignment: .bottomTrailing) { Text("\(i + 1)").font(.m3LabelMedium).foregroundStyle(m3.tertiaryTones.onAccent).padding(.horizontal, 7).padding(.vertical, 2).background(m3.tertiary, in: Capsule()).padding(4) }
                                    .accessibilityLabel("Foto \(i + 1)")
                            }
                        }
                    }
                    if thumbs.count < need, !cutting { Label("Mancano delle foto: l'AI ne ha viste almeno \(need).", systemImage: "exclamationmark.triangle.fill").font(.m3BodySmall) }
                }
                HStack(spacing: 12) {
                    PhotosPicker(selection: $picked, maxSelectionCount: 50, selectionBehavior: .ordered, matching: .images) { Label(thumbs.isEmpty ? "Scegli le foto" : "Riscegli", systemImage: "photo.on.rectangle") }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(cutting)
                    if cutting { ExpressiveLoader(size: 28) }
                }
            }
            .foregroundStyle(m3.onTertiaryContainer)
        }
    }

    private func resetCrops() {
        cropWork?.cancel()
        picked = []; thumbs = []; crops = [:]; cutting = false
    }

    private func load(_ items: [PhotosPickerItem]) {
        cropWork?.cancel()
        cutting = true
        cropWork = Task {
            var photos: [Data] = []
            for i in items {
                // An unreadable photo keeps its place, or the numbers would shift.
                photos.append((try? await i.loadTransferable(type: Data.self)) ?? Data())
                if Task.isCancelled { return }
            }
            cut(photos)
        }
    }

    private func cut(_ photos: [Data]) {
        guard let rows = plan?.draft.rows else { return }
        cropWork?.cancel()
        cutting = true
        let jobs = rows.compactMap { r in r.raw.box.flatMap { b in r.raw.photo.map { CoverCropper.Job(row: r.id, photo: $0, box: b) } } }
        cropWork = Task {
            let out = await CoverCropper.run(photos, jobs)
            if Task.isCancelled { return }
            var named: [String: UIImage] = [:], names: [UUID: String] = [:]
            for (id, image) in out.crops { let n = "\(UUID().uuidString.lowercased()).jpg"; named[n] = image; names[id] = n }
            crops = named
            thumbs = out.thumbs
            cutting = false
            change { p in for i in p.draft.rows.indices { p.draft.rows[i].crop = names[p.draft.rows[i].id] } }
        }
    }

    private func crop(of id: UUID) -> String? { plan?.draft.rows.first { $0.id == id }?.crop }

    private func unknownCard(_ plan: ImportPlan, _ r: ImportResult) -> some View {
        let open = r.unknown.filter { plan.resolutions[$0.id] == nil }
        return M3Card(color: m3.secondaryContainer, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Nomi che non conosco").font(.m3TitleMedium)
                Text(open.isEmpty ? "Tutto deciso. Puoi ancora cambiare." : "Dimmi se crearli o abbinarli a quelli che hai.").font(.m3BodySmall)
                if open.count > 1 {
                    HStack(spacing: 8) {
                        if open.contains(where: { $0.suggestion != nil }) {
                            Button("Usa i suggeriti") { change { p in for u in open { if let s = u.suggestion { p.resolutions[u.id] = .match(s.id) } } } }
                        }
                        Button("Crea tutti") { change { p in for u in open { p.resolutions[u.id] = .create } } }
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).font(.m3LabelLarge)
                }
                ForEach(r.unknown) { u in
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(u.question).font(.m3TitleSmall)
                            Text([u.context, pieces(u.count)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.m3BodySmall).opacity(0.75)
                        }
                        Spacer(minLength: 6)
                        Menu {
                            Button("Crea", systemImage: "plus") { change { $0.resolutions[u.id] = .create } }
                            if let s = u.suggestion { Button("Abbina a «\(s.name)»", systemImage: "wand.and.stars") { change { $0.resolutions[u.id] = .match(s.id) } } }
                            if !u.choices.isEmpty {
                                Menu("Abbina a…") { ForEach(u.choices) { k in Button(k.name) { change { $0.resolutions[u.id] = .match(k.id) } } } }
                            }
                            Button(u.kind == .category ? "Ignora questi pezzi" : "Lascia vuoto", systemImage: "nosign") { change { $0.resolutions[u.id] = .ignore } }
                        } label: { MenuValue(text: answer(plan.resolutions[u.id], u)).font(.m3LabelLarge) }
                    }
                }
            }
            .foregroundStyle(m3.onSecondaryContainer)
        }
    }

    private func answer(_ a: NameResolution?, _ u: UnknownName) -> String {
        switch a {
        case nil: return "Scegli"
        case .create?: return "Crea"
        case .ignore?: return "Ignora"
        case .match(let id)?: return u.choices.first { $0.id == id }?.name ?? "Abbinato"
        }
    }

    private func duplicateCard(_ plan: ImportPlan, _ r: ImportResult) -> some View {
        M3Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Cosa faccio con i doppioni").font(.m3TitleMedium)
                FlowRow(spacing: 8) {
                    ForEach(DuplicateAction.allCases, id: \.self) { a in
                        Chip(title: a.title, selected: plan.defaultAction == a) {
                            change { p in
                                p.defaultAction = p.defaultAction == a ? nil : a
                                for i in p.draft.rows.indices { p.draft.rows[i].action = nil }
                            }
                        }
                    }
                }
                if plan.draft.photosNeeded > 0 { Text("«Solo la foto» mette il ritaglio come copertina dei pezzi che hai già e non cambia altro.").font(.m3BodySmall) }
                Text(plan.defaultAction == nil ? "Se non scegli: quelli che hai già si saltano, i ripetuti nel file si sommano. Puoi cambiare riga per riga." : "Vale per tutti; puoi cambiare riga per riga.").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
            }
        }
    }

    private func row(_ e: EvaluatedRow, _ r: ImportResult) -> some View {
        let c = r.data.category(e.item?.categoryID)
        let out = e.state == .excluded
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                let cropName = crop(of: e.id)
                Group {
                    if let cover = cropName.flatMap({ crops[$0] }) { Image(uiImage: cover).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8)) } else {
                        CoverView(photo: nil, category: c, iconSize: 16).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .frame(width: cropName == nil ? 40 : 64, height: cropName == nil ? 56 : 88)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(e)).font(.m3TitleSmall).foregroundStyle(m3.onSurface).strikethrough(out)
                    if let it = e.item { Text(([c?.name].compactMap { $0 } + [ItemInfo.subtitle(it, c), it.location]).filter { !$0.isEmpty }.joined(separator: " · ")).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant).lineLimit(2) }
                }
                Spacer(minLength: 4)
                Menu {
                    Button("Correggi", systemImage: "pencil") { editing = e }
                    if let cropName {
                        Button("Ruota la copertina", systemImage: "rotate.right") { crops[cropName] = crops[cropName]?.turnedRight() }
                        Button("Togli la copertina", systemImage: "photo.badge.minus") { edit(row: e.id) { $0.crop = nil } }
                    }
                    Button(out ? "Rimetti" : "Togli", systemImage: out ? "arrow.uturn.backward" : "minus.circle") { edit(row: e.id) { $0.included.toggle() } }
                } label: { Image(systemName: "ellipsis").font(.headline).foregroundStyle(m3.onSurfaceVariant).frame(width: 36, height: 36) }
                .accessibilityLabel("Azioni sulla riga \(e.number)")
            }
            if let why = e.toVerify, !out { Label(why, systemImage: "exclamationmark.triangle.fill").font(.m3LabelLarge).foregroundStyle(m3.warning) }
            state(e, r)
            ForEach(e.warnings, id: \.self) { Label($0, systemImage: "info.circle").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant) }
        }
        .padding(12)
        .background(e.toVerify != nil && !out ? m3.warningContainer : e.isError ? m3.errorContainer : m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .opacity(out ? 0.5 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if !out { editing = e } }
    }

    private func title(_ e: EvaluatedRow) -> String {
        guard let it = e.item else { return "Riga \(e.number)" }
        return it.title.isEmpty ? "Riga \(e.number)" : it.title
    }

    @ViewBuilder private func state(_ e: EvaluatedRow, _ r: ImportResult) -> some View {
        switch e.state {
        case .new: Label(e.item?.status == .wish ? "Nuovo, nei desideri" : "Nuovo", systemImage: "plus.circle.fill").font(.m3LabelMedium).foregroundStyle(m3.success)
        case .pending: Label("In attesa: decidi i nomi qui sopra", systemImage: "hourglass").font(.m3LabelMedium).foregroundStyle(m3.onSurfaceVariant)
        case .error(let s): Label(s, systemImage: "xmark.octagon.fill").font(.m3LabelMedium).foregroundStyle(m3.error).lineLimit(4)
        case .excluded: Text("Tolto").font(.m3LabelMedium).foregroundStyle(m3.onSurfaceVariant)
        case .duplicate(let of, let sameFile, let action):
            HStack {
                let old = base.item(of)
                Label(sameFile ? "Ripetuto nel file" : "Ce l'hai già \(old.map { $0.code } ?? "")", systemImage: "square.on.square").font(.m3LabelMedium).foregroundStyle(m3.tertiary)
                Spacer()
                Menu {
                    ForEach(DuplicateAction.allCases, id: \.self) { a in Button(a.title) { edit(row: e.id) { $0.action = a } } }
                } label: { MenuValue(text: action.title).font(.m3LabelLarge) }
            }
        }
    }

    private func rowEditor(_ e: EvaluatedRow, _ r: ImportResult) -> some View {
        // Context without this row, or it would be its own duplicate.
        var context = r.data
        context.items.removeAll { $0.id == e.id || r.added.contains($0.id) && $0.id == e.item?.id }
        var it = e.item ?? context.categories.first.map { context.newItem(categoryID: $0.id) } ?? Item(categoryID: UUID())
        if e.item == nil { it.title = plan?.draft.rows.first { $0.id == e.id }?.raw.title ?? "" }
        it.toVerify = e.toVerify
        it.code = ""
        if let n = crop(of: e.id) { it.photos.removeAll { $0 == n } } // not on disk yet, the import adds it again
        return ItemEditorView(draft: ItemDraft(item: it, series: context.series(it.seriesID)?.name ?? e.seriesName), isNew: true, context: context) { d in
            var saved = d.item
            // A cover found online while correcting: it becomes a photo now.
            if let cover = d.cover, let n = model.savePhoto(cover) { saved.photos.append(n) }
            let new = saved
            edit(row: e.id) { $0.override = new; $0.overrideSeries = d.series; $0.included = true }
        }
    }

    private func confirmBar(_ plan: ImportPlan, _ r: ImportResult) -> some View {
        let n = r.added.count + r.updated.count
        return VStack(spacing: 6) {
            if r.pendingCount > 0 { Text("Prima decidi i nomi che non conosco (\(pieces(r.pendingCount)) in attesa).").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant) } else if r.errorCount > 0 { Text("Righe con errori, non importate: \(r.errorCount).").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant) }
            PillButton(title: writing ? "Salvo…" : n == 0 ? "Niente da importare" : "Importa \(n)", icon: "square.and.arrow.down.fill", tones: plan.mode == .replace ? m3.errorTones : m3.primaryTones, height: 58) {
                if plan.mode == .replace { confirmReplace = true } else { commit(plan, r) }
            }
            .disabled(n == 0 || r.pendingCount > 0 || writing || cutting)
            .opacity(n == 0 || r.pendingCount > 0 || writing ? 0.5 : 1)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(m3.surface)
    }

    private func commit(_ plan: ImportPlan, _ r: ImportResult) {
        writing = true
        Task {
            // Something changed meanwhile (e.g. covers arriving): run it again on the data of now.
            var final = r
            if model.data != base {
                let now = model.data
                final = await Task.detached(priority: .userInitiated) { plan.evaluate(on: now) }.value
                if final.pendingCount > 0 { base = now; result = final; writing = false; return }
            }
            let ok = await model.commit(final, mode: plan.mode, export: plan.draft.export, crops: crops)
            writing = false
            if ok { model.filter = ItemFilter(); model.path = []; model.tab = .collection; dismiss() }
        }
    }
}
