import Foundation
@testable import CollezioneCore

/// Synthetic data only.
enum Syn {
    static func sub(_ d: CollectionData, _ cat: String, _ code: String) -> (UUID, UUID) {
        let c = d.categories.first { $0.code == cat }!
        return (c.id, c.subcategories.first { $0.code == code }!.id)
    }

    static func field(_ d: CollectionData, _ cat: String, _ name: String) -> FieldDefinition {
        d.categories.first { $0.code == cat }!.fields.first { $0.name == name && !$0.archived }!
    }

    @discardableResult
    static func add(_ d: inout CollectionData, _ cat: String, _ code: String, _ title: String, _ change: (inout Item) -> Void = { _ in }) -> Item {
        let (c, s) = sub(d, cat, code)
        var it = d.newItem(categoryID: c, subcategoryID: s)
        it.title = title
        change(&it)
        return d.save(it)
    }

    @discardableResult
    static func add(_ d: inout CollectionData, _ title: String, _ change: (inout Item) -> Void = { _ in }) -> Item {
        add(&d, "GIO", "PS2", title, change)
    }

    @discardableResult
    static func volume(_ d: inout CollectionData, _ series: String, _ v: Int, status: ItemStatus = .owned) -> Item {
        let (c, s) = sub(d, "MAN", "STA")
        var it = d.newItem(categoryID: c, subcategoryID: s, status: status)
        it.seriesID = d.findOrCreateSeries(series, categoryID: c, subcategoryID: s)
        it.volume = v
        return d.save(it)
    }
}
