import AppKit
import BinderCore

/// One go at turning photos of binder pages into cards. Lives as long as the window, so switching screens keeps it.
@MainActor @Observable
final class ImportSession {
    enum Stage { case choose, adjust, identify, review }
    struct Photo: Identifiable {
        let id = UUID()
        let url: URL
        var preview: CGImage
        var grid: CardGrid
        /// Quarter turns clockwise, for pages photographed sideways.
        var turns = 0
        var read = false
    }
    struct Pocket: Identifiable {
        let id: String
        let photo: UUID
        let number: Int
        let crop: CGImage
        var reading: Reading?
        var choices: [Candidate] = []
        var chosen: Candidate?
        var card: Card?
        var include = false
        var sure = false
    }

    var stage = Stage.choose
    var binder = "My binder"
    private(set) var layout = PageLayout(columns: 3, rows: 3)
    var method = Assistant.available.first ?? .paste
    private(set) var photos: [Photo] = []
    private(set) var pockets: [Pocket] = []
    private(set) var busy: String?
    var problem: String?

    private var database: CardDatabase?
    private var guide: PriceGuide?
    private var prices: [Int: PriceEntry] = [:]
    private var work: Task<Void, Never>?

    func stop() { work?.cancel() }
    func reset() {
        stop()
        stage = .choose; photos = []; pockets = []; busy = nil; problem = nil
    }

    // MARK: Photos

    func add(_ urls: [URL]) async {
        problem = nil
        let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var unreadable = 0
        for (i, url) in sorted.enumerated() {
            busy = "Finding the cards in photo \(i + 1) of \(sorted.count)…"
            let layout = layout
            let found = await Task.detached(priority: .userInitiated) { () -> (CGImage, CardGrid)? in
                guard let image = CardCutter.load(url), let preview = CardCutter.load(url, maxSide: 1400) else { return nil }
                return (preview, CardCutter.detect(in: image, layout: layout))
            }.value
            if let found { photos.append(Photo(url: url, preview: found.0, grid: found.1)) } else { unreadable += 1 }
        }
        busy = nil
        if unreadable > 0 { problem = unreadable == 1 ? "One file isn't a picture I can open." : "\(unreadable) files aren't pictures I can open." }
        if !photos.isEmpty { stage = .adjust }
    }

    func setLayout(_ new: PageLayout) async {
        guard new != layout else { return }
        layout = new
        let urls = photos.map(\.url)
        photos = []
        if !urls.isEmpty { await add(urls) }
    }

    func findAgain(_ id: UUID) async {
        guard let i = photos.firstIndex(where: { $0.id == id }) else { return }
        let url = photos[i].url, layout = layout, turns = photos[i].turns
        let grid = await Task.detached { CardCutter.load(url, turns: turns).map { CardCutter.detect(in: $0, layout: layout) } }.value
        if let grid, let i = photos.firstIndex(where: { $0.id == id }) { photos[i].grid = grid }
    }

    func rotate(_ id: UUID) async {
        guard let i = photos.firstIndex(where: { $0.id == id }) else { return }
        let url = photos[i].url, layout = layout, turns = (photos[i].turns + 1) % 4
        let found = await Task.detached { () -> (CGImage, CardGrid)? in
            guard let image = CardCutter.load(url, turns: turns), let preview = CardCutter.load(url, maxSide: 1400, turns: turns) else { return nil }
            return (preview, CardCutter.detect(in: image, layout: layout))
        }.value
        guard let found, let i = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[i].turns = turns; photos[i].preview = found.0; photos[i].grid = found.1
    }

    /// Moving a corner of the page places every card from the grid again.
    func move(corner: Int, of id: UUID, to point: CGPoint) {
        guard let i = photos.firstIndex(where: { $0.id == id }) else { return }
        let p = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        switch corner {
        case 0: photos[i].grid.outer.tl = p
        case 1: photos[i].grid.outer.tr = p
        case 2: photos[i].grid.outer.br = p
        default: photos[i].grid.outer.bl = p
        }
        photos[i].grid.seen = [:]
    }

    func remove(photo id: UUID) {
        photos.removeAll { $0.id == id }
        if photos.isEmpty { stage = .choose }
    }

