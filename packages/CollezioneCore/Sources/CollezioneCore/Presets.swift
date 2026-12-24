import Foundation

/// Starting categories: plain data installed at first launch. The user can
/// change or delete all of them; the app has no code that depends on them.
public enum Presets {
    public static let categories: [Category] = [games, cards, comics, manga, photo]

    private static func subs(_ cat: String, _ list: [(String, String)], sources: [String: OnlineSource] = [:]) -> [Subcategory] {
        list.map { s in
            Subcategory(id: StableID.uuid("\(cat).sub.\(s.1)"), name: s.0, code: s.1, sources: sources[s.1].map { [$0.rawValue] } ?? [])
        }
    }

    private static func field(_ cat: String, _ name: String, _ kind: FieldKind, options: [String] = [], list: Bool = false, filter: Bool = true,
                              sub: String? = nil, online: OnlineKey? = nil, identity: Bool = false, def: FieldValue? = nil) -> FieldDefinition {
        FieldDefinition(id: StableID.uuid("\(cat).field.\(name)"), name: name, kind: kind,
                        options: options.map { ListOption(id: StableID.uuid("\(cat).\(name).\($0)"), name: $0) },
                        defaultValue: def, showInList: list, filterable: filter,
                        subcategoryID: sub.map { StableID.uuid("\(cat).sub.\($0)") }, onlineKey: online?.rawValue, identity: identity)
    }

    static let languages = ["Italiano", "Inglese", "Giapponese", "Francese", "Tedesco", "Spagnolo", "Coreano", "Cinese"]

    static let games = Category(
        id: StableID.uuid("GIO"), name: "Giochi", code: "GIO", color: "#5b4bd6", icon: "gamecontroller.fill", subcategoryLabel: "Console",
        subcategories: subs("GIO", [
            ("PlayStation", "PS1"), ("PlayStation 2", "PS2"), ("PlayStation 3", "PS3"), ("PlayStation 4", "PS4"), ("PlayStation 5", "PS5"),
            ("PSP", "PSP"), ("PS Vita", "PSV"), ("Xbox", "XBX"), ("Xbox 360", "X36"), ("Xbox One", "XON"), ("Xbox Series", "XSX"),
            ("NES", "NES"), ("Super Nintendo", "SNE"), ("Nintendo 64", "N64"), ("GameCube", "GCN"), ("Wii", "WII"), ("Wii U", "WIU"),
            ("Nintendo Switch", "NSW"), ("Nintendo Switch 2", "NS2"), ("Game Boy", "GBO"), ("Game Boy Color", "GBC"),
            ("Game Boy Advance", "GBA"), ("Nintendo DS", "NDS"), ("Nintendo 3DS", "3DS"), ("Master System", "SMS"), ("Mega Drive", "MDR"),
            ("Saturn", "SAT"), ("Dreamcast", "DCT"), ("PC", "PC")
        ]),
        fields: [
            field("GIO", "Completezza", .list, options: ["Loose", "Con scatola", "Sigillato"], list: true),
            field("GIO", "Regione", .list, options: ["PAL", "NTSC-U", "NTSC-J", "Region free"], identity: true),
            field("GIO", "Finito", .bool, list: true, def: .bool(false))
        ],
        features: CategoryFeatures(barcode: true, online: true, loans: true, wishlist: true,
                                   sources: [OnlineSource.upcitemdb.rawValue, OnlineSource.wikipedia.rawValue]))

