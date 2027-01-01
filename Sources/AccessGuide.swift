import AppKit
import ApplicationServices

/// The card that floats on System Settings, under the list, and shows how to let Code Cat press buttons.
/// It only points and watches: every click in System Settings is the person's own.
///
/// macOS 27.3 replaced the Accessibility list of switches with "System & App Protection Override":
/// a + button, then a choice between a few apps ("Choose Apps", nothing scary) and the whole Mac ("Override System Protections",
/// a red page with five OK buttons). Paste and send only needs the few, so its card says how to get back from the red page.
/// Reading, clicking and typing work in whatever app they're in, so that card asks for the whole Mac, and says what it means.
/// Older Macs get the old steps.
@MainActor
enum AccessGuide {
    private static var guide: Guide?

    /// Without an app, it's for every app.
    static func show(for app: DesktopApp?, to job: String, cat: CGImage?, onGranted: @escaping () -> Void) {
        if guide?.app?.bundleID != app?.bundleID { dismiss() } // about another app
        if let guide {
            guide.onGranted = onGranted
            guide.openSettings()
            return
        }
        let access = Access(apps: app.map { [$0] } ?? []) // only the one she's talking to
        if access.state == .full { return onGranted() }
        let g = Guide(cat: cat, access: access, job: job, onGranted: onGranted)
        guide = g
        g.onEnd = { guide = nil }
        g.start()
    }

    static func dismiss() { guide?.end() }

    /// The card by itself, for the checks.
    static func picture(for app: DesktopApp?, cat: CGImage?, perApp: Bool) -> (png: Data?, words: String) {
        let c = GuideCard(cat: cat, apps: app.map { [$0] } ?? [], job: app == nil ? "work in your apps" : "press Send for you", perApp: perApp)
        c.appearance = NSAppearance(named: .darkAqua)
        c.point(.right, column: 0, row: 60)
        c.layoutSubtreeIfNeeded()
        guard let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds) else { return (nil, c.spoken) }
        c.cacheDisplay(in: c.bounds, to: rep)
        return (rep.representation(using: .png, properties: [:]), c.spoken)
    }
    static var isOpen: Bool { guide != nil }

    /// Where the + is, from the window's left edge (from 27.3).
    static let plusColumn: CGFloat = 263
    /// Beside System Settings, never on its list: nobody can tell how long the list is, and the + and − are at its end.
    /// Without room on either side it covers the right end of the window, which leaves the + and − free.
    static func beside(_ w: NSRect, box: CGFloat, gap: CGFloat, in room: NSRect) -> (onLeft: Bool, x: CGFloat) {
        if w.maxX + gap + box <= room.maxX { return (false, w.maxX + gap) }
        if w.minX - gap - box >= room.minX { return (true, w.minX - gap - box) }
        return (false, room.maxX - box)
    }
}

/// What the person has allowed so far.
@MainActor
private struct Access {
    enum State { case none, listed, some, full }
    let apps: [DesktopApp] // none: every app

    static var perApp: Bool { if #available(macOS 27.3, *) { true } else { false } }

    var state: State {
        guard AXIsProcessTrusted() else { return .none }
        guard #available(macOS 27.3, *) else { return .full }
        if apps.isEmpty { return AX.everywhere ? .full : .listed }
        // Here the plain answer is already yes when any one app may be allowed, so ask about ours.
        let ok = apps.filter {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: $0.bundleID] as CFDictionary)
        }.count
        return ok == apps.count ? .full : ok > 0 ? .some : .listed
    }
}

@MainActor
private final class Guide {
    enum Side { case under, right, left }

    var onGranted: () -> Void
    var onEnd: () -> Void = {}
    private let access: Access
    var app: DesktopApp? { access.apps.first }
    private let card: GuideCard
    private let panel: GuidePanel
    private var follow: Timer?
    private var poll: Timer?
    private var target: Target?
    private var aside = false // the person moved the card off the list
    private var lastMove = 0.0
    private var hiddenSince = ProcessInfo.processInfo.systemUptime
    private var someSince: Double?
    private var granted = false
    private var announced = false

