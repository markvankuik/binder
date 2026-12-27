import BinderCore
import SwiftUI

/// The binders: a shelf of covers, and an open binder whose pages turn.
struct BinderView: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: Card?
    @Binding var pageID: String?

    var body: some View {
        if let id = pageID, let page = model.page(id), page.pockets > 1 {
            OpenBinder(name: page.binder, selected: $selected, pageID: $pageID)
        } else {
            BinderShelf(selected: $selected, pageID: $pageID)
        }
    }
}

struct Leather {
    let light, dark: Color
    static func of(_ binder: String) -> Leather {
        if binder.hasPrefix("Ring") { return Leather(light: Color(red: 0.14, green: 0.24, blue: 0.40), dark: Color(red: 0.05, green: 0.09, blue: 0.18)) }
        if binder.hasPrefix("30th") { return Leather(light: Color(red: 0.46, green: 0.10, blue: 0.14), dark: Color(red: 0.19, green: 0.03, blue: 0.06)) }
        return Leather(light: Color(red: 0.17, green: 0.17, blue: 0.19), dark: Color(red: 0.05, green: 0.05, blue: 0.06))
    }
    var fill: LinearGradient { LinearGradient(colors: [light, dark], startPoint: .topLeading, endPoint: .bottomTrailing) }
}

/// Stitched leather, used for covers and for the back of an open binder.
struct LeatherPanel: View {
    let leather: Leather
    var corner = 16.0
    var body: some View {
        RoundedRectangle(cornerRadius: corner).fill(leather.fill)
            .overlay { RoundedRectangle(cornerRadius: corner - 7).strokeBorder(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4])).padding(8) }
            .overlay { RoundedRectangle(cornerRadius: corner).strokeBorder(.white.opacity(0.16), lineWidth: 1) }
    }
}

private extension AppModel {
    func pages(of binder: String) -> [BinderPage] { library.pages.filter { $0.binder == binder } }
    func cards(of binder: String) -> [Card] {
        let ids = Set(pages(of: binder).map(\.id))
        return library.cards.filter { ids.contains($0.page) }
    }
    func best(_ cards: [Card]) -> Card? { cards.filter { $0.flag != .fake && $0.kind == .tcg }.max { valuer.value($0) < valuer.value($1) } }
}

struct BinderShelf: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: Card?
    @Binding var pageID: String?

    var body: some View {
        let names = model.library.pages.reduce(into: [String]()) { if $1.pockets > 1 && !$0.contains($1.binder) { $0.append($1.binder) } }
        let loaders = model.library.pages.filter { $0.pockets == 1 }.flatMap { p in model.library.cards.filter { $0.page == p.id } }
        ScrollView {
            VStack(spacing: 44) {
                VStack(spacing: 6) {
                    Text("Your binders").font(.display(34))
                    Text("Open one and turn the pages").foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 40) { covers(names) }
                    VStack(spacing: 30) { covers(names) }
                }
                if !loaders.isEmpty {
                    VStack(spacing: 20) {
                        Text("In toploaders").font(.display(22))
                        HStack(spacing: 36) {
                            ForEach(loaders) { c in
                                VStack(spacing: 14) {
                                    Button { selected = c } label: {
                                        HoloCard(card: c, pixels: 600).frame(width: 190).selectionRing(selected == c)
                                            .padding(EdgeInsets(top: 22, leading: 12, bottom: 12, trailing: 12))
                                            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.28), lineWidth: 1.5) }
                                    }.buttonStyle(.plain)
                                    Text(c.name).font(.display(16))
                                    Text(model.valuer.price(c)?.euro ?? "No price").foregroundStyle(Theme.accent).monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }
            .padding(36).frame(maxWidth: .infinity)
        }
        .navigationTitle("Binders")
    }

    private func covers(_ names: [String]) -> some View {
        ForEach(names, id: \.self) { name in
            let cards = model.cards(of: name)
            BinderCover(name: name, leather: .of(name), pages: model.pages(of: name).count, cards: cards.filter { $0.kind != .facedown }.count,
                        value: cards.reduce(0) { $0 + model.valuer.value($1) }, best: model.best(cards)) { pageID = model.pages(of: name).first?.id }
        }
    }
}

