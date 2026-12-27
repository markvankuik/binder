import Foundation

/// Looks cards up online: TCGdex for what a card is, Cardmarket's product list for what it is sold as.
public actor CardDatabase {
    public struct Failure: LocalizedError {
        public var errorDescription: String? { "Couldn't reach the card database. Check your connection and try again." }
    }
    struct SetSummary: Decodable {
        struct Count: Decodable { var official: Int; var total: Int }
        var id, name: String
        var cardCount: Count
    }
    struct Brief: Decodable { var id, localId, name: String; var image: String? }
    struct Detail: Decodable {
        struct Named: Decodable { var name: String? }
        struct SetRef: Decodable { var id: String }
        struct Market: Decodable { var idProduct: Int? }
        struct Pricing: Decodable { var cardmarket: Market? }
        struct Third: Decodable { var cardmarket: Int? }
        struct Variant: Decodable { var thirdParty: Third? }
        var id, localId, name: String
        var image, rarity, illustrator, category: String?
        var types: [String]?
        var attacks, abilities: [Named]?
        var set: SetRef
        var pricing: Pricing?
        var variants_detailed: [Variant]?
        var moves: [String] { ((abilities ?? []) + (attacks ?? [])).compactMap(\.name) }
        var productId: Int? { pricing?.cardmarket?.idProduct ?? variants_detailed?.compactMap { $0.thirdParty?.cardmarket }.first }
    }
    struct SetDetail: Decodable {
        struct Series: Decodable { var name: String }
        var id, name: String
        var releaseDate: String?
        var serie: Series
        var cardCount: SetSummary.Count
        var cards: [Brief]
    }

    private let api = URL(string: "https://api.tcgdex.net/v2/en")!
    private let cache: URL
    private var summaries: [String: SetSummary] = [:]
    private var details: [String: Detail] = [:]
    private var setDetails: [String: SetDetail] = [:]
    private var products: [Matching.Product] = []
    private var known: [String: Set<Int>] = [:]

    /// `cache` keeps Cardmarket's product list for a week.
    public init(cache: URL) { self.cache = cache }

    private func data(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url); request.timeoutInterval = 60
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure() }
        return data
    }
    private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        var url = api.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        do { return try JSONDecoder().decode(T.self, from: try await data(url)) }
        catch { throw Failure() }
    }

    private func allSets() async throws -> [String: SetSummary] {
        if summaries.isEmpty {
            let list: [SetSummary] = try await get("sets")
            summaries = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        return summaries
    }
    private func detail(_ id: String) async throws -> Detail {
        if let hit = details[id] { return hit }
        let d: Detail = try await get("cards/\(id)")
        details[id] = d
        return d
    }

    private func candidates(named name: String) async throws -> [Candidate] {
        let sets = try await allSets()
        // Search on the first word and compare here: "Seadra" must also turn up "Seadra δ", and "Charizard ex" also "Charizard-EX".
        let word = name.split { $0 == " " || $0 == "-" }.first.map(String.init) ?? name
        let near: [Brief] = try await get("cards", [URLQueryItem(name: "name", value: "like:\(word)")])
        let found = near.filter { Matching.plain($0.name) == Matching.plain(name) }
        return found.compactMap { b in
            let setId = b.id.hasSuffix("-\(b.localId)") ? String(b.id.dropLast(b.localId.count + 1)) : b.id
            // Cards from the phone game are not paper cards.
            guard let set = sets[setId], b.image?.contains("/tcgp/") != true else { return nil }
            return Candidate(id: b.id, name: b.name, number: b.localId, setId: setId, setName: set.name, official: set.cardCount.official, image: b.image)
        }
    }

    /// The likeliest cards for a reading, best first.
    public func matches(_ reading: Reading) async throws -> [Candidate] {
        var all = try await candidates(named: reading.name)
        for i in all.indices { all[i].score = Matching.score(all[i], reading) }
        var best = Array(all.sorted { ($0.score, $1.id) > ($1.score, $0.id) }.prefix(10))
        for i in best.indices {
            // One card the database can't describe shouldn't stop the whole page.
            best[i].attacks = (try? await detail(best[i].id))?.moves ?? []
            best[i].score += Matching.attackScore(best[i].attacks, reading.attacks)
        }
        return best.sorted { ($0.score, $1.id) > ($1.score, $0.id) }
    }

    /// Search by hand, for when the assistant got it wrong.
    public func search(name: String, number: String) async throws -> [Candidate] {
        let all = try await candidates(named: name)
        let wanted = Matching.plainNumber(number)
        return all.filter { wanted.isEmpty || Matching.plainNumber($0.number) == wanted }.sorted { $0.setName < $1.setName }
    }

    private func loadProducts() async throws -> [Matching.Product] {
        if !products.isEmpty { return products }
        struct File: Decodable { var products: [Matching.Product] }
        let saved = cache.appending(path: "products.json")
        let age = (try? saved.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { Date.now.timeIntervalSince($0) } ?? .infinity
        if age < 7 * 86400, let file = try? JSONDecoder().decode(File.self, from: Data(contentsOf: saved)) { products = file.products; return products }
        let fresh = try await data(URL(string: "https://downloads.s3.cardmarket.com/productCatalog/productList/products_singles_6.json")!)
        guard let file = try? JSONDecoder().decode(File.self, from: fresh) else { throw Failure() }
        try? fresh.write(to: saved, options: .atomic)
        products = file.products
        return products
    }

    /// Which Cardmarket expansion a set is, going by where a handful of its other cards are sold.
    private func expansions(of set: CardSet) async throws -> Set<Int> {
        if let hit = known[set.id] { return hit }
        let products = try await loadProducts()
        var votes: [Int: Int] = [:]
        for i in stride(from: 0, to: set.cards.count, by: max(1, set.cards.count / 8)) {
            guard let d = try? await detail(set.cards[i].id), let id = d.productId, !d.moves.isEmpty,
                  let p = products.first(where: { $0.idProduct == id }), let expansion = p.idExpansion,
                  Matching.product(for: d.name, attacks: d.moves, linked: id, expansions: [], in: [p]).id == id else { continue }
            votes[expansion, default: 0] += 1
        }
        let found = Set(votes.max { $0.value < $1.value }.map { [$0.key] } ?? [])
        known[set.id] = found
        return found
    }

    /// Everything needed to put the chosen card in a binder.
    public func card(for candidate: Candidate, reading: Reading, key: String) async throws -> (card: Card, priceSure: Bool) {
        let d = try await detail(candidate.id), set = try await set(candidate.setId), products = try await loadProducts()
        let product = Matching.product(for: d.name, attacks: d.moves, linked: d.productId, expansions: try await expansions(of: set), in: products)
        let card = Card(key: key, page: "", pocket: 0, depth: 0, kind: .tcg, name: d.name, cardId: d.id, setId: set.id, setName: set.name,
                        number: d.localId, setTotal: set.official, rarity: d.rarity, illustrator: d.illustrator, types: d.types ?? [], category: d.category,
                        release: set.release, language: reading.language, firstEdition: reading.firstEdition, finish: reading.finish,
                        productId: product.id, image: "cards/\(d.id).webp", photo: "photos/\(key).jpg", flag: product.id == nil ? .noprice : nil)
        return (card, product.sure)
    }

    /// The set with its full card list, for set completion.
    public func set(_ id: String) async throws -> CardSet {
        let s: SetDetail
        if let hit = setDetails[id] { s = hit } else { s = try await get("sets/\(id)"); setDetails[id] = s }
        return CardSet(id: s.id, name: s.name, series: s.serie.name, release: s.releaseDate, official: s.cardCount.official, total: s.cardCount.total,
                       cards: s.cards.map { SetCard(id: $0.id, number: $0.localId, name: $0.name, image: $0.image) })
    }

    /// The catalogue picture, when the database has one.
    public func picture(_ candidate: Candidate) async -> Data? {
        guard let base = candidate.image, let url = URL(string: base + "/high.webp") else { return nil }
        return try? await data(url)
    }
}
