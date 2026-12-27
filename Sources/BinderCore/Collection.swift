import Foundation

public struct Mover: Identifiable, Sendable {
    public var card: Card
    public var from, to: Double
    public var id: String { card.key }
    public var change: Double { to - from }
    public var percent: Double { from > 0 ? change / from : 0 }
}

/// Values the library: pure logic, no files or network.
public struct Valuer: Sendable {
    public var cards: [Card]
    public var edits: [String: CardEdit]
    public var prices: [Int: PriceEntry]

    public init(cards: [Card], edits: [String: CardEdit] = [:], guide: PriceGuide) {
        self.cards = cards; self.edits = edits
        prices = Dictionary(guide.priceGuides.map { ($0.idProduct, $0) }, uniquingKeysWith: { a, _ in a })
    }

    public func finish(_ c: Card) -> Card.Finish { edits[c.key]?.finish ?? c.finish }
    public func isCounted(_ c: Card) -> Bool { edits[c.key]?.counted ?? (c.flag != .fake) }
    public func entry(_ c: Card) -> PriceEntry? { c.productId.flatMap { prices[$0] } }
    /// The card's price, whether or not it counts towards the total. nil means unknown.
    public func price(_ c: Card) -> Double? { edits[c.key]?.manualValue ?? entry(c)?.market(finish(c)) }
    /// What the card adds to the total.
    public func value(_ c: Card) -> Double { isCounted(c) ? price(c) ?? 0 : 0 }
    public var total: Double { cards.reduce(0) { $0 + value($1) } }
    public var pricedCount: Int { cards.filter { isCounted($0) && price($0) != nil }.count }

    /// Today's collection at an earlier day's prices, so editing the library never bends the chart.
    public func total(on s: Snapshot) -> Double {
        cards.reduce(0) { $0 + (isCounted($1) ? price($1, on: s) ?? price($1) ?? 0 : 0) }
    }
    public func price(_ c: Card, on s: Snapshot) -> Double? {
        edits[c.key]?.manualValue ?? c.productId.flatMap { s.price($0, finish(c)) }
    }

    /// Largest changes first. Duplicates of one card are listed once.
    public func movers(from baseline: (Card) -> Double?) -> [Mover] {
        var seen = Set<String>()
        return cards.compactMap { c -> Mover? in
            guard isCounted(c), edits[c.key]?.manualValue == nil, let id = c.productId,
                  let to = price(c), let from = baseline(c), abs(to - from) >= 0.01,
                  seen.insert("\(id)-\(finish(c))").inserted else { return nil }
            return Mover(card: c, from: from, to: to)
        }.sorted { abs($0.change) > abs($1.change) }
    }

    /// Catalogue ids you own in a set. Counterfeits do not complete a set.
    public func owned(in set: CardSet) -> Set<String> {
        let ids = Set(set.cards.map(\.id))
        return Set(cards.filter { $0.flag != .fake }.compactMap(\.cardId)).intersection(ids)
    }
}
