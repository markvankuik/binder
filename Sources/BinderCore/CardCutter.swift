import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Four corners in a photo, in fractions of its width and height, from the top left.
public struct Quad: Codable, Equatable, Sendable {
    public var tl, tr, br, bl: CGPoint
    public init(tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint) { self.tl = tl; self.tr = tr; self.br = br; self.bl = bl }
    public var corners: [CGPoint] { [tl, tr, br, bl] }
    public var center: CGPoint { CGPoint(x: (tl.x + tr.x + br.x + bl.x) / 4, y: (tl.y + tr.y + br.y + bl.y) / 4) }
}

public struct PageLayout: Hashable, Sendable {
    public var columns, rows: Int
    public init(columns: Int, rows: Int) { self.columns = columns; self.rows = rows }
    public var pockets: Int { columns * rows }
}

/// Where the cards sit on a page: the outer corners of the whole grid plus the space between pockets,
/// as a fraction of a card's width and height.
public struct CardGrid: Equatable, Sendable {
    public var layout: PageLayout
    public var outer: Quad
    public var gapX, gapY: Double
    /// Pockets whose card edges were seen, with their exact corners.
    public var seen: [Int: Quad]

    public init(layout: PageLayout, outer: Quad, gapX: Double = 0.07, gapY: Double = 0.05, seen: [Int: Quad] = [:]) {
        self.layout = layout; self.outer = outer; self.gapX = gapX; self.gapY = gapY; self.seen = seen
    }

    /// The card outlines, left to right and top to bottom.
    public var cells: [Quad] {
        let width = Double(layout.columns) + Double(layout.columns - 1) * gapX
        let height = Double(layout.rows) + Double(layout.rows - 1) * gapY
        let unit = [(0.0, 0.0), (width, 0), (width, height), (0, height)]
        guard let h = Homography(from: unit.map { CGPoint(x: $0.0, y: $0.1) }, to: outer.corners) else { return [] }
        return (0..<layout.pockets).map { i in
            if let quad = seen[i] { return quad }
            let u = Double(i % layout.columns) * (1 + gapX), v = Double(i / layout.columns) * (1 + gapY)
            return Quad(tl: h.map(u, v), tr: h.map(u + 1, v), br: h.map(u + 1, v + 1), bl: h.map(u, v + 1))
        }
    }

    /// A guess to start adjusting from when no card edges are found.
    public static func centered(_ layout: PageLayout, imageSize: CGSize) -> CardGrid {
        let cardsWide = Double(layout.columns) * 1.07, cardsHigh = Double(layout.rows) * 1.05 * 88 / 63
        let scale = min(imageSize.width * 0.9 / cardsWide, imageSize.height * 0.9 / cardsHigh)
        let w = cardsWide * scale / imageSize.width, h = cardsHigh * scale / imageSize.height
        let x = (1 - w) / 2, y = (1 - h) / 2
        return CardGrid(layout: layout, outer: Quad(tl: CGPoint(x: x, y: y), tr: CGPoint(x: x + w, y: y),
                                                    br: CGPoint(x: x + w, y: y + h), bl: CGPoint(x: x, y: y + h)))
    }

