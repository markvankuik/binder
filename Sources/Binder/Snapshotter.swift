#if SNAPSHOT
import BinderCore
import SwiftUI

/// Test builds only: writes a picture of this app's own window, then quits.
@MainActor enum Snapshotter {
    static func run(model: AppModel, importer: ImportSession, select: (Card?) -> Void) async {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["BINDER_SHOT"] else { return }
        if let key = env["BINDER_CARD"] { select(model.library.cards.first { $0.key == key }) }
        try? await Task.sleep(for: .seconds(4))
        // Walks the import: BINDER_IMPORT lists photos, BINDER_UNTIL says how far to go (adjust, identify, review or added).
        if let list = env["BINDER_IMPORT"] {
            let until = env["BINDER_UNTIL"] ?? "adjust"
            await importer.add(list.split(separator: ",").map { URL(fileURLWithPath: String($0)) })
            if until != "adjust" {
                await importer.cut()
                if let m = env["BINDER_METHOD"].flatMap(Assistant.init) { importer.method = m }
                if until != "identify" { await importer.identify() }
                if let answers = env["BINDER_ANSWER"] { for file in answers.split(separator: ",") { await importer.use(answer: (try? String(contentsOfFile: String(file), encoding: .utf8)) ?? "") } }
                if until == "added" { _ = await importer.commit(into: model) }
            }
            print("import", importer.stage, importer.pockets.count, "pockets", importer.pockets.filter(\.include).count, "chosen", importer.problem ?? "")
            for p in importer.pockets { print(" ", p.number, p.card?.name ?? "-", p.card?.setName ?? "", p.card?.numberLabel ?? "", p.card?.productId ?? 0, p.sure ? "" : "CHECK") }
            try? await Task.sleep(for: .seconds(2))
        }
        for step in (env["BINDER_DO"] ?? "").split(separator: ";").map(String.init) {
            guard let w = NSApp.windows.first(where: { $0.isVisible }) else { break }
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            switch parts[0] {
            case "click":
                let n = parts[1].split(separator: ",").compactMap { Double($0) }
                for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSApp.postEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: n[0], y: w.frame.height - n[1]), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false)
                }
            case "activate": NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
            case "scroll":
                func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
                if let s = w.contentView.map(all)?.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
                    s.contentView.scroll(to: NSPoint(x: 0, y: s.contentView.bounds.origin.y + (Double(parts[1]) ?? 0))); s.reflectScrolledClipView(s.contentView)
                }
            case "drag":
                let n = parts[1].split(separator: ",").compactMap { Double($0) }
                func post(_ t: NSEvent.EventType, _ x: Double, _ y: Double) {
                    NSApp.postEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: w.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false)
                }
                post(.leftMouseDown, n[0], n[1])
                for i in 1...12 {
                    try? await Task.sleep(for: .milliseconds(30))
                    post(.leftMouseDragged, n[0] + (n[2] - n[0]) * Double(i) / 12, n[1] + (n[3] - n[1]) * Double(i) / 12)
                }
                post(.leftMouseUp, n[2], n[3])
            case "size":
                let n = parts[1].split(separator: ",").compactMap { Double($0) }
                w.setFrame(NSRect(x: w.frame.origin.x, y: w.frame.origin.y, width: n[0], height: n[1]), display: true)
            case "key":
                let code: (UInt16, String) = ["right": (124, "\u{F703}"), "left": (123, "\u{F702}"), "return": (36, "\r")][parts[1]] ?? (0, parts[1])
                NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: code.0 > 100 ? [.function, .numericPad] : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: code.1, charactersIgnoringModifiers: code.1, isARepeat: false, keyCode: code.0)!, atStart: false)
            default: break
            }
            try? await Task.sleep(for: .milliseconds(700))
        }
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let window = NSApp.windows.first(where: { $0.isVisible }),
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue() else { print("no picture"); exit(1) }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        print("status", model.status, model.priceDay, model.valuer.total, image.width, image.height)
        exit(0)
    }
}
#endif
