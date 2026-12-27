import CoreGraphics
import Foundation
import Testing
@testable import BinderCore

@Test func answersAreReadThroughChatter() throws {
    let answer = """
    Here you go [9 cards]:
    ```json
    [{"n":1,"name":"Lotad","set":"EX Deoxys","number":"63/107","total":null,"attacks":["Rain Splash"],"finish":"reverse holo","sure":true},
     {"n":2,"empty":true}]
    ```
    Card 1 [the Lotad] was easy.
    """
    let r = try #require(Reading.parse(answer))
    #expect(r.count == 2)
    #expect(r[0].number == "63"); #expect(r[0].total == 107); #expect(r[0].finish == .reverse); #expect(!r[0].empty)
    #expect(r[1].empty)
    #expect(Reading.parse("I can't see any cards.") == nil)
}

func candidate(_ id: String, _ set: String, _ number: String, _ official: Int) -> Candidate {
    Candidate(id: id, name: "Lotad", number: number, setId: String(id.prefix { $0 != "-" }), setName: set, official: official, image: nil)
}

@Test func numberAndSetPickTheRightCard() {
    let r = Reading(n: 1, name: "Lotad", set: "EX Deoxys", number: "063", total: 107)
    var ranked = [candidate("ex8-63", "Deoxys", "63", 107), candidate("ex8-35", "Deoxys", "35", 107), candidate("ex14-55", "Crystal Guardians", "55", 100)]
    for i in ranked.indices { ranked[i].score = Matching.score(ranked[i], r) }
    #expect(ranked[0].score > ranked[1].score); #expect(ranked[1].score > ranked[2].score)
    #expect(Matching.isSure(ranked, r))
    #expect(!Matching.isSure(ranked, Reading(n: 1, name: "Lotad", sure: false)))
    #expect(Matching.plain("Seadra δ") == "seadra")
}

@Test func wrongProductLinksAreReplaced() {
    let products = [Matching.Product(idProduct: 1, name: "Lotad [Rain Splash | Aqua Wave]", idExpansion: 10),
                    Matching.Product(idProduct: 2, name: "Lotad [Bubble]", idExpansion: 11),
                    Matching.Product(idProduct: 3, name: "Lombre [Rain Splash]", idExpansion: 10)]
    let good = Matching.product(for: "Lotad", attacks: ["Bubble"], linked: 2, expansions: [], in: products)
    #expect(good.id == 2); #expect(good.sure)
    let wrong = Matching.product(for: "Lotad", attacks: ["Rain Splash", "Aqua Wave"], linked: 3, expansions: [], in: products)
    #expect(wrong.id == 1); #expect(wrong.sure)
    let vague = Matching.product(for: "Lotad", attacks: [], linked: nil, expansions: [], in: products)
    #expect(!vague.sure)
}

@Test func cardmarketExtrasInNamesAreIgnored() {
    let products = [Matching.Product(idProduct: 1, name: "Seadra δ Delta Species [Smokescreen | Razor Wing]", idExpansion: 10),
                    Matching.Product(idProduct: 2, name: "Seadra δ Delta Species [Ram | Extra Ball]", idExpansion: 10),
                    Matching.Product(idProduct: 3, name: "Regigigas [FB] Lv.50 [Drain Punch]", idExpansion: 20),
                    Matching.Product(idProduct: 4, name: "Regigigas [FB] Lv.50 [Drain Punch]", idExpansion: 21),
                    Matching.Product(idProduct: 5, name: "Yanma Lv.22 [Sonicboom]", idExpansion: 20)]
    #expect(Matching.product(for: "Seadra δ", attacks: ["Ram", "Extra Ball"], linked: 1, expansions: [], in: products).id == 2)
    let inSet = Matching.product(for: "Regigigas FB", attacks: ["Drain Punch"], linked: 5, expansions: [21], in: products)
    #expect(inSet.id == 4); #expect(inSet.sure)
    #expect(Matching.product(for: "Lotad", attacks: [], linked: 5, expansions: [], in: products).id == nil)
}

@Test func demoCardsMakeWayForImports() {
    let demo = Library(cards: [card("d", 1)], pages: [], sets: [], demo: true)
    let mine = Library(cards: [card("m", 2)], pages: [], sets: [])
    #expect(demo.adding(Library(cards: [], pages: [], sets: [])).cards.map(\.key) == ["d"])
    #expect(demo.adding(mine).cards.map(\.key) == ["m"])
    #expect(Library(cards: [card("d", 1)], pages: [], sets: []).adding(mine).cards.map(\.key) == ["d", "m"])
}

@Test func gridIsRebuiltFromAFewCards() throws {
    // A 3 × 3 page on a 1500 × 2000 photo; only four of the cards are seen.
    let size = CGSize(width: 1500, height: 2000)
    func quad(_ column: Int, _ row: Int) -> Quad {
        let x = 90 + Double(column) * 450, y = 100 + Double(row) * 620, w = 420.0, h = 420.0 * 88 / 63
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x / size.width, y: y / size.height) }
        return Quad(tl: p(x, y), tr: p(x + w, y), br: p(x + w, y + h), bl: p(x, y + h))
    }
    let seen = [(0, 0), (2, 0), (1, 1), (0, 2)].map { (quad: quad($0.0, $0.1), confidence: Float(1)) }
    let grid = try #require(CardGrid.fit(seen, layout: PageLayout(columns: 3, rows: 3), imageSize: size))
    #expect(grid.cells.count == 9); #expect(grid.seen.count == 4)
    for (cell, index) in [(5, (2, 1)), (8, (2, 2))] {
        #expect(abs(grid.cells[cell].center.x - quad(index.0, index.1).center.x) < 0.02)
        #expect(abs(grid.cells[cell].center.y - quad(index.0, index.1).center.y) < 0.02)
    }
    #expect(CardGrid.fit([], layout: PageLayout(columns: 3, rows: 3), imageSize: size) == nil)
}

@Test func turningAPhotoGoesClockwise() throws {
    // 40 wide, 20 high, with a red block in the top left.
    let ctx = try #require(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 10, width: 10, height: 10))
    let url = FileManager.default.temporaryDirectory.appending(path: "turn-\(UUID().uuidString).jpg")
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(CardCutter.save(try #require(ctx.makeImage()), to: url, quality: 1))
    let turned = try #require(CardCutter.load(url, turns: 1))
    #expect(turned.width == 20); #expect(turned.height == 40)
    // After a clockwise quarter turn the top left corner is at the top right.
    let pixel = try #require(turned.cropping(to: CGRect(x: 15, y: 4, width: 1, height: 1)))
    let one = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    one.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    let rgba = try #require(one.data).assumingMemoryBound(to: UInt8.self)
    #expect(rgba[0] > 200); #expect(rgba[1] < 60)
}
