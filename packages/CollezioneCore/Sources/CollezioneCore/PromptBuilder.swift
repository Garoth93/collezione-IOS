import Foundation

/// Values the user sets once for the whole lot ("scaffale 2", "Buono").
public struct LotDefaults: Equatable, Sendable {
    public var subcategoryID: UUID?
    public var location = ""
    public var condition: String?
    public var purchaseDate: Date?
    public var tags: [String] = []
    public var values: [UUID: FieldValue] = [:]
    /// Asks where each piece is in the photos, so the app can cut it out.
    public var crops = true

    public init() {}
}

/// The prompt for Claude or ChatGPT, written from the current configuration:
/// new categories, fields and values appear by themselves.
public enum PromptBuilder {
    public static func build(_ data: CollectionData, category only: UUID? = nil, defaults: LotDefaults = LotDefaults()) -> String {
        let cats = only.flatMap { data.category($0) }.map { [$0] } ?? data.categories
        let common = commonObject(data, only.flatMap { data.category($0) }, defaults)
        let commonText = common.isEmpty ? "" : "\n  \"comuni\": \(object(common, indent: 2)),"
        var out = """
        Guarda le foto che ti allego: sono pezzi della mia collezione. Riconosci ogni pezzo e dammi un unico JSON da importare nella mia app «Collezione», con tutti i pezzi di tutte le foto.

        FORMATO (esempio)
        ```json
        {
          "collezione": "import",\(commonText)
          "pezzi": [
        \(example(data, cats, defaults))
          ]
        }
        ```

        CAMPI DI OGNI PEZZO
        - "categoria": una di quelle elencate sotto, scritta uguale.
        - "sottocategoria": una di quelle della categoria, scritta uguale; null se non si capisce.
        - "titolo": il titolo del pezzo, come è scritto.

        """
        if cats.contains(where: \.features.series) { out += "- \"serie\" e \"volume\": nome della serie senza numero, e numero intero (solo per le categorie che li usano).\n" }
        if cats.contains(where: \.features.barcode) { out += "- \"barcode\": solo se le cifre del codice a barre si leggono tutte.\n" }
        out += """
        - "quantita": 1 per ogni pezzo visibile.
        - "condizione": una di: \(data.settings.conditions.map(\.name).joined(separator: ", ")); null se non si giudica dalla foto.
        - "note": solo dettagli utili che si vedono (dedica, scatola rovinata…), altrimenti null.
        - "campi": i campi extra della categoria, elencati sotto.
        - "da_verificare": null se sei sicuro; altrimenti il motivo in poche parole.\(defaults.crops ? cropFields : "")

        \(cats.count == 1 ? "CATEGORIA" : "CATEGORIE")

        """
        out += cats.map(describe).joined(separator: "\n")
        out += """


        REGOLE
        1. Un elemento per ogni pezzo visibile: dieci volumi sullo scaffale sono dieci elementi. Se lo stesso pezzo compare in più foto, scrivilo una volta sola.
        2. Non inventare niente. Quello che non si legge o non si vede è null, compresi volume, set, numero e barcode.
        3. Non dedurre dai pezzi vicini: se il numero di un volume è coperto, "volume" è null e "da_verificare" dice perché.
        4. Se un dato è incerto metti il valore più probabile e scrivi il motivo in "da_verificare" (es. "numero poco leggibile").
        5. Per i campi con valori ammessi usa solo quelli, scritti uguali. Se nessuno va bene, null.
        6. Date nel formato AAAA-MM-GG, numeri senza simboli, sì/no come true o false.
        7. Non mettere codici articolo: li assegna l'app.

        """
        if defaults.crops { out += "8. \"riquadro\" serve all'app per ritagliare la copertina dalla mia foto: mettilo solo se il fronte del pezzo si vede intero, nitido e non coperto da altro. Se si vede solo il dorso, un pezzo tagliato o un angolo, è null. Non allegare immagini e non scriverle nel JSON.\n" }
        if !common.isEmpty { out += "\(defaults.crops ? 9 : 8). Riporta \"comuni\" esattamente come nell'esempio: valgono per tutti i pezzi. In un pezzo ripeti uno di quei campi solo se è chiaramente diverso.\n" }
        out += "\nRispondi solo con il JSON completo, senza altro testo. Se i pezzi sono tanti non riassumere e non fermarti: servono tutti."
        return out
    }

    private static let cropFields = """

        - "foto": numero della foto in cui il pezzo si vede meglio, nell'ordine in cui te le ho allegate (la prima è 1).
        - "riquadro": [sinistra, alto, destra, basso] del fronte del pezzo in quella foto, aderente ai bordi, in millesimi della larghezza e dell'altezza (0 = bordo sinistro o alto, 1000 = bordo destro o basso); altrimenti null.
        """