    init(cat: CGImage?, access: Access, job: String, onGranted: @escaping () -> Void) {
        self.access = access
        self.onGranted = onGranted
        card = GuideCard(cat: cat, apps: access.apps, job: job)
        panel = GuidePanel(contentRect: NSRect(origin: .zero, size: card.frame.size),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // the card draws its own, so the moving arrow doesn't leave one behind
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // Like Bar, the card is dark in light and dark mode alike.
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.title = "How to allow \(GuideCard.appName)"
        panel.contentView = card
        card.onClose = { [weak self] in self?.end() }
        card.onAside = { [weak self] in self?.aside = true; self?.place() }
    }

    func start() {
        openSettings()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        RunLoop.main.add(t, forMode: .common)
        poll = t
        track()
    }

    func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func end() {
        follow?.invalidate(); poll?.invalidate()
        follow = nil; poll = nil
        panel.orderOut(nil)
        let done = granted ? onGranted : nil // closed early, during the success message
        granted = false
        onEnd()
        done?()
    }

    // MARK: Permission

    private func check() {
        guard !granted else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let state = access.state
        card.stepOneDone = state != .none && !access.apps.isEmpty // on the list for a few apps isn't enough for every app
        someSince = state == .some ? someSince ?? now : nil
        // With several AI apps, leave time to add the next one, but one is enough.
        if state == .full || someSince.map({ now - $0 > 15 }) == true { return succeed() }
        if !panel.isVisible, now - hiddenSince > 600 { end() } // gave up long ago
    }

    private func succeed() {
        granted = true
        poll?.invalidate(); poll = nil
        card.showSuccess()
        if panel.isVisible { say("\(GuideCard.appName) is all set") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.granted else { return }
            self.end()
        }
    }

    private func say(_ s: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: Following the window

    /// Checks four times a second, and every frame while the window is moving.
    private func track() {
        let now = ProcessInfo.processInfo.systemUptime
        let found = Self.find()
        if found != target {
            target = found
            lastMove = now
            place()
        }
        let t = Timer(timeInterval: now - lastMove < 0.5 ? 1.0 / 60 : 0.25, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
        RunLoop.main.add(t, forMode: .common)
        follow = t
    }

    /// System Settings as it is on screen now, in AppKit coordinates.
    private struct Target: Equatable { var window: NSRect; var dialog: NSRect? }

    /// Windows' owners and bounds need no permission. What's inside them does, so the length of the list is unknown.
    private static func find() -> Target? {
        // By process, because the owner's name is translated.
        let pids = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").map(\.processIdentifier)
        guard !pids.isEmpty, let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        // Front to back, ordinary windows only.
        let all: [(ours: Bool, frame: NSRect)] = list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(), w[kCGWindowLayer as String] as? Int == 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return (pids.contains(pid), NSRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height))
        }
        guard let i = all.indices.filter({ all[$0].ours && all[$0].frame.width > 400 && all[$0].frame.height > 300 })
            .max(by: { all[$0].frame.width * all[$0].frame.height < all[$1].frame.width * all[$1].frame.height }) else { return nil }
        let window = all[i].frame
        // A dialog sits in front and inside. macOS may draw it from a helper process, so any owner counts.
        let dialog = all[..<i].first { $0.frame.width > 200 && $0.frame.height > 100 && window.insetBy(dx: -20, dy: -20).contains($0.frame) }
        return Target(window: window, dialog: dialog?.frame)
    }

    /// Under the list, with the arrow in the button's column, so it points at the button however long the list is.
    /// Beside the window when that space is too small or in use.
    private func place() {
        func overlap(_ s: NSScreen) -> CGFloat { let r = s.frame.intersection(target?.window ?? .zero); return r.width * r.height }
        guard let t = target, let screen = NSScreen.screens.max(by: { overlap($0) < overlap($1) }) else {
            if panel.isVisible { hiddenSince = ProcessInfo.processInfo.systemUptime }
            return panel.orderOut(nil)
        }
        let w = t.window, room = screen.visibleFrame.insetBy(dx: 8, dy: 8), box = card.box.frame.size, gap = GuideCard.gutter
        // The + is at the list's left end; before 27.3 the switches were at its right end.
        let column = Access.perApp ? w.minX + AccessGuide.plusColumn : w.maxX - 50
        let under = CGPoint(x: Access.perApp ? column - 23 : column + 23 - box.width, y: max(w.minY + 16, room.minY))
        let headerAndTwoApps: CGFloat = 260
        let fits = !Access.perApp && w.maxY - headerAndTwoApps >= under.y + box.height + GuideCard.catSpace
            && under.x >= room.minX && under.x + box.width <= room.maxX
        let beside = AccessGuide.beside(w, box: box.width, gap: gap, in: room)
        let side: Side = fits && !aside && t.dialog == nil ? .under
            : beside.onLeft ? .left : .right
        // Beside, it points at a dialog's bottom row of buttons, or just at the window: the + moves with the length of the list.
        let row = t.dialog.map { $0.minY + 34 } ?? w.midY
        var p = switch side {
        case .under: under
        case .right, .left: CGPoint(x: beside.x, y: t.dialog == nil ? row - box.height / 2 : row - 40)
        }
        p.x = min(max(p.x, room.minX), room.maxX - box.width)
        p.y = min(max(p.y, room.minY), room.maxY - box.height - GuideCard.catSpace)
        let origin = CGPoint(x: p.x - card.box.frame.minX, y: p.y - card.box.frame.minY)
        card.point(side, column: column - origin.x, row: row - origin.y)
        panel.setFrameOrigin(origin)
        guard !panel.isVisible else { return }
        panel.orderFrontRegardless()
        if !announced { announced = true; say(card.spoken) }
    }
}

private final class GuidePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

/// The dark card, with the cat standing on it and an arrow toward System Settings.
@MainActor
private final class GuideCard: NSView {
    static let gutter: CGFloat = 52     // beside the card, for the arrow
    static let catSpace: CGFloat = 74   // above it, for the cat
    private static let below: CGFloat = 24 // for the shadow
    private static let width: CGFloat = 440 // wide and short, to stay clear of the list
    static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Code Cat"

