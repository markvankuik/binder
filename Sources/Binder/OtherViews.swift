import BinderCore
import SwiftUI

struct MoversView: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: Card?
    @State private var sinceLast = true
    var body: some View {
        let v = model.valuer, previous = model.previous, last = sinceLast && previous != nil
        let movers = v.movers { c in last ? previous.flatMap { v.price(c, on: $0) } : v.entry(c)?.average30(v.finish(c)) }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(last ? "Compared with \(Day.label(previous?.day) ?? "")" : "Today's trend price compared with Cardmarket's 30-day average").font(.title3).foregroundStyle(.secondary)
                if previous == nil {
                    Text("Changes between your visits appear here once Binder has prices from a second day.").font(.callout).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 32) {
                    column("Up", Array(movers.filter { $0.change > 0 }.prefix(20)), Theme.up)
                    column("Down", Array(movers.filter { $0.change < 0 }.prefix(20)), Theme.down)
                }
            }.padding(24).frame(maxWidth: 1100, alignment: .leading)
        }
        .navigationTitle("Biggest movers")
        .toolbar {
            if previous != nil {
                Picker("Compare", selection: $sinceLast) { Text("Since last prices").tag(true); Text("30-day average").tag(false) }.pickerStyle(.segmented)
            }
        }
    }
    private func column(_ title: String, _ movers: [Mover], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.display(20)).padding(.bottom, 8)
            if movers.isEmpty { Text("No changes").foregroundStyle(.secondary) }
            ForEach(movers) { m in
                Button { selected = m.card } label: {
                    HStack(spacing: 12) {
                        CardImage(path: m.card.image, pixels: 160).frame(width: 40)
                        VStack(alignment: .leading, spacing: 2) { Text(m.card.name).lineLimit(1); Text(m.card.setName).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(m.change.signedEuro).foregroundStyle(color)
                            Text("\(m.percent.signedPercent), now \(m.to.euro)").font(.caption).foregroundStyle(.secondary)
                        }.monospacedDigit()
                    }.padding(.vertical, 8).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SetsView: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: Card?
    @State private var open: CardSet?
    @State private var launched = false
    var body: some View {
        if let s = open { SetDetail(set: s, selected: $selected) { open = nil } } else {
            let rows = model.library.sets.map { ($0, model.valuer.owned(in: $0).count) }.sorted { ($0.1, $1.0.name) > ($1.1, $0.0.name) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows, id: \.0.id) { s, n in
                        Button { open = s } label: {
                            HStack(spacing: 20) {
                                VStack(alignment: .leading, spacing: 2) { Text(s.name).fontWeight(.medium); Text([s.series, Day.label(s.release)].compactMap { $0 }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
                                    .frame(width: 260, alignment: .leading)
                                ProgressView(value: Double(n), total: Double(max(s.cards.count, 1)))
                                Text("\(n) of \(s.cards.count)").monospacedDigit().frame(width: 90, alignment: .trailing)
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }.padding(.vertical, 10).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }.padding(24)
            }.navigationTitle("Sets").onAppear { if !launched { launched = true; open = model.library.sets.first { $0.id == Launch.value("SET") } } }
        }
    }
}

struct SetDetail: View {
    @Environment(AppModel.self) private var model
    let set: CardSet
    @Binding var selected: Card?
    let back: () -> Void
    @State private var missingOnly = false
    var body: some View {
        let owned = model.valuer.owned(in: set)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("\(owned.count) of \(set.cards.count) cards").font(.title3).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 140), spacing: 14, alignment: .top)], spacing: 16) {
                    ForEach(set.cards.filter { !missingOnly || !owned.contains($0.id) }) { c in
                        let mine = owned.contains(c.id) ? model.library.cards.first { $0.cardId == c.id && $0.flag != .fake } : nil
                        VStack(alignment: .leading, spacing: 4) {
                            if let mine { Button { selected = mine } label: { CardImage(path: mine.image, pixels: 300) }.buttonStyle(.plain).accessibilityLabel(mine.name) } else {
                                AsyncImage(url: c.image.flatMap { URL(string: $0 + "/low.webp") }) { $0.resizable() } placeholder: { Theme.pocket }
                                    .aspectRatio(63 / 88, contentMode: .fit).clipShape(CardShape()).saturation(0).opacity(0.35)
                            }
                            Text("\(c.number)  \(c.name)").font(.caption).foregroundStyle(mine == nil ? .secondary : .primary).lineLimit(1)
                        }
                    }
                }
            }.padding(24)
        }
        .navigationTitle(set.name)
        .toolbar {
            ToolbarItem(placement: .navigation) { Button(action: back) { Label("All sets", systemImage: "chevron.left") } }
            ToolbarItem { Toggle("Missing only", isOn: $missingOnly) }
        }
    }
}

struct CheckView: View {
    @Environment(AppModel.self) private var model
    @Binding var selected: Card?
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                group("Probably counterfeit", .fake); group("Worth a second look", .check); group("No market price", .noprice)
            }.padding(24).frame(maxWidth: 820, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }.navigationTitle("To check")
    }
    private func group(_ title: String, _ flag: Card.Flag) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.display(20)).padding(.bottom, 8)
            ForEach(model.toCheck.filter { $0.flag == flag }) { c in
                Button { selected = c } label: {
                    HStack(alignment: .top, spacing: 14) {
                        CardImage(path: c.photo, pixels: 260).frame(width: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(c.name).fontWeight(.medium); Text(c.setName).foregroundStyle(.secondary); Spacer(); if let own = model.valuer.edits[c.key]?.manualValue { Text(own.euro).monospacedDigit() } }
                            Text(c.note ?? "").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        }
                    }.padding(.vertical, 10).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
            }
        }
    }
}
