import BinderCore
import Charts
import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: Card?
    @State private var search = Launch.value("SEARCH") ?? ""
    @AppStorage("sort") private var sort = Sort.value
    @State private var type: String?
    @State private var binder: String?
    @State private var reverseOnly = false

    enum Sort: String, CaseIterable { case value = "Value", name = "Name", newest = "Newest set", oldest = "Oldest set", binder = "Binder order" }

    private var filtering: Bool { type != nil || binder != nil || reverseOnly }
    private var types: [String] { Set(model.library.cards.flatMap(\.types)).sorted() }
    private var binders: [String] { model.library.pages.reduce(into: []) { if !$0.contains($1.binder) { $0.append($1.binder) } } }

    private var cards: [Card] {
        let words = search.lowercased().split(separator: " ")
        let pages = Dictionary(uniqueKeysWithValues: model.library.pages.map { ($0.id, $0.binder) })
        let found = model.library.cards.filter { c in
            guard c.kind != .facedown else { return false }
            let text = "\(c.name) \(c.setName) \(c.numberLabel) \(c.rarity ?? "") \(c.illustrator ?? "")".lowercased()
            return words.allSatisfy { text.contains($0) } && (type.map(c.types.contains) ?? true)
                && (binder == nil || pages[c.page] == binder) && (!reverseOnly || model.valuer.finish(c) == .reverse)
        }
        let v = model.valuer
        switch sort {
        case .value: return found.sorted { (v.value($0), $1.name) > (v.value($1), $0.name) }
        case .name: return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .newest: return found.sorted { ($0.release ?? "", $1.key) > ($1.release ?? "", $0.key) }
        case .oldest: return found.sorted { ($0.release ?? "9", $0.key) < ($1.release ?? "9", $1.key) }
        case .binder: return found
        }
    }

    var body: some View {
        let shown = cards
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if search.isEmpty && !filtering { ValueHeader() } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(shown.count == 1 ? "1 card" : "\(shown.count) cards").font(.display(24))
                        Text(shown.reduce(0) { $0 + model.valuer.value($1) }.euro).font(.title2).foregroundStyle(.secondary).monospacedDigit()
                        Spacer()
                        Button("Clear filters") { search = ""; type = nil; binder = nil; reverseOnly = false }
                    }
                }
                if shown.isEmpty {
                    ContentUnavailableView("No cards match", systemImage: "magnifyingglass", description: Text("Try a different name, set or number."))
                        .frame(maxWidth: .infinity, minHeight: 300)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 210), spacing: 18, alignment: .top)], spacing: 22) {
                    ForEach(shown) { c in CardTile(card: c, isSelected: selected == c) { selected = selected == c ? nil : c } }
                }
            }
            .padding(24)
        }
        .navigationTitle("Library")
        .searchable(text: $search, prompt: "Name, set or number")
        .toolbar {
            Menu {
                Picker("Type", selection: $type) { Text("All types").tag(String?.none); ForEach(types, id: \.self) { Text($0).tag(String?.some($0)) } }
                Picker("Binder", selection: $binder) { Text("All binders").tag(String?.none); ForEach(binders, id: \.self) { Text($0).tag(String?.some($0)) } }
                Toggle("Reverse holo only", isOn: $reverseOnly)
            } label: { Label("Filter", systemImage: filtering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
            Picker("Sort", selection: $sort) { ForEach(Sort.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.menu)
        }
    }
}

struct ValueHeader: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let v = model.valuer
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Estimated value").foregroundStyle(.secondary)
                Text(v.total.euro).font(.display(46, .bold)).foregroundStyle(Theme.gold).monospacedDigit()
                if let p = model.previous {
                    let change = v.total - v.total(on: p)
                    Text("\(change.signedEuro) since \(Day.label(p.day) ?? "")").foregroundStyle(change < 0 ? Theme.down : Theme.up).monospacedDigit()
                }
                Text("\(model.library.cards.filter { $0.kind != .facedown }.count) cards, \(v.pricedCount) with a price. Ungraded, Cardmarket trend price.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(minWidth: 280, alignment: .leading)
            HistoryChart(points: model.totals, empty: "Your chart starts here. Each day you open Binder adds a point.").frame(maxWidth: .infinity).frame(height: 130)
        }
    }
}

struct HistoryChart: View {
    let points: [(day: Date, value: Double)]
    let empty: String
    var body: some View {
        if points.count < 2 {
            Text(empty).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
        } else {
            let low = points.map(\.value).min()!, high = points.map(\.value).max()!, pad = max((high - low) * 0.15, high * 0.01)
            Chart(points, id: \.day) { p in
                LineMark(x: .value("Day", p.day), y: .value("Value", p.value)).foregroundStyle(Theme.accent)
                if points.count < 15 { PointMark(x: .value("Day", p.day), y: .value("Value", p.value)).foregroundStyle(Theme.accent).symbolSize(22) }
            }
            .chartYScale(domain: max(0, low - pad)...(high + pad))
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { m in AxisGridLine(); AxisValueLabel { if let d = m.as(Double.self) { Text(d.euro).monospacedDigit() } } } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { m in AxisValueLabel { if let d = m.as(Date.self) { Text(String(Day.label(d).prefix(5))).monospacedDigit() } } } }
        }
    }
}

struct CardTile: View {
    @Environment(AppModel.self) private var model
    let card: Card
    let isSelected: Bool
    let action: () -> Void
    var body: some View {
        let v = model.valuer
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HoloCard(card: card)
                    .opacity(card.flag == .fake ? 0.45 : 1)
                    .selectionRing(isSelected)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(card.name).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(card.flag == .fake && !v.isCounted(card) ? "Fake" : v.price(card)?.euro ?? "No price")
                            .monospacedDigit().foregroundStyle(v.price(card) == nil || card.flag == .fake ? .secondary : .primary).fixedSize()
                    }
                    Text([card.setName, card.numberLabel].filter { !$0.isEmpty }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if v.finish(card) == .reverse { Text("Reverse holo").font(.caption).foregroundStyle(Theme.accent) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(card.name), \(card.setName), \(v.price(card)?.euro ?? "no price")")
    }
}