    func cut() async {
        busy = "Cutting out the cards…"
        pockets = []
        for photo in photos {
            let url = photo.url, grid = photo.grid, turns = photo.turns
            let crops = await Task.detached(priority: .userInitiated) { () -> [CGImage] in
                guard let image = CardCutter.load(url, turns: turns) else { return [] }
                return grid.cells.compactMap { CardCutter.cut($0, from: image) }
            }.value
            pockets += crops.enumerated().map { Pocket(id: "\(photo.id)-\($0 + 1)", photo: photo.id, number: $0 + 1, crop: $1) }
        }
        for i in photos.indices { photos[i].read = false }
        busy = nil
        stage = .identify
    }

    // MARK: Naming the cards

    var next: Photo? { photos.first { !$0.read } }
    var nextNumber: Int { (photos.firstIndex { !$0.read } ?? 0) + 1 }
    func pockets(of photo: UUID) -> [Pocket] { pockets.filter { $0.photo == photo } }

    /// The picture and words to paste into claude.ai or ChatGPT for the next page.
    func sheet(of photo: UUID) -> CGImage? { CardCutter.sheet(pockets(of: photo).map(\.crop), columns: layout.columns) }
    var instructions: String { Reading.prompt(count: layout.pockets, asFiles: false) }

    /// Sends every page that hasn't been read to the chosen tool.
    func identify() async {
        guard method != .paste else { return }
        problem = nil
        let task = Task { [method] in
            while let photo = next, !Task.isCancelled {
                busy = "\(method.title) is looking at page \(nextNumber) of \(photos.count)…"
                let folder = FileManager.default.temporaryDirectory.appending(path: "binder-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: folder) }
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let files = pockets(of: photo.id).map { p in
                        CardCutter.save(p.crop, to: folder.appending(path: "card-\(p.number).jpg"))
                        return "card-\(p.number).jpg"
                    }
                    let answer = try await method.ask(Reading.prompt(count: files.count, asFiles: true), files: files, folder: folder)
                    guard let readings = Reading.parse(answer) else { throw Assistant.Failure(errorDescription: "\(method.title) didn't answer with a list of cards. Try again.") }
                    try await match(readings, to: photo.id)
                } catch {
                    if !Task.isCancelled { problem = error.localizedDescription }
                    break
                }
            }
            busy = nil
            if next == nil, stage == .identify { stage = .review }
        }
        work = task
        await task.value
    }

    /// Takes a pasted answer for the next page.
    func use(answer: String) async {
        guard let photo = next else { return }
        problem = nil
        guard let readings = Reading.parse(answer) else { problem = "That doesn't contain the list of cards. Copy the whole answer and paste it again."; return }
        let task = Task {
            do { try await match(readings, to: photo.id) }
            catch { if !Task.isCancelled { problem = error.localizedDescription } }
            busy = nil
            if next == nil, stage == .identify { stage = .review }
        }
        work = task
        await task.value
    }

    private func cardDatabase() -> CardDatabase {
        if let database { return database }
        try? FileManager.default.createDirectory(at: Assets.userFolder, withIntermediateDirectories: true)
        let new = CardDatabase(cache: Assets.userFolder)
        database = new
        return new
    }

