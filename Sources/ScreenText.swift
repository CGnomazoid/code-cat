import AppKit
import ScreenCaptureKit
import Vision

/// Words on screen, read from a screenshot on this Mac with Vision. Only with Peek at the screen on (Screen Recording).
/// It's how she can point at things without Accessibility. The picture is never saved or sent anywhere.
@MainActor
enum ScreenText {
    struct Line { let text: String; let frame: CGRect } // in AppKit's coordinates

    /// The front window that isn't hers. No permission needed: only its place, from the window list.
    static func frontWindowFrame(without mine: [Int]) -> CGRect? {
        Space.windows(ignoring: mine).first(where: \.front)?.frame
    }

    /// Every line of words in `rect` (the whole screen she's on when nil), read at full resolution.
    static func lines(in rect: CGRect?, without mine: [Int]) async -> [Line] {
        guard Screenshot.isAllowed else { return [] }
        let center = rect.map { CGPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let now = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = now.displays.first(where: { $0.displayID == id }) else { return [] }
        let area = (rect ?? screen.frame).intersection(screen.frame)
        guard area.width > 4, area.height > 4 else { return [] }
        let c = SCStreamConfiguration()
        // Display points from the top left of that display.
        c.sourceRect = CGRect(x: area.minX - screen.frame.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height)
        c.width = Int(area.width * screen.backingScaleFactor)
        c.height = Int(area.height * screen.backingScaleFactor)
        c.showsCursor = false
        let filter = SCContentFilter(display: display, excludingWindows: now.windows.filter { mine.contains(Int($0.windowID)) })
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c) else { return [] }
        return await recognize(image).map { text, box in
            Line(text: text, frame: CGRect(x: area.minX + box.minX * area.width, y: area.minY + box.minY * area.height,
                                           width: box.width * area.width, height: box.height * area.height))
        }
    }

    /// Vision's boxes run from 0 to 1, from the bottom left, the same way up as AppKit.
    nonisolated static func recognize(_ image: CGImage) async -> [(String, CGRect)] {
        await withCheckedContinuation { k in
            DispatchQueue.global(qos: .userInitiated).async {
                let r = VNRecognizeTextRequest()
                r.recognitionLevel = .accurate
                r.usesLanguageCorrection = true
                try? VNImageRequestHandler(cgImage: image, options: [:]).perform([r])
                let found = (r.results ?? []).compactMap { o -> (String, CGRect)? in
                    guard let t = o.topCandidates(1).first, t.confidence > 0.3 else { return nil }
                    return (t.string, o.boundingBox)
                }
                k.resume(returning: found)
            }
        }
    }
}