    var onClose: () -> Void = {}
    var onAside: () -> Void = {}
    private let job: String
    let box = NSView()
    let spoken: String
    private let cat = NSImageView()
    private let arrow = NSImageView()
    private let content = NSStackView()
    private let numberOne: NSImageView
    private lazy var asideButton = IconButton("rectangle.righthalf.inset.filled.arrow.right", "Move off the list", size: 12, target: self, action: #selector(tapAside))
    private var side: Guide.Side?
    private var picture: NSImage?, mirrored: NSImage?
    private var done = false

    var stepOneDone = false {
        didSet {
            guard stepOneDone != oldValue else { return }
            numberOne.image = Self.symbol(stepOneDone ? "checkmark.circle.fill" : "1.circle.fill", 20)
            numberOne.setAccessibilityLabel(stepOneDone ? "Step 1, done" : "Step 1")
        }
    }

    init(cat image: CGImage?, apps: [DesktopApp], job: String = "press Send for you", perApp asked: Bool? = nil, listed: Bool = AXIsProcessTrusted()) {
        self.job = job
        let name = Self.appName, names = apps.map(\.name).joined(separator: " and ")
        let perApp = asked ?? Access.perApp
        // At step 3, + opens a Finder window to find the app in. The installed ones are here to drag in instead.
        let chips: [DragChip] = perApp ? apps.compactMap { a in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: a.bundleID).map { DragChip(app: $0, name: a.name) }
        } : []
        let everyApp = perApp && apps.isEmpty
        let one, two: String
        var three: String?, oops: String?, drag: String?, privacy: String?
        if everyApp {
            one = listed ? "**\(name)** is in the list for just some apps. Select it, click **−**, then click **+** and pick it again."
                : "Click **+** under the list and pick **\(name)**."
            two = "Click **Override System Protections**, not Choose Apps."
            three = "Your Mac shows a red warning. Read it, and click **OK** on each page only if you're happy with it."
            oops = "The warning is real: \(name) will be able to read and control every app. It still asks before sending, deleting or buying, and stays out of passwords."
            privacy = "We **never** see your data. In fact, we have no servers to send it to! What's on your screen stays on your Mac unless you use an online AI, another server or web lookups."
        } else if perApp {
            one = "Click **+** under the list and pick **\(name)**."
            two = "Click **Choose Apps**. That way it can only use \(names), not your whole Mac."
            let each = apps.count > 1 ? "each" : "it"
            three = chips.isEmpty ? "Click **+**, add **\(names)**, and set \(each) to **At Any Time**."
                : "Click **+**, then drag **\(names)** from here into the window that opens and click **Open**. Set \(each) to **At Any Time**."
            oops = "See a red stop sign? That's for your whole Mac, and \(name) doesn't need it. Click **Cancel** and pick **Choose Apps** instead."
            drag = "Not in the **+** menu? Pick **Choose App…** and drag this icon into that window."
        } else {
            one = "Turn on the switch next to **\(name)**."
            two = "Not in the list? Drag this icon into it."
            drag = "Drag me into the list"
        }
        let title = "Let \(name) \(job)"
        spoken = [title, one, two, three, oops, privacy, drag].compactMap { $0 }.joined(separator: ". ").replacingOccurrences(of: "**", with: "")
        numberOne = Self.number(1)
        super.init(frame: .zero)

        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(white: 0.19, alpha: 0.98).cgColor
        box.layer?.cornerRadius = 20
        box.layer?.borderWidth = 1
        box.layer?.borderColor = NSColor(white: 1, alpha: 0.16).cgColor
        box.shadow = Self.softShadow(12)

        let heading = Self.text(title, size: 14, weight: .semibold)
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        let stop = NSImageView(image: Self.symbol("exclamationmark.octagon.fill", 18))
        stop.contentTintColor = NSColor(srgbRed: 0.95, green: 0.4, blue: 0.35, alpha: 1)
        stop.setAccessibilityElement(false)
        stop.setContentHuggingPriority(.required, for: .horizontal)
        stop.setContentCompressionResistancePriority(.required, for: .horizontal)
        var top: NSView = heading
        if everyApp {
            let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.setAccessibilityElement(false)
            icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 22).isActive = true
            heading.preferredMaxLayoutWidth -= 30
            let titled = NSStackView(views: [icon, heading])
            titled.spacing = 8
            top = titled
        }
        content.setViews([top, Self.row(numberOne, one), Self.row(Self.number(2), two)] + (three.map { [Self.row(Self.number(3), $0, chips)] } ?? [])
            + (oops.map { [Self.row(stop, $0)] } ?? []) + (privacy.map { let line = Self.text($0, size: 12); line.preferredMaxLayoutWidth = Self.width - 32; return [line] } ?? []) + (drag.map { [DragTile(text: Self.text($0, size: 12))] } ?? []), in: .top)
        content.setCustomSpacing(14, after: top)
        for v in content.views.dropFirst() { v.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true }

