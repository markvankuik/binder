import BinderCore
import SwiftUI

enum Theme {
    static let table = Color(red: 0.045, green: 0.047, blue: 0.062)
    static let pocket = Color(red: 0.13, green: 0.135, blue: 0.16)
    static let line = Color.white.opacity(0.09)
    static let accent = Color(red: 0.96, green: 0.77, blue: 0.32)
    static let up = Color(red: 0.45, green: 0.85, blue: 0.58)
    static let down = Color(red: 0.97, green: 0.50, blue: 0.46)
    static let gold = LinearGradient(colors: [Color(red: 1.0, green: 0.93, blue: 0.70), Color(red: 0.93, green: 0.72, blue: 0.30), Color(red: 1.0, green: 0.86, blue: 0.52)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)

    static func color(type: String?) -> Color {
        switch type {
        case "Grass": Color(red: 0.40, green: 0.74, blue: 0.36)
        case "Fire": Color(red: 0.96, green: 0.44, blue: 0.24)
        case "Water": Color(red: 0.28, green: 0.60, blue: 0.96)
        case "Lightning": Color(red: 0.98, green: 0.82, blue: 0.24)
        case "Psychic": Color(red: 0.70, green: 0.42, blue: 0.92)
        case "Fighting": Color(red: 0.84, green: 0.52, blue: 0.28)
        case "Darkness": Color(red: 0.36, green: 0.42, blue: 0.58)
        case "Metal": Color(red: 0.64, green: 0.70, blue: 0.78)
        case "Dragon": Color(red: 0.78, green: 0.64, blue: 0.20)
        default: Color(red: 0.78, green: 0.76, blue: 0.70)
        }
    }
}

extension Font {
    /// Serif display face for headings, like a museum label.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .serif) }
}

/// A dark gallery wall with a soft light from above.
struct Backdrop: View {
    var body: some View {
        ZStack {
            Theme.table
            RadialGradient(colors: [Color(red: 0.17, green: 0.15, blue: 0.22), .clear], center: UnitPoint(x: 0.5, y: -0.1), startRadius: 0, endRadius: 800)
            RadialGradient(colors: [Color(red: 0.10, green: 0.09, blue: 0.07).opacity(0.8), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 600)
        }.ignoresSafeArea()
    }
}

extension Card {
    /// Cards printed with foil get the rainbow shimmer.
    func isFoil(_ finish: Finish) -> Bool {
        let rarity = (rarity ?? "").lowercased()
        return finish == .reverse || name.hasSuffix(" ex") || name.contains("☆") || rarity.contains("holo") || rarity.contains("illustration") || rarity.contains("double")
    }
    var isSpecial: Bool { name.hasSuffix(" ex") || name.contains("☆") }
}

/// A card that tilts towards the pointer and catches the light.
struct HoloCard: View {
    let card: Card
    var path: String? = nil
    var pixels = 440
    var tilt = 11.0
    /// Swings into place and catches the light once, for the centrepiece.
    var flourish = false

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var entrance: CGPoint?
    @State private var pointer: CGPoint?
    @State private var size = CGSize(width: 1, height: 1)

    var body: some View {
        let shown = Launch.value("HOVER") == card.key ? CGPoint(x: 0.3, y: -0.3) : pointer ?? entrance
        face(shown ?? .zero, lit: shown != nil)
        .onAppear {
            guard flourish && !still else { return }
            entrance = CGPoint(x: -0.55, y: 0.28)
            withAnimation(.easeOut(duration: 1.6).delay(0.2)) { entrance = .zero } completion: { withAnimation(.easeOut(duration: 0.6)) { entrance = nil } }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onContinuousHover { phase in
            guard !still else { return }
            switch phase {
            case .active(let p): pointer = CGPoint(x: p.x / max(size.width, 1) - 0.5, y: p.y / max(size.height, 1) - 0.5)
            case .ended: withAnimation(.spring(duration: 0.5)) { pointer = nil }
            }
        }
        .zIndex(pointer == nil ? 0 : 1)
    }

    private func face(_ p: CGPoint, lit: Bool) -> some View {
        let lifted = pointer != nil
        let glow: Color = lifted ? Theme.color(type: card.types.first).opacity(0.65) : Color.black.opacity(0.55)
        let foil = path != card.photo && card.isFoil(model.valuer.finish(card))
        return CardImage(path: path ?? card.image, pixels: pixels)
            .overlay { if foil { Foil(p: p, lit: lit) } }
            .overlay { if lit { Glare(p: p, radius: size.width * 0.9) } }
            .compositingGroup()
            .clipShape(CardShape())
            .overlay { CardShape().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8) }
            .shadow(color: glow, radius: lifted ? 18 : 8, x: -p.x * 12, y: lifted ? 10 - p.y * 8 : 6)
            .rotation3DEffect(.degrees(p.x * tilt * 2), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(-p.y * tilt * 2), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .scaleEffect(lifted ? 1.05 : 1)
    }
}

private struct Glare: View {
    let p: CGPoint
    let radius: CGFloat
    var body: some View {
        let centre = UnitPoint(x: 0.5 + p.x, y: 0.5 + p.y)
        RadialGradient(colors: [Color.white.opacity(0.55), Color.clear], center: centre, startRadius: 0, endRadius: radius)
            .blendMode(.softLight)
    }
}

/// Rainbow film with a band of light that moves as the card turns.
private struct Foil: View {
    let p: CGPoint
    let lit: Bool
    private static let rainbow: [Color] = [.pink, .orange, .yellow, .green, .cyan, .blue, .purple, .pink]
    private static let band: [Gradient.Stop] = [.init(color: .clear, location: 0.38), .init(color: .white.opacity(0.5), location: 0.5), .init(color: .clear, location: 0.62)]

    var body: some View {
        let dx: CGFloat = p.x * 2, dy: CGFloat = p.y * 2
        let sweep: CGFloat = p.x * 2.4
        ZStack {
            LinearGradient(colors: Self.rainbow, startPoint: UnitPoint(x: dx - 0.3, y: dy - 0.3), endPoint: UnitPoint(x: dx + 1.3, y: dy + 1.3))
                .opacity(lit ? 0.55 : 0.16)
            LinearGradient(stops: Self.band, startPoint: UnitPoint(x: -0.6 - sweep, y: 0), endPoint: UnitPoint(x: 1.6 - sweep, y: 1))
                .opacity(lit ? 0.8 : 0)
        }
        .blendMode(.overlay)
    }
}

extension View {
    /// A ring just outside the card, so it shows on any border colour.
    func selectionRing(_ on: Bool) -> some View {
        overlay { CardShape().strokeBorder(on ? Theme.accent : .clear, lineWidth: 3).padding(-6) }
    }
}
