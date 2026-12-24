import Foundation

// Free online sources (no account, no key). This file only builds requests
// and reads answers, so it is testable offline; the app does the network.
// A category chooses which sources to use: nothing here depends on it.

/// Kinds of data a source can give; the user links them to extra fields.
public enum OnlineKey: String, CaseIterable, Codable, Sendable {
    case author, publisher, year, set, number, rarity, language, brand, model, format, link

    public var title: String {
        switch self {
        case .author: return "Autore / artista"
        case .publisher: return "Editore / etichetta"
        case .year: return "Anno"
        case .set: return "Set / espansione"
        case .number: return "Numero nel set"
        case .rarity: return "Rarità"
        case .language: return "Lingua"
        case .brand: return "Marca"
        case .model: return "Modello"
        case .format: return "Formato"
        case .link: return "Link alla scheda"
        }
    }
}

public struct OnlineRequest: Equatable, Sendable {
    public var url: URL
    public var body: Data?

    init?(_ s: String, body: Data? = nil) {
        guard let u = URL(string: s) else { return nil }
        url = u
        self.body = body
    }
}

public struct OnlineQuery: Equatable, Sendable {
    public var text: String
    public var barcode: String
    public var volume: Int?
    public var set: String
    public var number: String

    public init(text: String = "", barcode: String = "", volume: Int? = nil, set: String = "", number: String = "") {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.barcode = Barcode.normalize(barcode)
        self.volume = volume
        self.set = set.trimmingCharacters(in: .whitespacesAndNewlines)
        self.number = number.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What is known about a piece.
    public init(item: Item, in data: CollectionData) {
        let c = data.category(item.categoryID)
        func value(_ k: OnlineKey) -> String {
            guard let f = c?.activeFields(for: item.subcategoryID).first(where: { $0.onlineKey == k.rawValue }) else { return "" }
            return item.values[f.id]?.text ?? ""
        }
        let s = data.series(item.seriesID)?.name
        self.init(text: s ?? item.title, barcode: item.barcode, volume: s == nil ? nil : item.volume, set: value(.set), number: value(.number))
    }

    /// "Charizard 4/102", "OP01-001", "lea 161": splits name, set and number.
    public init(freeText raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count >= 8, t.allSatisfy({ $0.isNumber || $0 == "-" || $0 == " " }) { self.init(barcode: t); return }
        let w = t.split(separator: " ").map(String.init)
        if let last = w.last, w.count > 1, last.contains("/"), last.first?.isNumber == true {
            self.init(text: w.dropLast().joined(separator: " "), number: last)
        } else if w.count == 1, t.contains("-"), t.last?.isNumber == true, t.first?.isLetter == true {
            self.init(number: t)
        } else if w.count == 2, w[0].count <= 5, w[0] == w[0].uppercased(), w[0].contains(where: \.isLetter), Int(w[1]) != nil {
            self.init(set: w[0], number: w[1])
        } else {
            self.init(text: t)
        }
    }

    var textWithVolume: String { volume.map { "\(text) \($0)" } ?? text }
    /// "004/102" → "4"
    var plainNumber: String { OnlineQuery.plain(number) }

    static func plain(_ n: String) -> String {
        let h = (n.split(separator: "/").first.map(String.init) ?? n).trimmingCharacters(in: .whitespaces)
        return h.allSatisfy(\.isNumber) ? Int(h).map(String.init) ?? h : h
    }
}

public struct OnlineResult: Equatable, Identifiable, Sendable {
    public var source: OnlineSource
    public var recordID: String
    public var title: String
    public var subtitle = ""
    public var coverURL: String?
    public var barcode = ""
    public var series: String?
    public var volume: Int?
    public var seriesTotal: Int?
    /// The record is about the whole series: its image is not the cover of one volume.
    public var isSeriesRecord = false
    public var values: [OnlineKey: String] = [:]
    /// Market price in euro, only a hint.
    public var price: Double?
    public var id: String { "\(source.rawValue):\(recordID)" }

    init(_ source: OnlineSource, _ id: String, _ title: String) {
        self.source = source
        recordID = id
        self.title = title
    }

    mutating func set(_ k: OnlineKey, _ v: String?) {
        if let v = v?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { values[k] = v }
    }

