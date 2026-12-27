import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

/// macOS's own screenshot picker: drag out an area, or press Space and click a window. Needs Screen Recording,
/// so it's only used with Peek at the screen on in Settings > Advanced. Otherwise `PickedShot` takes it.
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

/// macOS's own sharing picker: they click a window or a whole screen, and only that is captured.
/// Code Cat needs no permission for this, because they chose what she sees, the same as sharing a window on a call.
@MainActor
final class PickedShot: NSObject, SCContentSharingPickerObserver {
    private static var current: PickedShot?
    /// The last one went wrong, rather than being cancelled.
    private(set) static var failed = false
    private var done: CheckedContinuation<CGImage?, Never>?

    /// Nil if they cancelled, or it didn't work.
    static func take() async -> CGImage? {
        current?.finish(nil)
        failed = false
        let shot = PickedShot()
        current = shot
        return await withCheckedContinuation { c in
            shot.done = c
            var config = SCContentSharingPickerConfiguration()
            config.allowedPickerModes = [.singleWindow, .singleDisplay]
            config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "local.codecat"]
            config.allowsChangingSelectedContent = false
            let picker = SCContentSharingPicker.shared
            picker.defaultConfiguration = config
            picker.add(shot)
            picker.isActive = true
            picker.present()
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in self.finish(nil) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        Task { @MainActor in
            record.error("screenshot picker: \(error.localizedDescription, privacy: .public)")
            Self.failed = true
            self.finish(nil)
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in
            let c = SCStreamConfiguration()
            let r = filter.contentRect, scale = CGFloat(filter.pointPixelScale)
            // No bigger than the models look at anyway.
            let shrink = min(1, 2000 / max(r.width * scale, r.height * scale, 1))
            c.width = max(1, Int(r.width * scale * shrink)); c.height = max(1, Int(r.height * scale * shrink))
            c.showsCursor = false
            do { self.finish(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c)) }
            catch {
                record.error("picked screenshot: \(error.localizedDescription, privacy: .public)")
                Self.failed = true
                self.finish(nil)
            }
        }
    }

    private func finish(_ i: CGImage?) {
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        done?.resume(returning: i)
        done = nil
        if Self.current === self { Self.current = nil }
    }
}
