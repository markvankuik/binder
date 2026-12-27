import BinderCore
import SwiftUI
import UniformTypeIdentifiers

/// Photos of binder pages in, cards in your library out.
struct ImportView: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: ImportSession
    let show: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    switch session.stage {
                    case .choose: ChooseStep(session: session, open: show)
                    case .adjust: AdjustStep(session: session)
                    case .identify: IdentifyStep(session: session)
                    case .review: ReviewStep(session: session)
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .navigationTitle("Add cards")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.display(26))
                Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if session.stage != .choose { Button("Start over") { session.reset() } }
        }
    }
    private var title: String {
        switch session.stage {
        case .choose: "Add cards from photos"
        case .adjust: "Check the outlines"
        case .identify: "Name the cards"
        case .review: "Check the cards"
        }
    }
    private var explanation: String {
        switch session.stage {
        case .choose: "Photograph one binder page per picture, straight from above, with as little glare as you can."
        case .adjust: "Each outline should sit on a card. If they don't, drag the four round handles to the corners of the page."
        case .identify: "Claude or ChatGPT reads the cards. Prices and pictures then come from the card databases."
        case .review: "Untick what you don't want. Orange ones are worth a second look."
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let busy = session.busy {
                ProgressView().controlSize(.small)
                Text(busy).foregroundStyle(.secondary)
            }
            if let problem = session.problem {
                Text(problem).foregroundStyle(Theme.down).lineLimit(3).textSelection(.enabled).help(problem)
            }
            Spacer()
            if session.busy != nil && session.stage == .identify { Button("Stop") { session.stop() } }
            switch session.stage {
            case .adjust:
                Button("Cut out the cards") { Task { await session.cut() } }.keyboardShortcut(.defaultAction)
            case .identify where session.method != .paste:
                Button("Name them with \(session.method.title)") { Task { await session.identify() } }.keyboardShortcut(.defaultAction)
            case .review:
                let count = session.pockets.filter(\.include).count
                Button("Add \(count) \(count == 1 ? "card" : "cards")") { Task { if let page = await session.commit(into: model) { show(page) } } }
                    .keyboardShortcut(.defaultAction).disabled(count == 0)
            default: EmptyView()
            }
        }
        .buttonStyle(.bordered).controlSize(.large)
        .padding(.horizontal, 32).padding(.vertical, 14)
        .background(.black.opacity(0.25))
        .opacity(session.stage == .choose && session.busy == nil && session.problem == nil ? 0 : 1)
    }
}

private struct ChooseStep: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: ImportSession
    let open: (String) -> Void
    @State private var picking = false
    @State private var over = false
    @State private var removing: BinderPage?

    private static let layouts: [(String, PageLayout)] = [
        ("9 pockets, 3 × 3", PageLayout(columns: 3, rows: 3)), ("4 pockets, 2 × 2", PageLayout(columns: 2, rows: 2)),
        ("12 pockets, 4 across", PageLayout(columns: 4, rows: 3)), ("12 pockets, 3 across", PageLayout(columns: 3, rows: 4)),
        ("16 pockets, 4 × 4", PageLayout(columns: 4, rows: 4)), ("A single card", PageLayout(columns: 1, rows: 1)),
    ]

    /// Binders you already have, so a new page can join one without typing its name.
    private var binders: [String] {
        if model.library.demo == true && model.mine.cards.isEmpty { return [] }
        return model.library.pages.reduce(into: []) { if $1.pockets > 1 && !$0.contains($1.binder) { $0.append($1.binder) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow {
                    Text("Page layout")
                    Picker("Page layout", selection: Binding(get: { session.layout }, set: { l in Task { await session.setLayout(l) } })) {
                        ForEach(Self.layouts, id: \.1) { Text($0.0).tag($0.1) }
                    }.labelsHidden().frame(width: 220)
                }
                if session.layout.pockets > 1 {
                    GridRow {
                        Text("Binder name")
                        HStack(spacing: 8) {
                            TextField("Binder name", text: $session.binder).labelsHidden().frame(width: 220)
                            if !binders.isEmpty {
                                Menu("Choose existing") {
                                    ForEach(binders, id: \.self) { name in Button(name) { session.binder = name } }
                                }.fixedSize()
                            }
                        }
                    }
                }
            }
            Button { picking = true } label: {
                VStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(Theme.accent)
                    Text("Choose photos").font(.display(20))
                    Text("or drop them here").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 48)
                .background(.white.opacity(over ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(over ? Theme.accent : .white.opacity(0.18), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(session.busy != nil)
            .dropDestination(for: URL.self) { urls, _ in Task { await session.add(urls) }; return true } isTargeted: { over = $0 }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { Task { await session.add(urls) } }
            }
            if !model.mine.pages.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Pages you added").font(.display(20))
                    ForEach(model.mine.pages) { page in
                        let cards = model.mine.cards.filter { $0.page == page.id }
                        HStack {
                            Text("\(page.binder), page \(page.number)")
                            Text("\(cards.count) \(cards.count == 1 ? "card" : "cards")").foregroundStyle(.secondary)
                            Spacer()
                            Button("Show") { open(page.id) }
                            Button("Remove", role: .destructive) { removing = page }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8).glass()
                    }
                }
            }
        }
        .confirmationDialog("Remove this page and its cards?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { page in
            Button("Remove page", role: .destructive) { model.removeImported(page: page.id) }
        } message: { page in
            Text("\(page.binder), page \(page.number). Your original photos are not touched.")
        }
    }
}

