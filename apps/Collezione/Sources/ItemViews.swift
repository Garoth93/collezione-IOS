import SwiftUI
import CollezioneCore

// Pieces shown in lists and grids.

extension Category {
    /// Every category has its own expressive shape.
    var shape: M3ShapeKind { .forKey(id.uuidString) }
}

/// Cover, or a tonal placeholder with the icon of the category.
struct CoverView: View {
    @Environment(\.m3) private var m3
    let photo: String?
    let category: Category?
    var side = 500
    var iconSize: CGFloat = 40

    var body: some View {
        let t = m3.tones(category?.color ?? Palette.defaultAccent)
        ZStack {
            Rectangle().fill(photo == nil ? t.container : m3.surfaceContainerHighest)
            if let photo { StoredPhoto(name: photo, side: side) } else {
                M3Shape(category?.shape ?? .cookie9, rotation: 10).fill(t.accent.opacity(0.18)).frame(width: iconSize * 2.1, height: iconSize * 2.1)
                Image(systemName: category?.icon ?? "shippingbox.fill").font(.system(size: iconSize, weight: .bold)).foregroundStyle(t.onContainer)
            }
        }
        .clipped()
    }
}

struct ItemInfo {
    /// Fields of the category marked "in lista", in order.
    static func details(_ it: Item, _ c: Category?) -> [String] {
        (c?.activeFields(for: it.subcategoryID) ?? []).filter(\.showInList).compactMap { f in
            guard let v = it.values[f.id], !v.isEmpty else { return nil }
            if case .bool(let b) = v { return b ? f.name : nil }
            return f.display(v)
        }
    }

    static func subtitle(_ it: Item, _ c: Category?) -> String { ([c?.subcategory(it.subcategoryID)?.name].compactMap { $0 } + details(it, c)).joined(separator: " · ") }
}

struct ItemCard: View {
    @Environment(\.m3) private var m3
    let item: Item
    let category: Category?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CoverView(photo: item.cover, category: category)
                .aspectRatio(0.71, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(alignment: .topTrailing) { ItemBadges(item: item).padding(6) }
                .overlay(alignment: .bottomTrailing) {
                    if item.quantity > 1 {
                        Text("×\(item.quantity)").font(.m3LabelLargeEmph).foregroundStyle(m3.onPrimary)
                            .padding(.horizontal, 9).padding(.vertical, 4).background(m3.primary, in: Capsule()).padding(6)
                    }
                }
                .shadow(color: .black.opacity(m3.dark ? 0.3 : 0.1), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayTitle).font(.m3LabelLarge).foregroundStyle(m3.onSurface).lineLimit(2).multilineTextAlignment(.leading)
                let s = ItemInfo.subtitle(item, category)
                if !s.isEmpty { Text(s).font(.m3LabelSmall).foregroundStyle(m3.onSurfaceVariant).lineLimit(1) }
            }
            .padding(.horizontal, 3)
        }
        .accessibilityElement(children: .combine)
    }
}

/// On loan / to check, icon only (the detail says it in words).
struct ItemBadges: View {
    @Environment(\.m3) private var m3
    let item: Item

    var body: some View {
        HStack(spacing: 4) {
            if item.toVerify != nil { badge("exclamationmark", m3.warningTones, "Da verificare") }
            if item.openLoan != nil { badge("person.fill", m3.tertiaryTones, "In prestito") }
        }
    }

    private func badge(_ icon: String, _ t: Tones, _ label: String) -> some View {
        Image(systemName: icon).font(.system(size: 12, weight: .heavy)).foregroundStyle(t.onAccent)
            .frame(width: 26, height: 26).background(t.accent, in: M3Shape(.cookie9))
            .accessibilityLabel(label)
    }
}

struct ItemRow: View {
    @Environment(\.m3) private var m3
    let item: Item
    let category: Category?
    /// Shows "Comprato", for the wishes.
    var onBuy: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            CoverView(photo: item.cover, category: category, side: 240, iconSize: 20)
                .frame(width: 52, height: 73)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayTitle).font(.m3TitleSmall).foregroundStyle(m3.onSurface).lineLimit(2).multilineTextAlignment(.leading)
                let s = ItemInfo.subtitle(item, category)
                if !s.isEmpty { Text(s).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant).lineLimit(1) }
                if !item.code.isEmpty { Text(item.code).font(.m3LabelSmall.monospaced()).foregroundStyle(m3.outline) }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 5) {
                if let v = item.estimatedValue { Text(Fmt.euro(v)).font(.m3LabelLarge).foregroundStyle(m3.onSurface).monospacedDigit() }
                if item.quantity > 1 { Text("×\(item.quantity)").font(.m3LabelMedium).foregroundStyle(m3.onSurfaceVariant) }
                ItemBadges(item: item)
                if let onBuy {
                    Button(action: onBuy) {
                        Label("Comprato", systemImage: "cart.fill").font(.m3LabelMedium).foregroundStyle(m3.onPrimary)
                            .padding(.horizontal, 12).frame(height: 36).background(m3.primary, in: Capsule())
                    }
                    .buttonStyle(SquashStyle())
                }
            }
            .fixedSize()
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: onBuy == nil ? .combine : .contain)
    }
}

