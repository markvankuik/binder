import BinderCore
import SwiftUI

/// The front window of the collection.
struct ShowcaseView: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: Card?

    var body: some View {
        let v = model.valuer
        let ranked = model.library.cards.filter { $0.kind == .tcg && $0.flag != .fake }.sorted { v.value($0) > v.value($1) }
        // Duplicates share a shelf place.
        var seen = Set<String>()
        let unique = ranked.filter { seen.insert($0.cardId ?? $0.key).inserted }
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                if let best = unique.first { hero(best) }
                Shelf(title: "Most valuable", cards: Array(unique.dropFirst().prefix(12)), ranked: true, selected: $selected)
                Shelf(title: "Gold Star and ex", cards: unique.filter(\.isSpecial), selected: $selected)
                Shelf(title: "Vintage, 1999 to 2002", cards: Array(unique.filter { ($0.release ?? "9") < "2003" }.prefix(24)), selected: $selected)
                TypeBreakdown()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Value over time").font(.display(22))
                    HistoryChart(points: model.totals, empty: "Your chart starts here. Each day you open Binder adds a point.").frame(height: 150)
                }
            }
            .padding(32)
        }
        .navigationTitle("Showcase")
    }

    private func hero(_ best: Card) -> some View {
        let v = model.valuer
        let cards = model.library.cards.filter { $0.kind != .facedown }
        let sets = Set(cards.filter { $0.kind == .tcg }.map(\.setId)).count
        let foils = cards.filter { $0.isFoil(v.finish($0)) && $0.flag != .fake }.count
        let oldest = cards.filter { $0.kind == .tcg }.compactMap(\.release).min().map { String($0.prefix(4)) } ?? ""
        return HStack(alignment: .center, spacing: 48) {
            VStack(spacing: 4) {
                Button { selected = best } label: { HoloCard(card: best, pixels: 900, tilt: 16, flourish: true).frame(width: 260).selectionRing(selected == best) }
                    .buttonStyle(.plain).accessibilityLabel("Most valuable card, \(best.name), \(v.price(best)?.euro ?? "")")
                // Its reflection in the glass shelf.
                CardImage(path: best.image, pixels: 900).frame(width: 260, height: 260 * 88 / 63).scaleEffect(y: -1)
                    .frame(height: 56, alignment: .top).clipped()
                    .mask(LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .background { RadialGradient(colors: [Theme.color(type: best.types.first).opacity(0.4), .clear], center: .center, startRadius: 20, endRadius: 280).padding(-120) }
            .padding(.leading, 8)
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Collection value").font(.display(17, .regular)).foregroundStyle(.secondary)
                    CountingValue(target: v.total).font(.display(58, .bold)).foregroundStyle(Theme.gold).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                    if let p = model.previous {
                        let change = v.total - v.total(on: p)
                        Text("\(change.signedEuro) since \(Day.label(p.day) ?? "")").foregroundStyle(change < 0 ? Theme.down : Theme.up).monospacedDigit()
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 180), spacing: 12)], alignment: .leading, spacing: 12) {
                    stat("\(cards.count)", "cards"); stat("\(sets)", "sets"); stat("\(foils)", "foil cards"); stat(oldest, "oldest set")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("The centrepiece").font(.callout).foregroundStyle(Theme.accent)
                    Text(best.name).font(.display(30))
                    Text("\(best.setName), \(best.numberLabel)").foregroundStyle(.secondary)
                    Text(v.price(best)?.euro ?? "No price").font(.display(24)).monospacedDigit()
                }
            }
            .frame(maxWidth: 460, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.display(26)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).glass()
    }
}

extension View {
    func glass() -> some View {
        background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.1)) }
    }
}

/// Counts up to the value when it first appears.
struct CountingValue: View {
    let target: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = 0.0
    var body: some View {
        Counter(value: shown)
            .onAppear { if still { shown = target } else { withAnimation(.easeOut(duration: 1.4)) { shown = target } } }
            .onChange(of: target) { _, new in withAnimation(.easeOut(duration: 0.8)) { shown = new } }
            .accessibilityElement().accessibilityLabel(target.euro)
    }
    private struct Counter: View, Animatable {
        var value: Double
        var animatableData: Double {
            get { value }
            set { value = newValue }
        }
        var body: some View { Text(value.euro) }
    }
}

struct Shelf: View {
    @Environment(AppModel.self) private var model
    let title: String
    let cards: [Card]
    var ranked = false
    @Binding var selected: Card?
    @State private var leading: String?

    /// Moves the row on by a few cards, for people without a trackpad.
    private func scroll(_ step: Int) {
        let now = cards.firstIndex { $0.key == leading } ?? 0
        withAnimation(.smooth) { leading = cards[min(max(now + step * 4, 0), cards.count - 1)].key }
    }

    var body: some View {
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.display(22))
                    Spacer()
                    Button { scroll(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Scroll \(title) back")
                    Button { scroll(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Scroll \(title) forward")
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 22) {
                        ForEach(Array(cards.enumerated()), id: \.element.key) { i, c in
                            VStack(alignment: .leading, spacing: 10) {
                                Button { selected = c } label: { HoloCard(card: c).frame(width: 156).selectionRing(selected == c) }.buttonStyle(.plain)
                                    .accessibilityLabel("\(c.name), \(model.valuer.price(c)?.euro ?? "no price")")
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    if ranked { Text("\(i + 2)").font(.display(24, .bold)).foregroundStyle(Theme.gold) }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(c.name).fontWeight(.medium).lineLimit(1)
                                        Text(model.valuer.price(c)?.euro ?? "No price").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                            .frame(width: 156, alignment: .leading)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 10).padding(.vertical, 16)
                }
                .scrollPosition(id: $leading, anchor: .leading)
                .scrollIndicators(.never)
                .background(alignment: .bottom) {
                    // The shelf the cards stand on.
                    LinearGradient(colors: [.white.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 10).overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.2)).frame(height: 1) }
                        .padding(.bottom, 56)
                }
                .padding(.horizontal, -10)
            }
        }
    }
}

struct TypeBreakdown: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let counts = model.library.cards.filter { $0.kind == .tcg }.reduce(into: [String: Int]()) { if let t = $1.types.first { $0[t, default: 0] += 1 } }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        let all = Double(counts.reduce(0) { $0 + $1.value })
        VStack(alignment: .leading, spacing: 12) {
            Text("Pokémon by type").font(.display(22))
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(counts, id: \.key) { type, n in
                        Rectangle().fill(Theme.color(type: type).gradient).frame(width: max(2, (g.size.width - Double(counts.count - 1) * 2) * Double(n) / max(all, 1)))
                    }
                }
            }
            .frame(height: 16).clipShape(Capsule())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(counts, id: \.key) { type, n in
                    HStack(spacing: 6) {
                        Circle().fill(Theme.color(type: type)).frame(width: 9, height: 9)
                        Text(type); Text("\(n)").foregroundStyle(.secondary).monospacedDigit()
                    }.font(.callout)
                }
            }
        }
    }
}
