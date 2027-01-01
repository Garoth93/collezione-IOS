import XCTest
@testable import CollezioneCore

final class RegistryTests: XCTestCase {
    func testCodesAreAutomaticAndNeverReused() {
        var d = CollectionData.initial()
        let a = Syn.add(&d, "Gioco TEST A"), b = Syn.add(&d, "Gioco TEST B")
        XCTAssertEqual(a.code, "GIO-PS2-0001")
        XCTAssertEqual(b.code, "GIO-PS2-0002")
        d.delete(items: [b.id])
        XCTAssertEqual(Syn.add(&d, "Gioco TEST C").code, "GIO-PS2-0003")
        // The code cannot be changed by saving.
        var x = d.item(a.id)!
        x.code = "ALTRO-1"
        x.title = "Rinominato TEST"
        XCTAssertEqual(d.save(x).code, "GIO-PS2-0001")
    }

    func testRenamingCodesKeepsOldOnesAndCounters() {
        var d = CollectionData.initial()
        Syn.add(&d, "Gioco TEST A")
        var c = d.categories[0]
        c.code = "VID"
        d.save(category: c)
        XCTAssertEqual(d.items[0].code, "GIO-PS2-0001")
        let (cid, sid) = (c.id, c.subcategories[1].id)
        var it = d.newItem(categoryID: cid, subcategoryID: sid); it.title = "Gioco TEST B"
        XCTAssertEqual(d.save(it).code, "VID-PS2-0001")
        // Back to the old code: goes on from where it was.
        c.code = "GIO"
        d.save(category: c)
        it.id = UUID()
        XCTAssertEqual(d.save(it).code, "GIO-PS2-0002")
    }

    func testCounterSurvivesDeletedCategoryAndRestore() {
        var d = CollectionData.initial()
        Syn.add(&d, "A TEST"); Syn.add(&d, "B TEST")
        let backup = d
        Syn.add(&d, "C TEST")
        d.delete(category: d.categories[0].id, movingItemsTo: nil)
        XCTAssertTrue(d.items.isEmpty)
        var r = d.replaced(by: backup)
        XCTAssertEqual(r.items.map(\.code), ["GIO-PS2-0001", "GIO-PS2-0002"])
        XCTAssertEqual(Syn.add(&r, "D TEST").code, "GIO-PS2-0004")
    }

    func testNoSubcategoryAndNewCategoryWithoutCode() {
        var d = CollectionData.initial()
        let c = Category(name: "Orologi TEST", code: "ORO", fields: [FieldDefinition(name: "Movimento", kind: .list, options: [ListOption(name: "Quarzo")], required: true)])
        XCTAssertEqual(d.problems(c), [])
        d.save(category: c)
        var it = d.newItem(categoryID: c.id); it.title = "Orologio TEST"
        XCTAssertEqual(d.missingRequired(it).map(\.name), ["Movimento"])
        XCTAssertEqual(d.save(it).code, "ORO-GEN-0001")
    }

    func testWishGetsCodeWhenBought() {
        var d = CollectionData.initial()
        let w = Syn.add(&d, "Desiderio TEST") { $0.status = .wish }
        XCTAssertEqual(w.code, "")
        let b = d.markBought(w.id, price: 20, date: nil, location: "Scaffale 1")!
        XCTAssertEqual(b.code, "GIO-PS2-0001")
        XCTAssertEqual(b.status, .owned)
        XCTAssertEqual(d.items.count, 1)
    }

    func testRemovedFieldWithDataIsArchived() {
        var d = CollectionData.initial()
        let f = Syn.field(d, "GIO", "Regione")
        let it = Syn.add(&d, "Gioco TEST") { $0.values[f.id] = .text("PAL") }
        var c = d.categories[0]
        c.fields.removeAll { $0.name == "Regione" || $0.name == "Completezza" }
        XCTAssertEqual(d.save(category: c), [.archived("Regione")])
        XCTAssertEqual(d.categories[0].archivedFields.map(\.name), ["Regione"]) // no data in the other: gone
        XCTAssertEqual(d.item(it.id)!.values[f.id], .text("PAL"))
        XCTAssertEqual(d.hiddenValues(d.item(it.id)!).map(\.field.name), ["Regione"])
    }