    /// Fits a grid to card rectangles found in a photo. Returns nil when there is too little to go on.
    public static func fit(_ found: [(quad: Quad, confidence: Float)], layout: PageLayout, imageSize: CGSize) -> CardGrid? {
        let px = { (p: CGPoint) in CGPoint(x: p.x * imageSize.width, y: p.y * imageSize.height) }
        func width(_ q: Quad) -> Double { (distance(px(q.tl), px(q.tr)) + distance(px(q.bl), px(q.br))) / 2 }
        func height(_ q: Quad) -> Double { (distance(px(q.tl), px(q.bl)) + distance(px(q.tr), px(q.br))) / 2 }
        // Card sized and card shaped only: not the art box inside a card, not the whole page.
        let columns = Double(layout.columns), rows = Double(layout.rows)
        var cards = found.filter { f in
            let w = width(f.quad) / imageSize.width, h = height(f.quad) / imageSize.height, shape = width(f.quad) / height(f.quad)
            return w > 0.55 / columns && w < 1.1 / columns && h < 1.1 / rows && shape > 0.63 && shape < 0.82
        }.sorted { $0.confidence > $1.confidence }
        guard !cards.isEmpty else { return nil }
        // Keep one rectangle per card, all of about the same size.
        let widths = cards.map { width($0.quad) }.sorted(), heights = cards.map { height($0.quad) }.sorted()
        let w = widths[widths.count * 2 / 3], h = heights[heights.count * 2 / 3]
        var kept: [Quad] = []
        for c in cards where abs(width(c.quad) - w) < w * 0.12 && abs(height(c.quad) - h) < h * 0.12 {
            if !kept.contains(where: { distance(px($0.center), px(c.quad.center)) < w * 0.6 }) { kept.append(c.quad) }
        }
        cards = []
        guard !kept.isEmpty else { return nil }
        // Which column and row each one is in, then shift so the grid sits in the middle of the photo.
        let pitchX = w * 1.07, pitchY = h * 1.05
        func places(_ values: [Double], _ pitch: Double, _ count: Int, _ length: Double) -> [Int]? {
            let least = values.min()!
            let index = values.map { Int((($0 - least) / pitch).rounded()) }
            let span = index.max()!
            guard span < count else { return nil }
            let shift = (0..<(count - span)).min { a, b in
                abs(least + (Double(count - 1) / 2 - Double(a)) * pitch - length / 2) < abs(least + (Double(count - 1) / 2 - Double(b)) * pitch - length / 2)
            }!
            return index.map { $0 + shift }
        }
        var column: [Int]?, row: [Int]?
        while !kept.isEmpty {
            column = places(kept.map { px($0.center).x }, pitchX, layout.columns, imageSize.width)
            row = places(kept.map { px($0.center).y }, pitchY, layout.rows, imageSize.height)
            if column != nil && row != nil { break }
            // Something outside the page slipped in: drop whatever is furthest from the middle.
            let far = kept.indices.max { abs(kept[$0].center.x - 0.5) + abs(kept[$0].center.y - 0.5) < abs(kept[$1].center.x - 0.5) + abs(kept[$1].center.y - 0.5) }!
            kept.remove(at: far)
        }
        guard !kept.isEmpty, let column, let row else { return nil }
        // Fit one flat page through every corner, trying the usual pocket spacings.
        var best: (error: Double, gx: Double, gy: Double, h: Homography)?
        let pixels = kept.flatMap { $0.corners.map { CGPoint(x: $0.x, y: $0.y * imageSize.height / imageSize.width) } }
        for gx in stride(from: 0.02, through: 0.16, by: 0.01) {
            for gy in stride(from: 0.02, through: 0.14, by: 0.01) {
                let plane = kept.indices.flatMap { i -> [CGPoint] in
                    let u = Double(column[i]) * (1 + gx), v = Double(row[i]) * (1 + gy)
                    return [CGPoint(x: u, y: v), CGPoint(x: u + 1, y: v), CGPoint(x: u + 1, y: v + 1), CGPoint(x: u, y: v + 1)]
                }
                guard let h = Homography(from: plane, to: pixels) else { continue }
                let error = zip(plane, pixels).reduce(0.0) { $0 + pow(distance(h.map($1.0.x, $1.0.y), $1.1), 2) }
                if error < best?.error ?? .infinity { best = (error, gx, gy, h) }
            }
        }
        guard let best else { return nil }
        let right = columns + (columns - 1) * best.gx, bottom = rows + (rows - 1) * best.gy
        func corner(_ u: Double, _ v: Double) -> CGPoint {
            let p = best.h.map(u, v)
            return CGPoint(x: p.x, y: p.y * imageSize.width / imageSize.height)
        }
        var grid = CardGrid(layout: layout, outer: Quad(tl: corner(0, 0), tr: corner(right, 0), br: corner(right, bottom), bl: corner(0, bottom)),
                            gapX: best.gx, gapY: best.gy)
        // Keep a seen outline only where it agrees with the page as a whole: glare can pull a corner away.
        let fitted = grid.cells
        for i in kept.indices {
            let cell = row[i] * layout.columns + column[i]
            if zip(kept[i].corners, fitted[cell].corners).allSatisfy({ distance(px($0), px($1)) < w * 0.09 }) { grid.seen[cell] = kept[i] }
        }
        return grid
    }
}

private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

/// A perspective mapping between two flat shapes, fitted by least squares.
struct Homography {
    private let h: [Double]
    init?(from: [CGPoint], to: [CGPoint]) {
        var a = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for (p, q) in zip(from, to) {
            let x = Double(p.x), y = Double(p.y), u = Double(q.x), v = Double(q.y)
            for (row, value) in [([x, y, 1, 0, 0, 0, -u * x, -u * y], u), ([0, 0, 0, x, y, 1, -v * x, -v * y], v)] {
                for i in 0..<8 {
                    for j in 0..<8 { a[i][j] += row[i] * row[j] }
                    a[i][8] += row[i] * value
                }
            }
        }
        for c in 0..<8 {
            let pivot = (c..<8).max { abs(a[$0][c]) < abs(a[$1][c]) }!
            guard abs(a[pivot][c]) > 1e-12 else { return nil }
            a.swapAt(c, pivot)
            for r in 0..<8 where r != c {
                let f = a[r][c] / a[c][c]
                for k in c..<9 { a[r][k] -= f * a[c][k] }
            }
        }
        h = (0..<8).map { a[$0][8] / a[$0][$0] }
    }
    func map(_ x: Double, _ y: Double) -> CGPoint {
        let w = h[6] * x + h[7] * y + 1
        return CGPoint(x: (h[0] * x + h[1] * y + h[2]) / w, y: (h[3] * x + h[4] * y + h[5]) / w)
    }
}