        let close = IconButton("xmark", "Close", size: 11, target: self, action: #selector(tapClose))
        close.contentTintColor = NSColor(white: 0.7, alpha: 1)
        close.keyEquivalent = "\u{1b}"
        close.translatesAutoresizingMaskIntoConstraints = false
        asideButton.contentTintColor = NSColor(white: 0.7, alpha: 1)
        asideButton.translatesAutoresizingMaskIntoConstraints = false
        [content, asideButton, close].forEach(box.addSubview)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            content.topAnchor.constraint(equalTo: box.topAnchor, constant: 16),
            content.widthAnchor.constraint(equalToConstant: Self.width - 32),
            top.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -52),
            close.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -8),
            close.topAnchor.constraint(equalTo: box.topAnchor, constant: 10),
            close.widthAnchor.constraint(equalToConstant: 28),
            close.heightAnchor.constraint(equalToConstant: 28),
            asideButton.trailingAnchor.constraint(equalTo: close.leadingAnchor),
            asideButton.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            asideButton.widthAnchor.constraint(equalToConstant: 28),
            asideButton.heightAnchor.constraint(equalToConstant: 28),
        ])
        let height = ceil(content.fittingSize.height) + 32
        box.frame = NSRect(x: Self.gutter, y: Self.below, width: Self.width, height: height)
        frame = NSRect(x: 0, y: 0, width: Self.width + Self.gutter * 2, height: Self.below + height + Self.catSpace)

        if let image {
            let size = NSSize(width: 72, height: 78), p = NSImage(cgImage: image, size: size)
            picture = p
            mirrored = NSImage(size: size, flipped: false) { r in
                NSGraphicsContext.current?.cgContext.concatenate(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: r.width, ty: 0))
                p.draw(in: r)
                return true
            }
        }
        cat.imageScaling = .scaleProportionallyUpOrDown
        cat.setAccessibilityElement(false)
        arrow.contentTintColor = Brand.orangeOnDark
        arrow.wantsLayer = true
        arrow.shadow = Self.softShadow(4)
        arrow.setAccessibilityElement(false)
        [box, cat, arrow].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func tapClose() { onClose() }
    @objc private func tapAside() { onAside() }

    /// Aims the arrow at a column (from below) or a row (from beside), in this view's coordinates.
    /// The cat stands next to it. Her picture should look up and to the left; it's flipped when the arrow is to her right.
    func point(_ s: Guide.Side, column: CGFloat, row: CGFloat) {
        let top = box.frame.maxY - 6 // her paws rest on the card's edge
        let rightward = s == .left || s == .under && column > box.frame.midX
        let catX = s == .under ? (rightward ? column - 104 : column + 32) : rightward ? box.frame.maxX - 82 : box.frame.minX + 10
        cat.frame = NSRect(x: catX, y: top, width: 72, height: 78)
        let y = min(max(row, 22), box.frame.maxY - 24) - 22
        arrow.frame = switch s {
        case .under: NSRect(x: column - 26, y: top + 2, width: 52, height: 46) // its tip stops short of the + it points at
        case .right: NSRect(x: box.frame.minX - 40, y: y, width: 44, height: 44)
        case .left: NSRect(x: box.frame.maxX - 4, y: y, width: 44, height: 44)
        }
        guard s != side else { return }
        side = s
        asideButton.isHidden = s != .under || done
        cat.image = rightward ? mirrored : picture
        arrow.image = Self.symbol(s == .under ? "arrow.up" : s == .right ? "arrow.left" : "arrow.right", s == .under ? 36 : 32, .heavy)
        arrow.layer?.removeAllAnimations()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let along = s == .under ? "transform.translation.y" : "transform.translation.x"
        let by: CGFloat = s == .right ? -8 : s == .left ? 8 : 4
        let nudge = CABasicAnimation(keyPath: along)
        nudge.fromValue = 0
        nudge.toValue = by
        nudge.duration = 0.6
        nudge.autoreverses = true
        nudge.repeatCount = .infinity
        nudge.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        arrow.layer?.add(nudge, forKey: "nudge")
    }

    func showSuccess() {
        done = true
        asideButton.isHidden = true
        let tick = NSImageView(image: Self.symbol("checkmark.circle.fill", 40))
        tick.contentTintColor = Brand.orangeOnDark
        tick.setAccessibilityElement(false)
        let line = Self.text(job.hasPrefix("press Send") ? "\(Self.appName) can press Send and Voice now." : "\(Self.appName) can \(job) now.", size: 13)
        line.alignment = .center
        let message = NSStackView(views: [tick, Self.text("All set!", size: 16, weight: .semibold), line])
        message.orientation = .vertical
        message.spacing = 8
        message.translatesAutoresizingMaskIntoConstraints = false
        content.isHidden = true
        arrow.isHidden = true
        box.addSubview(message)
        NSLayoutConstraint.activate([message.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                                     message.centerYAnchor.constraint(equalTo: box.centerYAnchor)])
    }

    // MARK: Pieces

    private static func softShadow(_ blur: CGFloat) -> NSShadow {
        let s = NSShadow()
        s.shadowColor = NSColor(white: 0, alpha: 0.4)
        s.shadowBlurRadius = blur
        s.shadowOffset = NSSize(width: 0, height: -blur / 3)
        return s
    }

    private static func symbol(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight)) ?? NSImage()
    }

    private static func number(_ n: Int) -> NSImageView {
        let v = NSImageView(image: symbol("\(n).circle.fill", 20))
        v.contentTintColor = Brand.orangeOnDark
        v.setAccessibilityLabel("Step \(n)")
        v.setContentHuggingPriority(.required, for: .horizontal)
        v.setContentCompressionResistancePriority(.required, for: .horizontal)
        return v
    }

    /// Wrapping text; **double stars** make it bold.
    private static func text(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
        let out = NSMutableAttributedString()
        for (i, part) in s.components(separatedBy: "**").enumerated() {
            out.append(NSAttributedString(string: part, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: i % 2 == 1 ? .bold : weight),
                .foregroundColor: NSColor(white: i % 2 == 1 || weight != .regular ? 1 : 0.88, alpha: 1)]))
        }
        let f = NSTextField(wrappingLabelWithString: "")
        f.attributedStringValue = out
        f.isSelectable = false
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.preferredMaxLayoutWidth = width - 32 - (size == 14 ? 52 : size == 12 ? 84 : 32)
        return f
    }

    /// A numbered step, with app icons to drag at its right end.
    private static func row(_ number: NSImageView, _ s: String, _ chips: [DragChip] = []) -> NSStackView {
        let words = text(s, size: 13)
        if !chips.isEmpty { words.preferredMaxLayoutWidth -= CGFloat(chips.count) * (DragChip.width + 8) }
        let r = NSStackView(views: [number, words] as [NSView] + chips)
        r.alignment = .top
        r.spacing = 8
        return r
    }
}

