import XCTest
@testable import CollezioneCore

final class ImportTests: XCTestCase {
    func plan(_ s: String, _ mode: ImportMode = .add) throws -> ImportPlan { ImportPlan(draft: try ImportParser.parse(s), mode: mode) }

    let simple = """
    Ecco i [3 pezzi] che vedo:
    ```json
    {"collezione":"import","comuni":{"posizione":"Scaffale 2","condizione":"Buono"},"pezzi":[
     {"categoria":"Manga","sottocategoria":"Star Comics","titolo":"Serie TEST 1","serie":"Serie TEST","volume":1,"campi":{"Letto":true},"da_verificare":null},
     {"categoria":"Manga","sottocategoria":"Star Comics","titolo":"Serie TEST","serie":"Serie TEST","volume":null,"condizione":"Ottimo","da_verificare":"numero coperto"},
     {"categoria":"Giochi","sottocategoria":"PS2","titolo":"Gioco TEST","campi":{"Completezza":"loose"}},
    ]}
    ```
    Fammi sapere!
    """

    func testTolerantAndCommonValues() throws {
        let d = CollectionData.initial()
        let r = try plan(simple).evaluate(on: d)
        XCTAssertEqual(r.newCount, 3)
        XCTAssertEqual(r.unknown, [])
        let i = r.data.items
        XCTAssertEqual(i.map(\.location), ["Scaffale 2", "Scaffale 2", "Scaffale 2"])
        XCTAssertEqual(i.map(\.condition), ["Buono", "Ottimo", "Buono"])
        XCTAssertEqual(i.map(\.code), ["MAN-STA-0001", "MAN-STA-0002", "GIO-PS2-0001"])
        XCTAssertEqual(i[2].values[Syn.field(d, "GIO", "Completezza").id], .text("Loose"))
        XCTAssertEqual(r.data.series.count, 1)
        XCTAssertEqual(r.verifyCount, 1)
        XCTAssertEqual(r.sortedRows.first?.toVerify, "numero coperto")
    }

    func testBrokenRowsDoNotStopTheOthers() throws {
        let s = """
        {"pezzi":[{"categoria":"Giochi","titolo":"Uno TEST","campi":{"Finito":true}},
        {"categoria":"Giochi","titolo":"Due TEST", oops},
        {"categoria":"Giochi","titolo":"Tre TEST"},
        {"categoria":"Giochi","tito
        """
        let r = try plan(s).evaluate(on: .initial())
        XCTAssertEqual(r.newCount, 2)
        XCTAssertEqual(r.errorCount, 2)
        XCTAssertEqual(r.data.items.map(\.title), ["Uno TEST", "Tre TEST"])
        // Array alone, curly quotes, row without title.
        let t = try plan("[{“categoria”:“Giochi”,“titolo”:“Quattro TEST”},{“categoria”:“Giochi”,“titolo”:null,“note”:“x”}]").evaluate(on: .initial())
        XCTAssertEqual(t.newCount, 1)
        XCTAssertEqual(t.errorCount, 1)
        XCTAssertThrowsError(try ImportParser.parse("nessun dato"))
    }

    func testUnknownNamesAreAsked() throws {
        let s = """
        [{"categoria":"Videogiochi","titolo":"A TEST"},
         {"categoria":"Giochi","sottocategoria":"Play Station 2","titolo":"B TEST","condizione":"Usato"},
         {"categoria":"Giochi","titolo":"C TEST","campi":{"Completezza":"Con scatola e manuale","Lingua":"Italiano"}}]
        """
        var p = try plan(s)
        let d = CollectionData.initial()
        var r = p.evaluate(on: d)
        // "Play Station 2" is "PlayStation 2": not asked.
        XCTAssertEqual(r.pendingCount, 3)
        XCTAssertEqual(r.unknown.map(\.kind), [.category, .condition, .option, .field])
        for u in r.unknown {
            switch u.kind {
            case .category:
                XCTAssertEqual(u.suggestion?.name, "Giochi")
                p.resolutions[u.id] = .match(u.suggestion!.id)
            case .option:
                XCTAssertEqual(u.suggestion?.name, "Con scatola")
                p.resolutions[u.id] = .match(u.suggestion!.id)
            default: p.resolutions[u.id] = .create
            }
        }
        r = p.evaluate(on: d)
        XCTAssertEqual(r.newCount, 3)
        XCTAssertTrue(r.data.settings.conditions.contains { $0.name == "Usato" })
        XCTAssertEqual(r.data.items[2].values[Syn.field(r.data, "GIO", "Lingua").id], .text("Italiano"))
        XCTAssertEqual(d, .initial())
    }

