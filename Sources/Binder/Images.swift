import ImageIO
import SwiftUI

enum Assets {
    static let root: URL = {
        if let r = Bundle.main.resourceURL?.appending(path: "Library"), FileManager.default.fileExists(atPath: r.path) { return r }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources").standardized
    }()
    /// The user's own files: edits, prices and imported cards.
    static let userFolder = Launch.value("DATA").map { URL(fileURLWithPath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Binder")
    /// An imported picture wins over a shipped one with the same name.
    static func url(_ path: String) -> URL {
        let mine = userFolder.appending(path: path)
        return path.contains("/") && FileManager.default.fileExists(atPath: mine.path) ? mine : root.appending(path: path)
    }
}

/// Decodes card images at the size they are shown, off the main thread.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()
    private let cache = NSCache<NSString, CGImage>()
    init() { cache.totalCostLimit = 300 << 20 }

    func cached(_ path: String, _ size: Int) -> CGImage? { cache.object(forKey: "\(path)@\(size)" as NSString) }
    func load(_ path: String, _ size: Int) async -> CGImage? {
        if let hit = cached(path, size) { return hit }
        return await Task.detached(priority: .userInitiated) { [cache] in
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                           kCGImageSourceThumbnailMaxPixelSize: size] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(Assets.url(path) as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
            cache.setObject(image, forKey: "\(path)@\(size)" as NSString, cost: image.bytesPerRow * image.height)
            return image
        }.value
    }
}

struct CardImage: View {
    let path: String
    var pixels = 440
    @State private var image: CGImage?

    var body: some View {
        Color.clear
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .overlay {
                if let shown = ImageStore.shared.cached(path, pixels) ?? image {
                    Image(decorative: shown, scale: 1).resizable().interpolation(.high)
                } else { Rectangle().fill(Theme.pocket) }
            }
            .clipShape(CardShape())
            .task(id: path) { image = await ImageStore.shared.load(path, pixels) }
    }
}

/// Rounded in proportion, the way a real card is cut.
struct CardShape: InsettableShape {
    var inset: CGFloat = 0
    func path(in r: CGRect) -> Path { Path(roundedRect: r.insetBy(dx: inset, dy: inset), cornerRadius: r.width * 0.045) }
    func inset(by amount: CGFloat) -> CardShape { CardShape(inset: inset + amount) }
}

/// Settings that only test builds read from the environment.
enum Launch {
    static func value(_ name: String) -> String? {
        #if SNAPSHOT
        ProcessInfo.processInfo.environment["BINDER_" + name].flatMap { $0.isEmpty ? nil : $0 }
        #else
        nil
        #endif
    }
}