/// The app's icon, draggable as the app itself, the same as dragging it from Finder.
@MainActor
private final class DragTile: NSView, NSDraggingSource {
    private let icon = NSImageView()

    init(text: NSTextField) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 1, alpha: 0.07).cgColor
        layer?.cornerRadius = 12
        icon.image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityLabel("\(GuideCard.appName) icon, to drag into System Settings")
        toolTip = "Drag \(GuideCard.appName) into System Settings"
        for v in [icon, text] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 52),
            icon.heightAnchor.constraint(equalToConstant: 52),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 10),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 68),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    // The whole tile is the handle, not just the picture.
    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with e: NSEvent) {} // taken here so the drag comes here too

    override func mouseDragged(with e: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(icon.frame, contents: icon.image)
        beginDraggingSession(with: [item], event: e, source: self)
    }

    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
        c == .outsideApplication ? [.copy, .link, .generic] : []
    }
}

/// A small icon of an app on this Mac with its name under it, draggable as the app itself, the same as dragging it from Finder.
@MainActor
private final class DragChip: NSView, NSDraggingSource {
    static let width: CGFloat = 60
    private let icon = NSImageView()
    private let app: URL

    init(app: URL, name: String) {
        self.app = app
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 1, alpha: 0.07).cgColor
        layer?.cornerRadius = 10
        icon.image = NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false))
        icon.imageScaling = .scaleProportionallyUpOrDown
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 10, weight: .medium)
        label.textColor = NSColor(white: 0.88, alpha: 1)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("\(name) icon, to drag into System Settings")
        toolTip = "Drag \(name) into the window that + opens"
        for v in [icon, label] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.setAccessibilityElement(false)
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 36),
            icon.heightAnchor.constraint(equalToConstant: 36),
            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 2),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with e: NSEvent) {}

    override func mouseDragged(with e: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: app as NSURL)
        item.setDraggingFrame(icon.frame, contents: icon.image)
        beginDraggingSession(with: [item], event: e, source: self)
    }

    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
        c == .outsideApplication ? [.copy, .link, .generic] : []
    }
}
