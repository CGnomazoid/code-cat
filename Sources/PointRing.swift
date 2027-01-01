import AppKit

/// A glowing outline around the thing she's about to click or is showing you. It never takes a click.
@MainActor
final class PointRing {
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // Above open menus too, so a menu item can be shown.
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.ignoresMouseEvents = true; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let v = NSView()
        v.wantsLayer = true
        p.contentView = v
        ring.fillColor = nil
        ring.lineWidth = 3
        ring.shadowOpacity = 0.9
        ring.shadowRadius = 6
        ring.shadowOffset = .zero
        v.layer?.addSublayer(ring)
        return p
    }()
    private let ring = CAShapeLayer()
    private var hideAt: DispatchWorkItem?
    private(set) var shown: CGRect?

    /// `warn` draws it in orange, for something she'll ask about first.
    func show(_ r: CGRect, warn: Bool = false, for seconds: Double? = nil) {
        hideAt?.cancel()
        let pad: CGFloat = 8
        let f = r.insetBy(dx: -pad, dy: -pad)
        panel.setFrame(f, display: false)
        let color = (warn ? NSColor.systemOrange : NSColor.controlAccentColor).cgColor
        ring.strokeColor = color
        ring.shadowColor = color
        ring.frame = CGRect(origin: .zero, size: f.size)
        ring.path = CGPath(roundedRect: CGRect(origin: .zero, size: f.size).insetBy(dx: 3, dy: 3), cornerWidth: 8, cornerHeight: 8, transform: nil)
        ring.removeAllAnimations()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1; pulse.toValue = 0.35; pulse.duration = 0.6
            pulse.autoreverses = true; pulse.repeatCount = .infinity
            ring.add(pulse, forKey: "pulse")
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        shown = r
        if let seconds { hide(after: seconds) }
    }

    func hide(after seconds: Double = 0) {
        hideAt?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.panel.orderOut(nil)
                self.shown = nil
            }
        }
        hideAt = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }
}
