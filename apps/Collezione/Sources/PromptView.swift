import SwiftUI
import CollezioneCore

/// "Copia prompt": the text for Claude or ChatGPT, written from the current
/// categories and fields, plus the values common to the whole lot.
struct PromptView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    @State private var category: UUID?
    @State private var lot = LotDefaults()
    @State private var tags = ""
    @State private var copied = false
    @State private var open = false

    var body: some View {
        let d = model.data, c = d.category(category)
        let prompt = PromptBuilder.build(d, category: category, defaults: ready)
        NavigationStack {
            Form {
                Group {
                    Section {
                        step(1, "Scegli cosa c'è nelle foto e copia il prompt.")
                        step(2, "Incollalo in Claude o ChatGPT insieme a una o più foto.")
                        step(3, "Copia la risposta e torna qui: la controlli prima di salvarla.")
                    }
                    Section {
                        Picker("Categoria", selection: $category) {
                            Text("Tutte").tag(UUID?.none)
                            ForEach(d.categories) { Label($0.name, systemImage: $0.icon).tag(Optional($0.id)) }
                        }
                        if let c, !c.subcategories.isEmpty {
                            Picker(c.subcategoryLabel, selection: $lot.subcategoryID) {
                                Text("Da riconoscere").tag(UUID?.none)
                                ForEach(c.subcategories) { Text($0.name).tag(Optional($0.id)) }
                            }
                        }
                    } header: { Text("Cosa c'è nelle foto") } footer: { Text(category == nil ? "Con una sola categoria il prompt è più corto e preciso." : "Se \(c?.subcategoryLabel.lowercased() ?? "la sottocategoria") è uguale per tutti, sceglila qui.") }
                    Section {
                        SuggestField(title: "Posizione", prompt: "Scaffale 2", text: $lot.location, suggestions: d.locations)
                        Picker("Condizione", selection: $lot.condition) {
                            Text("—").tag(String?.none)
                            ForEach(d.settings.conditions) { Text($0.name).tag(Optional($0.name)) }
                        }
                        OptionalDateRow(title: "Acquistati il", date: $lot.purchaseDate)
                        HStack { Text("Tag"); TextField("separati da virgola", text: $tags).multilineTextAlignment(.trailing).autocorrectionDisabled() }
                        ForEach(c?.activeFields(for: lot.subcategoryID) ?? []) { FieldInput(field: loose($0), value: $lot.values[$0.id]) }
                    } header: { Text("Uguale per tutto il lotto") } footer: { Text("Facoltativo: vale per ogni pezzo che non dice altro.") }
                    Section { Toggle("Ritaglia le copertine dalle foto", isOn: $lot.crops) } footer: { Text("L'AI indica dove sta ogni pezzo che si vede bene di fronte. Poi l'app lo ritaglia dalle tue foto: tienile nella libreria. Per gli altri pezzi cerca la copertina online.") }
                    Section {
                        PillButton(title: copied ? "Copiato" : "Copia prompt", icon: copied ? "checkmark" : "doc.on.doc.fill", tones: m3.primaryTones, height: 58) {
                            UIPasteboard.general.string = prompt
                            Haptics.success()
                            copied = true
                        }
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                        PillButton(title: "Ho la risposta", icon: "square.and.arrow.down.fill", tones: m3.primaryTones, filled: false, height: 58) { model.sheet = .importer("") }
                            .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 10, trailing: 12))
                        ShareLink(item: prompt) { Label("Apri il prompt in un'altra app", systemImage: "square.and.arrow.up") }
                        DisclosureGroup("Vedi il prompt", isExpanded: $open) { Text(prompt).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                    }
                    .listRowSeparator(.hidden)
                }
                .listRowBackground(m3.surfaceContainerLow)
            }
            .m3Form(m3)
            .navigationTitle("Importa da foto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
            .onChange(of: category) { _, _ in lot.subcategoryID = nil; lot.values = [:] }
            .onChange(of: prompt) { _, _ in copied = false }
        }
    }

    private var ready: LotDefaults {
        var l = lot
        l.location = l.location.trimmingCharacters(in: .whitespaces)
        l.tags = CollectionData.cleanTags(tags.split(separator: ",").map(String.init))
        return l
    }

    private func loose(_ f: FieldDefinition) -> FieldDefinition { var f = f; f.required = false; return f }

    private func step(_ n: Int, _ s: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.m3LabelLargeEmph).foregroundStyle(m3.onPrimaryContainer).frame(width: 28, height: 28).background(m3.primaryContainer, in: M3Shape(.cookie9))
            Text(s).font(.m3BodyMedium).padding(.top, 3)
        }
    }
}
