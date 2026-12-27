import Foundation

public struct PriceEntry: Codable, Hashable, Sendable {
    public var idProduct: Int
    public var low, trend, avg7, avg30: Double?
    public var lowHolo, trendHolo, avg7Holo, avg30Holo: Double?

    enum CodingKeys: String, CodingKey {
        case idProduct, low, trend, avg7, avg30
        case lowHolo = "low-holo", trendHolo = "trend-holo", avg7Holo = "avg7-holo", avg30Holo = "avg30-holo"
    }

    public init(idProduct: Int, low: Double? = nil, trend: Double? = nil, avg7: Double? = nil, avg30: Double? = nil,
                lowHolo: Double? = nil, trendHolo: Double? = nil, avg7Holo: Double? = nil, avg30Holo: Double? = nil) {
        self.idProduct = idProduct
        self.low = low; self.trend = trend; self.avg7 = avg7; self.avg30 = avg30
        self.lowHolo = lowHolo; self.trendHolo = trendHolo; self.avg7Holo = avg7Holo; self.avg30Holo = avg30Holo
    }

    /// Cardmarket writes 0 when it has no sales to go on, so 0 means "unknown", not "free".
    private func known(_ v: Double?) -> Double? { v.flatMap { $0 > 0 ? $0 : nil } }

    public func market(_ f: Card.Finish) -> Double? {
        let regular = known(trend) ?? known(avg30) ?? known(avg7) ?? known(low)
        guard f == .reverse else { return regular }
        return known(trendHolo) ?? known(avg30Holo) ?? known(avg7Holo) ?? known(lowHolo) ?? regular
    }
    public func lowest(_ f: Card.Finish) -> Double? { known(f == .reverse ? lowHolo : low) }
    public func average30(_ f: Card.Finish) -> Double? { known(f == .reverse ? avg30Holo : avg30) }
    public func average7(_ f: Card.Finish) -> Double? { known(f == .reverse ? avg7Holo : avg7) }
}

public struct PriceGuide: Codable, Sendable {
    public var createdAt: String
    public var priceGuides: [PriceEntry]

    public init(createdAt: String, priceGuides: [PriceEntry]) { self.createdAt = createdAt; self.priceGuides = priceGuides }

    /// "2026-12-26", the day Cardmarket made the file.
    public var day: String { String(createdAt.prefix(10)) }
    public func keeping(_ ids: Set<Int>) -> PriceGuide {
        PriceGuide(createdAt: createdAt, priceGuides: priceGuides.filter { ids.contains($0.idProduct) })
    }
}

public enum PriceError: LocalizedError, Equatable {
    case badStatus(Int), unreadable
    public var errorDescription: String? {
        switch self {
        case .badStatus(let c): "Cardmarket answered with an error (\(c))."
        case .unreadable: "Cardmarket's price file could not be read."
        }
    }
}

public enum PriceService {
    public static let url = URL(string: "https://downloads.s3.cardmarket.com/productCatalog/priceGuide/price_guide_6.json")!

    public static func parse(_ data: Data, keeping ids: Set<Int>) throws -> PriceGuide {
        guard let guide = try? JSONDecoder().decode(PriceGuide.self, from: data), guide.day.count == 10 else { throw PriceError.unreadable }
        let kept = guide.keeping(ids)
        // A file without our cards is a broken file: never replace good prices with it.
        guard ids.isEmpty || kept.priceGuides.count * 2 >= ids.count else { throw PriceError.unreadable }
        return kept
    }

    /// The whole file, for pricing cards that are not in the library yet.
    public static func everything() async throws -> PriceGuide {
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 120))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw PriceError.badStatus(status) }
        guard let guide = try? JSONDecoder().decode(PriceGuide.self, from: data), !guide.priceGuides.isEmpty else { throw PriceError.unreadable }
        return guide
    }

    /// Returns nil when Cardmarket has nothing newer than `etag`.
    public static func fetch(etag: String?, keeping ids: Set<Int>) async throws -> (PriceGuide, String?)? {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        if let etag { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, response) = try await URLSession.shared.data(for: r)
        let http = response as? HTTPURLResponse
        if http?.statusCode == 304 { return nil }
        guard http?.statusCode == 200 else { throw PriceError.badStatus(http?.statusCode ?? 0) }
        return (try parse(data, keeping: ids), http?.value(forHTTPHeaderField: "ETag"))
    }
}

/// One day of prices for the cards in the library.
public struct Snapshot: Codable, Sendable {
    public var day: String
    public var regular: [Int: Double]
    public var reverse: [Int: Double]

    public init(day: String, regular: [Int: Double], reverse: [Int: Double]) { self.day = day; self.regular = regular; self.reverse = reverse }
    public init(_ g: PriceGuide) {
        day = g.day; regular = [:]; reverse = [:]
        for e in g.priceGuides { regular[e.idProduct] = e.market(.regular); reverse[e.idProduct] = e.market(.reverse) }
    }
    public func price(_ id: Int, _ f: Card.Finish) -> Double? { f == .reverse ? reverse[id] : regular[id] }

    /// Adds or replaces that day and keeps the list in date order.
    public static func merge(_ s: Snapshot, into all: [Snapshot]) -> [Snapshot] {
        (all.filter { $0.day != s.day } + [s]).sorted { $0.day < $1.day }
    }
}
