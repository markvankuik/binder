import BinderCore
import SwiftUI

@MainActor @Observable
final class AppModel {
    enum Status: Equatable { case idle, checking, failed(String) }

    let library: Library
    private(set) var valuer: Valuer
    private(set) var priceDay: String
    private(set) var history: [Snapshot]
    private(set) var status: Status = .idle
    private(set) var lastChecked: Date?
    private var etag: String?
    private let folder: URL
    private let trackedIDs: Set<Int>

    struct SavedPrices: Codable { var etag: String?; var guide: PriceGuide }

    init() {
        folder = Launch.value("DATA").map { URL(fileURLWithPath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Binder")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func bundled<T: Decodable>(_ name: String) -> T {
            try! JSONDecoder().decode(T.self, from: Data(contentsOf: Assets.url(name)))
        }
        library = bundled("library.json")
        let ids = Set(library.cards.compactMap(\.productId))
        trackedIDs = ids
        let seed: PriceGuide = bundled("seed-prices.json")
        let saved: SavedPrices? = Self.read(folder.appending(path: "prices.json"))
        // Cards added since the last download are missing from the saved file: use the bundled prices until the next one.
        let usable = saved.flatMap { s in s.guide.day >= seed.day && Set(s.guide.priceGuides.map(\.idProduct)).isSuperset(of: seed.priceGuides.map(\.idProduct)) ? s : nil }
        let guide = usable?.guide ?? seed
        etag = usable?.etag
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
            if let (guide, tag) = try await PriceService.fetch(etag: etag, keeping: trackedIDs) {
                valuer = Valuer(cards: library.cards, edits: valuer.edits, guide: guide)
                priceDay = guide.day; etag = tag
                history = Snapshot.merge(Snapshot(guide), into: history)
                status = .idle
                write(SavedPrices(etag: tag, guide: guide), "prices.json")
            } else { status = .idle }
            write(history, "history.json")
            lastChecked = .now
        } catch {
            let offline = (error as? URLError).map { [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .timedOut, .networkConnectionLost].contains($0.code) } ?? false
            status = .failed(offline ? "No connection to Cardmarket. These are the last saved prices." : "Couldn't update prices. These are the last saved ones.")
            NSLog("Price update failed: %@", String(describing: error))
        }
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