    func testCreatingACategoryCreatesItsParts() throws {
        var p = try plan(#"[{"categoria":"Vinili","sottocategoria":"Rock","titolo":"Disco TEST","campi":{"giri":"33"}},{"categoria":"Vinili","sottocategoria":"Jazz","titolo":"Disco TEST 2"}]"#)
        let u = p.evaluate(on: .initial()).unknown
        XCTAssertEqual(u.count, 1)
        XCTAssertEqual(u[0].count, 2)
        p.resolutions[u[0].id] = .create
        let r = p.evaluate(on: .initial())
        XCTAssertEqual(r.data.items.map(\.code), ["VIN-ROC-0001", "VIN-JAZ-0001"])
        // Same ids at every evaluation: corrected rows stay valid.
        XCTAssertEqual(p.evaluate(on: .initial()).data.categories, r.data.categories)
    }

    func testDuplicateActions() throws {
        var d = CollectionData.initial()
        let old = Syn.add(&d, "Gioco TEST") { $0.location = "Scatola 1"; $0.notes = "nota" }
        var p = try plan(#"[{"categoria":"Giochi","sottocategoria":"PlayStation 2","titolo":"gioco test","quantita":2,"posizione":"Scaffale 3"}]"#)
        func run(_ a: DuplicateAction?) -> ImportResult { p.defaultAction = a; return p.evaluate(on: d) }
        XCTAssertEqual(run(nil).data.items, d.items)
        XCTAssertEqual(run(.update).data.items[0].location, "Scaffale 3")
        XCTAssertEqual(run(.update).data.items[0].notes, "nota")
        XCTAssertEqual(run(.update).data.items[0].quantity, 2)
        XCTAssertEqual(run(.sum).data.items[0].quantity, 3)
        XCTAssertEqual(run(.sum).data.items[0].location, "Scatola 1")
        XCTAssertEqual(run(.create).data.items.map(\.code), [old.code, "GIO-PS2-0002"])
        // The single row wins over the choice for all.
        p.draft.rows[0].action = .sum
        XCTAssertEqual(run(.create).data.items.count, 1)
    }

    func testSameFileRepeatsAreSummedAndWishesBecomeOwned() throws {
        var d = CollectionData.initial()
        Syn.volume(&d, "Serie TEST", 4, status: .wish)
        let r = try plan(#"[{"categoria":"Manga","serie":"Serie TEST","volume":4},{"categoria":"Giochi","titolo":"X TEST"},{"categoria":"Giochi","titolo":"X TEST"}]"#).evaluate(on: d)
        XCTAssertEqual(r.data.items.count, 2)
        XCTAssertEqual(r.data.items[0].status, .owned)
        XCTAssertEqual(r.data.items[0].code, "MAN-STA-0001")
        XCTAssertEqual(r.data.items[1].quantity, 2)
    }

    func testRangeOfVolumesExcludeAndOverride() throws {
        var p = try plan(#"[{"categoria":"Manga","serie":"Serie TEST","volume":"1-3"}]"#)
        XCTAssertEqual(p.draft.rows.count, 3)
        p.draft.rows[0].included = false
        var o = p.evaluate(on: .initial()).rows[1].item!
        o.volume = 9
        o.title = "Corretto TEST"
        p.draft.rows[1].override = o
        p.draft.rows[1].overrideSeries = "Serie TEST"
        let r = p.evaluate(on: .initial())
        XCTAssertEqual(r.data.items.map(\.volume), [9, 3])
        XCTAssertEqual(r.data.items[0].title, "Corretto TEST")
        XCTAssertEqual(r.data.series.count, 1)
    }

    func testReplaceKeepsCategoriesAndNeverReusesCodes() throws {
        var d = CollectionData.initial()
        Syn.add(&d, "Vecchio TEST")
        let p = try plan(#"[{"categoria":"Giochi","sottocategoria":"PS2","titolo":"Nuovo TEST"}]"#, .replace)
        let r = p.evaluate(on: d)
        XCTAssertEqual(r.data.items.map(\.code), ["GIO-PS2-0002"])
        let rec = ImportPlan.record(r, mode: .replace, before: d)
        var after = r.data
        Syn.add(&after, "Dopo TEST")
        let u = rec.undone(after)
        XCTAssertEqual(u.items.map(\.title), ["Vecchio TEST", "Dopo TEST"])
        XCTAssertEqual(u.counters["GIO-PS2"], 3)
    }

    func testUndoOfAddition() throws {
        var d = CollectionData.initial()
        Syn.add(&d, "Gioco TEST")
        var p = try plan(#"[{"categoria":"Giochi","sottocategoria":"PS2","titolo":"Gioco TEST","quantita":4},{"categoria":"Vinili","titolo":"Disco TEST"},{"categoria":"Manga","serie":"Serie TEST","volume":1}]"#)
        p.defaultAction = .sum
        for u in p.evaluate(on: d).unknown { p.resolutions[u.id] = .create }
        let r = p.evaluate(on: d)
        XCTAssertEqual(r.data.items[0].quantity, 5)
        let u = ImportPlan.record(r, mode: .add, before: d).undone(r.data)
        XCTAssertEqual(u.items, d.items)
        XCTAssertEqual(u.categories, d.categories)
        XCTAssertEqual(u.series, [])
    }

    func testExportComesBackWithItsCodes() throws {
        var d = CollectionData.initial()
        var watches = Category(name: "Orologi TEST", code: "ORO", subcategories: [Subcategory(name: "Polso", code: "POL")],
                               fields: [FieldDefinition(name: "Cassa", kind: .number), FieldDefinition(name: "Vecchio", kind: .text)])
        d.save(category: watches)
        var it = d.newItem(categoryID: watches.id, subcategoryID: watches.subcategories[0].id)
        it.title = "Orologio TEST"; it.values = [watches.fields[0].id: .number(40), watches.fields[1].id: .text("dato")]
        it.loans = [Loan(person: "Persona TEST", since: Date(timeIntervalSince1970: 1_700_000_000))]
        d.save(it)
        watches.fields.remove(at: 1)
        d.save(category: watches)
        Syn.add(&d, "Gioco TEST")
        let text = String(decoding: try BackupFile(data: d).encoded(), as: UTF8.self)

        // Total: identical collection.
        let t = try plan(text, .replace).evaluate(on: .initial())
        XCTAssertEqual(t.data.items.map(\.code), ["ORO-POL-0001", "GIO-PS2-0001"])
        XCTAssertEqual(t.data.categories, d.categories)

        // A corrected row keeps its original code.
        var fixed = try plan(text, .replace)
        var row = fixed.evaluate(on: .initial()).rows[1].item!
        row.title = "Corretto TEST"; row.code = ""
        fixed.draft.rows[1].override = row
        let f = fixed.evaluate(on: .initial()).data.items[1]
        XCTAssertEqual([f.code, f.title], ["GIO-PS2-0001", "Corretto TEST"])

        // Added to another collection: asks for the category, keeps codes.
        var other = CollectionData.initial()
        Syn.add(&other, "Altro TEST") // GIO-PS2-0001 already taken here
        var p = try plan(text)
        for _ in 0..<2 { for u in p.evaluate(on: other).unknown { p.resolutions[u.id] = .create } }
        let r = p.evaluate(on: other)
        XCTAssertEqual(r.newCount, 2)
        XCTAssertEqual(r.data.items.map(\.code), ["GIO-PS2-0001", "ORO-POL-0001", "GIO-PS2-0002"])
        let w = r.data.items[1]
        XCTAssertEqual(w.loans.count, 1)
        XCTAssertEqual(w.values.count, 2)
        XCTAssertEqual(r.data.hiddenValues(w).map(\.field.name), ["Vecchio"])
        // Again on itself: all already there.
        XCTAssertEqual(try plan(text).evaluate(on: d).duplicateCount, 2)
    }

    func testPromptFollowsConfigurationAndItsExampleImports() throws {
        var d = CollectionData.initial()
        d.save(category: Category(name: "Orologi TEST", code: "ORO", fields: [FieldDefinition(name: "Movimento", kind: .list, options: [ListOption(name: "Quarzo"), ListOption(name: "Automatico")])]))
        let all = PromptBuilder.build(d)
        XCTAssertTrue(all.contains("«Orologi TEST»"))
        XCTAssertTrue(all.contains("\"Movimento\": uno di: Quarzo, Automatico"))
        var l = LotDefaults()
        l.location = "scaffale 2"; l.condition = "Buono"
        let one = PromptBuilder.build(d, category: Presets.manga.id, defaults: l)
        XCTAssertFalse(one.contains("Orologi"))
        XCTAssertLessThan(one.count, all.count)
        for text in [all] + d.categories.map({ PromptBuilder.build(d, category: $0.id, defaults: l) }) {
            let r = try plan(text).evaluate(on: d)
            XCTAssertEqual(r.rows.count, 2)
            XCTAssertEqual(r.unknown, [])
            XCTAssertEqual(r.errorCount, 0)
            XCTAssertEqual(r.verifyCount, 1)
        }
        XCTAssertEqual(try plan(one).evaluate(on: d).data.items.map(\.location), ["scaffale 2", "scaffale 2"])
    }

    func testLargeImportIsFast() throws {
        var d = CollectionData.initial()
        for i in 0..<3000 { Syn.add(&d, "Gioco TEST numero \(i)") }
        let rows = (0..<300).map { #"{"categoria":"Giochi","sottocategoria":"PS2","titolo":"Gioco TEST numero \#($0 * 11)"}"# }.joined(separator: ",")
        let p = try plan("[\(rows)]")
        let start = Date()
        XCTAssertEqual(p.evaluate(on: d).duplicateCount, 273)
        XCTAssertLessThan(Date().timeIntervalSince(start), 4)
    }

    func testAutomaticMatchIsStrict() {
        XCTAssertEqual(Enrichment.sameTitle("Final Fantasy X", "Final Fantasy X (video game)"), 1)
        XCTAssertEqual(Enrichment.sameTitle("Final Fantasy X", "Final Fantasy X-2"), 0)
        XCTAssertEqual(Enrichment.sameTitle("Final Fantasy X", "Final Fantasy 10"), 0.85, accuracy: 0.15)
        XCTAssertGreaterThan(Enrichment.sameTitle("Death Stranding", "Death Stranding: Director's Cut"), 0.8)
        XCTAssertLessThan(Enrichment.sameTitle("Watchmen", "Absolute Watchmen"), 0.72)
    }

    func testVolumeWithoutSeriesGivesNoTitle() {
        var d = CollectionData.initial()
        let q = OnlineQuery(barcode: "9788834906286")
        let json = #"{"briefRecords":[{"codiceIdentificativo":"IT\\ICCU\\TO1\\0035208","isbn":"978-88-349-0628-6","titolo":"6 / Autore TEST","pubblicazione":"Milano : BD, [2021]"}]}"#
        let r = OnlineSource.sbn.parse(Data(json.utf8), query: q)
        XCTAssertEqual(r.first?.volume, 6)
        let c = d.categories.first { $0.features.series }!
        let it = Enrichment.fill(d.newItem(categoryID: c.id), with: r[0], in: &d)
        XCTAssertEqual(it.title, "")
        XCTAssertEqual(it.volume, 6)
    }

    func testBoxesAndCrops() throws {
        let text = #"{"pezzi":[{"categoria":"Giochi","titolo":"Uno TEST","foto":2,"riquadro":[100,200,300,600]},{"categoria":"Giochi","titolo":"Due TEST","foto":1,"riquadro":null},{"categoria":"Giochi","titolo":"Tre TEST","riquadro":[300,200,100,600]},{"categoria":"Manga","serie":"Serie TEST","volume":"1-3","riquadro":[0,0,500,500]}]}"#
        var plan = ImportPlan(draft: try ImportParser.parse(text))
        XCTAssertEqual(plan.draft.photosNeeded, 2)
        let b = try XCTUnwrap(plan.draft.rows[0].raw.box)
        XCTAssertEqual([b.x, b.y, b.width, b.height].map { ($0 * 1000).rounded() }, [100, 200, 200, 400])
        XCTAssertTrue(plan.draft.rows.dropFirst().allSatisfy { $0.raw.box == nil })
        XCTAssertEqual(b.overlap(b), 1, accuracy: 0.0001)
        XCTAssertEqual(b.overlap(CropBox(x: 0.5, y: 0, width: 0.1, height: 0.1)), 0)
        plan.draft.rows[0].crop = "a.jpg"
        var d = plan.evaluate(on: .initial()).data
        XCTAssertEqual(d.items[0].photos, ["a.jpg"])
        // Piece already there: skipped, or updated without losing its cover.
        d.items[0].photos = ["mia.jpg"]
        plan = ImportPlan(draft: try ImportParser.parse(text)) // a second import
        plan.draft.rows[0].crop = "b.jpg"
        XCTAssertEqual(plan.evaluate(on: d).data.items[0].photos, ["mia.jpg"])
        plan.draft.rows[0].action = .update
        XCTAssertEqual(plan.evaluate(on: d).data.items[0].photos, ["mia.jpg", "b.jpg"])
        // "Solo la foto": new cover first, nothing else touched.
        d.items[0].quantity = 3
        d.items[0].location = "Scaffale TEST"
        plan.draft.rows[0].action = .photo
        let r = plan.evaluate(on: d)
        var expected = d.items[0]
        expected.photos = ["b.jpg", "mia.jpg"]
        expected.updatedAt = r.data.items[0].updatedAt
        XCTAssertEqual(r.data.items[0], expected)
        XCTAssertEqual(r.updated, [d.items[0].id])
        plan.draft.rows[0].crop = nil
        XCTAssertTrue(plan.evaluate(on: d).updated.isEmpty)
    }

    func testPromptAsksForBoxesOnlyIfWanted() {
        var l = LotDefaults()
        XCTAssertTrue(PromptBuilder.build(.initial(), defaults: l).contains("riquadro"))
        l.crops = false
        XCTAssertFalse(PromptBuilder.build(.initial(), defaults: l).contains("riquadro"))
    }
}
