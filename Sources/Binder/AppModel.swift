import BinderCore
import SwiftUI

@MainActor @Observable
final class AppModel {
    enum Status: Equatable { case idle, checking, failed(String) }

    private(set) var library: Library
    /// Cards imported in the app, kept with the user's other files.
    private(set) var mine: Library
    private let shipped: Library
    private var guide: PriceGuide
    private(set) var valuer: Valuer
    private(set) var priceDay: String
    private(set) var history: [Snapshot]
    private(set) var status: Status = .idle
    private(set) var lastChecked: Date?
    private var etag: String?
    private let folder: URL
    private var trackedIDs: Set<Int> { Set(library.cards.compactMap(\.productId)) }

    struct SavedPrices: Codable { var etag: String?; var guide: PriceGuide; var tracked: Set<Int>? }

    init() {
        let folder = Assets.userFolder
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func bundled<T: Decodable>(_ name: String) -> T {
            try! JSONDecoder().decode(T.self, from: Data(contentsOf: Assets.url(name)))
        }
        let shipped: Library = bundled("library.json")
        let mine: Library = Self.read(folder.appending(path: "additions.json")) ?? Library(cards: [], pages: [], sets: [])
        let library = shipped.adding(mine)
        self.shipped = shipped; self.mine = mine; self.library = library
        let seed: PriceGuide = bundled("seed-prices.json")
        let saved: SavedPrices? = Self.read(folder.appending(path: "prices.json"))
        // Cards added since the last download are missing from the saved file: use the bundled prices until the next one.
        let usable = saved.flatMap { s in s.guide.day >= seed.day && Set(s.guide.priceGuides.map(\.idProduct)).isSuperset(of: seed.priceGuides.map(\.idProduct)) ? s : nil }
        let guide = usable?.guide ?? seed
        self.guide = guide
        // Ask for the whole file again if some card has never had its price downloaded.
        let ids = Set(library.cards.compactMap(\.productId))
        etag = usable.flatMap { ids.isSubset(of: $0.tracked ?? Set($0.guide.priceGuides.map(\.idProduct))) ? $0.etag : nil }
        valuer = Valuer(cards: library.cards, edits: Self.read(folder.appending(path: "edits.json")) ?? [:], guide: guide)
        priceDay = guide.day
        history = Snapshot.merge(Snapshot(guide), into: Self.read(folder.appending(path: "history.json")) ?? [])
    }

    private static func read<T: Decodable>(_ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(T.self, from: data) { return value }
        // Never overwrite a file we failed to read: set it aside so nothing is lost.
        try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970))"))
        return nil
    }
    private func write(_ value: some Encodable, _ name: String) {
        do { try JSONEncoder().encode(value).write(to: folder.appending(path: name), options: .atomic) }
        catch { status = .failed("Couldn't save your changes: \(error.localizedDescription)") }
    }

    // MARK: Prices

    func refreshIfStale() async {
        if let lastChecked, Date.now.timeIntervalSince(lastChecked) < 1800 { return }
        await refresh()
    }
    func refresh() async {
        guard status != .checking else { return }
        status = .checking
        do {
            let wanted = trackedIDs
            if let (fresh, tag) = try await PriceService.fetch(etag: etag, keeping: wanted) {
                guide = fresh
                // Cards may have been added while this was downloading.
                valuer = Valuer(cards: library.cards, edits: valuer.edits, guide: guide)
                priceDay = guide.day; etag = tag
                history = Snapshot.merge(Snapshot(guide), into: history)
                status = .idle
                write(SavedPrices(etag: tag, guide: guide, tracked: wanted), "prices.json")
            } else { status = .idle }
            write(history, "history.json")
            lastChecked = .now
        } catch {
            let offline = (error as? URLError).map { [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .timedOut, .networkConnectionLost].contains($0.code) } ?? false
            status = .failed(offline ? "No connection to Cardmarket. These are the last saved prices." : "Couldn't update prices. These are the last saved ones.")
            NSLog("Price update failed: %@", String(describing: error))
        }
    }

    // MARK: Imported cards

    /// Adds imported pages, with the prices already downloaded for them.
    func add(_ new: Library, prices: [PriceEntry]) throws {
        var all = mine
        all.cards += new.cards
        all.pages += new.pages
        all.sets += new.sets.filter { s in !all.sets.contains { $0.id == s.id } }
        try save(all)
        let known = Set(guide.priceGuides.map(\.idProduct))
        guide.priceGuides += prices.filter { !known.contains($0.idProduct) }
        reload()
    }

    func removeImported(page: String) {
        var all = mine
        for card in all.cards where card.page == page { try? FileManager.default.removeItem(at: folder.appending(path: card.photo)) }
        all.cards.removeAll { $0.page == page }
        all.pages.removeAll { $0.id == page }
        do { try save(all); reload() } catch { status = .failed("Couldn't save your changes: \(error.localizedDescription)") }
    }

    private func save(_ new: Library) throws {
        try JSONEncoder().encode(new).write(to: folder.appending(path: "additions.json"), options: .atomic)
        mine = new
    }

    private func reload() {
        library = shipped.adding(mine)
        valuer = Valuer(cards: library.cards, edits: valuer.edits, guide: guide)
        history = Snapshot.merge(Snapshot(guide), into: history)
        etag = nil
        lastChecked = nil
        Task { await refresh() }
    }

    var previous: Snapshot? { history.count > 1 ? history[history.count - 2] : nil }
    var totals: [(day: Date, value: Double)] { history.compactMap { s in Day.date(s.day).map { ($0, valuer.total(on: s)) } } }
    func priceHistory(_ c: Card) -> [(day: Date, value: Double)] {
        history.compactMap { s in Day.date(s.day).flatMap { d in valuer.price(c, on: s).map { (d, $0) } } }
    }

    // MARK: Edits

    func edit(_ c: Card, _ change: (inout CardEdit) -> Void) {
        var e = valuer.edits[c.key] ?? CardEdit()
        change(&e)
        valuer.edits[c.key] = e.isEmpty ? nil : e
        write(valuer.edits, "edits.json")
    }

    var toCheck: [Card] { library.cards.filter { $0.flag != nil } }
    func page(_ id: String) -> BinderPage? { library.pages.first { $0.id == id } }
}

enum Day {
    private static let parser: DateFormatter = make("yyyy-MM-dd"), printer: DateFormatter = make("dd-MM-yyyy")
    private static func make(_ f: String) -> DateFormatter {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = f; return d
    }
    static func date(_ s: String) -> Date? { parser.date(from: s) }
    static func label(_ s: String?) -> String? { s.map { v in date(v).map(printer.string) ?? v } }
    static func label(_ d: Date) -> String { printer.string(from: d) }
}

extension Double {
    var euro: String { formatted(.currency(code: "EUR").locale(Locale(identifier: "en_IE"))) }
    var signedEuro: String { formatted(.currency(code: "EUR").locale(Locale(identifier: "en_IE")).sign(strategy: .always(showZero: false))) }
    var signedPercent: String { formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(Locale(identifier: "en_IE"))) }
}
