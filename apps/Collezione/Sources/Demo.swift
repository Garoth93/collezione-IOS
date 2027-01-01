#if DEBUG
import SwiftUI
import PDFKit
import CollezioneCore

/// Synthetic collection and a fixed screen for screenshots.yml. Debug builds
/// only: `simctl launch <device> com.garoth93.collezione -demo stats`.
@MainActor
enum Demo {
    static var screen: String? { UserDefaults.standard.string(forKey: "demo") }

    static func start(_ model: AppModel) {
        guard let screen else { return }
        let covers = ["#5b4bd6", "#e8604c", "#00897b", "#c58b2a", "#c2185b", "#1f6fd6"].compactMap { model.savePhoto(cover($0)) }
        model.mutate { d in
            d = .initial()
            func add(_ c: Int, _ s: Int, _ title: String, _ price: Double?, _ value: Double?, photo: Int? = nil, status: ItemStatus = .owned, location: String = "Scaffale 1", _ more: (inout Item) -> Void = { _ in }) {
                let cat = d.categories[c]
                var it = d.newItem(categoryID: cat.id, subcategoryID: cat.subcategories[s].id, status: status)
                it.title = title; it.purchasePrice = price; it.estimatedValue = value; it.location = location
                it.condition = d.settings.conditions.dropFirst(photo ?? 1).first?.name
                if let photo { it.photos = [covers[photo % covers.count]] }
                more(&it)
                d.save(it)
            }
            add(0, 0, "Avventura spaziale TEST", 20, 45, photo: 0) { $0.barcode = "4006381333931"; $0.tags = ["preferito"]; $0.notes = "Nota di prova" }
            add(0, 1, "Corse notturne TEST", 15, 12, photo: 1) { $0.loans = [Loan(person: "Persona TEST", since: Date(timeIntervalSinceNow: -864_000))] }
            add(0, 2, "Labirinto TEST con un titolo molto lungo da mandare a capo", 30, 60)
            add(1, 0, "Drago di prova TEST", 5, 90, photo: 3)
            add(2, 0, "Eroe mascherato TEST", 4, 10, photo: 4)
            add(4, 0, "Corpo macchina TEST", 900, 650, photo: 5)
            add(0, 0, "Isola perduta TEST", nil, 35, photo: 2, status: .wish)
            let m = d.categories[3]
            for (n, t, own) in [("Pirati TEST", 20, Array(1...12) + [15]), ("Ninja TEST", 6, Array(1...6))] {
                let s = d.findOrCreateSeries(n, categoryID: m.id, subcategoryID: m.subcategories[0].id, total: t)
                for v in own { add(3, 0, "\(n) \(v)", 4.5, 6, photo: v % 3 == 0 ? nil : v) { $0.seriesID = s; $0.volume = v } }
            }
        }
        let d = model.data
        let game = d.items[0]
        switch screen {
        case "selectlist": model.updateSettings { $0.gridView = false }
        case "list": model.updateSettings { $0.gridView = false }
        case "dark": model.updateSettings { $0.appearance = .dark }
        case "item": model.open(item: game.id)
        case "series": model.tab = .series
        case "volumes": if let s = d.series.first { model.path = [.series(s.id)] }
        case "wishes": model.tab = .wishes
        case "stats": model.tab = .stats
        case "statsdark": model.updateSettings { $0.appearance = .dark }; model.tab = .stats
        case "more": model.tab = .more
        case "editor": model.sheet = .editor(ItemDraft(item: game))
        case "bulk": model.sheet = .bulk(d.series.first?.id)
        case "scan": model.sheet = .scan
        case "search": model.sheet = .search(model.choice)
        case "extract": model.sheet = .extract(nil)
        case "prompt": model.sheet = .prompt
        case "import":
            model.sheet = .importer("""
            Ecco il JSON:
            ```json
            {"pezzi":[
              {"categoria":"Giochi","sottocategoria":"\(d.categories[0].subcategories[0].name)","titolo":"Avventura spaziale TEST"},
              {"categoria":"Manga","serie":"Pirati TEST","volume":13,"titolo":"Pirati TEST 13","da_verificare":"numero poco leggibile"},
              {"categoria":"Orologi TEST","titolo":"Orologio TEST"},
              {"categoria":"Giochi","titolo":null}
            ]}
            ```
            """)
        case "importfoto":
            model.sheet = .importer("""
            {"pezzi":[
              {"categoria":"Giochi","titolo":"Carta dritta TEST","foto":1,"riquadro":[90,110,430,480]},
              {"categoria":"Giochi","titolo":"Carta storta TEST","foto":1,"riquadro":[520,90,940,520]},
              {"categoria":"Giochi","titolo":"Solo dorso TEST","foto":1,"riquadro":null}
            ]}
            """)
        default: break
        }
    }