public enum CardCutter {
    /// Reads a photo the right way up, no larger than `maxSide`, then turns it clockwise by `turns` quarters.
    public static func load(_ url: URL, maxSide: Int = 3000, turns: Int = 0) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxSide] as CFDictionary
        guard let image = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap({ CGImageSourceCreateThumbnailAtIndex($0, 0, options) }) else { return nil }
        let quarter = ((turns % 4) + 4) % 4
        guard quarter != 0 else { return image }
        let turned = CIImage(cgImage: image).oriented([.right, .down, .left][quarter - 1])
        return CIContext().createCGImage(turned, from: turned.extent)
    }

    /// Finds the cards of one page. Falls back to a centred grid for the user to drag into place.
    public static func detect(in image: CGImage, layout: PageLayout) -> CardGrid {
        let size = CGSize(width: image.width, height: image.height)
        var found: [(Quad, Float)] = []
        // Two passes: a strict one for clean edges, a loose one for cards behind glare and plastic.
        for (confidence, tolerance) in [(Float(0.6), Float(12)), (0.2, 25)] {
            let request = VNDetectRectanglesRequest()
            request.maximumObservations = 0
            request.minimumAspectRatio = 0.6
            request.maximumAspectRatio = 0.85
            request.minimumSize = Float(0.4 / Double(max(layout.columns, layout.rows)))
            request.minimumConfidence = confidence
            request.quadratureTolerance = tolerance
            try? VNImageRequestHandler(cgImage: image).perform([request])
            let flip = { (p: CGPoint) in CGPoint(x: p.x, y: 1 - p.y) }
            found += (request.results ?? []).map { (Quad(tl: flip($0.topLeft), tr: flip($0.topRight), br: flip($0.bottomRight), bl: flip($0.bottomLeft)), $0.confidence) }
        }
        return CardGrid.fit(found.map { (quad: $0.0, confidence: $0.1) }, layout: layout, imageSize: size)
            ?? .centered(layout, imageSize: size)
    }

    /// Cuts one card out and straightens it.
    public static func cut(_ quad: Quad, from image: CGImage, width: Int = 600) -> CGImage? {
        let source = CIImage(cgImage: image), size = source.extent.size
        let point = { (p: CGPoint) in CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = source
        filter.topLeft = point(quad.tl); filter.topRight = point(quad.tr)
        filter.bottomLeft = point(quad.bl); filter.bottomRight = point(quad.br)
        guard let flat = filter.outputImage, flat.extent.width > 1 else { return nil }
        let height = Int((Double(width) * 88 / 63).rounded())
        let scaled = flat.transformed(by: CGAffineTransform(translationX: -flat.extent.minX, y: -flat.extent.minY))
            .transformed(by: CGAffineTransform(scaleX: Double(width) / flat.extent.width, y: Double(height) / flat.extent.height))
        return CIContext().createCGImage(scaled, from: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// One picture with every card numbered, to hand to an assistant by copy and paste.
    public static func sheet(_ cards: [CGImage], columns: Int = 3) -> CGImage? {
        let w = 500, h = Int((500.0 * 88 / 63).rounded()), label = 60, gap = 24
        let rows = (cards.count + columns - 1) / columns
        let width = columns * (w + gap) + gap, height = rows * (h + label + gap) + gap
        guard !cards.isEmpty, let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 44, nil)
        for (i, card) in cards.enumerated() {
            let x = gap + (i % columns) * (w + gap), top = gap + (i / columns) * (h + label + gap)
            ctx.draw(card, in: CGRect(x: x, y: height - top - label - h, width: w, height: h))
            let text = NSAttributedString(string: "\(i + 1)", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            ctx.textPosition = CGPoint(x: x + w / 2 - 12, y: height - top - label + 14)
            CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
        }
        return ctx.makeImage()
    }

    @discardableResult
    public static func save(_ image: CGImage, to url: URL, quality: Double = 0.88) -> Bool {
        guard let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(out)
    }
}