/// Grid of covers or list, with the context menu.
struct ItemsView: View {
    @Environment(AppModel.self) private var model
    let items: [Item]
    let grid: Bool
    /// Not nil while choosing several pieces.
    var selection: Binding<Set<UUID>?>?
    @Environment(\.m3) private var m3
    @State private var deleting: Item?

    var body: some View {
        let cats = Dictionary(model.data.categories.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        Group {
            if grid {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: 12, alignment: .top)], spacing: 18) {
                    ForEach(items) { it in link(it) { ItemCard(item: it, category: cats[it.categoryID]) } }
                }
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(items) { it in link(it) { ItemRow(item: it, category: cats[it.categoryID]) } }
                }
            }
        }
        .confirmationDialog("Eliminare «\(deleting?.displayTitle ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Elimina", role: .destructive) { if let d = deleting { model.delete([d.id]) } }
        } message: { Text("Il codice non verrà riusato.") }
    }

    @ViewBuilder private func link<V: View>(_ it: Item, @ViewBuilder _ label: () -> V) -> some View {
        if let selection, let chosen = selection.wrappedValue {
            let on = chosen.contains(it.id)
            Button {
                Haptics.selection()
                selection.wrappedValue = on ? chosen.subtracting([it.id]) : chosen.union([it.id])
            } label: {
                label()
                    .opacity(on ? 1 : 0.7)
                    .overlay(alignment: .topLeading) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 24, weight: .bold))
                            .symbolRenderingMode(.palette).foregroundStyle(on ? m3.onPrimary : m3.outline, on ? m3.primary : m3.surface)
                            .background(on ? m3.primary : m3.surface, in: Circle()).padding(6)
                    }
            }
            .buttonStyle(SquashStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
        } else { open(it, label) }
    }

    private func open<V: View>(_ it: Item, @ViewBuilder _ label: () -> V) -> some View {
        NavigationLink(value: Route.item(it.id), label: label)
            .buttonStyle(SquashStyle())
            .contextMenu {
                if let selection { Button("Seleziona", systemImage: "checkmark.circle") { selection.wrappedValue = [it.id] } }
                Button("Modifica", systemImage: "pencil") { model.sheet = .editor(ItemDraft(item: it, series: model.data.series(it.seriesID)?.name ?? "")) }
                Button("Duplica", systemImage: "plus.square.on.square") { model.duplicate(it) }
                if it.status == .owned { Button("Aggiungi una copia (×\(it.quantity + 1))", systemImage: "plus") { model.update(it.id) { $0.quantity += 1 } } }
                Button("Elimina", systemImage: "trash", role: .destructive) { deleting = it }
            }
    }
}

// MARK: - Form pieces

extension View {
    /// Material surfaces for a `Form` or `List`.
    func m3Form(_ m3: M3Theme) -> some View { scrollContentBackground(.hidden).background(m3.surface) }
}

/// Number written in the Italian way ("12,50").
struct NumberField: View {
    let title: String
    @Binding var value: Double?
    var suffix = ""
    @State private var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("—", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 140)
                .accessibilityLabel(title)
            if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary) }
        }
        .onAppear { text = Self.plain(value) }
        .onChange(of: text) { _, t in
            let v = Fmt.parseNumber(t)
            if v != value { value = v }
        }
        .onChange(of: value) { _, v in if Fmt.parseNumber(text) != v { text = Self.plain(v) } }
    }

    private static func plain(_ v: Double?) -> String { v.map { Fmt.number($0, decimals: 6).replacingOccurrences(of: ".", with: "") } ?? "" }
}

struct OptionalDateRow: View {
    @Environment(\.m3) private var m3
    let title: String
    @Binding var date: Date?

