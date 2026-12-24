import SwiftUI
import CollezioneCore

struct CategoriesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @State private var editing: Category?
    @State private var deleting: Category?

    var body: some View {
        let d = model.data
        List {
            Group {
                Section {
                    ForEach(d.categories) { c in
                        Button { editing = c } label: { row(c) }
                            .contextMenu {
                                Button("Duplica come base", systemImage: "plus.square.on.square") { editing = d.duplicated(category: c) }
                                Button("Elimina", systemImage: "trash", role: .destructive) { deleting = c }
                            }
                            .swipeActions {
                                Button("Elimina", systemImage: "trash") { deleting = c }.tint(m3.error)
                                Button("Duplica", systemImage: "plus.square.on.square") { editing = d.duplicated(category: c) }.tint(m3.tertiary)
                            }
                    }
                    .onMove { from, to in model.mutate { $0.categories.move(fromOffsets: from, toOffset: to) } }
                } footer: { Text("Tocca per modificare, scorri per duplicare o eliminare. Tieni premuto e trascina per riordinare.") }
                Section { Button("Nuova categoria", systemImage: "plus", action: create) }
                if !d.missingPresets.isEmpty {
                    Section("Categorie iniziali che hai tolto") {
                        ForEach(d.missingPresets) { p in Button("Rimetti «\(p.name)»", systemImage: p.icon) { model.save(category: p) } }
                    }
                }
            }
            .listRowBackground(m3.surfaceContainerLow)
        }
        .m3Form(m3)
        .navigationTitle("Categorie")
        .sheet(item: $editing) { CategoryEditorView(category: $0).environment(\.m3, m3) }
        .sheet(item: $deleting) { DeleteCategorySheet(category: $0).environment(\.m3, m3) }
    }

    private func create() {
        let color = Palette.categoryColors[model.data.categories.count % Palette.categoryColors.count]
        editing = Category(name: "", code: "", color: color, features: CategoryFeatures(barcode: true, loans: true, wishlist: true))
    }

    private func row(_ c: Category) -> some View {
        let n = model.data.items.filter { $0.categoryID == c.id }.count
        return HStack(spacing: 14) {
            ShapeBadge(icon: c.icon, tones: m3.tones(c.color), shape: c.shape, filled: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.m3TitleMedium).foregroundStyle(m3.onSurface)
                Text("\(c.code) · \(counted(c.subcategories.count, "sottocategoria", "sottocategorie")) · \(counted(c.activeFields.count, "campo", "campi"))").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
            }
            Spacer()
            Text("\(n)").font(.m3LabelLarge).foregroundStyle(m3.onSurfaceVariant)
        }
    }
}