struct BinderCover: View {
    let name: String
    let leather: Leather
    let pages, cards: Int
    let value: Double
    let best: Card?
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            ZStack(alignment: .leading) {
                LeatherPanel(leather: leather, corner: 18)
                Rectangle().fill(.black.opacity(0.35)).frame(width: 3).padding(.leading, 26)
                VStack(spacing: 14) {
                    Text(name).font(.display(21)).foregroundStyle(Theme.gold).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
                    if let best {
                        CardImage(path: best.image, pixels: 400).frame(width: 128).rotationEffect(.degrees(hover ? 3 : 0))
                            .shadow(color: .black.opacity(0.6), radius: 10, y: 6)
                    }
                    VStack(spacing: 2) {
                        Text(value.euro).font(.display(24)).foregroundStyle(Theme.gold).monospacedDigit()
                        Text("\(cards) \(cards == 1 ? "card" : "cards"), \(pages) \(pages == 1 ? "page" : "pages")").font(.callout).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.leading, 30).padding(.horizontal, 14).frame(maxWidth: .infinity)
            }
            .frame(width: 250, height: 350)
            .rotation3DEffect(.degrees(hover ? -16 : 0), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.45)
            .shadow(color: .black.opacity(0.6), radius: hover ? 28 : 14, x: hover ? 10 : 0, y: hover ? 20 : 10)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(duration: 0.45)) { hover = h } }
        .accessibilityLabel("Open \(name), \(cards) cards, \(value.euro)")
    }
}

/// One side of an open binder.
private enum Side: Equatable { case front, page(BinderPage), back }

private struct Flip { var id: Int; var step: Int; var progress: Double; var dragging = false }

