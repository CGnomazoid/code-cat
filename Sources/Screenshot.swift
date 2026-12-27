import AppKit
import UniformTypeIdentifiers

/// macOS's own screenshot picker: drag out an area, or press Space and click a window.
enum Screenshot {
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Nil if they pressed Escape.
    static func take() async -> CGImage? {
        let file = FileManager.default.temporaryDirectory.appending(path: "codecat-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let p = Process()
        p.executableURL = URL(filePath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-o", "-x", file.path]
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            p.terminationHandler = { _ in done.resume() }
            do { try p.run() } catch { p.terminationHandler = nil; done.resume() }
        }
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        // No bigger than the models look at anyway.
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 2000,
            kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    static func png(_ i: CGImage) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) }

    /// Puts a picture on the clipboard and hands back what was there, to put back later.
    @MainActor
    static func borrowClipboard(for i: CGImage, on board: NSPasteboard = .general) -> Clipboard? {
        guard let data = png(i) else { return nil }
        let old = (board.pasteboardItems ?? []).map { item in Dictionary(uniqueKeysWithValues: item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }) }
        board.clearContents()
        board.setData(data, forType: .png)
        return Clipboard(old: old, mark: board.changeCount)
    }

    struct Clipboard: Sendable {
        let old: [[NSPasteboard.PasteboardType: Data]]
        let mark: Int
        /// Leaves it alone if something else has been copied since.
        @MainActor func giveBack(to board: NSPasteboard = .general) {
            guard board.changeCount == mark else { return }
            board.clearContents()
            board.writeObjects(old.map { kinds in
                let item = NSPasteboardItem()
                for (t, d) in kinds { item.setData(d, forType: t) }
                return item
            })
        }
    }
}