struct DeleteCategorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let category: Category
    @State private var confirm = false

    var body: some View {
        let n = model.data.items.filter { $0.categoryID == category.id }.count
        NavigationStack {
            Form {
                Group {
                    if n > 0 {
                        Section {
                            ForEach(model.data.categories.filter { $0.id != category.id }) { c in
                                Button("Sposta in \(c.name)", systemImage: c.icon) { delete(moving: c.id) }
                            }
                        } header: { Text("Ha \(pieces(n))") } footer: { Text("I pezzi spostati tengono il codice; i campi che lì non esistono si archiviano. Le serie passano nella nuova categoria se le usa.") }
                    }
                    Section { Button(n == 0 ? "Elimina la categoria" : "Elimina categoria e \(pieces(n))", systemImage: "trash", role: .destructive) { if n == 0 { delete(moving: nil) } else { confirm = true } } }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Elimina «\(category.name)»")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } } }
            .confirmationDialog("Eliminare anche \(pieces(n))?", isPresented: $confirm, titleVisibility: .visible) { Button("Elimina tutto", role: .destructive) { delete(moving: nil) } }
        }
        .presentationDetents([.medium, .large])
    }

    private func delete(moving target: UUID?) {
        model.mutate { $0.delete(category: category.id, movingItemsTo: target) }
        if model.filter.categoryID == category.id { model.filter = ItemFilter() }
        model.path = []
        model.show("Categoria eliminata", icon: "trash.fill", style: .info)
        dismiss()
    }
}

/// Name, code, color, icon, subcategories, fields and functions.
struct CategoryEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @State private var c: Category
    @State private var sub: Subcategory?
    @State private var field: FieldDefinition?
    @State private var icons = false
    @State private var discard = false
    @State private var codeTouched: Bool
    private let original: Category

    init(category: Category) {
        original = category
        _c = State(initialValue: category)
        _codeTouched = State(initialValue: !category.code.isEmpty)
    }

    var body: some View {
        let isNew = model.data.category(c.id) == nil
        let problems = model.data.problems(c)
        NavigationStack {
            Form {
                Group {
                    identity(isNew)
                    subcategories
                    fields
                    functions
                    if c.features.online { sources }
                    if !c.archivedFields.isEmpty { archived }
                    if c != original, !problems.isEmpty {
                        Section { ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.circle").foregroundStyle(m3.error) } }
                    }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle(isNew ? "Nuova categoria" : c.name)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(c != original)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { if c != original { discard = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) { Button("Salva") { model.save(category: c); dismiss() }.disabled(!problems.isEmpty) }
            }
            .confirmationDialog("Uscire senza salvare?", isPresented: $discard, titleVisibility: .visible) { Button("Esci senza salvare", role: .destructive) { dismiss() } }
            .sheet(item: $sub) { s in
                SubcategoryEditor(sub: s, category: c) { n in
                    if let i = c.subcategories.firstIndex(where: { $0.id == n.id }) { c.subcategories[i] = n } else { c.subcategories.append(n) }
                }.environment(\.m3, m3)
            }
            .sheet(item: $field) { f in
                FieldEditor(field: f, category: c, hasData: model.data.hasData(f.id)) { n in
                    if let i = c.fields.firstIndex(where: { $0.id == n.id }) { c.fields[i] = n } else { c.fields.append(n) }
                }.environment(\.m3, m3)
            }
            .sheet(isPresented: $icons) { IconPicker(icon: $c.icon, tones: m3.tones(c.color)).environment(\.m3, m3) }
        }
    }

    private func identity(_ isNew: Bool) -> some View {
        Section {
            HStack(spacing: 14) {
                Button { icons = true } label: { ShapeBadge(icon: c.icon, tones: m3.tones(c.color), shape: c.shape, size: 60, filled: true) }.buttonStyle(.plain).accessibilityLabel("Scegli l'icona")
                TextField("Nome, es. Orologi", text: $c.name).font(.m3TitleLarge)
                    .onChange(of: c.name) { _, n in
                        if !codeTouched { c.code = n.isEmpty ? "" : CodeRules.suggest(for: n, taken: Set(model.data.categories.filter { $0.id != c.id }.map(\.code))) }
                    }
            }
            CodeField(title: "Sigla", code: $c.code) { codeTouched = true }
            ColorRow(hex: $c.color)
        } footer: { Text(isNew ? "Codici come \(c.code.isEmpty ? "ORO" : c.code)-\(c.subcategories.first?.code ?? "GEN")-0001." : "Se cambi la sigla, i pezzi già inseriti tengono il loro codice.") }
    }

    private var subcategories: some View {
        Section {
            HStack { Text("Si chiamano"); TextField("Sottocategoria", text: $c.subcategoryLabel).multilineTextAlignment(.trailing) }
            ForEach(c.subcategories) { s in
                Button { sub = s } label: {
                    HStack { Text(s.name).foregroundStyle(m3.onSurface); Spacer(); Text(s.code).font(.m3LabelMedium.monospaced()).foregroundStyle(m3.onSurfaceVariant) }
                }
            }
            .onDelete { c.subcategories.remove(atOffsets: $0) }
            .onMove { c.subcategories.move(fromOffsets: $0, toOffset: $1) }
            Button("Aggiungi", systemImage: "plus") { sub = Subcategory(name: "", code: "") }
        } header: { Text("Sottocategorie") } footer: { Text("Se ne elimini una, i suoi pezzi restano senza sottocategoria e con lo stesso codice.") }
    }

    private var fields: some View {
        Section {
            ForEach(c.activeFields) { f in
                Button { field = f } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.name).foregroundStyle(m3.onSurface)
                            Text(summary(f)).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                        }
                        Spacer()
                        Image(systemName: f.kind.icon).foregroundStyle(m3.onSurfaceVariant)
                    }
                }
            }
            .onDelete { o in
                let ids = o.map { c.activeFields[$0].id }
                c.fields.removeAll { ids.contains($0.id) }
            }
            .onMove { from, to in
                var a = c.activeFields
                a.move(fromOffsets: from, toOffset: to)
                c.fields = a + c.archivedFields
            }
            Button("Aggiungi campo", systemImage: "plus") { field = FieldDefinition(name: "") }
        } header: { Text("Campi extra") } footer: { Text("Titolo, foto, condizione, quantità, acquisto, valore, posizione, note e tag ci sono sempre. Un campo tolto con dati dentro viene archiviato, non cancellato.") }
    }

    private func summary(_ f: FieldDefinition) -> String {
        var p = [f.kind.title]
        if let s = c.subcategory(f.subcategoryID) { p.append("solo \(s.name)") }
        if f.required { p.append("obbligatorio") }
        if f.showInList { p.append("in lista") }
        if f.filterable { p.append("filtri") }
        return p.joined(separator: " · ")
    }

    private var functions: some View {
        Section("Funzioni") {
            Toggle("Serie e volumi con buchi", isOn: $c.features.series)
            if c.features.series {
                HStack { Text("Nome della serie"); TextField("Serie", text: $c.features.seriesLabel).multilineTextAlignment(.trailing) }
                HStack { Text("Nome del numero"); TextField("Volume", text: $c.features.volumeLabel).multilineTextAlignment(.trailing) }
            }
            Toggle("Codice a barre", isOn: $c.features.barcode)
            Toggle("Ricerca online", isOn: $c.features.online)
            Toggle("Prestiti", isOn: $c.features.loans)
            Toggle("Lista desideri", isOn: $c.features.wishlist)
            Toggle("Garanzia con promemoria", isOn: $c.features.warranty)
        }
    }

    private var sources: some View {
        Section {
            SourcePicker(picked: $c.features.sources)
        } header: { Text("Fonti online") } footer: { Text("Vengono interrogate in quest'ordine. Ogni sottocategoria può avere le sue.") }
    }

    private var archived: some View {
        Section {
            ForEach(c.archivedFields) { f in
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(f.name); Text(f.kind.title).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant) }
                    Spacer()
                    Button("Riattiva") { if let i = c.fields.firstIndex(where: { $0.id == f.id }) { c.fields[i].archived = false } }.buttonStyle(.borderless)
                        .disabled(c.activeFields.contains { Search.key($0.name) == Search.key(f.name) && $0.subcategoryID == f.subcategoryID })
                }
            }
        } header: { Text("Campi archiviati") } footer: { Text("I dati ci sono ancora: li vedi in fondo alla scheda dei pezzi. Per riattivare un campo con lo stesso nome di uno attivo, prima rinomina quello attivo.") }
    }
}

