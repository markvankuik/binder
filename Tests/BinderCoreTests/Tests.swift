import Foundation
import Testing
@testable import BinderCore

func card(_ key: String, _ product: Int?, finish: Card.Finish = .regular, flag: Card.Flag? = nil, cardId: String? = nil) -> Card {
    Card(key: key, page: "1", pocket: 1, depth: 0, kind: .tcg, name: key, cardId: cardId, setId: "s", setName: "S", number: "1", setTotal: 2,
         types: [], language: "en", firstEdition: false, finish: finish, productId: product, image: "", photo: "", flag: flag)
}
let guide = PriceGuide(createdAt: "2026-12-26T02:44:40+0100", priceGuides: [
    PriceEntry(idProduct: 1, low: 1, trend: 10, avg30: 8, trendHolo: 50),
    PriceEntry(idProduct: 2, low: 1, trend: 0, avg30: 4, trendHolo: 0),
])
var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources").standardized }

@Test func finishPicksThePriceColumn() {
    let v = Valuer(cards: [card("a", 1), card("b", 1, finish: .reverse)], guide: guide)
    #expect(v.value(v.cards[0]) == 10); #expect(v.value(v.cards[1]) == 50); #expect(v.total == 60)
}
@Test func zeroMeansUnknownNotFree() {
    let v = Valuer(cards: [card("a", 2), card("b", 2, finish: .reverse), card("c", nil)], guide: guide)
    #expect(v.price(v.cards[0]) == 4); #expect(v.price(v.cards[1]) == 4); #expect(v.price(v.cards[2]) == nil); #expect(v.pricedCount == 2)
}
@Test func fakesAreLeftOutUnlessCounted() {
    var v = Valuer(cards: [card("a", 1, flag: .fake)], guide: guide)
    #expect(v.total == 0); #expect(v.price(v.cards[0]) == 10)
    v.edits["a"] = CardEdit(counted: true); #expect(v.total == 10)
}
@Test func manualValueWins() {
    let v = Valuer(cards: [card("a", 1), card("t", nil)], edits: ["a": CardEdit(manualValue: 3), "t": CardEdit(manualValue: 2.5)], guide: guide)
    #expect(v.total == 5.5)
}
@Test func historyUsesOldPricesAndFallsBack() {
    let v = Valuer(cards: [card("a", 1), card("b", 2)], guide: guide)
    #expect(v.total(on: Snapshot(day: "2026-12-01", regular: [1: 6], reverse: [:])) == 10)
}
@Test func snapshotsMergeByDay() {
    let a = Snapshot(day: "2026-12-26", regular: [1: 1], reverse: [:]), b = Snapshot(day: "2026-12-25", regular: [:], reverse: [:])
    let all = Snapshot.merge(Snapshot(day: "2026-12-26", regular: [1: 2], reverse: [:]), into: Snapshot.merge(b, into: [a]))
    #expect(all.map(\.day) == ["2026-12-25", "2026-12-26"]); #expect(all[1].regular[1] == 2)
}
@Test func moversSortAndSkipDuplicates() {
    let v = Valuer(cards: [card("a", 1), card("a2", 1), card("b", 2), card("f", 1, finish: .reverse, flag: .fake)], guide: guide)
    let m = v.movers { $0.productId == 1 ? 8 : 9 }
    #expect(m.map(\.card.key) == ["b", "a"]); #expect(m[0].change == -5); #expect(abs(m[1].percent - 0.25) < 1e-9)
}
@Test func completionIgnoresDuplicatesAndFakes() {
    let s = CardSet(id: "s", name: "S", series: "", release: nil, official: 3, total: 3, cards: ["x", "y", "z"].map { SetCard(id: $0, number: "1", name: $0, image: nil) })
    let v = Valuer(cards: [card("a", 1, cardId: "x"), card("b", 1, cardId: "x"), card("c", 1, flag: .fake, cardId: "y")], guide: guide)
    #expect(v.owned(in: s) == ["x"])
}
@Test func brokenPriceFilesAreRejected() throws {
    #expect(throws: PriceError.unreadable) { try PriceService.parse(Data("<html>".utf8), keeping: [1]) }
    #expect(throws: PriceError.unreadable) { try PriceService.parse(Data(#"{"createdAt":"2026-12-26T00:00:00","priceGuides":[]}"#.utf8), keeping: [1, 2]) }
}
@Test func shippedLibraryIsComplete() throws {
    let lib = try JSONDecoder().decode(Library.self, from: Data(contentsOf: resources.appending(path: "library.json")))
    let g = try JSONDecoder().decode(PriceGuide.self, from: Data(contentsOf: resources.appending(path: "seed-prices.json")))
    let v = Valuer(cards: lib.cards, guide: g), pages = Set(lib.pages.map(\.id)), sets = Set(lib.sets.map(\.id))
    #expect(Set(lib.cards.map(\.key)).count == lib.cards.count)
    #expect(Set(lib.cards.map { "\($0.page)-\($0.pocket)-\($0.depth)" }).count == lib.cards.count)
    for c in lib.cards {
        #expect(pages.contains(c.page))
        #expect(FileManager.default.fileExists(atPath: resources.appending(path: c.image).path), "\(c.key) image")
        #expect(FileManager.default.fileExists(atPath: resources.appending(path: c.photo).path), "\(c.key) photo")
        if c.productId != nil { #expect(v.price(c) != nil, "\(c.key) price") }
        if c.cardId != nil { #expect(sets.contains(c.setId)) }
    }
    #expect(v.total > 0)
}
@Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE"] == "1")) func livePriceFileStillWorks() async throws {
    let lib = try JSONDecoder().decode(Library.self, from: Data(contentsOf: resources.appending(path: "library.json")))
    let ids = Set(lib.cards.compactMap(\.productId))
    let first = try await PriceService.fetch(etag: nil, keeping: ids)
    let (g, etag) = try #require(first)
    #expect(g.priceGuides.count == ids.count)
    #expect(try await PriceService.fetch(etag: etag, keeping: ids) == nil)
}