    func testChangingKindArchivesAndConverts() {
        var d = CollectionData.initial()
        let f = Syn.field(d, "CAR", "Rarità")
        Syn.add(&d, "CAR", "PKM", "Carta TEST A") { $0.values[f.id] = .text("12") }
        Syn.add(&d, "CAR", "PKM", "Carta TEST B") { $0.values[f.id] = .text("Rara") }
        var c = d.categories[1]
        let i = c.fields.firstIndex { $0.id == f.id }!
        c.fields[i].kind = .number
        XCTAssertEqual(d.save(category: c), [.converted("Rarità", kept: 1)])
        let n = Syn.field(d, "CAR", "Rarità")
        XCTAssertNotEqual(n.id, f.id)
        XCTAssertEqual(d.items[0].values[n.id], .number(12))
        XCTAssertNil(d.items[1].values[n.id])
        XCTAssertEqual(d.items[1].values[f.id], .text("Rara"))
    }

    func testRenamedListValueIsRenamedInPieces() {
        var d = CollectionData.initial()
        let f = Syn.field(d, "GIO", "Completezza")
        Syn.add(&d, "Gioco TEST") { $0.values[f.id] = .text("Loose") }
        var c = d.categories[0]
        c.fields[0].options[0].name = "Solo disco"
        d.save(category: c)
        XCTAssertEqual(d.items[0].values[f.id], .text("Solo disco"))
        var cs = d.settings.conditions
        d.items[0].condition = cs[0].name
        cs[0].name = "Mint"
        d.save(conditions: cs)
        XCTAssertEqual(d.items[0].condition, "Mint")
    }

    func testRemovedSubcategoryKeepsPieces() {
        var d = CollectionData.initial()
        let f = Syn.field(d, "FOT", "Scatti")
        Syn.add(&d, "FOT", "COR", "Corpo TEST") { $0.values[f.id] = .number(1200) }
        var c = d.categories[4]
        c.subcategories.removeAll { $0.code == "COR" }
        d.save(category: c)
        XCTAssertNil(d.items[0].subcategoryID)
        XCTAssertEqual(d.items[0].values[f.id], .number(1200))
        XCTAssertTrue(d.categories[4].field(f.id)!.archived)
    }

    func testMovingToAnotherCategoryLosesNothing() {
        var d = CollectionData.initial()
        let a = Syn.field(d, "MAN", "Autore"), l = Syn.field(d, "MAN", "Letto")
        Syn.add(&d, "MAN", "STA", "Manga TEST") { $0.values = [a.id: .text("Autore TEST"), l.id: .bool(true)] }
        d.delete(category: d.categories[3].id, movingItemsTo: d.categories[2].id)
        let it = d.items[0]
        XCTAssertEqual(it.code, "MAN-STA-0001")
        XCTAssertEqual(it.categoryID, Presets.comics.id)
        XCTAssertEqual(d.hiddenValues(it).count, 2)
    }

    func testDuplicateCategoryAndItem() {
        var d = CollectionData.initial()
        let c = d.duplicated(category: d.categories[4])
        XCTAssertEqual(d.problems(c), [])
        XCTAssertEqual(c.code, "FOT2")
        XCTAssertTrue(Set(c.fields.map(\.id)).isDisjoint(with: d.categories[4].fields.map(\.id)))
        XCTAssertEqual(c.subcategory(c.fields.first { $0.name == "Scatti" }!.subcategoryID)?.code, "COR")
        let it = Syn.add(&d, "Gioco TEST") { $0.loans = [Loan(person: "Persona TEST")] }
        let n = d.save(d.duplicated(d.item(it.id)!))
        XCTAssertEqual(n.code, "GIO-PS2-0002")
        XCTAssertTrue(n.loans.isEmpty)
    }

    func testPresetsAreValid() {
        let d = CollectionData.initial()
        for c in d.categories { XCTAssertEqual(d.problems(c), [], c.name) }
        XCTAssertTrue(d.isEmpty)
        for c in d.categories { for s in c.features.sources + c.subcategories.flatMap(\.sources) { XCTAssertNotNil(OnlineSource(rawValue: s)) } }
        XCTAssertEqual(Set(d.categories.flatMap { $0.fields.map(\.id) + $0.subcategories.map(\.id) }).count, d.categories.reduce(0) { $0 + $1.fields.count + $1.subcategories.count })
    }