extension FieldKind {
    var icon: String {
        switch self {
        case .text: return "textformat"
        case .number: return "number"
        case .date: return "calendar"
        case .bool: return "checkmark.square"
        case .price: return "eurosign"
        case .link: return "link"
        case .list: return "list.bullet"
        }
    }
}

struct CodeField: View {
    let title: String
    @Binding var code: String
    var onEdit: () -> Void = {}
    var body: some View {
        HStack {
            Text(title)
            TextField("ORO", text: Binding(get: { code }, set: { let n = CodeRules.clean($0); if n != code { code = n; onEdit() } }))
                .multilineTextAlignment(.trailing).textInputAutocapitalization(.characters).autocorrectionDisabled().font(.m3BodyLarge.monospaced())
        }
    }
}

struct ColorRow: View {
    @Environment(\.m3) private var m3
    @Binding var hex: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Palette.categoryColors, id: \.self) { h in
                    let on = h.lowercased() == hex.lowercased()
                    Button { hex = h; Haptics.selection() } label: {
                        M3Shape(on ? .sunny : .circle).fill(m3.tones(h).accent).frame(width: 40, height: 40)
                            .overlay { if on { Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(m3.tones(h).onAccent) } }
                            .animation(.m3FastSpatial, value: on)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(on ? "Colore scelto" : "Colore")
                }
                ColorPicker("Altro colore", selection: Binding(get: { RGBColor(hex: hex).map(Color.init(rgb:)) ?? .indigo }, set: { hex = Self.hex($0) }), supportsOpacity: false).labelsHidden()
            }
            .padding(.vertical, 4)
        }
    }

    private static func hex(_ c: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        func k(_ v: CGFloat) -> Double { min(1, max(0, Double(v))) }
        return RGBColor(red: k(r), green: k(g), blue: k(b)).hex
    }
}

struct IconPicker: View {
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @Binding var icon: String
    let tones: Tones