    private func loadPrices() async throws {
        if guide != nil { return }
        busy = "Downloading today's prices…"
        let all = try await PriceService.everything()
        guide = all
        prices = Dictionary(all.priceGuides.map { ($0.idProduct, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func match(_ readings: [Reading], to photo: UUID) async throws {
        try await loadPrices()
        let mine = pockets(of: photo)
        for (i, pocket) in mine.enumerated() {
            guard let reading = readings.first(where: { $0.n == pocket.number }), let at = pockets.firstIndex(where: { $0.id == pocket.id }) else { continue }
            try Task.checkCancellation()
            busy = "Looking up card \(i + 1) of \(mine.count)…"
            pockets[at].reading = reading
            guard !reading.empty else { pockets[at].include = false; pockets[at].sure = true; continue }
            let choices = try await cardDatabase().matches(reading)
            pockets[at].choices = choices
            if let best = choices.first { try await choose(best, for: pocket.id, sure: Matching.isSure(choices, reading)) }
        }
        if let i = photos.firstIndex(where: { $0.id == photo }) { photos[i].read = true }
    }

    func choose(_ candidate: Candidate, for id: String, sure: Bool) async throws {
        let reading = pockets.first { $0.id == id }?.reading ?? Reading(n: 0)
        try await loadPrices()
        var found = try await cardDatabase().card(for: candidate, reading: reading, key: id)
        guard let i = pockets.firstIndex(where: { $0.id == id }) else { return }
        // A finish picked by hand survives choosing another card.
        if let old = pockets[i].card { found.card.finish = old.finish }
        pockets[i].card = found.card
        pockets[i].chosen = candidate
        pockets[i].sure = sure && found.priceSure
        pockets[i].include = true
    }

    /// Picked by the user: that settles which card it is.
    func pick(_ candidate: Candidate, for id: String) async {
        problem = nil
        do { try await choose(candidate, for: id, sure: true) } catch { problem = error.localizedDescription }
    }

    func search(name: String, number: String) async -> [Candidate] {
        do { return try await cardDatabase().search(name: name, number: number) }
        catch { problem = error.localizedDescription; return [] }
    }

    func setInclude(_ on: Bool, for id: String) {
        if let i = pockets.firstIndex(where: { $0.id == id }) { pockets[i].include = on }
    }
    func setFinish(_ finish: Card.Finish, for id: String) {
        if let i = pockets.firstIndex(where: { $0.id == id }) { pockets[i].card?.finish = finish }
    }
    func price(_ card: Card) -> Double? { card.productId.flatMap { prices[$0] }?.market(card.finish) }

    // MARK: Adding

    /// Saves the chosen cards and their pictures. Returns the first new page.
    func commit(into model: AppModel) async -> String? {
        problem = nil
        busy = "Saving your cards…"
        defer { busy = nil }
        let folder = Assets.userFolder, database = cardDatabase()
        let stamp = Int(Date.now.timeIntervalSince1970)
        let name = binder.trimmingCharacters(in: .whitespaces).isEmpty ? "My binder" : binder.trimmingCharacters(in: .whitespaces)
        let single = layout.pockets == 1
        // Numbering continues after the pages already in a binder of that name.
        let existing = model.library.demo == true && model.mine.cards.isEmpty ? [] : model.library.pages
        var number = existing.filter { $0.binder == (single ? "Toploaders" : name) }.map(\.number).max() ?? 0
        var new = Library(cards: [], pages: [], sets: [])
        do {
            for sub in ["cards", "photos"] { try FileManager.default.createDirectory(at: folder.appending(path: sub), withIntermediateDirectories: true) }
            for (index, photo) in photos.enumerated() {
                let chosen = pockets(of: photo.id).filter { $0.include && $0.card != nil }
                guard !chosen.isEmpty else { continue }
                number += 1
                let page = "imp-\(stamp)-\(index + 1)"
                new.pages.append(BinderPage(id: page, binder: single ? "Toploaders" : name, number: number, pockets: layout.pockets, columns: layout.columns))
                for pocket in chosen {
                    guard var card = pocket.card else { continue }
                    card.key = "\(page)-\(pocket.number)"; card.page = page; card.pocket = pocket.number
                    card.photo = "photos/\(card.key).jpg"
                    if !pocket.sure { card.flag = card.flag ?? .check; card.note = "Imported from a photo. Check that the set and number are right." }
                    guard CardCutter.save(pocket.crop, to: folder.appending(path: card.photo)) else { throw CocoaError(.fileWriteUnknown) }
                    let picture = folder.appending(path: card.image)
                    if !FileManager.default.fileExists(atPath: picture.path) {
                        if let candidate = pocket.chosen, let data = await database.picture(candidate) { try data.write(to: picture, options: .atomic) }
                        else { card.image = card.photo }
                    }
                    new.cards.append(card)
                    if !model.mine.sets.contains(where: { $0.id == card.setId }), !new.sets.contains(where: { $0.id == card.setId }) {
                        new.sets.append(try await database.set(card.setId))
                    }
                }
            }
            guard let first = new.pages.first else { problem = "No cards are selected."; return nil }
            try model.add(new, prices: new.cards.compactMap(\.productId).compactMap { prices[$0] })
            reset()
            return first.id
        } catch {
            problem = "Couldn't add the cards: \(error.localizedDescription)"
            return nil
        }
    }
}