    func testVolumesAndSeries() {
        XCTAssertEqual(Volumes.parse("volumi da 1 a 5"), [1, 2, 3, 4, 5])
        XCTAssertEqual(Volumes.parse("1-3, 8 e 10"), [1, 2, 3, 8, 10])
        XCTAssertEqual(Volumes.compact([1, 2, 3, 5, 7, 8]), "1-3, 5, 7, 8")
        XCTAssertEqual(Volumes.split("One Piece vol. 71")?.name, "One Piece")
        XCTAssertNil(Volumes.split("1984")?.name)

        var d = CollectionData.initial()
        Syn.volume(&d, "Serie TEST", 2)
        Syn.volume(&d, "Serie TEST", 5, status: .wish)
        let t = d.items[0]
        let r = d.addVolumes(Array(1...5), template: t)
        XCTAssertEqual(r.skipped, [2])
        XCTAssertEqual(r.added.count, 4)
        XCTAssertEqual(d.items.count, 5) // the wished one became owned
        XCTAssertEqual(d.items.filter { $0.status == .wish }.count, 0)
        XCTAssertEqual(Set(d.items.map(\.code)).count, 5)
        var p = SeriesProgress(series: d.series[0], items: d.items)
        XCTAssertFalse(p.isComplete)
        d.series[0].total = 7
        p = SeriesProgress(series: d.series[0], items: d.items)
        XCTAssertEqual(p.missing, [6, 7])
        d.series[0].total = 5
        XCTAssertTrue(SeriesProgress(series: d.series[0], items: d.items).isComplete)
        XCTAssertEqual(CollectionStats(d).seriesComplete, 1)
    }

    func testBarcodes() {
        XCTAssertEqual(Barcode.normalize("978-88-04-66823-7"), "9788804668237")
        XCTAssertEqual(Barcode.normalize("8804668237"), "9788804668237")
        XCTAssertEqual(Barcode.normalize("711719407775"), "0711719407775")
        XCTAssertTrue(Barcode.isValidEAN("0711719407775"))
        XCTAssertEqual(Barcode.expandUPCE("04252614"), "042100005264")
    }

    func testDuplicates() {
        var d = CollectionData.initial()
        let a = Syn.add(&d, "Gioco TEST") { $0.barcode = "711719407775" }
        XCTAssertEqual(Duplicates.find(barcode: "0711719407775", in: d).map(\.id), [a.id])
        let num = Syn.field(d, "CAR", "Numero")
        Syn.add(&d, "CAR", "PKM", "Drago TEST") { $0.values[num.id] = .text("004/102") }
        var c = d.newItem(categoryID: d.categories[1].id)
        c.title = "drago test"
        c.values[num.id] = .text("4")
        XCTAssertEqual(Duplicates.find(c, in: d).count, 1)
        c.values[num.id] = .text("5/102")
        XCTAssertEqual(Duplicates.find(c, in: d).count, 0)
        // Newsstand code: the same on every issue.
        var m = Syn.volume(&d, "Testata TEST", 1)
        m.barcode = "9771121580009"
        d.save(m)
        m.id = UUID(); m.code = ""; m.volume = 2; m.title = "Testata TEST 2"
        XCTAssertEqual(Duplicates.find(m, in: d).count, 0)
    }

    func testQueryCombinesFilters() {
        var d = CollectionData.initial()
        let comp = Syn.field(d, "GIO", "Completezza"), fin = Syn.field(d, "GIO", "Finito")
        Syn.add(&d, "Alfa TEST") { $0.values[comp.id] = .text("Loose"); $0.values[fin.id] = .bool(true); $0.estimatedValue = 10; $0.location = "Scaffale 1" }
        Syn.add(&d, "Beta TEST") { $0.values[comp.id] = .text("Loose"); $0.estimatedValue = 50 }
        Syn.add(&d, "GIO", "PS1", "Gamma TEST") { $0.values[comp.id] = .text("Sigillato") }
        var f = ItemFilter()
        f.fields[comp.id] = .options(["Loose"])
        XCTAssertEqual(Query.run(f, sort: .title, ascending: true, in: d).map(\.title), ["Alfa TEST", "Beta TEST"])
        f.fields[fin.id] = .bool(false)
        XCTAssertEqual(Query.run(f, in: d).map(\.title), ["Beta TEST"])
        f = ItemFilter()
        f.text = "ps2 loose"
        XCTAssertEqual(Query.run(f, in: d).count, 2) // the code is searched too
        f.text = "playstation 2 loose"
        XCTAssertEqual(Query.run(f, sort: .value, ascending: false, in: d).map(\.title), ["Beta TEST", "Alfa TEST"])
        f = ItemFilter(); f.minValue = 20
        XCTAssertEqual(Query.run(f, in: d).count, 1)
    }