    /// Cover for a piece, when the image really shows that piece.
    public func cover(for volume: Int?) -> String? { isSeriesRecord && (volume ?? 1) != 1 ? nil : coverURL }
}

public enum OnlineSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case sbn, appleBooks, openLibrary, aniList, gcd
    case tcgdex, scryfall, ygoprodeck, optcg, lorcast
    case upcitemdb, wikipedia, wikipediaIT, musicBrainz

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sbn: return "OPAC SBN (biblioteche italiane)"
        case .appleBooks: return "Apple Libri Italia"
        case .openLibrary: return "Open Library"
        case .aniList: return "AniList"
        case .gcd: return "Grand Comics Database"
        case .tcgdex: return "TCGdex (Pokémon)"
        case .scryfall: return "Scryfall (Magic)"
        case .ygoprodeck: return "YGOPRODeck (Yu-Gi-Oh!)"
        case .optcg: return "OPTCG (One Piece)"
        case .lorcast: return "Lorcast (Lorcana)"
        case .upcitemdb: return "UPCitemdb"
        case .wikipedia: return "Wikipedia (inglese)"
        case .wikipediaIT: return "Wikipedia (italiano)"
        case .musicBrainz: return "MusicBrainz"
        }
    }

    public var about: String {
        switch self {
        case .sbn: return "ISBN dei libri e manga italiani: titolo, autore, editore, anno. Senza copertine."
        case .appleBooks: return "Copertine e titoli in italiano di manga, fumetti e libri usciti anche in digitale."
        case .openLibrary: return "Libri di tutto il mondo per ISBN o titolo, con copertina."
        case .aniList: return "Manga: autore, anno, totale dei volumi, immagine della serie."
        case .gcd: return "Fumetti per serie e numero, anche italiani."
        case .tcgdex: return "Carte Pokémon in italiano, per nome e numero."
        case .scryfall: return "Carte Magic, per nome o set e numero."
        case .ygoprodeck: return "Carte Yu-Gi-Oh! in italiano, per nome o codice (es. LOB-IT001)."
        case .optcg: return "Carte One Piece, per codice (es. OP01-001) o nome."
        case .lorcast: return "Carte Lorcana, per nome o set e numero."
        case .upcitemdb: return "Codici a barre di giochi, elettronica e prodotti vari. Massimo 100 ricerche al giorno."
        case .wikipedia: return "Copertine dei videogiochi e immagini di prodotti, per titolo."
        case .wikipediaIT: return "Come sopra, per i titoli italiani."
        case .musicBrainz: return "Vinili, CD e cassette, per codice a barre o titolo."
        }
    }

    public var supportsBarcode: Bool { [.sbn, .openLibrary, .upcitemdb, .musicBrainz].contains(self) }
    public var supportsText: Bool { true }

    /// Seconds to leave between two requests to the same source.
    public var pause: Double {
        switch self {
        case .upcitemdb: return 10
        case .aniList: return 2.2
        case .musicBrainz: return 1.1
        case .appleBooks: return 3.1
        case .gcd: return 1
        default: return 0.25
        }
    }

    // MARK: Requests

    private static func enc(_ s: String) -> String {
        var ok = CharacterSet.alphanumerics
        ok.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: ok) ?? ""
    }

    public func request(_ q: OnlineQuery) -> OnlineRequest? {
        let e = Self.enc
        switch self {
        case .sbn:
            if Barcode.isISBN(q.barcode) { return OnlineRequest("https://opac.sbn.it/opacmobilegw/search.json?isbn=\(q.barcode)&rows=5") }
            guard !q.text.isEmpty else { return nil }
            return OnlineRequest("https://opac.sbn.it/opacmobilegw/search.json?any=\(e(q.textWithVolume))&rows=20")
        case .openLibrary:
            if Barcode.isISBN(q.barcode) { return OnlineRequest("https://openlibrary.org/api/books?bibkeys=ISBN:\(q.barcode)&format=json&jscmd=data") }
            guard !q.text.isEmpty else { return nil }
            return OnlineRequest("https://openlibrary.org/search.json?q=\(e(q.textWithVolume))&limit=15&fields=key,title,author_name,cover_i,first_publish_year,publisher")
        case .appleBooks:
            guard !q.text.isEmpty else { return nil }
            return OnlineRequest("https://itunes.apple.com/search?term=\(e(q.textWithVolume))&media=ebook&country=it&limit=25")
        case .aniList:
            guard !q.text.isEmpty else { return nil }
            let gql = "query($s:String){Page(perPage:8){media(search:$s,type:MANGA){id siteUrl title{romaji english} volumes status startDate{year} coverImage{extraLarge} staff(perPage:1){nodes{name{full}}}}}}"
            return OnlineRequest("https://graphql.anilist.co", body: try? JSONSerialization.data(withJSONObject: ["query": gql, "variables": ["s": q.text]]))
        case .gcd:
            guard !q.text.isEmpty else { return nil }
            if let v = q.volume { return OnlineRequest("https://www.comics.org/api/series/name/\(e(q.text))/issue/\(v)/?format=json") }
            return OnlineRequest("https://www.comics.org/api/series/name/\(e(q.text))/?format=json")
        case .tcgdex:
            guard !q.text.isEmpty || !q.number.isEmpty else { return nil }
            var p: [String] = []
            if !q.text.isEmpty { p.append("name=\(e(q.text))") }
            if !q.number.isEmpty { p.append("localId=\(e(q.plainNumber))") }
            return OnlineRequest("https://api.tcgdex.net/v2/it/cards?" + p.joined(separator: "&"))
        case .scryfall:
            let n = q.plainNumber
            if q.text.isEmpty {
                guard !q.set.isEmpty, !n.isEmpty else { return nil }
                if q.set.count <= 5, !q.set.contains(" ") { return OnlineRequest("https://api.scryfall.com/cards/\(e(q.set.lowercased()))/\(e(n))") }
            }
            var s = q.text.isEmpty ? "" : q.text + " "
            if !n.isEmpty { s += "cn:\"\(n)\" " }
            if q.text.isEmpty { s += "set:\"\(q.set)\" " }
            return OnlineRequest("https://api.scryfall.com/cards/search?q=\(e(s + "(lang:it or lang:en)"))&unique=prints&include_multilingual=true")
        case .ygoprodeck:
            if !q.number.isEmpty, q.number.contains("-") { return OnlineRequest("https://db.ygoprodeck.com/api/v7/cardsetsinfo.php?setcode=\(e(Self.englishSetCode(q.number)))") }
            guard !q.text.isEmpty else { return nil }
            return OnlineRequest("https://db.ygoprodeck.com/api/v7/cardinfo.php?fname=\(e(q.text))&language=it&num=20&offset=0")
        case .optcg:
            if !q.number.isEmpty {
                let n = q.number.uppercased()
                return OnlineRequest("https://optcgapi.com/api/\(n.hasPrefix("ST") ? "decks" : "sets")/card/\(e(n))/")
            }
            guard !q.text.isEmpty else { return nil }
            return OnlineRequest("https://optcgapi.com/api/sets/filtered/?card_name=\(e(q.text))")
        case .lorcast:
            if q.text.isEmpty {
                guard !q.set.isEmpty, !q.number.isEmpty else { return nil }
                return OnlineRequest("https://api.lorcast.com/v0/cards/\(e(q.set))/\(e(q.plainNumber))")
            }
            return OnlineRequest("https://api.lorcast.com/v0/cards/search?q=\(e(q.text))&unique=prints")
        case .upcitemdb:
            if q.barcode.count == 13 || q.barcode.count == 8, q.barcode.allSatisfy(\.isNumber) { return OnlineRequest("https://api.upcitemdb.com/prod/trial/lookup?upc=\(q.barcode)") }
            guard !q.text.isEmpty else { return nil }
            return OnlineRequest("https://api.upcitemdb.com/prod/trial/search?s=\(e(q.text))&type=product")
        case .wikipedia, .wikipediaIT:
            guard !q.text.isEmpty else { return nil }
            return OnlineRequest("https://\(self == .wikipedia ? "en" : "it").wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=\(e(q.text))&gsrlimit=10&prop=pageimages%7Cdescription&piprop=thumbnail&pithumbsize=800&pilicense=any&format=json")
        case .musicBrainz:
            let s = q.barcode.isEmpty ? q.text : "barcode:\(q.barcode)"
            guard !s.isEmpty else { return nil }
            return OnlineRequest("https://musicbrainz.org/ws/2/release?query=\(e(s))&fmt=json&limit=15")
        }
    }

    /// Italian printings have "-IT" in the code, the database "-EN".
    static func englishSetCode(_ s: String) -> String {
        let p = s.uppercased().split(separator: "-", maxSplits: 1).map(String.init)
        guard p.count == 2 else { return s.uppercased() }
        for l in ["IT", "I"] where p[1].hasPrefix(l) && p[1].dropFirst(l.count).allSatisfy(\.isNumber) {
            return "\(p[0])-EN\(p[1].dropFirst(l.count))"
        }
        return s.uppercased()
    }

    /// More complete record of one result, when the search gives little.
    /// The next ones are asked only while the cover is missing.
    public func detailRequests(_ r: OnlineResult) -> [OnlineRequest] {
        let e = Self.enc
        switch self {
        case .tcgdex: return ["it", "en"].compactMap { OnlineRequest("https://api.tcgdex.net/v2/\($0)/cards/\(e(r.recordID))") }
        case .sbn: return [OnlineRequest("https://opac.sbn.it/opacmobilegw/full.json?bid=\(e(r.recordID))")].compactMap { $0 }
        case .gcd where !r.isSeriesRecord: return [OnlineRequest("https://www.comics.org/api/issue/\(e(r.recordID))/?format=json")].compactMap { $0 }
        case .ygoprodeck where r.coverURL == nil:
            return [OnlineRequest("https://db.ygoprodeck.com/api/v7/cardinfo.php?id=\(e(r.recordID))&language=it"),
                    OnlineRequest("https://db.ygoprodeck.com/api/v7/cardinfo.php?id=\(e(r.recordID))")].compactMap { $0 }
        default: return []
        }
    }

    // MARK: Answers

    public func parse(_ data: Data, query q: OnlineQuery) -> [OnlineResult] {
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return [] }
        let j = J(raw)
        switch self {
        case .sbn: return j["briefRecords"].list.compactMap { sbn($0) }
        case .openLibrary:
            if let d = j.dict, d["docs"] == nil { return d.values.compactMap { openLibraryBook(J($0), barcode: q.barcode) } }
            return j["docs"].list.compactMap { d in
                guard let t = d["title"].string else { return nil }
                var r = OnlineResult(self, d["key"].string ?? t, t)
                r.set(.author, d["author_name"].list.first?.string)
                r.set(.year, d["first_publish_year"].string)
                if let c = d["cover_i"].string { r.coverURL = "https://covers.openlibrary.org/b/id/\(c)-L.jpg" }
                return described(withVolume(r))
            }
        case .appleBooks:
            return j["results"].list.compactMap { d in
                guard let t = d["trackName"].string, let id = d["trackId"].string else { return nil }
                var r = OnlineResult(self, id, t)
                r.set(.author, d["artistName"].string)
                r.set(.year, d["releaseDate"].string.map { String($0.prefix(4)) })
                r.set(.link, d["trackViewUrl"].string)
                r.coverURL = d["artworkUrl100"].string?.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")
                return described(withVolume(r))
            }
        case .aniList:
            return j["data"]["Page"]["media"].list.compactMap { d in
                guard let id = d["id"].string, let t = d["title"]["english"].string ?? d["title"]["romaji"].string else { return nil }
                var r = OnlineResult(self, id, t)
                r.isSeriesRecord = true
                r.series = t
                r.volume = q.volume
                r.seriesTotal = d["volumes"].int
                r.coverURL = d["coverImage"]["extraLarge"].string
                r.set(.author, d["staff"]["nodes"].list.first?["name"]["full"].string)
                r.set(.year, d["startDate"]["year"].string)
                r.set(.link, d["siteUrl"].string)
                return described(r)
            }
        case .gcd: return gcd(j, q)
        case .tcgdex:
            let n = q.plainNumber.lowercased()
            return Array(j.list.compactMap { d -> OnlineResult? in
                guard let id = d["id"].string, let name = d["name"].string, let local = d["localId"].string else { return nil }
                if !n.isEmpty, OnlineQuery.plain(local).lowercased() != n { return nil }
                var r = OnlineResult(self, id, name)
                r.set(.number, local)
                r.coverURL = d["image"].string.map { $0 + "/high.webp" }
                r.subtitle = "\(id.split(separator: "-").dropLast().joined(separator: "-").uppercased()) · \(local)"
                return r
            }.prefix(60))
        case .scryfall:
            let cards = j["object"].string == "card" ? [j] : j["data"].list
            return Array(cards.compactMap { scryfall($0) }.sorted { a, b in (a.values[.language] == "Italiano" ? 0 : 1) < (b.values[.language] == "Italiano" ? 0 : 1) }.prefix(60))
        case .ygoprodeck:
            if j["set_code"].string != nil, let id = j["id"].string, let name = j["name"].string {
                var r = OnlineResult(self, id, name)
                r.set(.set, j["set_name"].string)
                r.set(.number, q.number.uppercased())
                r.set(.rarity, j["set_rarity"].string)
                return [described(r)]
            }
            return j["data"].list.compactMap { ygo($0) }
        case .optcg:
            return j.list.compactMap { d in
                guard let id = d["card_set_id"].string, let name = d["card_name"].string else { return nil }
                var r = OnlineResult(self, d["card_image_id"].string ?? id, name.replacingOccurrences(of: " (\(id.suffix(3)))", with: ""))
                r.set(.set, d["set_name"].string)
                r.set(.number, id)
                r.set(.rarity, d["rarity"].string)
                r.coverURL = d["card_image"].string
                return described(r)
            }
        case .lorcast:
            let cards = j["results"].exists ? j["results"].list : [j]
            return cards.compactMap { d in
                guard let id = d["id"].string, let name = d["name"].string else { return nil }
                var r = OnlineResult(self, id, d["version"].string.map { "\(name) - \($0)" } ?? name)
                r.set(.set, d["set"]["name"].string)
                r.set(.number, d["collector_number"].string)
                r.set(.rarity, d["rarity"].string)
                r.coverURL = d["image_uris"]["digital"]["large"].string
                return described(r)
            }
        case .upcitemdb:
            return j["items"].list.compactMap { d in
                guard let t = d["title"].string, let ean = d["ean"].string else { return nil }
                var r = OnlineResult(self, ean, t)
                r.barcode = Barcode.normalize(ean)
                r.set(.brand, d["brand"].string)
                r.set(.model, d["model"].string)
                r.coverURL = d["images"].list.compactMap(\.string).first { $0.hasPrefix("https") } ?? d["images"].list.first?.string
                return described(r)
            }
        case .wikipedia, .wikipediaIT:
            let pages = (j["query"]["pages"].dict ?? [:]).values.map { J($0) }.sorted { ($0["index"].int ?? 99) < ($1["index"].int ?? 99) }
            return pages.compactMap { d in
                guard let id = d["pageid"].string, let t = d["title"].string else { return nil }
                // "Halo 3 (video game)" → "Halo 3"
                var name = t
                if name.hasSuffix(")"), let p = name.range(of: " (", options: .backwards) { name = String(name[..<p.lowerBound]) }
                var r = OnlineResult(self, id, name)
                r.subtitle = d["description"].string ?? ""
                r.coverURL = d["thumbnail"]["source"].string
                r.set(.link, "https://\(self == .wikipedia ? "en" : "it").wikipedia.org/?curid=\(id)")
                return r
            }
        case .musicBrainz:
            return j["releases"].list.compactMap { d in
                guard let id = d["id"].string, let t = d["title"].string else { return nil }
                var r = OnlineResult(self, id, t)
                r.set(.author, d["artist-credit"].list.compactMap { $0["name"].string }.joined(separator: ", "))
                r.set(.year, d["date"].string.map { String($0.prefix(4)) })
                r.set(.format, d["media"].list.first?["format"].string)
                r.set(.publisher, d["label-info"].list.first?["label"]["name"].string)
                r.barcode = Barcode.normalize(d["barcode"].string ?? "")
                r.coverURL = "https://coverartarchive.org/release/\(id)/front-500"
                return described(r)
            }
        }
    }

    public func parseDetail(_ data: Data, for old: OnlineResult) -> OnlineResult {
        guard let raw = try? JSONSerialization.jsonObject(with: data) else { return old }
        let j = J(raw)
        var r = old
        func fill(_ k: OnlineKey, _ v: String?) { if r.values[k] == nil { r.set(k, v) } }
        switch self {
        case .tcgdex:
            fill(.set, j["set"]["name"].string)
            if let n = j["localId"].string {
                r.set(.number, j["set"]["cardCount"]["official"].int.map { "\(n)/\($0)" } ?? n)
            }
            fill(.rarity, j["rarity"].string)
            if r.coverURL == nil { r.coverURL = j["image"].string.map { $0 + "/high.webp" } }
            if r.price == nil {
                let m = j["pricing"]["cardmarket"].exists ? j["pricing"]["cardmarket"] : j["variants_detailed"].list.first?["pricing"]["cardmarket"] ?? J(nil)
                r.price = m["trend"].double
            }
            r = described(r)
        case .sbn:
            let isbn = j["numeri"].list.compactMap(\.string).first { $0.uppercased().contains("ISBN") }
            if r.barcode.isEmpty, let i = isbn { r.barcode = Barcode.normalize(i.filter { $0.isNumber || $0 == "X" || $0 == "-" }) }
            // The series is in a linked record ("Fa parte di: One piece / Eiichiro Oda").
            if r.series == nil, let p = j.strings.first(where: { Search.normalize($0).hasPrefix("fa parte di") || Search.normalize($0).hasPrefix("[fa parte di") }) {
                let after = p.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init) ?? p.replacingOccurrences(of: "Fa parte di", with: "")
                r.series = Self.cleanSBN(after).title
            } else if r.series == nil {
                for l in j["legami"].list + j["faParteDi"].list {
                    if let t = l["titolo"].string ?? l["notizia"].string ?? l["descrizione"].string { r.series = Self.cleanSBN(t).title; break }
                }
            }
            if let s = r.series, let v = r.volume { r.title = Volumes.title(s, v) }
            r = described(r)
        case .gcd:
            if let c = j["cover"].string, !c.isEmpty { r.coverURL = c }
            if r.barcode.isEmpty, let b = j["barcode"].string ?? j["isbn"].string {
                let n = Barcode.normalize(String(b.split(whereSeparator: { $0 == " " || $0 == ";" }).first ?? ""))
                if Barcode.isValidEAN(n) { r.barcode = n }
            }
            fill(.publisher, j["indicia_publisher"].string)
        case .ygoprodeck:
            if let c = j["data"].list.first.flatMap({ ygo($0) }) {
                r.title = c.title
                r.coverURL = c.coverURL
            }
        default: break
        }
        return r
    }

    // MARK: Record readers

    /// Subtitle for the lists, from the data found.
    private func described(_ r: OnlineResult) -> OnlineResult {
        var r = r
        r.subtitle = [r.values[.set], r.values[.number], r.values[.rarity], r.values[.author], r.values[.publisher], r.values[.format], r.values[.brand], r.values[.year], r.values[.language]]
            .compactMap { $0 }.joined(separator: " · ")
        return r
    }

    /// "One Piece 71" → series and volume.
    private func withVolume(_ r: OnlineResult) -> OnlineResult {
        var r = r
        if let (s, v) = Volumes.split(r.title) { r.series = s; r.volume = v }
        return r
    }

    /// "71: Un colosseo di canaglie / Eiichiro Oda" → 71, title, author.
    static func cleanSBN(_ raw: String) -> (volume: Int?, title: String, author: String?) {
        let parts = raw.replacingOccurrences(of: "*", with: "").components(separatedBy: " / ")
        var t = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " .;[]"))
        let author = parts.count > 1 ? parts[1].components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces) : nil
        var vol: Int?
        let head = t.prefix { $0.isNumber }
        if !head.isEmpty, let n = Int(head), n < 2000 {
            let rest = t.dropFirst(head.count)
            if rest.isEmpty { vol = n; t = "" } else if rest.hasPrefix(":") || rest.hasPrefix(".") {
                vol = n
                t = rest.dropFirst().trimmingCharacters(in: .whitespaces)
            }
        }
        return (vol, t, author)
    }

    private func sbn(_ d: J) -> OnlineResult? {
        guard let id = d["codiceIdentificativo"].string, let raw = d["titolo"].string else { return nil }
        let c = Self.cleanSBN(raw)
        var r = OnlineResult(self, id.replacingOccurrences(of: "\\", with: ""), c.title.isEmpty ? c.volume.map { "Volume \($0)" } ?? raw : c.title)
        r.volume = c.volume
        if c.volume == nil, let (s, v) = Volumes.split(c.title) { r.series = s; r.volume = v }
        r.set(.author, c.author ?? d["autorePrincipale"].string)
        r.barcode = Barcode.normalize(d["isbn"].string ?? "")
        // "Bosco (PG) : Star Comics ; Milano : RCS, 2016"
        if let p = d["pubblicazione"].string {
            r.set(.publisher, p.components(separatedBy: " : ").dropFirst().first?.split(whereSeparator: { $0 == "," || $0 == ";" }).first.map(String.init))
            let y = p.suffix(4)
            if y.count == 4, y.allSatisfy(\.isNumber) { r.set(.year, String(y)) }
        }
        return described(r)
    }

    private func openLibraryBook(_ d: J, barcode: String) -> OnlineResult? {
        guard let t = d["title"].string else { return nil }
        var r = OnlineResult(self, d["key"].string ?? barcode, t)
        r.barcode = barcode
        r.set(.author, d["authors"].list.compactMap { $0["name"].string }.joined(separator: ", "))
        r.set(.publisher, d["publishers"].list.first?["name"].string)
        r.set(.year, d["publish_date"].string.flatMap { s in s.split(whereSeparator: { !$0.isNumber }).first { $0.count == 4 }.map(String.init) })
        r.coverURL = d["cover"]["large"].string
        return described(withVolume(r))
    }

    private func gcd(_ j: J, _ q: OnlineQuery) -> [OnlineResult] {
        let out = j["results"].list.compactMap { d -> (OnlineResult, Int)? in
            guard let url = d["api_url"].string, let id = url.split(separator: "/").last(where: { $0.allSatisfy(\.isNumber) }) else { return nil }
            func strip(_ s: String) -> String { s.replacingOccurrences(of: #" \(\d{4} series\)$"#, with: "", options: .regularExpression) }
            if let name = d["name"].string {
                var r = OnlineResult(self, String(id), name)
                r.isSeriesRecord = true
                r.series = name
                r.set(.year, d["year_began"].string)
                r.subtitle = [d["language"].string?.uppercased(), d["year_began"].string, "\(d["active_issues"].list.count) numeri"].compactMap { $0 }.joined(separator: " · ")
                return (r, d["language"].string == "it" ? 0 : 1)
            }
            guard let sn = d["series_name"].string else { return nil }
            var r = OnlineResult(self, String(id), Volumes.title(strip(sn), q.volume))
            r.series = strip(sn)
            r.volume = q.volume
            let date = d["publication_date"].string ?? ""
            r.set(.year, date.split(whereSeparator: { !$0.isNumber }).first { $0.count == 4 }.map(String.init))
            r.subtitle = [d["descriptor"].string, date, d["price"].string].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            let price = d["price"].string ?? ""
            let italian = price.contains("ITL") || price.contains("EUR")
            return (r, (italian ? 0 : 2) + (d["variant_of"].string == nil ? 0 : 1))
        }
        return out.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
    }

    private func scryfall(_ d: J) -> OnlineResult? {
        guard let id = d["id"].string, let name = d["name"].string else { return nil }
        var r = OnlineResult(self, id, d["printed_name"].string ?? name)
        r.set(.set, d["set_name"].string)
        r.set(.number, d["collector_number"].string)
        r.set(.rarity, ["common": "Comune", "uncommon": "Non comune", "rare": "Rara", "mythic": "Rara mitica"][d["rarity"].string ?? ""] ?? d["rarity"].string)
        r.set(.language, ["it": "Italiano", "en": "Inglese", "ja": "Giapponese", "fr": "Francese", "de": "Tedesco", "es": "Spagnolo"][d["lang"].string ?? ""])
        r.coverURL = d["image_uris"]["large"].string ?? d["card_faces"].list.first?["image_uris"]["large"].string
        r.price = d["prices"]["eur"].double
        return described(r)
    }

    private func ygo(_ d: J) -> OnlineResult? {
        guard let id = d["id"].string, let name = d["name"].string else { return nil }
        var r = OnlineResult(self, id, name)
        r.subtitle = [d["humanReadableCardType"].string, d["name_en"].string].compactMap { $0 }.joined(separator: " · ")
        r.coverURL = d["card_images"].list.first?["image_url"].string
        r.set(.link, d["ygoprodeck_url"].string)
        return r
    }
}

/// Small reader for untyped JSON.
struct J {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }

    var exists: Bool { raw != nil }
    var dict: [String: Any]? { raw as? [String: Any] }
    var list: [J] { (raw as? [Any])?.map { J($0) } ?? [] }
    subscript(_ k: String) -> J { J(dict?[k]) }

    var string: String? {
        if let s = raw as? String { return s.isEmpty ? nil : s }
        if dict == nil, raw as? [Any] == nil, let n = raw as? NSNumber { return n.stringValue }
        return nil
    }
    var double: Double? { (raw as? NSNumber)?.doubleValue ?? (raw as? String).flatMap { Double($0) } }
    var int: Int? { double.flatMap { $0.isFinite && abs($0) < 1e12 ? Int($0) : nil } }

    /// Every text inside, in depth.
    var strings: [String] {
        if let s = raw as? String { return [s] }
        if let a = raw as? [Any] { return a.flatMap { J($0).strings } }
        if let d = dict { return d.keys.sorted().flatMap { J(d[$0]).strings } }
        return []
    }
}

