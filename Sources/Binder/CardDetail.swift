import BinderCore
import SwiftUI

struct CardDetail: View {
    @Environment(AppModel.self) private var model
    let card: Card
    let close: () -> Void
    let showInBinder: () -> Void
    @State private var showPhoto = false
    @State private var manual: Double?

    private var languageName: String { ["en": "English", "nl": "Dutch", "es": "Spanish", "fr": "French", "de": "German"][card.language] ?? card.language }

    var body: some View {
        let v = model.valuer, entry = v.entry(card), finish = v.finish(card)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HoloCard(card: card, path: showPhoto ? card.photo : card.image, pixels: 900, tilt: 14).frame(maxWidth: 280).frame(maxWidth: .infinity)
                    .background { RadialGradient(colors: [Theme.color(type: card.types.first).opacity(0.3), .clear], center: .center, startRadius: 10, endRadius: 250).padding(-60) }
                    .padding(.vertical, 8)
                if card.image != card.photo {
                    Picker("Image", selection: $showPhoto) { Text("Catalogue").tag(false); Text("Your photo").tag(true) }.pickerStyle(.segmented).labelsHidden()
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.name).font(.display(26)).textSelection(.enabled)
                    Text([card.setName, card.numberLabel].filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(.secondary)
                }
                if let note = card.note {
                    Text(note).font(.callout).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.pocket, in: RoundedRectangle(cornerRadius: 8))
                }
                if card.kind != .facedown {
                    VStack(alignment: .leading, spacing: 10) {
                        if card.flag == .fake && !v.isCounted(card) { Text("What a genuine one is worth").font(.callout).foregroundStyle(.secondary) }
                        Text(v.price(card)?.euro ?? "No price").font(.display(34, .bold)).monospacedDigit()
                            .foregroundStyle(v.price(card) == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.gold))
                        if let entry {
                            row("Lowest listed", entry.lowest(finish)?.euro)
                            row("7-day average", entry.average7(finish)?.euro)
                            row("30-day average", entry.average30(finish)?.euro)
                        }
                    }
                    if card.productId != nil {
                        HistoryChart(points: model.priceHistory(card), empty: "Price history builds up as you open Binder.").frame(height: 110)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        if entry != nil {
                            Picker("Finish", selection: Binding(get: { finish }, set: { f in model.edit(card) { $0.finish = f == card.finish ? nil : f } })) {
                                Text("Regular or holo").tag(Card.Finish.regular); Text("Reverse holo").tag(Card.Finish.reverse)
                            }
                        }
                        HStack {
                            Text("Your own value")
                            Spacer()
                            TextField("Your own value", value: $manual, format: .number.precision(.fractionLength(0...2)), prompt: Text("€"))
                                .labelsHidden().multilineTextAlignment(.trailing).frame(width: 90).onSubmit(saveManual)
                            if v.edits[card.key]?.manualValue != nil {
                                Button { manual = nil; saveManual() } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).help("Go back to the market price")
                                    .accessibilityLabel("Remove your own value")
                            }
                        }
                        Toggle("Count in the total", isOn: Binding(get: { v.isCounted(card) }, set: { on in model.edit(card) { $0.counted = on == (card.flag != .fake) ? nil : on } }))
                    }
                    Divider()
                    VStack(spacing: 8) {
                        row("Rarity", card.rarity); row("Illustrator", card.illustrator); row("Language", languageName)
                        row("Set released", Day.label(card.release)); if card.firstEdition { row("Edition", "1st edition") }
                    }
                }
                if let p = model.page(card.page) { row("Where it is", "\(p.binder)" + (p.pockets > 1 ? ", page \(p.number)" : "")) }
                HStack {
                    Button("Show in binder", action: showInBinder)
                    if let id = card.productId { Link("Open on Cardmarket", destination: URL(string: "https://www.cardmarket.com/en/Pokemon/Products?idProduct=\(id)")!) }
                }
            }
            .padding(18)
        }
        .toolbar { ToolbarItem { Button(action: close) { Label("Close card", systemImage: "sidebar.trailing") } } }
        .onAppear { manual = v.edits[card.key]?.manualValue; showPhoto = card.flag == .fake }
        .onDisappear { if manual != model.valuer.edits[card.key]?.manualValue { saveManual() } }
    }
    private func saveManual() {
        let value = manual.flatMap { $0 >= 0 ? $0 : nil }
        manual = value
        model.edit(card) { $0.manualValue = value }
    }
    @ViewBuilder private func row(_ name: String, _ value: String?) -> some View {
        if let value {
            HStack(alignment: .firstTextBaseline) { Text(name).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit().multilineTextAlignment(.trailing) }.font(.callout)
        }
    }
}