    static func describe(_ c: Category) -> String {
        var s = "\n«\(c.name)»"
        if !c.subcategories.isEmpty { s += "\n- sottocategorie (\(c.subcategoryLabel.lowercased())): " + c.subcategories.map(\.name).joined(separator: ", ") }
        if c.features.series { s += "\n- usa \"serie\" (\(c.features.seriesLabel.lowercased())) e \"volume\" (\(c.features.volumeLabel.lowercased()))" }
        for f in c.activeFields {
            var d: String
            switch f.kind {
            case .text: d = "testo"
            case .number: d = "numero"
            case .date: d = "data AAAA-MM-GG"
            case .bool: d = "true o false"
            case .price: d = "prezzo in euro, solo il numero"
            case .link: d = "link"
            case .list: d = "uno di: " + f.options.map(\.name).joined(separator: ", ")
            }
            if let sub = c.subcategory(f.subcategoryID) { d += "; solo per \(sub.name)" }
            if f.required { d += "; importante" }
            s += "\n- campo \"\(f.name)\": \(d)"
        }
        return s
    }

    // MARK: Example

    static func example(_ data: CollectionData, _ cats: [Category], _ defaults: LotDefaults) -> String {
        guard let c = cats.first else { return "" }
        let second = cats.count > 1 ? cats[1] : c
        return [piece(c, doubtful: false, defaults), piece(second, doubtful: true, defaults)].map { "    " + object($0, indent: 4) }.joined(separator: ",\n")
    }

    static func piece(_ c: Category, doubtful: Bool, _ defaults: LotDefaults) -> [(String, String)] {
        let sub = c.subcategory(defaults.subcategoryID) ?? c.subcategories.first
        let name = doubtful ? "Altro titolo di esempio" : "Titolo di esempio"
        var p: [(String, String)] = [("categoria", quote(c.name)), ("sottocategoria", sub.map { quote($0.name) } ?? "null")]
        if c.features.series {
            p += [("titolo", quote(doubtful ? name : "\(name) 3")), ("serie", quote(name)), ("volume", doubtful ? "null" : "3")]
        } else { p.append(("titolo", quote(name))) }
        if c.features.barcode { p.append(("barcode", "null")) }
        p += [("quantita", "1"), ("condizione", "null"), ("note", "null")]
        let fields = c.activeFields(for: sub?.id).filter { defaults.values[$0.id] == nil }.map { f -> (String, String) in
            if doubtful { return (f.name, "null") }
            switch f.kind {
            case .bool: return (f.name, "false")
            case .list: return (f.name, f.options.first.map { quote($0.name) } ?? "null")
            default: return (f.name, "null")
            }
        }
        if !fields.isEmpty { p.append(("campi", "{ " + fields.map { "\(quote($0.0)): \($0.1)" }.joined(separator: ", ") + " }")) }
        if defaults.crops { p += [("foto", "1"), ("riquadro", doubtful ? "null" : "[120, 80, 410, 520]")] }
        p.append(("da_verificare", doubtful ? quote(c.features.series ? "numero coperto da un altro volume" : "titolo letto solo in parte") : "null"))
        return p
    }

    static func commonObject(_ data: CollectionData, _ c: Category?, _ l: LotDefaults) -> [(String, String)] {
        var p: [(String, String)] = []
        if let c, let s = c.subcategory(l.subcategoryID) { p += [("sottocategoria", quote(s.name))] }
        if !l.location.trimmingCharacters(in: .whitespaces).isEmpty { p.append(("posizione", quote(l.location))) }
        if let k = l.condition { p.append(("condizione", quote(k))) }
        if let d = l.purchaseDate { p.append(("data_acquisto", quote(Fmt.isoDay(d)))) }
        if !l.tags.isEmpty { p.append(("tag", "[" + l.tags.map(quote).joined(separator: ", ") + "]")) }
        let f = (c?.activeFields(for: l.subcategoryID) ?? []).compactMap { f in
            l.values[f.id].map { v -> (String, String) in
                switch v {
                case .bool(let b): return (f.name, b ? "true" : "false")
                case .number: return (f.name, f.plain(v))
                default: return (f.name, quote(f.plain(v)))
                }
            }
        }
        if !f.isEmpty { p.append(("campi", "{ " + f.map { "\(quote($0.0)): \($0.1)" }.joined(separator: ", ") + " }")) }
        return p
    }

    static func object(_ p: [(String, String)], indent: Int) -> String {
        let pad = String(repeating: " ", count: indent)
        return "{\n" + p.map { "\(pad)  \(quote($0.0)): \($0.1)" }.joined(separator: ",\n") + "\n\(pad)}"
    }

    static func quote(_ s: String) -> String {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return (try? e.encode(s)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