    var body: some View {
        HStack {
            if let d = date {
                DatePicker(title, selection: Binding(get: { d }, set: { date = $0 }), displayedComponents: .date)
                Button { date = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(m3.outline) }
                    .buttonStyle(.plain).accessibilityLabel("Togli la data")
            } else {
                Text(title)
                Spacer()
                Button("Imposta") { date = Fmt.parseDay(Fmt.isoDay(Date())) }.buttonStyle(.borderless)
            }
        }
    }
}

/// Text with the values already used, offered as chips while writing.
struct SuggestField: View {
    @Environment(\.m3) private var m3
    let title: String
    let prompt: String
    @Binding var text: String
    let suggestions: [String]
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                TextField(prompt, text: $text).multilineTextAlignment(.trailing).focused($focused).submitLabel(.done).accessibilityLabel(title)
            }
            let list = suggestions.filter { Search.key($0) != Search.key(text) && (text.isEmpty || Search.matches(text, $0)) }.prefix(8)
            if focused, !list.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(list), id: \.self) { s in
                            Chip(title: s, selected: false) { text = s; focused = false }
                        }
                    }
                }
            }
        }
    }
}

/// Input for an extra field of any kind.
struct FieldInput: View {
    let field: FieldDefinition
    @Binding var value: FieldValue?
    var onAddOption: ((String) -> Void)?
    @State private var adding = false
    @State private var newOption = ""

    private var label: String { field.required ? "\(field.name) *" : field.name }

    var body: some View {
        switch field.kind {
        case .text, .link:
            HStack {
                Text(label)
                TextField("—", text: Binding(get: { value?.text ?? "" }, set: { value = $0.isEmpty ? nil : .text($0) }))
                    .multilineTextAlignment(.trailing)
                    .keyboardType(field.kind == .link ? .URL : .default)
                    .textInputAutocapitalization(field.kind == .link ? .never : .sentences)
                    .autocorrectionDisabled(field.kind == .link)
                    .accessibilityLabel(field.name)
            }
        case .number, .price:
            NumberField(title: label, value: Binding(get: { value?.number }, set: { value = $0.map { .number($0) } }), suffix: field.kind == .price ? "€" : "")
        case .bool:
            Toggle(label, isOn: Binding(get: { value?.bool ?? false }, set: { value = .bool($0) }))
        case .date:
            OptionalDateRow(title: label, date: Binding(get: { value?.date }, set: { value = $0.map { .date($0) } }))
        case .list:
            HStack {
                Text(label)
                Spacer()
                Menu {
                    Button("Nessuno") { value = nil }
                    ForEach(field.options) { o in
                        Button { value = .text(o.name) } label: {
                            if value?.text == o.name { Label(o.name, systemImage: "checkmark") } else { Text(o.name) }
                        }
                    }
                    if onAddOption != nil { Button("Nuovo valore…", systemImage: "plus") { newOption = ""; adding = true } }
                } label: { MenuValue(text: value?.text ?? "Scegli") }
            }
            .alert("Nuovo valore per «\(field.name)»", isPresented: $adding) {
                TextField("Valore", text: $newOption)
                Button("Aggiungi") {
                    let n = newOption.trimmingCharacters(in: .whitespaces)
                    guard !n.isEmpty else { return }
                    onAddOption?(n)
                    value = .text(field.option(named: n)?.name ?? n)
                }
                Button("Annulla", role: .cancel) {}
            }
        }
    }
}

struct MenuValue: View {
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
        }
    }
}

/// Category and subcategory in two rows.
struct CategoryPickers: View {
    let categories: [Category]
    @Binding var categoryID: UUID?
    @Binding var subcategoryID: UUID?

    var body: some View {
        let c = categories.first { $0.id == categoryID }
        HStack {
            Text("Categoria")
            Spacer()
            Menu {
                ForEach(categories) { k in Button(k.name, systemImage: k.icon) { if k.id != categoryID { subcategoryID = nil; categoryID = k.id } } }
            } label: { MenuValue(text: c?.name ?? "Scegli") }
        }
        if let c, !c.subcategories.isEmpty {
            HStack {
                Text(c.subcategoryLabel)
                Spacer()
                Menu {
                    Button("Nessuna") { subcategoryID = nil }
                    ForEach(c.subcategories) { s in Button(s.name) { subcategoryID = s.id } }
                } label: { MenuValue(text: c.subcategory(subcategoryID)?.name ?? "Scegli") }
            }
        }
    }
}

/// Banner with an icon on a tonal card.
struct NoteCard: View {
    let icon: String
    let text: String
    let tones: Tones
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(tones.accent).padding(.top, 2)
            Text(text).font(.m3BodyMedium).foregroundStyle(tones.onContainer).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(tones.container, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