// MARK: - Filling a piece from a result

public enum Enrichment {
    /// 0…1: how surely the result is that piece.
    public static func score(_ r: OnlineResult, _ q: OnlineQuery) -> Double {
        if !q.barcode.isEmpty, r.barcode == q.barcode, !Barcode.isPeriodical(q.barcode) { return 1 }
        if let v = q.volume, r.volume != v { return 0 }
        if !q.number.isEmpty, let n = r.values[.number], OnlineQuery.plain(n).lowercased() != q.plainNumber.lowercased(),
           Search.key(OnlineSource.englishSetCode(n)) != Search.key(OnlineSource.englishSetCode(q.number)) { return 0 }
        var s = q.text.isEmpty ? (q.number.isEmpty || r.values[.number] == nil ? 0.7 : 0.9)
            : max(sameTitle(q.text, r.title), q.volume == nil ? 0 : sameTitle(q.text, r.series ?? ""))
        // A set code ("LEA", "1") can't be compared with the set name.
        let isCode = q.set.count <= 5 && !q.set.contains(" ")
        if !q.set.isEmpty, !isCode, let set = r.values[.set] {
            let m = Search.similarity(q.set, set)
            if m < 0.35 { return 0 }
            s = s * 0.8 + m * 0.2
        }
        return s
    }

