import Foundation

/// What an assistant read off one card picture.
public struct Reading: Equatable, Sendable {
    public var n: Int
    public var empty: Bool
    public var name: String
    public var set: String?
    public var number: String?
    public var total: Int?
    public var attacks: [String]
    public var language: String
    public var finish: Card.Finish
    public var firstEdition: Bool
    public var sure: Bool

    public init(n: Int, empty: Bool = false, name: String = "", set: String? = nil, number: String? = nil, total: Int? = nil,
                attacks: [String] = [], language: String = "en", finish: Card.Finish = .regular, firstEdition: Bool = false, sure: Bool = true) {
        self.n = n; self.empty = empty; self.name = name; self.set = set; self.number = number; self.total = total
        self.attacks = attacks; self.language = language; self.finish = finish; self.firstEdition = firstEdition; self.sure = sure
    }

    public static func prompt(count: Int, asFiles: Bool) -> String {
        let what = asFiles
            ? "The files card-1.jpg to card-\(count).jpg in this folder are photos of single Pokémon cards, one per binder pocket. Look at each one and identify it."
            : "This picture shows \(count) photos of Pokémon cards, each with its number above it. They are binder pockets. Identify each one."
        return """
        \(what) Reply with only a JSON array, one object per card, in number order:
        {"n":1,"name":"English card name","set":"set name","number":"collector number as printed","total":102,"attacks":["attack or power names"],"language":"en","finish":"regular or reverse","firstEdition":false,"sure":true}
        For an empty pocket or a card back use {"n":1,"empty":true}. "finish" is "reverse" only for a reverse holo. Use null for anything you cannot read and never invent a number. Set "sure" to false if you are not certain which set it is from.
        """
    }

    /// Picks the list out of an answer, which may have words or code fences around it.
    public static func parse(_ answer: String) -> [Reading]? {
        guard let start = answer.range(of: #"\[\s*\{"#, options: .regularExpression)?.lowerBound else { return nil }
        var end = answer.endIndex
        while let close = answer[start..<end].lastIndex(of: "]") {
            if let list = try? JSONSerialization.jsonObject(with: Data(answer[start...close].utf8)) as? [[String: Any]] {
                return list.enumerated().map { Reading(row: $1, position: $0 + 1) }
            }
            end = close
        }
        return nil
    }

    private init(row: [String: Any], position: Int) {
        func text(_ key: String) -> String? {
            let value = (row[key] as? String) ?? (row[key] as? NSNumber)?.stringValue
            return value.flatMap { $0.isEmpty || $0.lowercased() == "null" ? nil : $0 }
        }
        // "64/100" carries both the number and the size of the set.
        let parts = text("number")?.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        self.init(n: text("n").flatMap(Int.init) ?? position, empty: row["empty"] as? Bool ?? (text("name") == nil), name: text("name") ?? "",
                  set: text("set"), number: parts.first, total: text("total").flatMap(Int.init) ?? (parts.count > 1 ? Int(parts[1]) : nil),
                  attacks: (row["attacks"] as? [Any])?.compactMap { $0 as? String } ?? [], language: text("language") ?? "en",
                  finish: text("finish")?.lowercased().contains("reverse") == true ? .reverse : .regular,
                  firstEdition: row["firstEdition"] as? Bool ?? false, sure: row["sure"] as? Bool ?? true)
    }
}

/// A card from the database that could be the one in the picture.
public struct Candidate: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var number: String
    public var setId: String
    public var setName: String
    public var official: Int
    public var image: String?
    public var attacks: [String] = []
    public var score: Double = 0

    public var label: String { "\(name), \(setName) \(number)/\(official)" }
}