    static let icons = [
        "gamecontroller.fill", "arcade.stick", "dice.fill", "puzzlepiece.fill", "rectangle.portrait.on.rectangle.portrait.fill", "suit.spade.fill", "books.vertical.fill", "book.fill", "book.closed.fill",
        "magazine.fill", "newspaper.fill", "text.book.closed.fill", "camera.fill", "camera.aperture", "film.fill", "opticaldisc.fill", "record.circle", "music.note", "guitars.fill",
        "headphones", "hifispeaker.fill", "radio.fill", "tv.fill", "watch.analog", "clock.fill", "eyeglasses", "sunglasses.fill", "crown.fill", "medal.fill", "trophy.fill", "banknote.fill", "eurosign.circle.fill",
        "envelope.fill", "seal.fill", "star.fill", "sparkles", "paintbrush.fill", "paintpalette.fill", "photo.artframe", "theatermasks.fill", "figure.run", "figure.skiing.downhill", "bicycle", "car.fill",
        "airplane", "tram.fill", "sailboat.fill", "wrench.and.screwdriver.fill", "hammer.fill", "desktopcomputer", "laptopcomputer", "iphone", "memorychip.fill", "keyboard.fill", "printer.fill",
        "tshirt.fill", "shoe.fill", "handbag.fill", "backpack.fill", "teddybear.fill", "building.columns.fill", "globe.europe.africa.fill", "map.fill", "leaf.fill", "fish.fill", "pawprint.fill",
        "wineglass.fill", "mug.fill", "cup.and.saucer.fill", "fork.knife", "flame.fill", "bolt.fill", "lightbulb.fill", "lamp.desk.fill", "key.fill", "tag.fill", "gift.fill", "cube.fill", "shippingbox.fill", "archivebox.fill"
    ].filter { UIImage(systemName: $0) != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 12)], spacing: 12) {
                    ForEach(Self.icons, id: \.self) { n in
                        Button { icon = n; dismiss() } label: { ShapeBadge(icon: n, tones: tones, shape: n == icon ? .sunny : .squircle, size: 58, filled: n == icon) }.buttonStyle(SquashStyle())
                    }
                }
                .padding(16)
            }
            .background(m3.surface)
            .navigationTitle("Icona")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
    }
}

/// Ordered choice: chosen ones on top, in the order they are asked.
struct SourcePicker: View {
    @Environment(\.m3) private var m3
    @Binding var picked: [String]

    var body: some View {
        let on = picked.compactMap(OnlineSource.init(rawValue:))
        ForEach(Array(on.enumerated()), id: \.element) { i, s in
            row(s, true).contextMenu { if i > 0 { Button("Prima", systemImage: "arrow.up") { picked.move(fromOffsets: [i], toOffset: i - 1) } } }
        }
        .onMove { picked = on.map(\.rawValue); picked.move(fromOffsets: $0, toOffset: $1) }
        ForEach(OnlineSource.allCases.filter { !on.contains($0) }) { row($0, false) }
    }

    private func row(_ s: OnlineSource, _ on: Bool) -> some View {
        Button { if on { picked.removeAll { $0 == s.rawValue } } else { picked.append(s.rawValue) } } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? m3.primary : m3.outline)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) { Text(s.title).foregroundStyle(m3.onSurface); if s.supportsBarcode { Image(systemName: "barcode").font(.caption).foregroundStyle(m3.onSurfaceVariant).accessibilityLabel("cerca per codice a barre") } }
                    Text(s.about).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                }
            }
        }
    }
}

struct SubcategoryEditor: View {
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @State var sub: Subcategory
    let category: Category
    let onSave: (Subcategory) -> Void
    @State private var touched = false

    var body: some View {
        let others = category.subcategories.filter { $0.id != sub.id }
        let clash = others.contains { $0.code == sub.code }
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Nome", text: $sub.name).onChange(of: sub.name) { old, n in
                            if !touched, sub.code.isEmpty || sub.code == CodeRules.suggest(for: old, taken: Set(others.map(\.code))) { sub.code = n.isEmpty ? "" : CodeRules.suggest(for: n, taken: Set(others.map(\.code))) }
                        }
                        CodeField(title: "Sigla", code: $sub.code) { touched = true }
                    } footer: { Text(clash ? "Questa sigla è già usata." : "Codici come \(category.code)-\(sub.code.isEmpty ? "XXX" : sub.code)-0001.") }
                    if category.features.online {
                        Section { SourcePicker(picked: $sub.sources) } header: { Text("Fonti solo per questa") } footer: { Text("Se non ne scegli, valgono quelle della categoria.") }
                    }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle(sub.name.isEmpty ? "Sottocategoria" : sub.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Fatto") { onSave(sub); dismiss() }.disabled(clash || sub.code.count < 2 || sub.name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
    }
}

