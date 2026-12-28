import AppKit
import SwiftUI

/// The Demo buttons beside the behaviors in Settings > General, and beside Browse along with you in Advanced. Each one shows the behavior once, right now,
/// even with its switch off. None needs a permission, except the music one, which asks the music app to shuffle:
/// the Mac asks once about controlling it, and only when that button is pressed.
enum BehaviorDemo { case purr, notice, call, music, thought, browse, video }

extension Pet {
    func demo(_ d: BehaviorDemo) {
        untuck()
        setHidden(false)
        stopRunning()
        if dozing { sit() }
        switch d {
        case .purr:
            sit()
            demoPurr = now + 3.5 // tick strokes her head until then
        case .notice:
            let banner = PretendBanner.show(on: NSScreen.screens.first(where: { $0.visibleFrame == screenArea }) ?? NSScreen.main)
            if let banner { noticeBanner(in: banner, now) }
        case .call:
            pretend(.call, for: 5)
        case .music:
            MusicDemo.shuffle()
        case .thought:
            think(anyway: true)
        case .browse:
            demoBrowse(video: false)
        case .video:
            demoBrowse(video: true)
        }
    }

    /// A pretend call for a few seconds, unless something else has taken its place by then.
    private func pretend(_ k: Calls.Kind, for seconds: Double) {
        pretendCall = k; nextCallCheck = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.pretendCall == k else { return }
            self.pretendCall = nil; self.nextCallCheck = 0
        }
    }

    /// While a purr demo runs: a hand that strokes back and forth over her head.
    func demoStroke(_ t: Double) -> CGPoint? {
        guard t < demoPurr else { return nil }
        let f = cat.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        return CGPoint(x: f.minX + f.width * (0.5 + 0.12 * sin(t * 5)), y: f.minY + f.height * 0.78)
    }
}

/// Opens the music app they use and shuffles their library, so she bobs along for real.
enum MusicDemo {
    static let spotify = "com.spotify.client", music = "com.apple.Music"

    static func shuffle() {
        let running = [spotify, music].first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        let installed = [spotify, music].first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        guard let id = running ?? installed, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: app, configuration: config) { _, error in
            guard error == nil else { return }
            // A moment for it to start, then shuffle. If they say no to the Mac's question, the app is simply left open.
            DispatchQueue.global().asyncAfter(deadline: .now() + (running == nil ? 2.5 : 0.2)) {
                let source = id == spotify
                    ? "tell application id \"\(spotify)\"\nset shuffling to true\nplay\nend tell"
                    : "tell application id \"\(music)\"\nset shuffle enabled to true\nplay library playlist 1\nend tell"
                var problem: NSDictionary?
                NSAppleScript(source: source)?.executeAndReturnError(&problem)
                if let problem { record.log("music demo didn't shuffle: \(String(describing: problem), privacy: .public)") }
            }
        }
    }
}

/// A banner like the Mac's own, from Code Cat itself, so the notifications demo needs no permission. Gone in a few seconds.
@MainActor
enum PretendBanner {
    private static var panel: NSPanel?

    static func show(on screen: NSScreen?) -> CGRect? {
        guard let screen else { return nil }
        let size = CGSize(width: 344, height: 66), v = screen.visibleFrame
        let frame = CGRect(x: v.maxX - size.width - 12, y: v.maxY - size.height - 8, width: size.width, height: size.height)
        panel?.orderOut(nil)
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.ignoresMouseEvents = true
        p.contentView = NSHostingView(rootView: BannerLook())
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; p.animator().alphaValue = 1 }
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            guard panel === p else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; p.animator().alphaValue = 0 }) { MainActor.assumeIsolated { p.orderOut(nil); if panel === p { panel = nil } } }
        }
        return frame
    }

    private struct BannerLook: View {
        var body: some View {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Code Cat").font(.system(size: 13, weight: .semibold))
                    Text("This is a pretend notification. Watch your pet look over.").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: .rect(cornerRadius: 16, style: .continuous))
        }
    }
}