    static let cards = Category(
        id: StableID.uuid("CAR"), name: "Carte", code: "CAR", color: "#c58b2a", icon: "rectangle.portrait.on.rectangle.portrait.fill", subcategoryLabel: "Gioco",
        subcategories: subs("CAR", [
            ("Pokémon", "PKM"), ("Magic", "MTG"), ("Yu-Gi-Oh!", "YGO"), ("One Piece", "OPC"), ("Lorcana", "LOR"), ("Dragon Ball", "DRB"), ("Figurine", "FIG")
        ], sources: ["PKM": .tcgdex, "MTG": .scryfall, "YGO": .ygoprodeck, "OPC": .optcg, "LOR": .lorcast]),
        fields: [
            field("CAR", "Set", .text, list: true, online: .set, identity: true),
            field("CAR", "Numero", .text, list: true, filter: false, online: .number, identity: true),
            field("CAR", "Rarità", .text, online: .rarity),
            field("CAR", "Lingua", .list, options: languages, online: .language, identity: true),
            field("CAR", "Foil", .bool, identity: true, def: .bool(false)),
            field("CAR", "Gradazione", .list, options: ["PSA 10", "PSA 9", "PSA 8", "BGS 10", "BGS 9.5", "BGS 9", "CGC 10", "CGC 9", "GRAAD 10", "GRAAD 9"], identity: true)
        ],
        features: CategoryFeatures(online: true, loans: true, wishlist: true,
                                   sources: [OnlineSource.tcgdex, .scryfall, .ygoprodeck, .optcg, .lorcast].map(\.rawValue)))

    static let comics = Category(
        id: StableID.uuid("FUM"), name: "Fumetti", code: "FUM", color: "#e8604c", icon: "book.fill", subcategoryLabel: "Editore",
        subcategories: subs("FUM", [
            ("Sergio Bonelli Editore", "SBE"), ("Panini Comics", "PAN"), ("Panini Disney", "DIS"), ("Star Comics", "STA"), ("Saldapress", "SAL"),
            ("Bao Publishing", "BAO"), ("Editoriale Cosmo", "COS"), ("Astorina", "AST"), ("Marvel", "MAR"), ("DC Comics", "DCC"), ("Image Comics", "IMG")
        ]),
        fields: [
            field("FUM", "Variant", .text, list: true, identity: true),
            field("FUM", "Autori", .text, online: .author)
        ],
        features: CategoryFeatures(series: true, barcode: true, online: true, loans: true, wishlist: true,
                                   sources: [OnlineSource.sbn, .appleBooks, .gcd, .openLibrary].map(\.rawValue), seriesLabel: "Serie", volumeLabel: "Numero"))

    static let manga = Category(
        id: StableID.uuid("MAN"), name: "Manga", code: "MAN", color: "#c2185b", icon: "books.vertical.fill", subcategoryLabel: "Editore",
        subcategories: subs("MAN", [
            ("Star Comics", "STA"), ("Planet Manga", "PLM"), ("J-POP", "JPO"), ("Edizioni BD", "EBD"), ("Goen", "GOE"), ("Dynit", "DYN"),
            ("Magic Press", "MGP"), ("Flashbook", "FLA"), ("Coconino Press", "COC"), ("Toshokan", "TOS")
        ]),
        fields: [
            field("MAN", "Edizione", .text, list: true, identity: true),
            field("MAN", "Letto", .bool, list: true, def: .bool(false)),
            field("MAN", "Autore", .text, online: .author)
        ],
        features: CategoryFeatures(series: true, barcode: true, online: true, loans: true, wishlist: true,
                                   sources: [OnlineSource.sbn, .appleBooks, .aniList, .openLibrary].map(\.rawValue)))

    static let photo = Category(
        id: StableID.uuid("FOT"), name: "Fotografia", code: "FOT", color: "#00897b", icon: "camera.fill", subcategoryLabel: "Tipo",
        subcategories: subs("FOT", [("Corpi", "COR"), ("Obiettivi", "OBI"), ("Accessori", "ACC")]),
        fields: [
            field("FOT", "Marca", .text, list: true, online: .brand),
            field("FOT", "Modello", .text, list: true, filter: false, online: .model),
            field("FOT", "Matricola", .text, filter: false, identity: true),
            field("FOT", "Attacco", .text),
            field("FOT", "Scatti", .number, sub: "COR")
        ],
        features: CategoryFeatures(barcode: true, online: true, loans: true, wishlist: true, warranty: true,
                                   sources: [OnlineSource.upcitemdb.rawValue, OnlineSource.wikipedia.rawValue]))
}