    func testStatsAndReminders() {
        var d = CollectionData.initial()
        Syn.add(&d, "Alfa TEST") { $0.quantity = 2; $0.purchasePrice = 10; $0.estimatedValue = 15 }
        let s = CollectionStats(d)
        XCTAssertEqual([s.spent, s.value, Double(s.pieces)], [20, 30, 2])
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let it = Syn.add(&d, "FOT", "COR", "Corpo TEST") { $0.warrantyUntil = now.addingTimeInterval(40 * 86_400); $0.warrantyRemindDays = 30 }
        d.lend(it.id, Loan(person: "Persona TEST", since: now, remindAt: now.addingTimeInterval(86_400)))
        XCTAssertEqual(ReminderPlan.plans(d, now: now).count, 2)
        d.returnLoan(it.id)
        XCTAssertEqual(ReminderPlan.plans(d, now: now).count, 1)
    }

    func testDataRoundTripAndDamagedFile() throws {
        var d = CollectionData.initial()
        Syn.add(&d, "Gioco TEST") { $0.photos = ["a.jpg"]; $0.purchaseDate = Fmt.parseDay("2024-03-09") }
        let raw = try BackupFile(data: d, photos: ["a.jpg": Data([1, 2])]).encoded()
        let b = try BackupFile.decode(raw)
        XCTAssertEqual(b.data.items.map(\.code), d.items.map(\.code))
        XCTAssertEqual(b.data.categories, d.categories)
        XCTAssertEqual(b.photoData["a.jpg"], Data([1, 2]))
        XCTAssertThrowsError(try JSONFileStore<CollectionData>.decoder.decode(CollectionData.self, from: Data("{}".utf8)))
        XCTAssertEqual(CloudBackupPlan.folderName, "collezione")
    }

    func testExtract() throws {
        var d = CollectionData.initial()
        let region = Syn.field(d, "GIO", "Regione")
        Syn.add(&d, "Gioco; \"uno\" TEST & <b>") { $0.purchaseDate = Fmt.parseDay("2024-03-09"); $0.estimatedValue = 12.5; $0.quantity = 2; $0.values[region.id] = .text(region.options[0].name) }
        Syn.volume(&d, "Serie TEST", 3)
        let items = d.items, all = Extract.columns(items, in: d)
        XCTAssertTrue(all.contains { $0.name == "Regione" })
        XCTAssertFalse(all.contains { $0.id == "barcode" }) // empty columns are left out
        let csv = String(decoding: Extract.csv(items, columns: all, in: d), as: UTF8.self)
        XCTAssertTrue(csv.contains("GIO-PS2-0001;Collezione;Giochi;PlayStation 2;\"Gioco; \"\"uno\"\" TEST & <b>\""))
        XCTAssertTrue(csv.contains("2024-03-09;12,5"))
        let few = all.filter { Extract.proposed(.text, from: all).contains($0.id) }
        let text = Extract.text(items, columns: few, in: d)
        XCTAssertTrue(text.contains("3 pezzi\n"))
        XCTAssertTrue(text.contains("GIOCHI (2)\n- Gioco; \"uno\" TEST & <b> · PlayStation 2 · ×2\n"))
        XCTAssertEqual(Extract.serial(Fmt.parseDay("2024-03-09")!), 45360)
        XCTAssertEqual([0, 25, 26, 701, 702].map(Extract.letters), ["A", "Z", "AA", "ZZ", "AAA"])
        XCTAssertEqual(Zip.crc(Data("123456789".utf8)), 0xCBF4_3926)
        let x = Extract.xlsx(items, columns: all, in: d)
        XCTAssertEqual(Array(x.prefix(2)), Array("PK".utf8))
        if let out = ProcessInfo.processInfo.environment["EXTRACT_OUT"] { try x.write(to: URL(fileURLWithPath: out)) }
    }

    func testParsing() {
        XCTAssertEqual(Fmt.parseNumber("1.234,56 €"), 1234.56)
        XCTAssertEqual(Fmt.parseNumber("1.500 €"), 1500)
        XCTAssertEqual(Fmt.parseNumber("12.5"), 12.5)
        XCTAssertEqual(Fmt.parseDay("09/03/2024").map(Fmt.isoDay), "2024-03-09")
        XCTAssertNil(Fmt.parseDay("boh"))
    }
}
