import Foundation

public struct Card: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case tcg, topps, facedown }
    public enum Finish: String, Codable, CaseIterable, Sendable { case regular, reverse }
    /// fake: left out of the total. noprice: no market price exists. check: worth a second look.
    public enum Flag: String, Codable, Sendable { case fake, noprice, check }

    public var key: String
    public var page: String
    public var pocket: Int
    public var depth: Int
    public var kind: Kind
    public var name: String
    public var cardId: String?
    public var setId: String
    public var setName: String
    public var number: String
    public var setTotal: Int?
    public var rarity: String?
    public var illustrator: String?
    public var types: [String]
    public var category: String?
    public var release: String?
    public var language: String
    public var firstEdition: Bool
    public var finish: Finish
    public var productId: Int?
    public var image: String
    public var photo: String
    public var flag: Flag?
    public var note: String?

    public var id: String { key }
    public var numberLabel: String {
        guard !number.isEmpty else { return "" }
        return setTotal.map { "\(number)/\($0)" } ?? number
    }
}

public struct BinderPage: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var binder: String
    public var number: Int
    public var pockets: Int
    /// Pockets across; left out for the usual 3 (2 on a page of four).
    public var columns: Int?

    public init(id: String, binder: String, number: Int, pockets: Int, columns: Int? = nil) {
        self.id = id; self.binder = binder; self.number = number; self.pockets = pockets; self.columns = columns
    }
    public var across: Int { columns ?? (pockets == 4 ? 2 : pockets == 1 ? 1 : 3) }
}

public struct SetCard: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var number: String
    public var name: String
    public var image: String?
}

public struct CardSet: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var series: String
    public var release: String?
    public var official: Int
    public var total: Int
    public var cards: [SetCard]
}

public struct Library: Codable, Sendable {
    public var cards: [Card]
    public var pages: [BinderPage]
    public var sets: [CardSet]
    /// Set on the sample library in the repository: it is hidden once you add your own cards.
    public var demo: Bool?

    public init(cards: [Card], pages: [BinderPage], sets: [CardSet], demo: Bool? = nil) {
        self.cards = cards; self.pages = pages; self.sets = sets; self.demo = demo
    }
}

/// What the user changed in the app, stored apart from the library so rebuilding the library keeps it.
public struct CardEdit: Codable, Hashable, Sendable {
    public var finish: Card.Finish?
    public var manualValue: Double?
    /// nil follows the default: counterfeits are left out, everything else counts.
    public var counted: Bool?
    public init(finish: Card.Finish? = nil, manualValue: Double? = nil, counted: Bool? = nil) {
        self.finish = finish; self.manualValue = manualValue; self.counted = counted
    }
    public var isEmpty: Bool { finish == nil && manualValue == nil && counted == nil }
}