struct OpenBinder: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let name: String
    @Binding var selected: Card?
    @Binding var pageID: String?
    @State private var flip: Flip?
    @State private var flips = 0
    @State private var keys: Any?

    private var pages: [BinderPage] { model.pages(of: name) }
    /// Page 1 faces the inside cover; after that pages face each other two by two, as in a real binder.
    private var spread: Int { ((pages.firstIndex { $0.id == pageID } ?? 0) + 1) / 2 }
    private var lastSpread: Int { pages.count / 2 }
    private func left(_ s: Int) -> Side { s == 0 ? .front : .page(pages[2 * s - 1]) }
    private func right(_ s: Int) -> Side { 2 * s < pages.count ? .page(pages[2 * s]) : .back }

    var body: some View {
        VStack(spacing: 14) {
            header
            GeometryReader { g in
                let pad = 14.0, gap = 8.0, edge = 18.0, gutter = 40.0
                let card = max(30, min((g.size.width - gutter - 2 * edge - 4 * pad - 4 * gap) / 6, (g.size.height - 2 * edge - 2 * pad - 2 * gap) / 3 * 63 / 88))
                let size = CGSize(width: 3 * card + 2 * gap + 2 * pad, height: 3 * card * 88 / 63 + 2 * gap + 2 * pad)
                let step = flip?.step ?? 0, s = spread
                ZStack {
                    LeatherPanel(leather: .of(name), corner: 20)
                        .frame(width: 2 * size.width + gutter + 2 * edge, height: size.height + 2 * edge)
                        .shadow(color: .black.opacity(0.65), radius: 30, y: 18)
                    HStack(spacing: gutter) {
                        sheet(left(step < 0 ? s - 1 : s), size: size, card: card, isLeft: true)
                        sheet(right(step > 0 ? s + 1 : s), size: size, card: card, isLeft: false)
                    }
                    if let flip {
                        // The turning leaf hinges on the middle of the spine and lands on the other side.
                        let forward = flip.step > 0, reach = gutter / 2 / size.width
                        Leaf(progress: flip.progress, forward: forward, anchor: UnitPoint(x: forward ? -reach : 1 + reach, y: 0.5),
                             front: sheet(forward ? right(s) : left(s), size: size, card: card, isLeft: !forward),
                             back: sheet(forward ? left(s + 1) : right(s - 1), size: size, card: card, isLeft: forward))
                            .offset(x: (forward ? 1 : -1) * (size.width + gutter) / 2)
                            .zIndex(2)
                    }
                    rings(height: size.height, gutter: gutter).zIndex(3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(drag(width: size.width))
            }
        }
        .padding(24)
        .navigationTitle("Binders")
        .toolbar {
            ToolbarItem(placement: .navigation) { Button { pageID = nil } label: { Label("All binders", systemImage: "books.vertical") }.help("All binders") }
        }
        .task(id: pageID) { await preload() }
        .onAppear {
            if let f = Launch.value("FLIP").flatMap(Double.init) { flip = Flip(id: 0, step: f > 0 ? 1 : -1, progress: abs(f)) }
            // Arrow keys turn the page wherever the focus is, except while typing in a text field.
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let step = event.keyCode == 123 ? -1 : event.keyCode == 124 ? 1 : 0
                guard step != 0, event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]), !(event.window?.firstResponder is NSText) else { return event }
                turn(step)
                return nil
            }
        }
        .onDisappear { if let keys { NSEvent.removeMonitor(keys) }; keys = nil }
    }

    private var header: some View {
        let shown = [left(spread), right(spread)].compactMap { if case .page(let p) = $0 { p } else { nil } }
        let ids = Set(shown.map(\.id))
        let value = model.library.cards.filter { ids.contains($0.page) }.reduce(0) { $0 + model.valuer.value($1) }
        let numbers = shown.map { String($0.number) }.joined(separator: " and ")
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.display(26))
                Text("\(shown.count > 1 ? "Pages" : "Page") \(numbers) of \(pages.count)").foregroundStyle(.secondary)
            }
            Spacer()
            Text(value.euro).font(.display(24)).foregroundStyle(Theme.gold).monospacedDigit()
            Button { turn(-1) } label: { Image(systemName: "chevron.left") }.disabled(spread == 0).accessibilityLabel("Previous pages").controlSize(.large)
            Button { turn(1) } label: { Image(systemName: "chevron.right") }.disabled(spread == lastSpread).accessibilityLabel("Next pages").controlSize(.large)
        }
    }

    @ViewBuilder private func sheet(_ side: Side, size: CGSize, card: Double, isLeft: Bool) -> some View {
        Group {
            switch side {
            case .page(let page): SleevePage(cards: model.library.cards.filter { $0.page == page.id }, page: page, card: card, isLeft: isLeft, selected: $selected)
            case .front: insideCover(front: true)
            case .back: insideCover(front: false)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func insideCover(front: Bool) -> some View {
        let cards = model.cards(of: name)
        return ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Leather.of(name).dark)
            RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent.opacity(0.3)).padding(12)
            VStack(spacing: 12) {
                if front {
                    Text(name).font(.display(28)).foregroundStyle(Theme.gold).multilineTextAlignment(.center)
                    Text("\(cards.filter { $0.kind != .facedown }.count) cards on \(pages.count) \(pages.count == 1 ? "page" : "pages")").foregroundStyle(.white.opacity(0.65))
                    Text(cards.reduce(0) { $0 + model.valuer.value($1) }.euro).font(.display(34)).foregroundStyle(.white).monospacedDigit()
                    if let best = model.best(cards) {
                        Button { selected = best } label: { HoloCard(card: best).frame(maxWidth: 150, maxHeight: 210) }.buttonStyle(.plain)
                        Text("Best card: \(best.name)").font(.callout).foregroundStyle(.white.opacity(0.65))
                    }
                } else {
                    Text("The end").font(.display(26)).foregroundStyle(Theme.gold)
                    Button("Close the binder") { pageID = nil }.controlSize(.large)
                }
            }
            .padding(24).minimumScaleFactor(0.6)
        }
    }

    private func rings(height: Double, gutter: Double) -> some View {
        VStack(spacing: height * 0.24) {
            ForEach(0..<3, id: \.self) { _ in
                Capsule()
                    .fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.45), Color(white: 0.75), Color(white: 0.3)], startPoint: .top, endPoint: .bottom))
                    .frame(width: gutter + 18, height: 11)
                    .shadow(color: .black.opacity(0.7), radius: 3, y: 4)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Turning

    private func finish(_ f: Flip, turned: Bool) {
        guard flip?.id == f.id else { return }
        if turned { pageID = pages[max(0, 2 * (spread + f.step) - 1)].id }
        flip = nil
    }

    private func run(to target: Double) {
        guard let f = flip else { return }
        let left = abs(target - f.progress)
        withAnimation(.easeInOut(duration: 0.25 + 0.5 * left)) { flip?.progress = target } completion: { finish(f, turned: target == 1) }
    }

    private func turn(_ step: Int) {
        if let f = flip { finish(f, turned: true) }
        guard (0...lastSpread).contains(spread + step) else { return }
        flips += 1
        let new = Flip(id: flips, step: step, progress: 0)
        flip = new
        if still { finish(new, turned: true); return }
        // Let the leaf appear flat before it starts to move.
        DispatchQueue.main.async { if flip?.id == new.id { run(to: 1) } }
    }

    private func drag(width: Double) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                if flip == nil {
                    let step = v.translation.width < 0 ? 1 : -1
                    guard (0...lastSpread).contains(spread + step) else { return }
                    flips += 1
                    flip = Flip(id: flips, step: step, progress: 0, dragging: true)
                }
                guard let f = flip, f.dragging else { return }
                flip?.progress = min(0.999, max(0, -Double(f.step) * v.translation.width / (width * 1.5)))
            }
            .onEnded { v in
                guard let f = flip, f.dragging else { return }
                flip?.dragging = false
                let flung = -Double(f.step) * v.predictedEndTranslation.width / (width * 1.5)
                run(to: f.progress > 0.4 || flung > 0.5 ? 1 : 0)
            }
    }

    private func preload() async {
        let s = spread
        let near = (max(0, s - 1)...min(lastSpread, s + 1)).flatMap { [left($0), right($0)] }
        for case .page(let page) in near {
            for c in model.library.cards where c.page == page.id && c.depth == 0 { _ = await ImageStore.shared.load(c.image, 500) }
        }
    }
}