struct FieldEditor: View {
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @State var field: FieldDefinition
    let category: Category
    let hasData: Bool
    let onSave: (FieldDefinition) -> Void
    @State private var newOption = ""
    @State private var original: FieldKind?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Nome del campo", text: $field.name)
                        Picker("Tipo", selection: Binding(get: { field.kind }, set: { field.kind = $0; field.defaultValue = nil })) { ForEach(FieldKind.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0) } }
                        if !category.subcategories.isEmpty {
                            Picker("Vale per", selection: $field.subcategoryID) {
                                Text("Tutta la categoria").tag(UUID?.none)
                                ForEach(category.subcategories) { Text("Solo \($0.name)").tag(Optional($0.id)) }
                            }
                        }
                    } footer: { if hasData, let original, original != field.kind { Text("Ci sono già dati: converto quelli che si possono convertire e archivio il campo di prima con i valori originali.") } }
                    if field.kind == .list { options }
                    Section {
                        Toggle("Obbligatorio", isOn: $field.required)
                        Toggle("Visibile in lista", isOn: $field.showInList)
                        Toggle("Usabile nei filtri", isOn: $field.filterable)
                        Toggle("Distingue i doppioni", isOn: $field.identity)
                    } footer: { Text("«Distingue i doppioni»: due pezzi con valori diversi qui non sono lo stesso pezzo (lingua, numero, edizione…).") }
                    Section("Valore predefinito") { FieldInput(field: plain, value: $field.defaultValue) }
                    if category.features.online {
                        Section {
                            Picker("Dato online", selection: $field.onlineKey) {
                                Text("Nessuno").tag(String?.none)
                                ForEach(OnlineKey.allCases, id: \.rawValue) { Text($0.title).tag(Optional($0.rawValue)) }
                            }
                        } footer: { Text("La ricerca online lo riempie quando è vuoto.") }
                    }
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle(field.name.isEmpty ? "Nuovo campo" : field.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fatto") { addOption(); onSave(field); dismiss() }
                        .disabled(field.name.trimmingCharacters(in: .whitespaces).isEmpty || (field.kind == .list && field.options.isEmpty && newOption.isEmpty))
                }
            }
        }
        .onAppear { if original == nil { original = field.kind } }
    }

    /// Without the "required" star and the online link.
    private var plain: FieldDefinition {
        var f = field
        f.name = "Predefinito"
        f.required = false
        return f
    }

    private var options: some View {
        Section {
            OptionsEditor(options: $field.options, newOption: $newOption, add: addOption)
        } header: { Text("Valori") } footer: { Text("Se rinomini un valore, si aggiorna anche nei pezzi. Se lo togli, i pezzi che lo usano lo tengono.") }
    }

    private func addOption() {
        let n = newOption.trimmingCharacters(in: .whitespaces)
        newOption = ""
        if !n.isEmpty, field.kind == .list, field.option(named: n) == nil { field.options.append(ListOption(name: n)) }
    }
}

struct OptionsEditor: View {
    @Binding var options: [ListOption]
    @Binding var newOption: String
    let add: () -> Void
    var body: some View {
        ForEach($options) { $o in TextField("Valore", text: $o.name) }
            .onDelete { options.remove(atOffsets: $0) }
            .onMove { options.move(fromOffsets: $0, toOffset: $1) }
        HStack {
            TextField("Nuovo valore", text: $newOption).onSubmit(add)
            Button("Aggiungi", systemImage: "plus.circle.fill", action: add).labelStyle(.iconOnly).buttonStyle(.borderless).disabled(newOption.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

struct ConditionsEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @State private var options: [ListOption] = []
    @State private var newOption = ""

    var body: some View {
        Form {
            Section { OptionsEditor(options: $options, newOption: $newOption, add: add) } footer: { Text("Dalla migliore alla peggiore: l'ordine vale anche per ordinare la lista.") }
                .listRowBackground(m3.surfaceContainerLow)
        }
        .m3Form(m3)
        .navigationTitle("Condizioni")
        .onAppear { options = model.data.settings.conditions }
        .onDisappear {
            add()
            var seen = Set<String>()
            let new = options.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && seen.insert(Search.key($0.name)).inserted }
            if new != model.data.settings.conditions, !new.isEmpty { model.mutate { $0.save(conditions: new) } }
        }
    }

    private func add() {
        let n = newOption.trimmingCharacters(in: .whitespaces)
        newOption = ""
        if !n.isEmpty, !options.contains(where: { Search.key($0.name) == Search.key(n) }) { options.append(ListOption(name: n)) }
    }
}