    /// Stricter than a search: a subtitle is fine, a different number or an
    /// extra word is another work ("Final Fantasy X-2", "Absolute Watchmen").
    static func sameTitle(_ asked: String, _ found: String) -> Double {
        func clean(_ s: String) -> String { Search.normalize(s.replacingOccurrences(of: #"[(\[][^)\]]*[)\]]"#, with: " ", options: .regularExpression)) }
        let a = clean(asked), b = clean(found)
        if Search.key(a) == Search.key(b), !Search.key(a).isEmpty { return 1 }
        func numbers(_ s: String) -> [String] {
            let roman = ["i": "1", "ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7", "viii": "8", "ix": "9", "x": "10", "xi": "11", "xii": "12", "xiii": "13", "xiv": "14", "xv": "15", "xvi": "16"]
            return s.split { !$0.isLetter && !$0.isNumber }.map(String.init).compactMap { roman[$0] ?? ($0.allSatisfy(\.isNumber) ? $0 : nil) }.sorted()
        }
        guard numbers(a) == numbers(b) else { return 0 }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        if short.count >= 3, long.hasPrefix(short), [":", " -", " –", " /", ","].contains(where: { long.dropFirst(short.count).hasPrefix($0) }) { return 0.85 }
        return Search.letterPairs(a, b)
    }

    /// Best sure result, nil when none is sure or when several different
    /// printings fit equally (better nothing than wrong data).
    public static func best(_ results: [OnlineResult], for q: OnlineQuery, threshold: Double = 0.72) -> OnlineResult? {
        let ranked = results.map { ($0, score($0, q)) }.filter { $0.1 >= threshold }.sorted { $0.1 > $1.1 }
        guard let top = ranked.first else { return nil }
        let rivals = ranked.dropFirst().filter { $0.1 > top.1 - 0.01 }
        func edition(_ r: OnlineResult) -> String { "\(r.values[.set] ?? "")|\(OnlineQuery.plain(r.values[.number] ?? ""))|\(r.values[.set] == nil && r.values[.number] != nil ? r.recordID : "")" }
        if rivals.contains(where: { edition($0.0) != edition(top.0) }) { return nil }
        return top.0
    }

    /// Fills only what is empty: never overwrites. The market price is
    /// proposed only when the user picks the result by hand.
    public static func fill(_ item: Item, with r: OnlineResult, in data: inout CollectionData, chosenByUser: Bool = false) -> Item {
        var it = item
        let c = data.category(it.categoryID)
        if c?.features.series == true, it.seriesID == nil, let s = r.series, r.volume != nil || r.isSeriesRecord {
            it.seriesID = data.findOrCreateSeries(s, categoryID: it.categoryID, subcategoryID: it.subcategoryID)
            if it.volume == nil { it.volume = r.volume }
        }
        if let sid = it.seriesID, let t = r.seriesTotal, let i = data.series.firstIndex(where: { $0.id == sid }), data.series[i].total == nil { data.series[i].total = t }
        // "Volume 6" alone, with no series, is not a title: better left to complete.
        let nameless = r.series == nil && r.volume != nil && r.title == r.volume.map { "Volume \($0)" }
        if nameless, c?.features.series == true, it.volume == nil { it.volume = r.volume }
        if !nameless, it.title.trimmingCharacters(in: .whitespaces).isEmpty { it.title = r.isSeriesRecord ? Volumes.title(r.title, it.volume) : r.title }
        if it.barcode.isEmpty, !r.barcode.isEmpty, c?.features.barcode == true { it.barcode = r.barcode }
        for f in c?.activeFields(for: it.subcategoryID) ?? [] where it.values[f.id]?.isEmpty ?? true {
            if let k = f.onlineKey.flatMap(OnlineKey.init(rawValue:)), let v = r.values[k], let p = f.parse(v) { it.values[f.id] = p }
        }
        if chosenByUser, it.estimatedValue == nil { it.estimatedValue = r.price }
        if it.onlineRef == nil { it.onlineRef = r.id }
        return it
    }

    /// Something an online search could add.
    public static func needsWork(_ it: Item, in data: CollectionData) -> Bool {
        guard let c = data.category(it.categoryID), !c.sources(for: it.subcategoryID).isEmpty else { return false }
        if it.photos.isEmpty { return true }
        return it.onlineRef == nil && c.activeFields(for: it.subcategoryID).contains { $0.onlineKey != nil && (it.values[$0.id]?.isEmpty ?? true) }
    }
}
