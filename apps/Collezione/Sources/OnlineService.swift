import UIKit
import CollezioneCore

/// Network for the online sources: generic client name, no personal data,
/// only the text or the code searched. Requests to a source are spaced.
actor OnlineClient {
    static let shared = OnlineClient()
    private var nextSlot: [OnlineSource: Date] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        c.httpAdditionalHeaders = ["User-Agent": "Collezione/1.0 (iOS app)", "Accept": "application/json,image/*;q=0.9,*/*;q=0.8"]
        return URLSession(configuration: c)
    }()

    enum Failure: Error, LocalizedError {
        case offline, busy, answer(Int)
        var errorDescription: String? {
            switch self {
            case .offline: return "nessuna connessione"
            case .busy: return "troppe richieste, riprova tra un minuto"
            case .answer(let c): return "il sito ha risposto con l'errore \(c)"
            }
        }
    }

    /// nil = nothing found (404).
    func get(_ r: OnlineRequest, source: OnlineSource) async throws -> Data? {
        let now = Date()
        let start = max(now, nextSlot[source] ?? now)
        nextSlot[source] = start.addingTimeInterval(source.pause)
        if start > now { try await Task.sleep(for: .seconds(start.timeIntervalSince(now))) }
        var q = URLRequest(url: r.url)
        if let b = r.body {
            q.httpMethod = "POST"
            q.httpBody = b
            q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, answer): (Data, URLResponse)
        do { (data, answer) = try await session.data(for: q) } catch let e as URLError where e.code != .cancelled { throw Failure.offline }
        let code = (answer as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200..<300: return data
        case 400, 404: return nil
        case 429, 503: throw Failure.busy
        default: throw Failure.answer(code)
        }
    }

    func image(_ s: String?) async -> UIImage? {
        guard let s, let u = URL(string: s.replacingOccurrences(of: "http://", with: "https://")),
              let (d, a) = try? await session.data(from: u), (a as? HTTPURLResponse)?.statusCode ?? 0 < 300,
              let img = UIImage(data: d), img.size.width > 60 else { return nil }
        return img
    }
}

enum Online {
    struct Answer {
        var results: [OnlineResult] = []
        var error: String?
    }

    static func search(_ source: OnlineSource, _ q: OnlineQuery) async -> Answer {
        guard let r = source.request(q) else { return Answer() }
        do {
            guard let d = try await OnlineClient.shared.get(r, source: source) else { return Answer() }
            return Answer(results: source.parse(d, query: q))
        } catch is CancellationError { return Answer() } catch {
            return Answer(error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    static func detailed(_ r: OnlineResult) async -> OnlineResult {
        var out = r
        for q in r.source.detailRequests(r) {
            if let d = try? await OnlineClient.shared.get(q, source: r.source) { out = r.source.parseDetail(d, for: out) }
            if out.coverURL != nil || r.source == .sbn { break }
        }
        return out
    }

    struct Completion {
        var results: [OnlineResult] = []
        var cover: UIImage?
        var error: String?
    }

    /// Asks the sources of the category, one after the other, until the
    /// piece has a cover and no field left to fill. Takes only sure matches.
    static func complete(_ item: Item, in data: CollectionData, needsCover: Bool) async -> Completion {
        var out = Completion(), work = data, it = item
        guard let c = data.category(item.categoryID) else { return out }
        for s in c.sources(for: item.subcategoryID) {
            if Task.isCancelled { break }
            let open = c.activeFields(for: it.subcategoryID).contains { $0.onlineKey != nil && (it.values[$0.id]?.isEmpty ?? true) }
            if !it.title.isEmpty, !(needsCover && out.cover == nil), !open { break }
            var q = OnlineQuery(item: it, in: work)
            if !s.supportsBarcode, q.text.isEmpty, q.number.isEmpty { continue }
            var a = await search(s, q)
            // The code is unknown to the source: try by title.
            if Enrichment.best(a.results, for: q) == nil, !q.barcode.isEmpty, !q.text.isEmpty, a.error == nil {
                q.barcode = ""
                a = await search(s, q)
            }
            out.error = out.error ?? a.error
            guard let hit = Enrichment.best(a.results, for: q) else { continue }
            let r = await detailed(hit)
            out.results.append(r)
            it = Enrichment.fill(it, with: r, in: &work)
            if needsCover, out.cover == nil { out.cover = await OnlineClient.shared.image(r.cover(for: it.volume)) }
        }
        return out
    }
}

/// Looks for covers and missing data after an import, one piece at a time.
/// Fills only what is empty.
@MainActor
@Observable
final class EnrichmentService {
    static let shared = EnrichmentService()
    private(set) var queue: [UUID] = []
    private(set) var total = 0
    private(set) var found = 0
    private(set) var stoppedOffline = false
    var isRunning: Bool { task != nil }
    var done: Int { total - queue.count }
    private var task: Task<Void, Never>?

    var waiting: [UUID] { AppModel.shared.data.items.filter { Enrichment.needsWork($0, in: AppModel.shared.data) }.map(\.id) }

    func add(_ ids: [UUID]) {
        let data = AppModel.shared.data, have = Set(queue)
        let new = ids.filter { id in !have.contains(id) && data.item(id).map { Enrichment.needsWork($0, in: data) } ?? false }
        guard !new.isEmpty else { return }
        if task == nil { total = 0; found = 0 }
        queue += new
        total += new.count
        stoppedOffline = false
        if task == nil { task = Task { await run() } }
    }

    func stop() {
        task?.cancel()
        task = nil
        queue = []
        total = 0
    }

    private func run() async {
        var offline = 0
        while let id = queue.first, !Task.isCancelled {
            let model = AppModel.shared, snapshot = model.data
            if let it = snapshot.item(id) {
                let c = await Online.complete(it, in: snapshot, needsCover: it.photos.isEmpty)
                if Task.isCancelled { return }
                offline = c.error == OnlineClient.Failure.offline.errorDescription && c.results.isEmpty ? offline + 1 : 0
                if apply(c, to: id) { found += 1 }
                if offline >= 3 { stoppedOffline = true; break }
            }
            if !queue.isEmpty { queue.removeFirst() }
        }
        if Task.isCancelled { return }
        if stoppedOffline {
            AppModel.shared.show("Ricerca copertine ferma: niente rete", icon: "wifi.slash", style: .info)
        } else if total > 0 {
            AppModel.shared.show("Pezzi completati: \(found) su \(total)", icon: "sparkles")
        }
        queue = []
        total = 0
        task = nil
    }

    /// Works on the piece as it is now: it may have changed meanwhile.
    private func apply(_ c: Online.Completion, to id: UUID) -> Bool {
        let model = AppModel.shared
        guard let now = model.data.item(id), !c.results.isEmpty else { return false }
        let photo = now.photos.isEmpty ? c.cover.flatMap { model.savePhoto($0) } : nil
        var changed = false
        model.mutate { d in
            var it = now
            for r in c.results { it = Enrichment.fill(it, with: r, in: &d) }
            if let photo { it.photos = [photo] }
            changed = it != now
            d.save(it)
        }
        return changed
    }
}