    /// A table with two covers, one of them tilted.
    static var photo: Data? {
        guard screen == "importfoto" || screen == "crops" else { return nil }
        let size = CGSize(width: 1600, height: 2000), one = cover("#e8604c"), two = cover("#1f6fd6")
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIColor(white: 0.25, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: size))
            one.draw(in: CGRect(x: 160, y: 240, width: 510, height: 714))
            c.cgContext.translateBy(x: 1168, y: 610)
            c.cgContext.rotate(by: 0.2)
            two.draw(in: CGRect(x: -255, y: -357, width: 510, height: 714))
        }.jpegData(compressionQuality: 0.9)
    }

    private static func cover(_ hex: String) -> UIImage {
        let size = CGSize(width: 300, height: 420), t = Tones(hex: hex, dark: false)
        return UIGraphicsImageRenderer(size: size).image { c in
            UIColor(t.accent).setFill(); c.fill(CGRect(origin: .zero, size: size))
            UIColor(t.container).setFill(); c.cgContext.fillEllipse(in: CGRect(x: 60, y: 90, width: 180, height: 180))
            UIColor.white.setFill(); c.fill(CGRect(x: 40, y: 330, width: 220, height: 26))
        }
    }
}

/// The covers cut out of the synthetic photo, whole: the second must be straight.
struct DemoCrops: View {
    @State private var images: [UIImage] = []
    var body: some View {
        VStack(spacing: 16) {
            ForEach(Array(images.enumerated()), id: \.offset) { _, i in
                Image(uiImage: i).resizable().scaledToFit().frame(maxHeight: 330).border(.green, width: 1)
                Text("\(Int(i.size.width))×\(Int(i.size.height))")
            }
        }
        .task {
            let jobs = [CropBox(x: 0.09, y: 0.11, width: 0.34, height: 0.37), CropBox(x: 0.52, y: 0.09, width: 0.42, height: 0.43)].map { CoverCropper.Job(row: UUID(), photo: 1, box: $0) }
            let out = await CoverCropper.run([Demo.photo ?? Data()], jobs)
            images = jobs.compactMap { out.crops[$0.row] }
        }
    }
}

/// First page of the extracted PDF.
struct DemoPDF: View {
    @Environment(AppModel.self) private var model
    @State private var page: UIImage?
    var body: some View {
        Group { if let page { Image(uiImage: page).resizable().scaledToFit().border(.gray) } else { Color.clear } }
            .padding(8)
            .task {
                let d = model.data, all = Extract.columns(d.items, in: d), cols = all.filter { Extract.proposed(.pdf, from: all).contains($0.id) }
                let raw = ExtractPDF.make(Extract.groups(d.items, columns: cols, in: d), summary: Extract.summary(d.items, columns: cols), covers: true)
                page = PDFDocument(data: raw)?.page(at: 0)?.thumbnail(of: CGSize(width: 1190, height: 1684), for: .mediaBox)
            }
    }
}

/// Screens reached by a tap in the app.
struct DemoCover: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    func body(content: Content) -> some View {
        if model.isLoaded, let c = model.data.categories.first {
            switch Demo.screen {
            case "category": CategoryEditorView(category: c)
            case "categories": NavigationStack { CategoriesView() }
            case "field": FieldEditor(field: c.fields[0], category: c, hasData: true) { _ in }
            case "crops": DemoCrops()
            case "pdf": DemoPDF()
            case "filter": FilterView(filter: .constant(model.filter))
            default: content
            }
        } else { content }
    }
}
#endif