private struct Leaf<Front: View, Back: View>: View, Animatable {
    var progress: Double
    let forward: Bool
    let anchor: UnitPoint
    let front: Front
    let back: Back
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack {
            if progress < 0.5 { front } else { back.scaleEffect(x: -1) }
        }
        .overlay { RoundedRectangle(cornerRadius: 10).fill(.black.opacity(sin(progress * .pi) * 0.4)).allowsHitTesting(false) }
        .rotation3DEffect(.degrees((forward ? -180 : 180) * progress), axis: (x: 0, y: 1, z: 0), anchor: anchor, perspective: 0.35)
        .shadow(color: .black.opacity(sin(progress * .pi) * 0.6), radius: 20)
    }
}

/// A black sleeve page with its plastic pockets.
private struct SleevePage: View {
    let cards: [Card]
    let page: BinderPage
    let card: Double
    let isLeft: Bool
    @Binding var selected: Card?

    private var rows: Int { (page.pockets + page.across - 1) / page.across }
    /// Fits any layout into the room nine cards would take.
    private var width: Double {
        let w = card * 3 + 16, h = card * 88 / 63 * 3 + 16
        return min((w - 8 * Double(page.across - 1)) / Double(page.across), (h - 8 * Double(rows - 1)) / Double(rows) * 63 / 88)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.055, green: 0.055, blue: 0.065))
            // The page curves down into the spine.
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: isLeft ? .trailing : .leading, endPoint: isLeft ? UnitPoint(x: 0.8, y: 0.5) : UnitPoint(x: 0.2, y: 0.5))
            VStack(spacing: 8) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 8) {
                        ForEach(0..<page.across, id: \.self) { c in
                            Pocket(cards: cards.filter { $0.pocket == r * page.across + c + 1 }.sorted { $0.depth < $1.depth }, selected: $selected)
                                .frame(width: width, height: width * 88 / 63)
                        }
                    }
                }
            }
        }
        .overlay(alignment: isLeft ? .bottomLeading : .bottomTrailing) {
            Text("\(page.number)").font(.system(size: 9, weight: .medium, design: .serif)).foregroundStyle(.white.opacity(0.35)).padding(.horizontal, 6).padding(.bottom, 2)
        }
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.1)) }
    }
}

private struct Pocket: View {
    let cards: [Card]
    @Binding var selected: Card?
    var body: some View {
        ZStack(alignment: .topTrailing) {
            CardShape().fill(.white.opacity(0.035))
            if let front = cards.first {
                Button { selected = front } label: {
                    CardImage(path: front.image, pixels: 500).padding(2).opacity(front.flag == .fake ? 0.45 : 1).selectionRing(selected == front)
                }
                .buttonStyle(.plain).accessibilityLabel(front.name)
            }
            // The sheen of the plastic sleeve.
            LinearGradient(stops: [.init(color: .white.opacity(0.13), location: 0), .init(color: .clear, location: 0.3), .init(color: .clear, location: 0.62), .init(color: .white.opacity(0.07), location: 0.72), .init(color: .clear, location: 0.85)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(CardShape()).allowsHitTesting(false)
            CardShape().strokeBorder(.white.opacity(0.12)).allowsHitTesting(false)
            if cards.count > 1 {
                Menu { ForEach(cards.dropFirst()) { c in Button(c.name) { selected = c } } } label: { Text("+\(cards.count - 1) behind") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().font(.caption.weight(.medium))
                    .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.82), in: Capsule()).padding(5)
            }
        }
    }
}