private struct AdjustStep: View {
    let session: ImportSession

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340, maximum: 520), spacing: 24)], spacing: 24) {
            ForEach(session.photos) { photo in
                VStack(spacing: 8) {
                    Outlines(session: session, photo: photo)
                    HStack {
                        Text(photo.url.lastPathComponent).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { Task { await session.rotate(photo.id) } } label: { Image(systemName: "rotate.right") }
                            .help("Turn the photo").accessibilityLabel("Turn the photo")
                        Button("Find again") { Task { await session.findAgain(photo.id) } }
                        Button("Leave out") { session.remove(photo: photo.id) }
                    }
                }
                .padding(10).glass()
            }
        }
    }
}

/// A photo with the card outlines and a handle on each corner of the page.
private struct Outlines: View {
    let session: ImportSession
    let photo: ImportSession.Photo

    var body: some View {
        Image(decorative: photo.preview, scale: 1).resizable().aspectRatio(contentMode: .fit)
            .overlay {
                GeometryReader { g in
                    let at = { (p: CGPoint) in CGPoint(x: p.x * g.size.width, y: p.y * g.size.height) }
                    Path { path in
                        for cell in photo.grid.cells { path.addLines(cell.corners.map(at)); path.closeSubpath() }
                    }
                    .stroke(Theme.accent, lineWidth: 2)
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(Theme.accent).overlay { Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1.5) }
                            .frame(width: 16, height: 16).contentShape(Circle().inset(by: -8))
                            .position(at(photo.grid.outer.corners[i]))
                            .gesture(DragGesture(coordinateSpace: .named(photo.id)).onChanged { d in
                                session.move(corner: i, of: photo.id, to: CGPoint(x: d.location.x / g.size.width, y: d.location.y / g.size.height))
                            })
                            .accessibilityLabel(["Top left", "Top right", "Bottom right", "Bottom left"][i] + " corner of the page")
                    }
                }
                .coordinateSpace(name: photo.id)
            }
            .frame(maxHeight: 520)
    }
}

private struct IdentifyStep: View {
    @Bindable var session: ImportSession
    @State private var answer = ""
    @State private var sheet: CGImage?
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Who reads the cards", selection: $session.method) {
                ForEach(Assistant.available) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).fixedSize().disabled(session.busy != nil)
            if session.method == .paste { paste }
            else {
                Text("The card pictures are sent to \(session.method.company) through your own \(session.method.title) sign-in and count towards your plan. It takes about half a minute per page.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                cards(session.pockets)
            }
        }
    }

    @ViewBuilder private var paste: some View {
        if let photo = session.next {
            VStack(alignment: .leading, spacing: 14) {
                Text("Page \(session.nextNumber) of \(session.photos.count)").font(.display(20))
                step(1, "Copy the picture and paste it into a new chat.") {
                    Button("Copy picture") { copy(picture: true, photo: photo.id) }
                }
                step(2, "Copy the instructions, paste them under the picture and send.") {
                    Button("Copy instructions") { copy(picture: false, photo: photo.id) }
                    Link("Open claude.ai", destination: URL(string: "https://claude.ai/new")!)
                    Link("Open ChatGPT", destination: URL(string: "https://chatgpt.com/")!)
                }
                step(3, "Copy the whole answer and paste it here.") {
                    Button("Paste answer") { answer = NSPasteboard.general.string(forType: .string) ?? "" }
                }
                TextEditor(text: $answer).font(.system(size: 11, design: .monospaced)).scrollContentBackground(.hidden)
                    .frame(height: 110).padding(6).glass().accessibilityLabel("The assistant's answer")
                Button("Use this answer") { Task { await session.use(answer: answer); if session.problem == nil { answer = "" } } }
                    .disabled(answer.isEmpty || session.busy != nil)
                if let copied { Text(copied).font(.callout).foregroundStyle(Theme.up) }
                cards(session.pockets(of: photo.id))
            }
        }
    }

    private func step(_ n: Int, _ text: String, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text("\(n)").font(.display(18)).foregroundStyle(Theme.accent).frame(width: 18)
            Text(text)
            buttons()
        }
    }

    private func copy(picture: Bool, photo: UUID) {
        let board = NSPasteboard.general
        board.clearContents()
        if picture, let sheet = session.sheet(of: photo) {
            board.writeObjects([NSImage(cgImage: sheet, size: NSSize(width: sheet.width, height: sheet.height))])
        } else {
            board.setString(session.instructions, forType: .string)
        }
        copied = picture ? "Picture copied." : "Instructions copied."
    }

    private func cards(_ pockets: [ImportSession.Pocket]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80, maximum: 96), spacing: 10)], alignment: .leading, spacing: 10) {
            ForEach(pockets) { p in
                Image(decorative: p.crop, scale: 1).resizable().aspectRatio(63.0 / 88.0, contentMode: .fit).clipShape(CardShape())
                    .accessibilityLabel("Card \(p.number)")
            }
        }
    }
}