public enum Matching {
    /// Letters and digits only, so "Seadra δ" meets "Seadra" and "EX Deoxys" meets "Deoxys".
    public static func plain(_ s: String) -> String {
        String(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "δ", with: "").replacingOccurrences(of: "☆", with: "")
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
    static func plainSet(_ s: String) -> String {
        var t = plain(s)
        for prefix in ["pokemontcg", "pokemon", "ex", "diamondpearl", "swordshield", "scarletviolet", "sunmoon"] where t.count > prefix.count && t.hasPrefix(prefix) { t.removeFirst(prefix.count) }
        return t
    }
    static func plainNumber(_ s: String) -> String {
        let t = plain(s).drop { $0 == "0" }
        return String(t)
    }

    /// How well a database card fits what was read, before looking at its attacks.
    public static func score(_ c: Candidate, _ r: Reading) -> Double {
        var score = 0.0
        if let n = r.number, plainNumber(n) == plainNumber(c.number) { score += 4 }
        if let t = r.total, t == c.official { score += 3 }
        if let s = r.set, plainSet(s) == plainSet(c.setName) { score += 4 }
        if c.image != nil { score += 0.25 }
        return score
    }

    /// Up to 5 points for attack names that agree.
    public static func attackScore(_ found: [String], _ read: [String]) -> Double {
        let a = Set(found.map(plain)), b = Set(read.map(plain))
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        return 5 * Double(a.intersection(b).count) / Double(max(a.count, b.count))
    }

    /// Certain enough to add without a second look: a clear winner the assistant was sure about.
    public static func isSure(_ ranked: [Candidate], _ r: Reading) -> Bool {
        guard let best = ranked.first, r.sure, best.score >= 8 else { return false }
        return ranked.count < 2 || best.score - ranked[1].score >= 2
    }

    public struct Product: Decodable, Sendable {
        public var idProduct: Int
        public var name: String
        public var idExpansion: Int?
        public init(idProduct: Int, name: String, idExpansion: Int? = nil) { self.idProduct = idProduct; self.name = name; self.idExpansion = idExpansion }
        /// Cardmarket writes attacks last, after extras: "Regigigas [FB] Lv.50 [Drain Punch | Rainbow Lariat]".
        private var parts: (name: String, attacks: String) {
            guard name.hasSuffix("]"), let open = name.lastIndex(of: "[") else { return (name, "") }
            return (String(name[..<open]), String(name[name.index(after: open)...].dropLast()))
        }
        var card: String {
            plain(parts.name.replacingOccurrences(of: #"(?i)\s+(lv\.\s*[0-9X]+|delta species)"#, with: "", options: .regularExpression))
        }
        var attacks: Set<String> { Set(parts.attacks.split(separator: "|").map { plain(String($0)) }) }
    }

    /// The Cardmarket product for a card. The database's own link is checked against name and attacks, because it is sometimes wrong.
    /// `expansions` are Cardmarket's numbers for the card's set. `sure` is false when the choice deserves a look.
    public static func product(for name: String, attacks: [String], linked: Int?, expansions: Set<Int>, in products: [Product]) -> (id: Int?, sure: Bool) {
        let wanted = plain(name), moves = Set(attacks.map(plain))
        let fits = products.filter { $0.card == wanted && (moves.isEmpty || $0.attacks.isEmpty || !$0.attacks.isDisjoint(with: moves)) }
        let inSet = fits.filter { $0.idExpansion.map(expansions.contains) == true }
        if !inSet.isEmpty {
            if let linked, inSet.contains(where: { $0.idProduct == linked }) { return (linked, true) }
            // The one whose attacks agree best; more than one of those is a guess.
            let agree = inSet.filter { $0.attacks == moves }
            let best = agree.isEmpty ? inSet : agree
            return (best[0].idProduct, best.count == 1)
        }
        if let linked, fits.contains(where: { $0.idProduct == linked }) { return (linked, expansions.isEmpty) }
        guard let first = fits.first else { return (nil, false) }
        return (first.idProduct, fits.count == 1 && !moves.isEmpty && expansions.isEmpty)
    }
}

extension Library {
    /// The shipped library plus what the user imported. A demo library makes way for real cards.
    public func adding(_ mine: Library) -> Library {
        var all = demo == true && !mine.cards.isEmpty ? Library(cards: [], pages: [], sets: []) : self
        all.cards += mine.cards
        all.pages += mine.pages
        all.sets += mine.sets.filter { s in !all.sets.contains { $0.id == s.id } }
        return all
    }
}