private struct ReviewStep: View {
    let session: ImportSession

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 16)], alignment: .leading, spacing: 16) {
            ForEach(session.pockets.filter { $0.reading?.empty != true }) { ReviewCard(session: session, pocket: $0) }
        }
    }
}

private struct ReviewCard: View {
    let session: ImportSession
    let pocket: ImportSession.Pocket
    @State private var changing = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(decorative: pocket.crop, scale: 1).resizable().aspectRatio(63.0 / 88.0, contentMode: .fit).clipShape(CardShape()).frame(width: 90)
            VStack(alignment: .leading, spacing: 5) {
                if let card = pocket.card {
                    Text(card.name).font(.display(17)).lineLimit(2)
                    Text("\(card.setName) \(card.numberLabel)").font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    Text(session.price(card)?.euro ?? "No price").monospacedDigit()
                    Toggle("Reverse holo", isOn: Binding(get: { card.finish == .reverse }, set: { session.setFinish($0 ? .reverse : .regular, for: pocket.id) }))
                    Toggle("Add this card", isOn: Binding(get: { pocket.include }, set: { session.setInclude($0, for: pocket.id) }))
                } else {
                    Text(pocket.reading?.name ?? "Not read").font(.display(17))
                    Text("Not found in the card database.").font(.callout).foregroundStyle(.secondary)
                }
                Button(pocket.card == nil ? "Find it" : "Wrong card?") { changing = true }
                    .popover(isPresented: $changing) { Finder(session: session, pocket: pocket) { changing = false } }
            }
            .controlSize(.small)
            Spacer(minLength: 0)
        }
        .padding(10)
        .glass()
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(pocket.sure ? .clear : .orange.opacity(0.8), lineWidth: 1.5) }
        .opacity(pocket.card != nil && !pocket.include ? 0.5 : 1)
    }
}

/// Pick the right card from the likely ones, or search for it.
private struct Finder: View {
    let session: ImportSession
    let pocket: ImportSession.Pocket
    let done: () -> Void
    @State private var name = ""
    @State private var number = ""
    @State private var found: [Candidate]?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Name", text: $name).onSubmit(search)
                TextField("Number", text: $number).frame(width: 70).onSubmit(search)
                Button("Search", action: search).disabled(name.isEmpty)
            }
            let list = found ?? pocket.choices
            if list.isEmpty { Text(found == nil ? "Type the name on the card." : "Nothing found.").foregroundStyle(.secondary) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(list) { c in
                        Button { Task { await session.pick(c, for: pocket.id); done() } } label: {
                            HStack(spacing: 10) {
                                AsyncImage(url: c.image.flatMap { URL(string: $0 + "/low.webp") }) { $0.resizable().aspectRatio(contentMode: .fit) } placeholder: { Rectangle().fill(Theme.pocket) }
                                    .frame(width: 44, height: 61)
                                Text(c.label)
                                Spacer()
                                if c.id == pocket.chosen?.id { Image(systemName: "checkmark") }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 300)
        }
        .padding(14).frame(width: 420)
        .onAppear { name = pocket.reading?.name ?? "" }
    }

    private func search() { Task { found = await session.search(name: name, number: number) } }
}
