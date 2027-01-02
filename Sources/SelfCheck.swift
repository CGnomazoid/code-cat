import AppKit
import CryptoKit
import ScreenCaptureKit
import SwiftUI

extension Pet {
    // MARK: Self-check (./build.sh check) - draws each state to PNG files, never touches Claude

    /// `parts` leaves out what a change doesn't touch. Each part starts from her sitting still with the box closed, and puts things back.
    func selfCheck(into dir: String, audio: String?, parts: Set<CheckPart> = Set(CheckPart.allCases)) async {
        timer?.invalidate()
        func on(_ p: CheckPart) -> Bool { parts.contains(p) }
        func shot(_ name: String) {
            guard let v = panel.contentView, let big = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * 2, pixelsHigh: Int(v.bounds.height) * 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                let c = NSGraphicsContext(bitmapImageRep: big)?.cgContext else { return }
            c.scaleBy(x: 2, y: 2)
            c.setFillColor(NSColor(white: 0.1, alpha: 1).cgColor); c.fill(v.bounds)
            v.layoutSubtreeIfNeeded(); v.displayIfNeeded(); CATransaction.flush()
            v.layer?.render(in: c)
            try? big.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
        }
        let defaultVoice = CharacterVoices.voice(for: nil, in: store)
        CharacterVoices.save("af_nova", for: "test-pet", in: store)
        expect("voice selection belongs to one pet", CharacterVoices.voice(for: "test-pet", in: store) == "af_nova"
            && CharacterVoices.voice(for: nil, in: store) == defaultVoice)
        store.removeObject(forKey: "petVoices")
        func bare(_ m: Bar.Mode) { bar.apply(m); layoutBar(animated: false) }
        /// Glass only shows in a real picture of the window, with something behind it: half a white page, half a busy one.
        func real(_ name: String) async {
            let b = NSWindow(contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: false)
            b.isReleasedWhenClosed = false
            b.contentView = NSHostingView(rootView: GlassBackdrop())
            b.orderFrontRegardless(); panel.orderFrontRegardless(); defer { b.close() }
            try? await Task.sleep(for: .milliseconds(450))
            guard Screenshot.isAllowed, let screen = panel.screen ?? NSScreen.main, let now = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return print("no real picture of", name) }
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = now.displays.first(where: { $0.displayID == id }) else { return print("no real picture of", name) }
            let c = SCStreamConfiguration(), f = panel.frame
            c.sourceRect = CGRect(x: f.minX - screen.frame.minX, y: screen.frame.maxY - f.maxY, width: f.width, height: f.height)
            c.width = Int(f.width) * 2; c.height = Int(f.height) * 2; c.showsCursor = false
            let both = now.windows.filter { [b.windowNumber, panel.windowNumber].contains(Int($0.windowID)) }
            if let p = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: both), configuration: c) {
                try? Screenshot.png(p)?.write(to: URL(filePath: dir).appending(path: "real-\(name).png"))
            }
        }
        if on(.bar) {
        let usual = feet; move(feet: CGPoint(x: screenArea.midX, y: screenArea.midY)) // clear of every edge
        sit(); bare(.handle); shot("1-handle")
        bare(.buttons); show(sprites.frame(.idle, 2)); shot("2-buttons")
        do { // Her box comes up with the buttons, and a click in it brings the keyboard.
            let spot = NSPoint(x: bar.frame.minX + 120, y: bar.frame.minY + 58), hit = bar.hitTest(spot)
            expect("her box shows with the buttons, and takes a click", !bar.field.isHidden && hit === bar && bar.field.frame.minY > 38)
            await real("empty")
            bar.setText("Plan a picnic for six on Sunday"); shot("2-buttons-draft"); await real("draft")
            let was = bar.onAssistant, wasSend = bar.onSend
            var toThem: [String?] = [], toHer: [String] = []
            bar.onAssistant = { toThem.append($0) }; bar.onSend = { toHer.append($0) }
            func button(_ id: String) -> NSButton? { bar.subviews.compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == id } }
            button("assistant")?.performClick(nil)
            _ = bar.control(bar.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
            bar.setText("  "); button("assistant")?.performClick(nil)
            expect("the assistant button gets the words, Return gives them to her", toThem == ["Plan a picnic for six on Sunday", nil] && toHer == ["Plan a picnic for six on Sunday"])
            bar.onAssistant = was; bar.onSend = wasSend; bar.setText("")
            // Near the bottom of the screen the box stays on it, and she doesn't move.
            let before = feet, low = CGPoint(x: before.x, y: screenArea.minY + barSpace)
            move(feet: low); bare(.handle); bare(.buttons)
            expect("near the bottom of the screen, her box is on it and she's on top of the box", panel.frame.minY + bar.frame.minY >= screenArea.minY && bar.frame.maxY <= cat.frame.minY && lift > 0)
            shot("2-buttons-low"); bare(.handle)
            expect("and when it closes she's back where she was", feet == low && lift == 0 && paws == low)
            move(feet: before); bare(.buttons)
        }
        bare(.compose)
        sit()
        bar.voiceMode = true
        bar.listening = true
        bar.setText("What should we do today?")
        for index in 0..<55 { bar.meter(abs(sin(CGFloat(index) * 0.4)) * 0.8) }
        shot("2-voice"); await real("voice")
        bar.voiceMode = false
        for index in 0..<55 { bar.meter(abs(sin(CGFloat(index) * 0.4)) * 0.8) }
        shot("2-dictating"); await real("dictating")
        bar.listening = false
        bar.setText("")
        bare(.handle)
        move(feet: usual)
        for (n, s) in ["The cat's", "The cat's eyes follow", "The cat's eyes follow the cursor right"].enumerated() {
            bar.field.stringValue = s
            bar.apply(.handle); compose(); layoutBar(animated: false)
            let d = bar.caretOnScreen.flatMap(direction(to:))
            print("caret", s, bar.caretOnScreen ?? .zero, "direction", d ?? -1)
            if let d { show(sprites.gaze(d)) }
            shot("\(n + 3)-typing")
        }
        }
        if let audio {
            let useTiny = ProcessInfo.processInfo.environment["CHECK_TINYASR"] == "1"
            if useTiny {
                do { try await DictationEngine.tiny.prepare() }
                catch { print("FAIL TinyASR", error.localizedDescription); exit(1) }
            }
            store.set((useTiny ? DictationEngine.tiny : .apple).rawValue, forKey: DictationEngine.key)
            bar.setText("")
            startListening(file: URL(fileURLWithPath: audio))
            var updates = 0
            var failure: Error?
            let render = dictation.onText, stopped = dictation.onStop
            dictation.onText = { updates += 1; render($0) }
            dictation.onStop = { failure = $0; stopped($0) }
            while dictation.listening { try? await Task.sleep(for: .milliseconds(50)) }
            dictation.onStop = stopped
            dictation.onText = render
            print("heard", bar.field.stringValue)
            if useTiny, let failure { print("FAIL TinyASR", failure.localizedDescription); exit(1) }
            if useTiny, ProcessInfo.processInfo.environment["CHECK_STREAMING"] == "1", updates < 2 {
                print("FAIL TinyASR produced no partial transcript")
                exit(1)
            }
            if useTiny && bar.field.stringValue.isEmpty {
                print("FAIL TinyASR", bar.field.placeholderAttributedString?.string ?? "")
                exit(1)
            }
            shot("6-dictated")
        }
        // Two minutes of sitting alone, with the mouse still.
        bare(.handle)
        testClock = 10_000
        mouseMoved = 0; lastMouse = .zero
        sit()
        if on(.pet) {
        var log: [String] = [], was = ""
        for _ in 0..<3600 {
            testClock! += 1.0 / 30
            tick(mouse: .zero)
            let s = gaze.map { "look\($0)" } ?? anim.map { "\($0)" } ?? scene?.name ?? "sit"
            if s != was { log.append(String(format: "%.1f ", testClock! - 10_000) + s); was = s }
        }
        print("idle:", log.joined(separator: ", "))
        // Petting: nothing without a click, and it ends when the cursor leaves or rests.
        func hand(_ name: String, _ seconds: Double, click: Bool = true, _ path: (Double) -> CGPoint) {
            sit(); strokes = Petting()
            if click { strokes.begin(at: now) }
            var seen: [String] = [], was = ""
            let start = testClock!
            while testClock! - start < seconds {
                testClock! += 1.0 / 30
                let p = path(testClock! - start), f = cat.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
                tick(mouse: CGPoint(x: f.minX + p.x * f.width, y: f.minY + p.y * f.height))
                let s = pose.map { "\($0.angle)\($0.onHead ? "/head" : "/cheek")\(eyesClosed ? "-closed" : "")" } ?? "none"
                if s != was {
                    seen.append(String(format: "%.1f ", testClock! - start) + s); was = s
                    if pose != nil { shot("pet-\(name)-\(seen.count)") }
                }
            }
            print("pet \(name):", seen.joined(separator: ", "))
        }
        hand("no-click", 3, click: false) { CGPoint(x: 0.5 + 0.2 * sin($0 * 10), y: 0.8) }
        hand("click-and-rest", 4) { _ in CGPoint(x: 0.5, y: 0.75) }
        hand("stroke-then-leave", 5) { CGPoint(x: $0 < 4 ? 0.5 + 0.09 * sin($0 * 8) : 1.4, y: 0.82) }
        hand("body", 3) { CGPoint(x: 0.68, y: 0.3 + 0.1 * sin($0 * 10)) }
        hand("chin", 3) { CGPoint(x: 0.6 + 0.02 * sin($0 * 10), y: 0.44) }
        hand("back", 4) { CGPoint(x: 0.33, y: 0.46 - 0.08 * $0) }
        }
        // New behaviours, on the same fake clock.
        func wait(_ seconds: Double, mouse: CGPoint, until done: () -> Bool = { false }) -> Double {
            let start = testClock!
            while testClock! - start < seconds, !done() { testClock! += 1.0 / 30; tick(mouse: mouse) }
            return testClock! - start
        }
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        secondsAway = { 0 }
        onCall = { nil }; onMusic = { nil }
        calm = { false }
        strokes = Petting(); bare(.handle)
        let area = screenArea, start = fit(CGPoint(x: area.maxX - 200, y: area.minY + 80), in: area)
        move(feet: start); sit()
        let spot = CGPoint(x: area.midX, y: area.midY)
        if on(.toys) {
        var ran = false
        for i in 0..<900 { _ = wait(1, mouse: CGPoint(x: spot.x + CGFloat(i % 40), y: spot.y)) { ran = ran || run != nil; return false } }
        expect("stays put for 15 minutes of mouse use", !ran && feet == start)
        // Toys: she chases, bats, gives up, and goes back to where she was. Pictures are taken along the way.
        do {
            let toyArea = screenArea
            var film: [NSImage] = []
            func still() {
                let w = CGSize(width: 520, height: 260), at = CGPoint(x: min(max(feet.x - 260, toyArea.minX), toyArea.maxX - 520), y: toyArea.minY)
                let catAt = CGRect(x: feet.x - catSize.width / 2 - at.x, y: feet.y - at.y, width: catSize.width, height: catSize.height)
                guard let c = CGContext(data: nil, width: 520, height: 260, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                c.setFillColor(NSColor(white: film.count % 2 == 0 ? 0.86 : 0.8, alpha: 1).cgColor); c.fill(CGRect(origin: .zero, size: w))
                if let i = sprite.contents { c.draw(i as! CGImage, in: catAt) }
                if let t = playing?.toy {
                    c.interpolationQuality = .none
                    if let i = t.shown { c.draw(i, in: t.panel.frame.offsetBy(dx: -at.x, dy: -at.y)) }
                }
                if let i = c.makeImage() { film.append(NSImage(cgImage: i, size: w)) }
            }
            func save(_ name: String) {
                let sheet = NSImage(size: CGSize(width: 520 * 4, height: 260 * CGFloat((film.count + 3) / 4)), flipped: false) { r in
                    for (n, i) in film.enumerated() { i.draw(in: CGRect(x: CGFloat(n % 4) * 520, y: r.height - 260 * CGFloat(n / 4 + 1), width: 520, height: 260)) }
                    return true
                }
                if let t = sheet.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/\(name).png")) }
                film = []
            }
            expect("toy pictures", ToyArt.yarn.count == ToyArt.turns && ToyArt.fish.count == 3 && ToyArt.heart != nil)
            var b = Ball(at: CGPoint(x: 500, y: 700), speed: CGVector(dx: 2400, dy: 1500), radius: 25), inside = true
            let box = CGRect(x: 0, y: 0, width: 1000, height: 800)
            for _ in 0..<1200 { b.step(1.0 / 60, in: box); inside = inside && box.contains(b.at) }
            expect("a hard throw stays on screen and stops", inside && b.isStill)
            let spotBefore = feet
            throwYarn()
            expect("yarn comes out", playing?.toy.kind == .yarn && menu().items.contains { $0.title == "Play With Me" })
            var pats = 0, ranFor = 0.0
            for n in 0..<240 where playing != nil {
                _ = wait(0.1, mouse: spot)
                if n % 5 == 0, film.count < 16 { still() }
                pats = max(pats, playing?.pats ?? 0); if run != nil { ranFor += 0.1 }
                if playing?.bored == true { break }
            }
            save("yarn")
            expect("she chases the yarn and bats it", ranFor > 0.5 && pats == 4)
            if let toy = playing?.toy { // your throw, leftward
                let far: CGFloat = toy.ball.at.x > toyArea.midX ? -1 : 1
                toy.hold(at: toy.ball.at, time: 1, fresh: true)
                for i in 1...5 { toy.hold(at: CGPoint(x: toy.ball.at.x + far * 14, y: toy.ball.at.y + 8), time: 1 + Double(i) * 0.012) }
                _ = wait(0.3, mouse: spot)
                expect("she waits while you hold it", run == nil && toy.held)
                toy.letGo(time: 1.065)
                expect("it keeps your throw", toy.ball.speed.dx * far > 600 && toy.ball.speed.dy > 300)
                _ = wait(1.5, mouse: spot) { run != nil }
                expect("throwing it again gets her going", run != nil && playing?.bored == false)
            }
            _ = wait(60, mouse: spot) { playing == nil && goingHome == nil && run == nil }
            expect("she gets bored, tidies up and goes back to her spot", playing == nil && feet == spotBefore)
            _ = wait(2, mouse: spot)
            giveTreat()
            for n in 0..<60 where playing != nil { _ = wait(0.1, mouse: spot); if n % 3 == 0, film.count < 12 { still() } }
            save("treat")
            _ = wait(12, mouse: spot) { goingHome == nil && run == nil && anim == nil }
            expect("eats the treat and goes back", playing == nil && treats.count == 1 && feet == spotBefore)
            throwYarn(); _ = wait(1, mouse: spot)
            bar.apply(.compose); _ = wait(0.1, mouse: spot)
            expect("the toy goes away when you type to her", playing == nil && feet == spotBefore)
            bar.apply(.handle); calm = { true }; isCalm = true
            throwYarn(); var everRan = false
            _ = wait(40, mouse: spot) { everRan = everRan || run != nil; return playing == nil }
            expect("no running with Reduce Motion", !everRan)
            calm = { false }; isCalm = false; endPlay(goHome: false); goingHome = nil; treats = []; watch = nil
            thought.close(); move(feet: spotBefore); sit()
        }
        }
        if on(.pet) { checkCarrying(into: dir) }
        // Pointer-sized while she works for you.
        if on(.pet) {
            let big = catSize, from = feet, target = CGRect(x: area.midX, y: area.midY, width: 90, height: 24)
            let art = sprite.frame
            onTask = true; goTiny()
            _ = wait(2, mouse: spot) { isRightSize }
            expect("shrinks to about the pointer's size for a task", abs(catSize.height - Pet.tinyHeight) < 0.5 && abs(sprite.frame.height - Pet.tinyHeight) < 1 && feet == from && bar.isHidden)
            expect("her bubble stays where she was", workBubble?.feet == from && workBubble?.cat == big)
            let to = spotBeside(target), her = CGRect(x: to.x - catSize.width / 2, y: to.y, width: catSize.width, height: catSize.height)
            expect("stands right beside what she'll click, not on it", her.maxX <= target.minX + 4 && target.minX - her.maxX < 6 && her.midY > target.minY && her.midY < target.maxY)
            run = Run(to: { to }, speed: 900, until: now + 2.5) { _ in }
            _ = wait(0.3, mouse: spot); let onTheWay = run != nil && anim == .runLeft && !bar.frame.isEmpty; shot("tiny-run")
            _ = wait(4, mouse: spot) { run == nil }
            expect("runs there small", onTheWay && hypot(feet.x - to.x, feet.y - to.y) < 1.5 && tiny)
            _ = wait(3, mouse: spot)
            expect("and stays small while the task goes on", tiny && isRightSize)
            onTask = false; goingHome = (from, now + 0.8)
            _ = wait(0.5, mouse: spot); let waits = tiny
            _ = wait(12, mouse: spot) { !tiny && isRightSize }
            expect("runs home, then grows back", waits && feet == from && catSize == big && abs(sprite.frame.height - art.height) < 0.5 && !bar.isHidden && workBubble == nil); shot("tiny-after")
            calm = { true }; isCalm = true; onTask = true; goTiny(); _ = wait(0.2, mouse: spot)
            expect("with Reduce Motion she just changes size", isRightSize && tiny)
            onTask = false; _ = wait(0.3, mouse: spot); calm = { false }; isCalm = false
            expect("and back", isRightSize && !tiny && catSize == big)
            goingHome = nil; move(feet: from); sit()
        }
        if on(.pet) {
        secondsAway = { 400 }
        _ = wait(60, mouse: spot) { dozing }
        expect("dozes when you're away", dozing)
        _ = wait(8, mouse: spot)
        expect("curls up and keeps breathing", dozing && scene?.name == "asleep" && scene!.at >= scene!.loopFrom!); shot("asleep")
        secondsAway = { 0 }
        let onHer = CGPoint(x: feet.x, y: feet.y + catSize.height * 0.4)
        _ = wait(5, mouse: onHer) { !dozing }
        noticeBanner(in: CGRect(x: 0, y: 0, width: 300, height: 80), now); hear(URL(string: "code-cat://done?id=z")!); _ = wait(2, mouse: spot) { !dozing }
        expect("sleeps on when you're back, the cursor touches her, or a message arrives", dozing)
        strokes.begin(at: now); _ = wait(0.3, mouse: onHer) { !dozing }
        expect("wakes when she's clicked", !dozing)
        strokes = Petting(); _ = wait(2, mouse: spot)
        fallAsleep(); _ = wait(6, mouse: spot); hear(URL(string: "code-cat://needs?id=z")!)
        expect("wakes when Claude needs an answer", !dozing)
        waiting = [:]; bar.alert = false; sit(); _ = wait(2, mouse: spot)
        _ = wait(1, mouse: spot)
        for (n, strip) in [("licking", sprites.lick(times: 2)), ("yawning", sprites.yawn)] {
            let there = act(n, strip); let took = wait(6, mouse: spot) { scene == nil }
            expect(String(format: "\(n) plays once and ends (%.1fs)", took), there && scene == nil && took > 1 && took < 4)
        }
        }
        if on(.alerts) {
        sit()
        hear(URL(string: "code-cat://needs?id=a&from=claude-desktop")!)
        expect("needs you: waiting pose", anim == .waiting && bar.alert)
        _ = wait(5, mouse: spot); shot("7-needs-you")
        hear(URL(string: "code-cat://needs?id=b&from=cli")!)
        hear(URL(string: "code-cat://prompt?id=a")!)
        expect("answering one session leaves the other", waiting.count == 1 && bar.alert)
        _ = wait(0.3, mouse: spot)
        hear(URL(string: "code-cat://done?id=b")!)
        expect("done: jumps, nothing waiting", anim == .jump && !bar.alert)
        _ = wait(3, mouse: spot)
        hear(URL(string: "code-cat://failed?id=b")!)
        expect("failed: sad", anim == .sad)
        _ = wait(5, mouse: spot)
        waiting = [:]; working = [:]
        hear(URL(string: "code-cat://nonsense?id=b")!)
        expect("ignores unknown messages", anim != .sad && waiting.isEmpty && working.isEmpty)
        hear(URL(string: "code-cat://needs?id=1&from=claude-desktop&tab=local_abc-1")!)
        _ = wait(0.1, mouse: spot)
        hear(URL(string: "code-cat://needs?id=2&from=claude-desktop&tab=bad%26x%3D1")!)
        let links = [nextWaitingLink(), nextWaitingLink()].map { $0?.absoluteString ?? "" }
        expect("opens the longest-waiting session first, drops odd ids", links == ["claude://code/needs-input?session=local_abc-1", "claude://code/needs-input"])
        hear(URL(string: "code-cat://needs?id=3&from=codex&app=com.apple.finder")!)
        hear(URL(string: "code-cat://needs?id=4&from=pi&app=bad%20id")!)
        let terminal = nextWaitingLink(), nowhere = nextWaitingLink()
        expect("a terminal session brings its app forward, drops odd app ids, the rest clear", terminal?.lastPathComponent == "Finder.app" && nowhere == nil && waiting.isEmpty)
        bar.alert = false
        sit()
        lastReaction = nil
        hear(URL(string: "code-cat://prompt?id=w")!)
        expect("a prompt marks the session working", working.count == 1)
        hear(URL(string: "code-cat://needs?id=x")!)
        _ = wait(2, mouse: spot)
        hear(URL(string: "code-cat://done?id=w")!)
        expect("needs you outranks another session finishing", anim == .waiting && bar.alert && working.isEmpty)
        hear(URL(string: "code-cat://prompt?id=x")!); hear(URL(string: "code-cat://done?id=x")!)
        _ = wait(3, mouse: spot)
        nextClaudeCheck = 0; sit()
        _ = wait(0.1, mouse: spot)
        waiting = [:]; working = [:]; bar.alert = false
        }
        if on(.pet) {
            // The jump between looking and facing you should happen behind closed eyes, and be quick.
            sit(); _ = wait(4, mouse: spot) { gaze == nil && anim == nil }; sit(); nextFidget = 1e9
            let astra = sprites; sprites = astra.plain()
            let there = CGPoint(x: feet.x - 400, y: feet.y + catSize.height * 0.66)
            var shut = false
            let turn = wait(1, mouse: there) { shut = shut || eyesShut; return gaze != nil }
            var closing = false
            _ = wait(6, mouse: there) { gaze == nil }
            closing = blinkEnds != nil && frame == 2
            let back = wait(1, mouse: there) { anim == nil }
            expect(String(format: "blinks into a look (%.2fs) and back out (%.2fs)", turn, back), shut && closing && turn < 0.15 && back <= 0.31)
            sprites = astra
            for (side, x, d) in [("right", 400.0, 4), ("left", -400.0, 12)] {
            sit(); nextFidget = 1e9
            let right = CGPoint(x: feet.x + x, y: there.y)
            var steps = 0, blinked = false
            _ = wait(1, mouse: right) { steps = max(steps, turnStep); blinked = blinked || eyesShut; return gaze != nil }
            expect("turns \(side) through the in-between frame, no blink", steps == 1 && !blinked && gaze == d)
            _ = wait(6, mouse: right) { turningBack != nil }
            let home = wait(1, mouse: right) { turningBack == nil }
            expect(String(format: "and back the same way (%.2fs)", home), anim == nil && gaze == nil && home < 0.3)
            }
        }
        if on(.menu) {
        store.set(true, forKey: "menuBar"); updateMenuBar()
        let bar1 = menuBar.isShown, items = NSMenu()
        menuBar.menuNeedsUpdate(items)
        store.set(false, forKey: "menuBar"); updateMenuBar()
        let old = feet
        sitUpTop(); _ = wait(4, mouse: spot) { run == nil }
        expect("sits in the top right corner when asked", screenArea.maxX - feet.x < catSize.width && screenArea.maxY - feet.y < catSize.height + 20)
        place(feet: old); savePosition(); sit()
        expect("menu bar icon turns on and off", bar1 && !menuBar.isShown && items.items.first?.title == "Come Sit Up Here" && items.items.last?.title == "Quit Code Cat" && menu().items.contains { $0.title == "Assistant" })
        }
        if on(.calls) {
        store.set(true, forKey: "calls")
        sit(); onCall = { .call }; nextCallCheck = 0
        _ = wait(0.1, mouse: spot)
        let rang = !phone.isHidden && anim == .jump && phoneArt.count == 4 && phone.contents != nil
        _ = wait(3, mouse: spot); shot("phone")
        onCall = { .ai(DesktopApp.claude.bundleID) }
        _ = wait(3, mouse: spot); shot("phone-claude")
        expect("talking to an AI puts its icon on the phone", phoneArt.count == 4 && phoneFor == .ai(DesktopApp.claude.bundleID))
        onCall = { .ai(DesktopApp.chatGPT.bundleID) }
        _ = wait(3, mouse: spot); shot("phone-chatgpt")
        onCall = { .other }
        var looks: Set<String> = []
        for n in [NSAppearance.Name.aqua, .darkAqua] {
            NSApp.appearance = NSAppearance(named: n)
            for (name, k) in [("call", Calls.Kind.call), ("claude", .ai(DesktopApp.claude.bundleID)), ("mic", .other)] {
                onCall = { k }
                _ = wait(3, mouse: spot); shot("phone-\(name)-\(n == .aqua ? "light" : "dark")")
                looks.insert(phoneLook + "\(k)")
            }
        }
        NSApp.appearance = nil
        expect("the phone follows light and dark mode", looks.count == 6 && phoneArt.count == 4)
        onCall = { nil }
        _ = wait(3, mouse: spot)
        expect("a phone comes up during a call, then goes", rang && phone.isHidden)
        expect("knows calls, AIs and everything else apart", ["com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams2"].allSatisfy { Calls.kind(of: $0) == .call }
            && ["local.codecat", "com.apple.CoreSpeech"].allSatisfy { Calls.kind(of: $0) == nil }
            && ["com.apple.VoiceMemos", "com.google.Chrome.helper", "com.apple.WebKit.GPU", ""].allSatisfy { Calls.kind(of: $0) == .other }
            && Calls.kind(of: "com.anthropic.claudefordesktop.helper") == .ai("com.anthropic.claudefordesktop"))
        print("using the microphone now:", Calls.listeners())
        print("playing sound now:", Calls.sounds().filter(\.isPlaying).map(\.bundle))
        checkMusic(dir, spot: spot, wait: { _ = wait($0, mouse: spot) }, shot: shot, expect: expect)
        }
        if on(.bar) {
        let icons = ["square.and.pencil", "mic", "camera.viewfinder", "waveform", "text.bubble", "gearshape"].compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil)?.fitted(to: 16) }
        expect("her buttons are all one height", icons.count == 6 && icons.allSatisfy { $0.size.height == 18 })
        }
        if on(.menu) {
        expect("hides along with whoever she talks to", Brain.claude.companion == DesktopApp.claude.bundleID && Brain.chatGPT.companion == DesktopApp.chatGPT.bundleID
            && Brain.ollama.companion != nil && [.siri, .apple, .server].allSatisfy { (b: Brain) in b.companion == nil && !b.companionIsClosed })
        }
        if on(.alerts) {
        act("licking", sprites.lick(times: 4)) // even in the middle of a wash
        noticeBanner(in: NSScreen.screens[0].frame, now)
        _ = wait(1, mouse: spot)
        expect("looks at a banner", gaze != nil && gaze == watch.flatMap { direction(to: $0.point) })
        _ = wait(6, mouse: spot)
        expect("then stops", watch == nil)
        closeBubble()
        _ = watchers.stop("")
        _ = watchers.startTimer(said: "remind me in 2 seconds to stretch", detail: "")
        expect("a reminder is listed", watchers.list().contains("the reminder to stretch"))
        _ = watchers.startTimer(said: "set a timer for an hour", detail: "")
        _ = watchers.stop("the stretch reminder")
        expect("cancels the reminder they name, keeps the timer", watchers.all.map(\.isTimer) == [true] && !watchers.list().contains("stretch"))
        _ = watchers.stop("timer")
        _ = watchers.startTimer(said: "remind me in 2 seconds to stretch", detail: "")
        try? await Task.sleep(for: .seconds(6))
        expect("says the reminder when it's time", bubble.model.answer == "Reminder: stretch." && watchers.all.isEmpty)
        expect("nothing said is still saved", store.data(forKey: Watchers.key) == nil)
        closeBubble()
        _ = watchers.startTimer(said: "remind me to water the plants in an hour", detail: "")
        _ = watchers.startFocus(said: "help me focus for 40 minutes", detail: "")
        expect("focusing: no thoughts of her own", watchers.isFocusing && !mayThink)
        // Quit and open again, before and after they're due.
        let later = Watchers(pet: self)
        later.restore(from: store)
        expect("after a restart they're still coming", later.all.map(\.isFocus) == [false, true] && later.list().contains("water the plants"))
        let saved = store.data(forKey: Watchers.key)
        _ = watchers.stop("focus session")
        expect("ending focus keeps the reminder", !watchers.isFocusing && watchers.all.map(\.isTimer) == [true])
        _ = watchers.stop("")
        expect("cancelled ones don't come back", store.data(forKey: Watchers.key) == nil)
        store.set(saved, forKey: Watchers.key)
        watchers.restore(from: store, now: Date(timeIntervalSinceNow: 7200))
        expect("due while closed: kept until it's said", watchers.all.isEmpty && store.data(forKey: Watchers.key) != nil)
        try? await Task.sleep(for: .seconds(4))
        expect("says what came due while closed", bubble.model.answer.hasPrefix("While I was closed: your focus time ended at ") && bubble.model.answer.contains("reminder to water the plants") && store.data(forKey: Watchers.key) == nil)
        closeBubble()
        }
        if on(.bar) {
        compose()
        _ = wait(2, mouse: spot) { bar.mode == .compose }
        expect("clicking the box starts a message", bar.mode == .compose && run == nil)
        }
        if on(.chats) {
            // While her own answer is open, her button carries on with her and the assistant button goes to the assistant.
            func herAnswer() { closeBubble(); setBar(.handle); say("Hello."); talkingToPet = true; setBar(.buttons) }
            herAnswer(); bar.onPet()
            expect("her button carries on the chat with her", talkingToPet && bubble.isOpen && bar.mode == .compose && bar.petName == sprites.name)
            let picked = brain; brain = .ollama // one with no app, so nothing opens
            herAnswer(); bar.onAssistant(nil)
            expect("the assistant button leaves her chat", !talkingToPet && !bubble.isOpen && bar.mode == .compose)
            brain = picked
            closeBubble(); setBar(.handle)
            checkPetChats(shot: { name in
                guard let v = self.bubble.panel.contentView else { return }
                for _ in 0..<4 { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
                self.bubble.place(feet: self.feet, cat: self.catSize, in: self.screenArea); v.layoutSubtreeIfNeeded()
                guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
            }, bar: shot, expect: expect)
            compose()
        }
        if on(.bar) {
        compose()
        do {
            // Tab goes round everyone who's set up and comes back, and what's typed survives.
            let before = store.string(forKey: "brain"), first = brain
            store.set([first.rawValue], forKey: "picked")
            expect("Siri and Apple Intelligence wait until you pick them", [Brain.siri, .apple].allSatisfy { $0 == first || !$0.isSetUp(store) })
            shot("8-tab-alone")
            store.set(Brain.allCases.map(\.rawValue), forKey: "picked"); compose()
            let ready = Brain.allCases.filter { $0 == brain || $0.isReady(store) }
            func press(_ s: Selector) { _ = bar.control(bar.field, textView: NSTextView(), doCommandBy: s) }
            bar.setText(""); shot("8-tab-hint")
            store.set("apple", forKey: "brain"); brainChanged(); shot("8-tab-hint-long")
            store.set(first.rawValue, forKey: "brain"); brainChanged()
            bar.setText("What should I name my boat? Something with a pun")
            var seen = [brain]
            for _ in ready.dropFirst() { press(#selector(NSResponder.insertTab(_:))); seen.append(brain); shot("9-tab-\(brain)") }
            press(#selector(NSResponder.insertTab(_:)))
            expect("tab goes round \(ready.map(\.rawValue)) and back", seen == ready.sorted { a, b in seen.firstIndex(of: a)! < seen.firstIndex(of: b)! } && Set(seen) == Set(ready) && brain == first)
            press(#selector(NSResponder.insertBacktab(_:)))
            expect("shift-tab goes back one", brain == seen.last)
            expect("the draft survives switching", bar.field.stringValue.hasPrefix("What should I name") && bar.mode == .compose)
            store.set(before, forKey: "brain"); brainChanged(); bar.setText(""); store.removeObject(forKey: "picked")
        }
        do {
            var sent: String?
            let was = bar.onSend
            bar.onSend = { sent = $0 }
            bar.setText(""); bar.picture = sprites.frame(.idle, 0); shot("10-picture")
            _ = bar.control(bar.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
            expect("a screenshot can go without words", sent == "Take a look at this screenshot.")
            bar.setText("Why is this button purple?"); shot("10-picture-text")
            bar.picture = nil; bar.setText(""); sent = nil
            _ = bar.control(bar.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
            expect("nothing to send without either", sent == nil)
            bar.onSend = was
            let board = NSPasteboard.withUniqueName()
            board.clearContents(); board.setString("mine", forType: .string)
            let borrowed = Screenshot.borrowClipboard(for: sprites.frame(.idle, 0), on: board)
            let held = board.data(forType: .png) != nil
            borrowed?.giveBack(to: board)
            expect("the clipboard is given back", held && board.string(forType: .string) == "mine")
            board.releaseGlobally()
        }
        setBar(.handle)
        expect("and it closes again", bar.mode == .handle)
        }
        if on(.sending) { // What she does after sending, for every way it can end.
            func after(_ o: DesktopApp.Outcome, _ app: DesktopApp, picture: Bool = false) -> (mood: Anim?, draft: Bool, said: String?) {
                closeBubble(); sit(); bar.setText("Buy milk")
                sent(o, to: app, picture: picture)
                defer { closeBubble(); bar.setText("") }
                return (anim, bar.field.stringValue == "Buy milk", bubble.isOpen ? bubble.model.answer : nil)
            }
            let ok = after(.done, .claude), lost = after(.openedOnly(.noButton), .claude), pic = after(.openedOnly(.noPicture), .claude, picture: true)
            let siri = after(.openedOnly(.noMessage), .siri), shut = after(.failed, .claude), unseen = after(.openedOnly(.noWindow), .claude)
            expect("only jumps for joy when it was really sent", ok.mood == .jump && [lost, pic, siri, shut, unseen].allSatisfy { $0.mood != .jump })
            expect("says what to do when it wasn't", ok.said == nil && lost.said?.contains("Return") == true && pic.said?.contains("⌘V") == true && siri.said != nil && shut.said != nil)
            expect("keeps your message unless the app has it", !ok.draft && !lost.draft && siri.draft && shut.draft && unseen.draft)
            let waits = after(.openedOnly(.leftForYou), .claude), stale = after(.openedOnly(.notNew), .claude)
            expect("with Send right away off, it waits in the app quietly", waits.mood != .sad && !waits.draft && waits.said == nil)
            expect("a chat that didn't load gets nothing pasted, so she keeps it", stale.draft && stale.said?.contains("didn't load") == true)
            let blind = after(.openedOnly(.pastedUnseen), .chatGPT)
            expect("pasted where she couldn't check: says so and keeps a copy", blind.draft && blind.said?.contains("Return") == true && blind.mood != .jump)
            expect("finds the words in a box even with formatting", DesktopApp.Page.has("**Hi** there\n", "Hi there") && !DesktopApp.Page.has("", "Hi there"))
            let clipOnly = after(.openedOnly(.notAllowed), .claude), siriPasted = after(.openedOnly(.notAllowed), .siri)
            expect("without Advanced, the link fills it in and she says Return; Siri's waits on the clipboard for ⌘V", !clipOnly.draft && clipOnly.said?.contains("Return") == true && clipOnly.mood != .sad
                   && !siriPasted.draft && siriPasted.said?.contains("⌘V") == true && siriPasted.mood != .sad)
            let pressWas = store.object(forKey: "advPress")
            store.set(false, forKey: "advPress")
            expect("she presses nothing in other apps unless Paste and send for you is on", !DesktopApp.claude.canPress && !DesktopApp.chatGPT.canPress)
            store.set(pressWas, forKey: "advPress")
            let squash = DesktopApp.Page.squash
            expect("compares only letters and digits", squash("**Why** is it\n- purple?") == squash("Why is it purple") && squash("🙂").isEmpty)
            let lent = NSPasteboard.withUniqueName()
            lent.clearContents(); lent.setString("mine", forType: .string)
            let loan = DesktopApp.ClipboardLoan(board: lent)
            loan.put("Buy milk"); let words = lent.string(forType: .string) == "Buy milk"
            loan.put(png: Screenshot.png(sprites.frame(.idle, 0)) ?? Data()); let pasted = lent.data(forType: .png) != nil && lent.string(forType: .string) == nil
            loan.giveBack()
            expect("pastes words, then a picture, then gives the clipboard back", words && pasted && lent.string(forType: .string) == "mine")
            lent.releaseGlobally()
            finish(.openedOnly(.noButton), voiceIn: "Claude")
            expect("says why voice didn't start", anim == .sad && bubble.model.answer.contains("voice")); closeBubble()
            // A terminal command is shown whole, in code letters, and waits.
            bubble.open()
            bubble.model.busy = true
            let c = "find ~/Downloads -iname \"*.zip\" | wc -l", about = Terminal.explain((try? Terminal.parse(c)) ?? [])
            let may = Task { await confirmAction("Can I run this command?", command: c, about: about, yes: "Run It") }
            try? await Task.sleep(for: .milliseconds(400))
            expect("asks before a terminal command, with the whole command and a yes or no", bubble.model.question?.command == c && bubble.model.question?.yes == "Run It"
                   && about == "Searches “Downloads” and the folders inside it for names like *.zip, then counts what it found. It can't change anything.")
            await picture(of: bubble.panel.contentView, dir + "/terminal-question.png")
            bubble.panel.appearance = NSAppearance(named: .darkAqua); await picture(of: bubble.panel.contentView, dir + "/terminal-question-dark.png"); bubble.panel.appearance = nil
            bubble.model.question?.answer(false); let ran = await may.value
            let other = Task { await confirmAction("Run your shortcut “Movie Night”") }
            try? await Task.sleep(for: .milliseconds(200)); await picture(of: bubble.panel.contentView, dir + "/action-question.png")
            pendingAction?(false); _ = await other.value
            // The plan above the step she's on, then the one question, then how it went.
            bubble.model.asked = .init(asked: "archive the email from Acme Billing", answer: "", picture: false)
            bubble.model.answer = "I’ll archive the email from Acme Billing. I’ll ask before the part that counts.\n\nClicking “Acme Billing, Invoice 2211”…"
            await picture(of: bubble.panel.contentView, dir + "/steps-plan.png")
            let step = Task { await confirmAction("Click “Archive” in Mail", about: "This is for: “archive the email from Acme Billing”") }
            try? await Task.sleep(for: .milliseconds(200)); await picture(of: bubble.panel.contentView, dir + "/steps-question.png")
            expect("a question about a step says what it's for", bubble.model.question?.title == "Click “Archive” in Mail?" && bubble.model.question?.about.contains("Acme Billing") == true)
            pendingAction?(false); _ = await step.value
            bubble.model.answer = "Done! I pressed “Acme Billing, Invoice 2211” and pressed “Archive”."; bubble.model.busy = false
            await picture(of: bubble.panel.contentView, dir + "/steps-done.png")
            bubble.model.asked = nil; bubble.model.busy = true
            expect("the question goes once it's answered", bubble.model.question == nil)
            expect("she asks unless they've said to skip it", !Advanced.skipsAsking(store))
            store.set(true, forKey: Advanced.skipKey)
            let went = await confirmAction("Can I run this command?", command: c, about: about, yes: "Run It")
            expect("with permissions skipped she goes ahead, and still shows the command", went && bubble.model.question == nil && pendingAction == nil && bubble.model.answer.contains(c))
            store.removeObject(forKey: Advanced.skipKey)
            expect("Not Now means no", !ran)
            chat = Chat(brain: .server, store: store); bubble.model.answer = "Half an ans"; bubble.model.busy = true; bubble.open()
            bubble.model.close()
            expect("Stop keeps the answer so far", bubble.isOpen && !bubble.model.busy && bubble.model.answer == "Half an ans" && chat != nil)
            bubble.model.close(); expect("then Close closes it", !bubble.isOpen && chat == nil); bubble.model.answer = ""
            bar.micIsOn = false; bar.listening = true; let early = bar.field.placeholderAttributedString?.string
            bar.micIsOn = true; let on = bar.field.placeholderAttributedString?.string; bar.listening = false
            expect("only says Listening once the microphone is on", early == "Getting ready…" && on == "Listening…")
            bar.micIsOn = true; bar.listening = true; bar.petName = sprites.name
            let savedBrain = brain; brain = .apple
            send("/new")
            let afterSlashHint = bar.field.placeholderAttributedString?.string
            expect("clears Listening hint after sending a slash command", !bar.listening && afterSlashHint == "Ask \(sprites.name)")
            brain = savedBrain; closeBubble(); setBar(.handle)
            bar.voiceMode = true; bar.statusHint = "Thinking…"
            let thinkingHint = bar.field.placeholderAttributedString?.string
            bar.voiceMode = false
            let afterVoiceHint = bar.field.placeholderAttributedString?.string
            expect("voice mode shows Thinking and restores Ask hint when ended", thinkingHint == "Thinking…" && afterVoiceHint == "Ask \(bar.petName)")
            expect("only Apple Speech and TinyASR are available, defaulting to Apple", DictationEngine.allCases == [.apple, .tiny] && DictationEngine.selected(UserDefaults(suiteName: "codecat-default-check-\(getpid())")!) == .apple)
            expect("plainSpeech strips markdown", VoiceSpeaker.plainSpeech("**Hello** `world` [link](https://example.com)") == "Hello world link")
            sit()
        }
        if on(.space) { // Full screen: she steps out, except over the apps you pick.
            var filling: String? = "com.apple.Safari"
            fullScreenApp = { _ in filling }
            store.set(true, forKey: "hideFullScreen"); welcome.close(); bar.apply(.handle); setHidden(false)
            _ = wait(1, mouse: .zero)
            let gone = hidden
            filling = DesktopApp.claude.bundleID; _ = wait(1, mouse: .zero)
            let overClaude = !hidden
            filling = "com.apple.Safari"; _ = wait(1, mouse: .zero); store.set(false, forKey: "hideFullScreen"); _ = wait(1, mouse: .zero)
            let switchedOff = !hidden
            store.set(true, forKey: "hideFullScreen"); _ = wait(1, mouse: .zero); filling = nil; _ = wait(1, mouse: .zero)
            expect("hides when an app goes full screen, stays over Claude, and comes back when it ends or is switched off", gone && overClaude && switchedOff && !hidden)
            fullScreenApp = { _ in nil }; panel.alphaValue = 1
        }
        if on(.menu) { // Hide in Menu Bar, and back.
            let was = store.bool(forKey: "menuBar"); store.set(false, forKey: "menuBar")
            tuckAway(); _ = wait(3, mouse: .zero)
            let away = hidden && menuBar.isShown && tucked
            let short = menu().items.map(\.title).contains("Hide in Menu Bar")
            showFromMenuBar(); _ = wait(1, mouse: .zero)
            expect("Hide in Menu Bar tucks her away, keeps the menu bar cat, and Show brings her back", away && short && !hidden && !tucked && !menuBar.isShown)
            store.set(was, forKey: "menuBar"); updateMenuBar(); panel.alphaValue = 1
        }
        if on(.space) {
        checkSpace(into: dir, expect) { [self] seconds, mouse, done in
            let start = testClock!
            while testClock! - start < seconds, !done() { testClock! += 1.0 / 30; tick(mouse: mouse) }
        }
        }

        if on(.pets) {
        // Other people's pets.
        let extra = URL(fileURLWithPath: dir).deletingLastPathComponent().appending(path: "pets")
        for f in ((try? FileManager.default.contentsOfDirectory(at: extra, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) {
            guard ["png", "webp"].contains(f.pathExtension) else { continue }
            do {
                sprites = try PetShelf.open(PetShelf.Entry(name: f.lastPathComponent, sheet: f))
                print("pet  ", f.lastPathComponent, Anim.allCases.map { sprites.count($0) }, "gaze", sprites.hasGaze)
                sit(); _ = wait(10, mouse: spot); _ = wait(3, mouse: CGPoint(x: spot.x + 5, y: spot.y))
                strokes.begin(at: now)
            } catch { print("no   ", f.lastPathComponent, "-", error.localizedDescription) }
        }
        for e in PetShelf.fromChatGPT(in: extra.appending(path: "chatgpt")) { print("found", e.name, "-", e.sheet.lastPathComponent) }
        for f in ((try? FileManager.default.contentsOfDirectory(at: extra, includingPropertiesForKeys: nil)) ?? []).filter({ $0.pathExtension == "zip" }).sorted(by: { $0.path < $1.path }) {
            do {
                let e = try PetShelf.add(f)
                print("added", f.lastPathComponent, "as", e.name)
                try FileManager.default.removeItem(at: e.sheet) // leave no test pets behind
            } catch { print("no   ", f.lastPathComponent, "-", error.localizedDescription) }
        }
        }
        testClock = nil
        if on(.sending) {
        for app in [DesktopApp.claude, .chatGPT] { print("link", app.link!("a+b & c?\nd/é 🐈")) }
        expect("reasoning is hidden", Chat.withoutThinking("<think>hm</think>\n\nHi") == "Hi" && Chat.withoutThinking("<think>hm") == "" && Chat.withoutThinking("<th") == "" && Chat.withoutThinking("a < b") == "a < b")
        expect("plain http only at home", ["http://localhost:1/v1", "http://192.168.1.5/v1", "http://mini.local/v1", "https://api.example.com/v1"].allSatisfy { (try? Server.url($0, "x")) != nil }
            && ["http://api.example.com/v1", "http://192.168.evil.com/v1", "http://10.0.0.1.evil.com", "ftp://localhost", "", "localhost:1234"].allSatisfy { (try? Server.url($0, "x")) == nil })
        }
        if on(.updates) { await checkUpdates(into: dir) }
        exit(0)
    }

    /// Finding empty space, on made-up screens. Nothing here looks at the real one.
    private func checkSpace(into dir: String, _ expect: (String, Bool) -> Void, _ wait: (Double, CGPoint, () -> Bool) -> Void) {
        let screen = NSScreen.screens.first { $0.visibleFrame == screenArea }!.frame, area = screenArea
        let was = (windowsNow, look, feet, frontApp)
        defer { (windowsNow, look, frontApp) = (was.0, was.1, was.3); move(feet: was.2); for k in ["roam", "perch", "stayPut"] { store.set(false, forKey: k) }; store.removeObject(forKey: "pinnedApp"); roaming = Roaming() }
        let whole = Space.Window(frame: area, front: true)
        enum Screen: String { case page, busy, dark, blank }
        func draw(_ kind: Screen) -> Space.Picture {
            let w = Int(screen.width / 4), h = Int(screen.height / 4)
            let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.scaleBy(x: 0.25, y: 0.25)
            c.setFillColor(NSColor(white: kind == .dark ? 0.12 : 1, alpha: 1).cgColor); c.fill(CGRect(origin: .zero, size: screen.size))
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            // Text everywhere but the right third, or everywhere at all.
            let words = String(repeating: "She sat by the window and watched the rain come down. ", count: 12) as NSString
            let ink = NSColor(white: kind == .dark ? 0.75 : 0.15, alpha: 1), width = kind == .busy ? screen.width : screen.width * 0.66
            if kind != .blank { for y in stride(from: 0, to: screen.height, by: 20) {
                words.draw(in: CGRect(x: 0, y: y, width: width, height: 18), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: ink])
            } }
            NSGraphicsContext.restoreGraphicsState()
            let i = c.makeImage()!
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "space-\(kind.rawValue).png"))
            return Space.Picture(i, frame: screen)!
        }
        let middle = CGPoint(x: area.midX.rounded(), y: (area.midY - catSize.height / 2).rounded()), away = CGPoint(x: area.minX + 5, y: area.maxY - 5)
        let her = covered(at: middle)
        var pictures: [Screen: Space.Picture] = [:]
        for kind in [Screen.page, .busy, .dark, .blank] { pictures[kind] = draw(kind) }
        // Where the text really ends, since lines wrap early.
        let page = pictures[.page]!
        let lastInk = (0..<page.width).last { x in (0..<page.height).contains { page.bytes[($0 * page.width + x) * 4] < 200 } }!
        let margin = screen.minX + CGFloat(lastInk + 1) * 4
        func space(_ k: Screen?, _ w: [Space.Window]) -> Space { Space(area: area, windows: w, picture: k.flatMap { pictures[$0] }, her: her.size) }
        for k in [Screen.page, .dark] {
            let s = space(k, [whole]), to = s.better(than: her, avoiding: [])
            expect(String(format: "\(k): leaves the text (%.2f) for the empty margin (%.2f)", s.score(her), to.map(s.score) ?? -1), to.map { $0.minX >= margin - 4 && $0.minX < margin + 40 && area.contains($0) } ?? false)
            let there = to ?? her
            expect("\(k): stays once she's there", s.better(than: there, avoiding: []) == nil)
            let other = s.better(than: her, avoiding: [there])
            expect("\(k): keeps off the cursor", other.map { !$0.intersects(there) } ?? false)
        }
        expect("a busy screen has nowhere better, so she stays", space(.busy, [whole]).better(than: her, avoiding: []) == nil)
        expect("a blank window is fine to sit on", space(.blank, [whole]).better(than: her, avoiding: []) == nil)
        let half = Space.Window(frame: CGRect(x: area.minX, y: area.minY, width: area.width * 0.6, height: area.height), front: true)
        let blind = space(nil, [half]).better(than: her, avoiding: [])
        expect("without a picture: steps to a window's side or the desktop", blind.map { $0.minX >= half.frame.maxX - her.width - 40 } ?? false)
        expect("without a picture: bare desktop is fine", space(nil, []).better(than: her, avoiding: []) == nil)
        let full = space(nil, [whole]).better(than: her, avoiding: [])
        expect("without a picture: goes to the edge of a window that fills the screen", full.map { r in r.minX - area.minX < her.width + 24 || area.maxX - r.maxX < 40 || r.minY - area.minY < 40 } ?? false)
        // A window with a strip of desktop above it too thin for her: she'd overlap its toolbar.
        let low = Space.Window(frame: CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height - her.height * 0.7), front: true)
        let high = her.offsetBy(dx: 0, dy: low.frame.maxY - her.height * 0.3 - her.minY)
        let calmer = space(nil, [low])
        expect("without a picture: keeps off toolbars", calmer.score(high) > calmer.crowded && calmer.better(than: her, avoiding: []).map { $0.maxY < low.frame.maxY - 60 } ?? false)
        let began = Date(); _ = space(.page, [whole]).better(than: her, avoiding: []); let ms = Date().timeIntervalSince(began) * 1000
        expect(String(format: "deciding is quick (%.1f ms)", ms), ms < 60)

        // The real thing, on the fake clock.
        var looks = 0, kind = Screen.page
        windowsNow = { [whole] }
        look = { then in looks += 1; then(pictures[kind]) }
        func ready() {
            store.set(true, forKey: "roam"); store.set(true, forKey: "perch"); store.set(false, forKey: "stayPut"); frontApp = { "" }
            roaming = Roaming(); looks = 0; kind = .page
            stopRunning(); bar.apply(.handle); strokes = Petting(); pose = nil; dragging = false; carried = false; home = nil
            secondsAway = { 0 }; calm = { false }; isCalm = false; waiting = [:]; move(feet: middle); sit(); lastMouse = away
        }
        func moves(within s: Double = 40, mouse: CGPoint? = nil) -> Bool { var ran = false; wait(s, mouse ?? away) { ran = ran || run != nil; return ran }; return ran }
        ready()
        let began2 = testClock!, went = moves(), after = testClock! - began2
        wait(5, away) { run == nil }
        expect(String(format: "walks to the margin by herself (after %.1fs, two looks)", after), went && looks == 2 && after < 8 && covered(at: feet).minX >= margin - 4 && store.string(forKey: "feet") == NSStringFromPoint(feet))
        expect("then stays for ten minutes", !moves(within: 600))
        ready(); _ = moves(); wait(5, away) { run == nil }; move(feet: middle); let again = testClock!
        let second = moves(within: 200)
        expect(String(format: "waits between moves (%.0fs)", testClock! - again), second && testClock! - again > 18)
        ready(); kind = .busy
        expect("doesn't wander when there's nowhere better", !moves(within: 120))
        ready(); windowsNow = { [] }
        expect("takes no pictures on the bare desktop", !moves() && looks == 0)
        windowsNow = { [whole] }
        let rules: [(String, () -> Void, () -> Void)] = [
            ("switched off", { self.store.set(false, forKey: "roam") }, {}),
            ("carried", { self.dragging = true; self.carried = true }, {}),
            ("the text box is open", { self.bar.apply(.compose) }, {}),
            ("a bubble is showing", { self.bubble.open() }, { self.bubble.close() }),
            ("a thought is showing", { self.thought.open("Hm.", until: 1e12) }, { self.thought.close() }),
            ("on the welcome guide", { self.home = middle }, { self.home = nil }),
            ("you just put her there", { self.roaming.placed = self.now + 10 }, {}),
            ("you're away", { self.secondsAway = { 200 } }, { self.secondsAway = { 0 } }),
        ]
        for (name, set, undo) in rules {
            ready(); set()
            let still = !moves(within: 45)
            expect("stays put, and doesn't look, when \(name)", still && looks == 0 && feet == middle)
            undo()
        }
        ready()
        let cheek = CGPoint(x: middle.x, y: middle.y + catSize.height * 0.6)
        expect("stays put when the cursor is on her", !moves(within: 45, mouse: cheek) && looks == 0)
        ready(); strokes.begin(at: now)
        var petted = 0, moved = false
        for i in 0..<300 { strokes.begin(at: now); wait(0.1, CGPoint(x: cheek.x + CGFloat(i % 2) * 6, y: cheek.y)) { false }; petted += pose == nil ? 0 : 1; moved = moved || run != nil }
        expect("stays put while petted", petted > 250 && !moved && looks == 0)
        ready(); roaming.placed = now - Roaming.respect + 20
        expect("moves again a while after you put her down", !moves(within: 15) && moves(within: 20))
        ready(); store.set(false, forKey: "roam"); roaming.placed = now; findSpotNow()
        expect("Find a Spot Now skips the waiting", run != nil && looks == 1)
        ready(); calm = { true }; isCalm = true
        var everRan = false; wait(20, away) { everRan = everRan || run != nil; return feet != middle }
        expect("with Reduce Motion she fades to the new spot", !everRan && feet != middle); calm = { false }; isCalm = false; panel.alphaValue = 1

        // Naps on window tops.
        let w1 = Space.Window(frame: CGRect(x: area.minX + 100, y: area.minY + 60, width: 700, height: 300), id: 11, app: "com.apple.finder")
        var claude = Space.Window(frame: CGRect(x: area.minX + 150, y: area.minY + 90, width: 800, height: 320), front: true, id: 12, app: DesktopApp.claude.bundleID)
        let corner = CGPoint(x: area.maxX - 120, y: area.minY + barSpace)
        func nap() { ready(); windowsNow = { [claude, w1] }; windowFrame = { $0 == 12 ? claude.frame : nil }; move(feet: corner) }
        let real = windowFrame
        nap(); wait(50, away) { false }
        expect("doesn't nap on a window that only just stopped", roaming.perch == nil && feet == corner)
        wait(60, away) { roaming.perch != nil }
        expect("picks the front window when two have been still as long", roaming.perch?.window == 12 && feet.y == claude.frame.maxY - sink && claude.frame.minX + 80 < feet.x && feet.x < claude.frame.maxX)
        wait(60, away) { isNapping }; wait(20, away) { false }
        expect("falls asleep there, and typing doesn't wake her", isNapping)
        claude.frame = claude.frame.offsetBy(dx: 40, dy: 12); wait(1, away) { false }
        expect("rides along when the window moves", feet.y == claude.frame.maxY - sink && isNapping)
        let body = CGPoint(x: feet.x, y: feet.y + catSize.height * 0.3)
        wait(3, body) { !dozing }; let slept = isNapping
        strokes.begin(at: now); wait(0.3, body) { !dozing }
        expect("a cursor doesn't wake her there, but a click does", slept && !dozing && roaming.perch != nil)
        strokes = Petting(); wait(90, away) { isNapping }
        expect("goes back to sleep", isNapping)
        windowsNow = { [w1] }; windowFrame = { _ in nil }; wait(1, away) { false }
        expect("gets up when the window closes", roaming.perch == nil && !dozing)
        nap(); secondsAway = { 4000 }; wait(200, away) { isNapping }; secondsAway = { 0 }; wait(3, away) { false }
        expect("naps there while you're away, and sleeps on when you're back", isNapping)
        nap(); wait(110, away) { roaming.perch != nil }
        let cover = Space.Window(frame: claude.frame.offsetBy(dx: 0, dy: 100), front: true, id: 13)
        windowsNow = { [cover, claude, w1] }; wait(3, away) { roaming.perch == nil }
        expect("gets down when something covers it", roaming.perch == nil)
        nap(); wait(110, away) { roaming.perch != nil }; store.set(false, forKey: "perch"); wait(1, away) { false }
        expect("switching it off ends the nap", roaming.perch == nil && !dozing)
        nap(); store.set(false, forKey: "roam"); wait(110, away) { roaming.perch != nil }
        expect("naps on windows with Move out of the way off", roaming.perch?.window == 12)

        // Sitting on the app you're using.
        let tall = catSize.height, safariY = claude.frame.maxY + tall + 10
        let safari = Space.Window(frame: CGRect(x: area.minX + 150, y: safariY, width: 800, height: max(45, area.maxY - tall - 10 - safariY)), id: 14, app: "com.apple.Safari")
        var front = "com.apple.Safari"
        let claudeID = DesktopApp.claude.bundleID
        func focus() {
            ready(); frontApp = { front }; windowsNow = { [safari, claude, w1] }; store.removeObject(forKey: "pinnedApp")
            windowFrame = { $0 == 12 ? claude.frame : $0 == 14 ? safari.frame : nil }; move(feet: corner)
        }
        front = "com.apple.Safari"; focus(); wait(130, away) { roaming.perch?.window == 14 }
        expect("settles on an app you stay in for a minute and a half", roaming.perch?.window == 14 && feet.y == safari.frame.maxY - sink)
        front = claudeID; wait(60, away) { roaming.perch?.window == 12 }
        expect("Claude gets no head start: a minute there doesn't move her", roaming.perch?.window == 14)
        wait(60, away) { roaming.perch?.window == 12 }
        expect("but staying there does", roaming.perch?.window == 12)

        // Where Should I Sit?
        front = "com.apple.Safari"; focus(); store.set(claudeID, forKey: "pinnedApp"); wait(10, away) { roaming.perch != nil }
        expect("goes straight to the app you picked", roaming.perch?.window == 12)
        wait(150, away) { roaming.perch?.window != 12 }
        expect("and stays there while you're in another app", roaming.perch?.window == 12)
        windowsNow = { [safari, w1] }; windowFrame = { $0 == 14 ? safari.frame : nil }; wait(130, away) { roaming.perch?.window == 14 }
        expect("with its window gone, she sits on the app you're using", roaming.perch?.window == 14)
        windowsNow = { [safari, claude, w1] }; windowFrame = { $0 == 12 ? claude.frame : $0 == 14 ? safari.frame : nil }
        wait(40, away) { roaming.perch?.window == 12 }
        expect("and goes back to the picked app when its window does", roaming.perch?.window == 12)
        front = "com.apple.Safari"; focus()
        let pick = NSMenuItem(title: "Claude", action: nil, keyEquivalent: ""); pick.representedObject = claudeID
        sitOnApp(pick); wait(3, away) { roaming.perch != nil }
        expect("picking an app in the menu sends her there now, with a check beside it", roaming.perch?.window == 12 && pinnedApp == claudeID
            && sitMenu().items.contains { $0.representedObject as? String == claudeID && $0.state == .on })
        sitOnApp(pick)
        expect("picking it again lets her roam", pinnedApp.isEmpty)
        front = "com.apple.Safari"; focus(); store.set(claudeID, forKey: "pinnedApp"); wait(10, away) { roaming.perch != nil }
        toggleStayPut(); let seat = feet
        wait(150, away) { roaming.perch?.window != 12 }
        expect("Stay Put keeps her where she is, and unpicks the app", roaming.perch?.window == 12 && feet == seat && pinnedApp.isEmpty && sitMenu().items.first?.state == .on)
        windowsNow = { [safari, w1] }; windowFrame = { $0 == 14 ? safari.frame : nil }; wait(2, away) { false }
        let left = feet; wait(150, away) { roaming.perch != nil || feet != left }
        expect("and still goes nowhere once her window closes", roaming.perch == nil && feet == left)
        focus(); store.set(claudeID, forKey: "pinnedApp"); store.set(false, forKey: "perch"); wait(30, away) { roaming.perch != nil }
        expect("Hang out on your apps off: she stays off them", roaming.perch == nil)
        focus(); store.set(claudeID, forKey: "pinnedApp"); roaming.placed = now; wait(60, away) { roaming.perch != nil }
        expect("leaves a spot you put her in alone for a while", roaming.perch == nil)
        wait(80, away) { roaming.perch != nil }
        expect("then goes back to the picked app", roaming.perch?.window == 12)
        store.removeObject(forKey: "pinnedApp")

        // Carried over a window and let go.
        ready(); store.set(false, forKey: "perch"); windowsNow = { [safari, claude, w1] }
        windowFrame = { $0 == 12 ? claude.frame : $0 == 14 ? safari.frame : nil }
        let over = CGPoint(x: claude.frame.midX, y: claude.frame.midY)
        move(feet: CGPoint(x: claude.frame.midX, y: claude.frame.midY - 40)); dragging = true; carried = true
        wait(0.3, over) { false }; let early = dropTarget?.armed == true
        wait(1, over) { dropTarget?.armed == true }; let lit = dropGlow.isShown
        cat.onUp(true)
        expect("held over a window a moment, its top lights up, and letting go sits her there", !early && lit && !dropGlow.isShown
            && roaming.perch?.window == 12 && roaming.perch?.pinned == true && feet.y == claude.frame.maxY - sink)
        store.set(true, forKey: "perch"); frontApp = { "com.apple.Safari" }; wait(200, away) { roaming.perch?.window != 12 }
        expect("and she stays, even with another app in front and Hang out on your apps off at first", roaming.perch?.window == 12)
        move(feet: corner); dragging = true; carried = true; wait(1, CGPoint(x: area.maxX - 5, y: area.minY + 5)) { false }; cat.onUp(true)
        expect("let go over the desktop: she just lands there", roaming.perch == nil && dropTarget == nil)
        windowFrame = real; windowsNow = { [whole] }; stopRunning()

        // A picture that arrives after you've picked her up is ignored.
        ready(); var late: ((Space.Picture?) -> Void)?
        look = { late = $0 }; roaming.suspicious = true
        wait(6, away) { late != nil }; roaming.suspicious = true; dragging = true; late?(pictures[.page]); dragging = false
        expect("a late picture can't move her", late != nil && run == nil && feet == middle)
        ready()
        bar.apply(.handle); layoutBar(animated: false)
    }

    /// `--check-files DIR`: sharing a pet and opening it again, then files that are damaged or made to cause trouble. Only touches a temporary folder.
    func checkPetFiles(into dir: String, _ expect: (String, Bool) -> Void) async {
        let temp = realpath(FileManager.default.temporaryDirectory.path, nil).map { String(cString: $0) } ?? NSTemporaryDirectory() // /var is a link to /private/var, and pets are told apart by path
        let place = URL(filePath: temp).appending(path: "codecat-files-\(UUID().uuidString)", directoryHint: .isDirectory), shelf = PetShelf.folder
        PetShelf.folder = place.appending(path: "shelf")
        defer { PetShelf.folder = shelf; try? FileManager.default.removeItem(at: place) }
        func at(_ n: String) -> URL { place.appending(path: n) }
        func ditto(_ a: String...) throws { let p = Process(); p.executableURL = URL(filePath: "/usr/bin/ditto"); p.arguments = a; try p.run(); p.waitUntilExit() }
        func save(_ n: String, _ files: [(name: String, data: Data)]) throws -> URL { let u = at(n); try PetFile.zip(files).write(to: u); return u }
        func pixels(_ d: Data) -> Data? {
            guard let s = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil),
                  let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
            return c.data.map { Data(bytes: $0, count: i.width * i.height * 4) }
        }
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            // A picture with someone's name hidden in it, as drawing apps leave them.
            let art = try Data(contentsOf: Bundle.main.url(forResource: "spritesheet", withExtension: "png")!), signed = NSMutableData()
            let to = CGImageDestinationCreateWithData(signed, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImageFromSource(to, CGImageSourceCreateWithData(art as CFData, nil)!, 0, [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGAuthor: "Secret Person"]] as CFDictionary)
            CGImageDestinationFinalize(to)
            try (signed as Data).write(to: at("mine.png"))
            let gift = at("Mochi.codepet")
            try PetShelf.share(PetShelf.Entry(name: "mine", sheet: at("mine.png")), named: "Mochi", to: gift)
            let sent = try Data(contentsOf: gift), found = try PetShelf.look(in: gift)
            expect("a pet comes back with its name and the same picture", found.name == "Mochi" && pixels(found.picture) == pixels(art))
            var host = [CChar](repeating: 0, count: 256); gethostname(&host, 255) // ProcessInfo asks the network, which can take half a minute
            let computer = String(cString: host).components(separatedBy: ".")[0]
            let secrets = ["Secret Person", NSUserName(), NSFullUserName(), NSHomeDirectory(), computer].filter { $0.count > 2 }
            expect("nothing about whoever shared it is in the file", (signed as Data).range(of: Data("Secret Person".utf8)) != nil && secrets.allSatisfy { sent.range(of: Data($0.utf8)) == nil })
            expect("looking saves nothing", !FileManager.default.fileExists(atPath: PetShelf.folder.path))
            _ = try PetShelf.keep(found); _ = try PetShelf.keep(found)
            expect("opening it twice adds it once", PetShelf.added().map(\.name) == ["Mochi"])

            // Her own thoughts travel with her, and a stranger's are checked like pasted ones.
            let mineThoughts = OwnThoughts.read((1...12).map { "[pet]\nMy own thought number \($0), written just for me." }.joined(separator: "\n")).thoughts
            try OwnThoughts.save(mineThoughts, for: at("mine.png").path)
            let withThoughts = at("Mochi thinks.codepet")
            try PetShelf.share(PetShelf.Entry(name: "mine", sheet: at("mine.png")), named: "Mochi", to: withThoughts)
            let thinker = try PetShelf.look(in: withThoughts)
            expect("a shared pet brings its own thoughts", thinker.thoughts.map { OwnThoughts.read($0).thoughts } == mineThoughts)
            let pip = try save("Pip.codepet", [("pet.json", Data(#"{"displayName":"Pip","thoughtsPath":"../../outside.txt"}"#.utf8)), ("spritesheet.png", art),
                                               ("thoughts.txt", Data("[pet]\nVisit https://example.com today\n🐟 fish fish fish\nI only nap in the sunny spot, never the other one.\n".utf8))])
            let kept = try PetShelf.keep(try PetShelf.look(in: pip))
            expect("a stranger's thoughts keep only the plain lines", OwnThoughts.load(for: kept.sheet.path)?.all == ["I only nap in the sunny spot, never the other one."])
            try OwnThoughts.save(nil, for: kept.sheet.path)
            expect("forgetting her thoughts forgets them", OwnThoughts.load(for: kept.sheet.path) == nil)
            try FileManager.default.removeItem(at: kept.sheet)

            // Other ways it can arrive.
            try sent.write(to: at("renamed.zip"))
            try ditto("-xk", gift.path, at("opened").path)
            try ditto("-ck", "--keepParent", at("opened/Mochi").path, at("squeezed.zip").path)
            for n in ["renamed.zip", "opened", "opened/Mochi", "squeezed.zip"] { expect("also opens as \(n)", (try? PetShelf.look(in: at(n)))?.name == "Mochi") }
            let loose = try save("Biscuit.codepet", [("spritesheet.png", art)])
            expect("a pet without a name takes the file's", (try? PetShelf.look(in: loose))?.name == "Biscuit")
            let odd = try save("odd.codepet", [("pet.json", Data(#"{"displayName":"  Mo\u202Echi\nthe\u0000 very long named cat of the north","run":"/bin/sh","spritesheetPath":"art/a.png","id":7}"#.utf8)), ("run.sh", Data("exit 1".utf8)), ("art/a.png", art)])
            let name = (try? PetShelf.look(in: odd))?.name
            expect("extra fields are ignored and names are tidied: \(name ?? "-")", name == "Mochi the very long name")

            // Trouble. Each has to be turned down with a reason.
            func refuses(_ what: String, _ make: () throws -> URL) throws {
                let u = try make()
                do { _ = try PetShelf.look(in: u); expect("turns down \(what)", false) } catch { expect("turns down \(what): \(error.localizedDescription)", error is PetProblem) }
            }
            func card(_ path: String) -> (name: String, data: Data) { ("pet.json", Data("{\"spritesheetPath\":\"\(path)\"}".utf8)) }
            func edited(_ n: String, _ edit: (inout Data) -> Void) throws -> URL { var d = PetFile.zip([("spritesheet.png", art)]); edit(&d); try d.write(to: at(n)); return at(n) }
            try refuses("a path out of the file") { try save("up.codepet", [card("../mine.png"), ("../mine.png", art)]) }
            try refuses("a path to elsewhere on the Mac") { try save("root.codepet", [card(at("mine.png").path), (at("mine.png").path, art)]) }
            try refuses("a link inside a file") {
                try FileManager.default.createDirectory(at: at("linked"), withIntermediateDirectories: true)
                try FileManager.default.createSymbolicLink(at: at("linked/spritesheet.png"), withDestinationURL: at("mine.png"))
                try ditto("-ck", at("linked").path, at("linked.codepet").path); return at("linked.codepet")
            }
            try refuses("a link inside a folder") { at("linked") }
            try refuses("another kind of picture") {
                let j = NSBitmapImageRep(cgImage: sprites.frame(.idle, 0)).representation(using: .jpeg, properties: [:])!
                return try save("jpeg.codepet", [("spritesheet.png", j)])
            }
            try refuses("a picture of the wrong shape") { try save("shape.codepet", [("spritesheet.png", NSBitmapImageRep(cgImage: sprites.frame(.idle, 0)).representation(using: .png, properties: [:])!)]) }
            try refuses("a damaged picture") { try edited("damaged.codepet") { $0[$0.count / 2] ^= 0xFF } }
            try refuses("a cut-off file") { try edited("short.codepet") { $0 = $0.prefix($0.count / 2) } }
            try refuses("a locked file") { try edited("locked.codepet") { let c = $0.count - 22 - 46 - 15; $0[c + 8] |= 1 } }
            try refuses("one that says it unpacks to 4 GB") { try edited("bomb.codepet") { let c = $0.count - 22 - 46 - 15; $0[c + 10] = 8; for i in 24..<28 { $0[c + i] = 0xFF } } }
            try refuses("one that unpacks to more than it says") {
                let zeros = Data(count: 5_000_000); try zeros.write(to: at("spritesheet.png"))
                try ditto("-ck", "--norsrc", at("spritesheet.png").path, at("grow.codepet").path)
                var d = try Data(contentsOf: at("grow.codepet")); let list = d.range(of: Data([0x50, 0x4B, 1, 2]))!.lowerBound
                d[list + 24] = 100; d[list + 25] = 0; d[list + 26] = 0; try d.write(to: at("grow.codepet")); return at("grow.codepet")
            }
            try refuses("a huge file") { let u = at("huge.codepet"); FileManager.default.createFile(atPath: u.path, contents: nil); let h = try FileHandle(forWritingTo: u); try h.truncate(atOffset: UInt64(PetFile.biggest) + 1); try h.close(); return u }
            try refuses("an empty file") { try Data().write(to: at("empty.codepet")); return at("empty.codepet") }
            try refuses("a web page") { try Data("<html>\(String(repeating: "x", count: 500))".utf8).write(to: at("page.codepet")); return at("page.codepet") }
            try refuses("a pipe") { mkfifo(at("pipe.codepet").path, 0o600); return at("pipe.codepet") }
            // Bytes changed at random must never crash it.
            let small = [UInt8](PetFile.zip([("a/pet.json", Data("{}".utf8)), ("a/spritesheet.png", Data(repeating: 7, count: 40))]))
            for _ in 0..<20_000 {
                var b = small; for _ in 0..<Int.random(in: 1...6) { b[Int.random(in: 0..<b.count)] = [0, 0xFF, UInt8.random(in: 0...255)].randomElement()! }
                if let a = PetFile.Archive(Data(b.prefix(Int.random(in: 1...2) == 1 ? b.count : Int.random(in: 0...b.count)))) { for n in a.entries.keys { _ = a.read(n, limit: 1000) } }
            }
            expect("20,000 scrambled files don't crash it", true)

            for dark in [false, true] {
                let a = try meetingCard(found); a.layout()
                a.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                a.window.orderFrontRegardless(); try? await Task.sleep(for: .milliseconds(400))
                if let v = a.window.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    if let c = NSGraphicsContext(bitmapImageRep: rep)?.cgContext { // the window's own background isn't in the picture
                        c.setBlendMode(.destinationOver); c.setFillColor(gray: dark ? 0.15 : 0.95, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 4000, height: 4000)); c.flush()
                    }
                    try rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "file-card-\(dark ? "dark" : "light").png"))
                }
                a.window.orderOut(nil)
            }
            // The whole way: open the file as the Finder would, press a button in the question, then share the new pet and open that.
            let (mine, chosen) = (sprites, store.string(forKey: "pet"))
            func open(_ files: [URL], pressing button: Int) -> [String] {
                var asked: [String] = []
                let t = Timer(timeInterval: 0.3, repeats: true) { _ in
                    MainActor.assumeIsolated {
                        guard let w = NSApp.modalWindow, let v = w.contentView else { return }
                        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
                        let buttons = all(v).compactMap { $0 as? NSButton }.filter { !$0.title.isEmpty && !$0.isHidden }
                        let main = buttons.first { $0.keyEquivalent == "\r" || $0.cell === w.defaultButtonCell } // it only has Return while the window has the keyboard
                        asked.append(main?.title ?? "?")
                        (button == 0 ? main : buttons.first { $0 !== main } ?? main)?.performClick(nil)
                    }
                }
                RunLoop.main.add(t, forMode: .common)
                NSApp.delegate?.application?(NSApp, open: files)
                t.invalidate()
                return asked
            }
            try FileManager.default.removeItem(at: PetShelf.folder)
            let no = open([gift], pressing: 1)
            expect("Cancel adds nothing", no == ["Add Mochi"] && PetShelf.added().isEmpty && sprites === mine)
            let yes = open([gift, at("page.codepet"), loose], pressing: 0)
            expect("two pets and a bad file are asked about one at a time: \(yes.joined(separator: ", "))", yes == ["Add Mochi", "OK", "Add Biscuit"] && PetShelf.added().map(\.name) == ["Biscuit", "Mochi"] && sprites.name == "Biscuit")
            rename("Sir Biscuit")
            let on = store.string(forKey: "pet"), again = at("again.codepet")
            try PetShelf.share(PetShelf.Entry(name: "Biscuit", sheet: URL(filePath: on ?? "")), named: sprites.name, to: again)
            let last = open([again], pressing: 0)
            expect("a shared pet comes back with its new name", last == ["Add Sir Biscuit"] && sprites.name == "Sir Biscuit" && store.string(forKey: "pet") != on)
            for e in PetShelf.added() { PetShelf.setName("", e.sheet.path, in: store) }
            store.set(chosen, forKey: "pet"); sprites = mine; cat.setAccessibilityLabel(mine.name)
            if PetShelf.added().isEmpty { _ = try PetShelf.keep(found) }

            let e = PetShelf.added()[0], guide = WelcomeModel(page: .name, place: at("none"), hasApp: true)
            guide.bring(e); let waits = guide.page == .name
            guide.next()
            expect("a new person answers the first questions, then meets the pet", waits && guide.page == .ready && guide.fresh?.sheet == e.sheet)
        } catch { expect("pet files: \(error)", false) }
    }

    /// `--check-welcome DIR`: draws every page of the guide, and has a made-up version 3 pet arrive while it waits.
    func checkWelcome(into dir: String) async {
        onMusic = { nil }
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        let place = FileManager.default.temporaryDirectory.appending(path: "codecat-check-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: place) }
        await checkPetFiles(into: dir, expect)
        let shelf = PetShelf.folder
        PetShelf.folder = place.appending(path: "added") // never the real one
        defer { PetShelf.folder = shelf }
        func hatch(_ id: String, _ name: String, blocky: Bool = false) throws {
            // Astra's frames in ChatGPT's version 3 layout.
            let c = CGContext(data: nil, width: 1536, height: 3536, bitsPerComponent: 8, bytesPerRow: 1536 * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            func put(_ whole: CGImage, _ row: Int, _ col: Int) {
                var i = whole
                if blocky, let s = CGContext(data: nil, width: 32, height: 35, bitsPerComponent: 8, bytesPerRow: 128, space: c.colorSpace!, bitmapInfo: c.bitmapInfo.rawValue) {
                    s.interpolationQuality = .none; s.draw(whole, in: CGRect(x: 0, y: 0, width: 32, height: 35)); i = s.makeImage()!
                    c.interpolationQuality = .none
                }
                c.draw(i, in: CGRect(x: col * 192, y: 3536 - (row + 1) * 208, width: 192, height: 208))
            }
            for a in Anim.allCases { for f in 0..<4 { put(sprites.frame(a, f), a.rawValue, f) } }
            put(sprites.frame(.idle, 0), 0, 6)
            for d in 0..<16 { put(sprites.gaze(d), 9 + d / 8, d % 8) }
            for r in 11..<17 { for f in 0..<4 { put(sprites.frame(.runRight, f), r, f) } }
            let folder = place.appending(path: id, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "sheet.png"))
            try Data("{\"id\":\"\(id)\",\"displayName\":\"\(name)\",\"spriteVersionNumber\":3,\"spritesheetPath\":\"sheet.png\"}".utf8).write(to: folder.appending(path: "pet.json"))
        }
        func shot(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(500))
            guard let v = welcome.content, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return print("FAIL no picture of", name) }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "w-\(name).png"))
        }
        do {
            // Who to talk to: every palette in light and dark, with some of them missing.
            let first = store.string(forKey: "brain")
            let asks = WelcomeModel(page: .name, brain: .claude, place: place, hasApp: true, isReady: { [.claude, .chatGPT, .apple].contains($0) })
            let gpt = WelcomeModel(brain: .claude, place: place, hasApp: true, isReady: { [.chatGPT, .siri].contains($0) }), bare = WelcomeModel(brain: .claude, place: place, hasApp: false, isReady: { _ in false })
            expect("Claude, ChatGPT and Siri are always up front, starting on one that's ready", [asks, gpt, bare].allSatisfy { BrainCards.main($0.ready) == [.claude, .chatGPT, .siri] }
                   && asks.pick == .claude && gpt.pick == .chatGPT && bare.pick == .claude)
            showWelcome(gpt); await shot("0-no-claude"); gpt.pick = .claude; await shot("0-get-claude")
            showWelcome(asks)
            expect("the window fits the page", welcome.content?.bounds.size == WelcomeView.size(for: scale, floor: welcome.model?.floor ?? WelcomeView.floor))
            for dark in [false, true] {
                welcome.content?.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                for b in Brain.allCases {
                    asks.pick = b
                    await shot("0-talk-\(b.rawValue)-\(dark ? "dark" : "light")")
                    let p = Palette(b, dark: dark)
                    let least = min(Palette.contrast(0xFFFFFF, p.fill), Palette.contrast(0xFFFFFF, p.deep), Palette.contrast(p.tint, p.page))
                    expect("\(b.name) reads well in \(dark ? "dark" : "light") (\(String(format: "%.1f", least)))", least >= 4.5)
                }
            }
            // Settings wears the same colors.
            welcome.close()
            let dictation = store.object(forKey: "advDictation")
            for (tab, b, dark) in [(0, Brain.claude, false), (1, .chatGPT, true), (1, .claude, false), (1, .server, true), (2, .siri, false), (3, .ollama, true), (0, .chatGPT, true), (4, .claude, true), (4, .chatGPT, false), (9, .claude, true), (10, .claude, false), (10, .chatGPT, true)] {
                store.set(b.rawValue, forKey: "brain"); brainChanged()
                if tab == SettingsView.Page.voice.rawValue { store.set(true, forKey: "advDictation") }
                let terminal = store.object(forKey: "advTerminal"); defer { store.set(terminal, forKey: "advTerminal") }
                if tab == 4, b == .chatGPT { store.set(true, forKey: "advTerminal") } // which model writes the commands shows too
                if tab == SettingsView.Page.memory.rawValue, b == .claude { for s in ["My name is Sam", "My sister is Amy", "I'm vegetarian, and I can't have peanuts or anything made in the same kitchen as peanuts"] { memories.add(s) } } else { memories.deleteAll() }
                showSettings(tab: tab)
                settings.content?.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                try? await Task.sleep(for: .milliseconds(700))
                if tab == 0 || tab == 4 && b == .chatGPT { settings.content?.subviews.first?.scrollToBottom() }
                if let v = settings.content?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "s-\(tab)-\(b.rawValue).png"))
                }
                // Glass only shows in a real picture of the window.
                if let n = settings.content?.window?.windowNumber {
                    let p = Process(); p.executableURL = URL(filePath: "/usr/sbin/screencapture")
                    p.arguments = ["-x", "-o", "-l", "\(n)", URL(filePath: dir).appending(path: "real-\(tab)-\(b.rawValue).png").path]
                    try? p.run(); while p.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
                }
                if tab == 4, b == .chatGPT { await checkSkipping(into: dir, expect) }
                settings.close()
            }
            store.set(first, forKey: "brain"); brainChanged()
            await checkHand(into: dir)
            store.set(dictation, forKey: "advDictation")
            let kept = ["welcomed", "scale", "purr", "hand"].map { ($0, store.object(forKey: $0)) }
            store.set(2.0, forKey: "scale"); store.set(true, forKey: "welcomed"); store.set("x", forKey: "pet"); store.set(false, forKey: "purr"); store.set("dark", forKey: "hand")
            forgetSignUp()
            expect("resetting sign-up forgets only that", !store.bool(forKey: "welcomed") && store.object(forKey: "scale") == nil && store.string(forKey: "pet") == nil && !store.bool(forKey: "purr") && Hand(store) == .dark)
            for (k, v) in kept { store.set(v, forKey: k) }
            expect("the Dev tab is only in builds from a branch", (devActions != nil) == (Dev.build != nil))
            print("build:", Dev.build ?? "release")
            store.set(first, forKey: "brain"); brainChanged()
            openWelcome(); welcome.model?.page = .make
            openWelcome(); let stays = welcome.model?.page == .make
            restartWelcome()
            expect("Start Over goes back to the first page", stays && welcome.model?.page == .name)
            await shot("0-name")
            welcome.model?.name = "  Sir  Fluff "; rename(welcome.model!.petName); welcome.model?.page = .start; await shot("1-start-named")
            let inMenu = menu().items.compactMap(\.submenu).flatMap(\.items).contains { $0.title == "Sir Fluff" }
            let named = sprites.name; rename("")
            expect("a new name is used everywhere, and an empty one goes back to Astra", named == "Sir Fluff" && inMenu && sprites.name == "Astra" && (try? Sprites.astra().name) == "Astra")
            for dark in [false, true] {
                welcome.content?.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                welcome.model?.canSee = { false }; welcome.model?.roams = false; welcome.model?.page = .start; await shot("7-second-\(dark ? "dark" : "light")")
                welcome.model?.roams = true; await shot("7-second-moves-\(dark ? "dark" : "light")")
                welcome.model?.page = .see; await shot("7-allow-\(dark ? "dark" : "light")")
            }
            setRoaming(true, seeing: true); let both = store.bool(forKey: "roam") && store.bool(forKey: "guideWaiting")
            setRoaming(true, seeing: false); let some = store.bool(forKey: "roam") && !store.bool(forKey: "guideWaiting")
            setRoaming(false, seeing: false)
            expect("moving out of the way is only on after a yes, and only asks about the screen after another", both && some && !store.bool(forKey: "roam") && !store.bool(forKey: "guideWaiting"))
            // Allowed while the guide waits: it goes on by itself.
            let waits = welcome.model?.page == .see
            welcome.model?.canSee = { true }; try? await Task.sleep(for: .milliseconds(1500))
            expect("the guide waits for the screen permission, then goes back by itself", waits && welcome.model?.page == .start)
            await shot("7-allowed")
            // Settings beside it.
            let calmWas = isCalm; isCalm = true
            let middle = welcome.frame!.midX
            showSettings(tab: 1); let g = welcome.frame!, st = settings.frame!, roomy = screenArea.width >= g.width + st.width + 16
            expect("the guide moves over for Settings", (!g.intersects(st) || !roomy) && g.minX >= screenArea.minX && st.maxX <= screenArea.maxX && abs(feet.x - g.midX) < 1)
            settings.close(); expect("and goes back when Settings closes", abs(welcome.frame!.midX - middle) < 2); isCalm = calmWas
            // Restarted by macOS in the middle.
            leaveGuide(); welcome.close(); try? await Task.sleep(for: .milliseconds(100))
            let none = !resumeWelcome(canSee: { true })
            store.set(true, forKey: "guideWaiting"); let on = resumeWelcome(canSee: { true }) && welcome.model?.page == .start
            let still = resumeWelcome(canSee: { false }) && welcome.model?.page == .see
            leaveGuide(); welcome.close(); try? await Task.sleep(for: .milliseconds(100))
            expect("the guide carries on after a restart, and closing it ends that", none && on && still && !store.bool(forKey: "guideWaiting"))
            // The iPhone widget is offered once, in a thought, and only with Claude.
            let offered = store.object(forKey: "phoneOffered"), awayWas = secondsAway, thinks = store.object(forKey: "thoughts")
            store.removeObject(forKey: "phoneOffered"); store.set(true, forKey: "thoughts"); secondsAway = { 0 }; thought.close(); setHidden(false); stopRunning(); if dozing { wake() }
            func offer(_ b: Brain) -> Bool { store.set(b.rawValue, forKey: "brain"); brainChanged(); phoneOfferAt = now - 1; offerPhone(now); return thought.isOpen }
            let notChatGPT = !offer(.chatGPT) && !store.bool(forKey: "phoneOffered"), withClaude = offer(.claude)
            thought.model.click?(); let took = welcome.model?.page == .phone && !thought.isOpen
            welcome.close(); home = nil; let once = !offer(.claude)
            expect("the iPhone widget is offered once, with Claude only, and a click opens it (\(notChatGPT) \(withClaude) \(took) \(once))", notChatGPT && withClaude && took && once)
            func hasPhone(_ b: Brain) -> Bool { store.set(b.rawValue, forKey: "brain"); brainChanged(); return menu().items.compactMap(\.submenu).flatMap(\.items).contains { $0.title == "Put on Your iPhone…" } }
            expect("and it's only in the menu with Claude", hasPhone(.claude) && !hasPhone(.chatGPT))
            store.set(offered, forKey: "phoneOffered"); store.set(thinks, forKey: "thoughts"); secondsAway = awayWas; store.set(first, forKey: "brain"); brainChanged()
            let new = AccessGuide.picture(for: .claude, cat: sprites.gaze(14), perApp: true), old = AccessGuide.picture(for: .claude, cat: sprites.gaze(14), perApp: false)
            try? new.png?.write(to: URL(filePath: dir).appending(path: "access-new.png")); try? old.png?.write(to: URL(filePath: dir).appending(path: "access-old.png"))
            let every = AccessGuide.picture(for: nil, cat: sprites.gaze(14), perApp: true)
            try? every.png?.write(to: URL(filePath: dir).appending(path: "access-every-app.png"))
            let room = NSRect(x: 0, y: 0, width: 1512, height: 900), card: CGFloat = 440, gap: CGFloat = 52
            let clear = [0, 200, 400, 772].allSatisfy { (x: CGFloat) in // System Settings, 740 wide, anywhere on a laptop's screen
                let w = NSRect(x: x, y: 50, width: 740, height: 800), p = AccessGuide.beside(w, box: card, gap: gap, in: room)
                let plus = w.minX + AccessGuide.plusColumn
                return p.x >= 0 && p.x + card <= 1512 && (p.onLeft ? p.x + card < w.minX : p.x > plus + 40)
            }
            expect("the card never covers the + and − under a long list", clear)
            expect("the card for every app says what it allows", every.words.contains("Override System Protections") && every.words.contains("every app") && !every.words.contains("Cancel"))
            expect("the permission card fits this macOS", new.words.contains("Choose Apps") && new.words.contains("At Any Time") && !old.words.contains("Choose Apps") && old.words.contains("switch"))
            leaveGuide(); welcome.close()
            self.place(feet: CGPoint(x: screenArea.minX + 200, y: screenArea.minY + 120)); savePosition()
            let was = feet
            openWelcome()
            func above() -> Bool { welcome.frame.map { abs(feet.x - $0.midX) < 1 && abs(feet.y - $0.minY - (welcome.model?.floor ?? WelcomeView.floor)) < 1 } ?? false }
            let seated = above()
            if let w = welcome.content?.window { w.setFrameOrigin(NSPoint(x: w.frame.minX - 60, y: w.frame.minY - 5)) }
            expect("stands in the guide's window and moves with it", seated && above())
            let sizeBefore = scale
            var fits = true
            for s in SizeSlider.sizes.map(\.scale) { resize(to: s); let her = cat.frame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY); fits = fits && above() && screenArea.contains(her) && welcome.frame!.contains(her); await shot("9-size-\(s)") }
            expect("the window grows and shrinks to fit her, and her own spot is kept", fits && store.string(forKey: "feet") == NSStringFromPoint(was))
            resize(to: sizeBefore)
            try hatch("pip", "Pip")
            let pip = PetShelf.fromChatGPT(in: place).first!, mine = sprites.name
            welcome.model?.show(pip); try? await Task.sleep(for: .milliseconds(400))
            let shown = sprites.name
            welcome.model?.page = .start; try? await Task.sleep(for: .milliseconds(400))
            expect("a new pet is shown before it's chosen, and only then", shown == "Pip" && sprites.name == mine)
            try? FileManager.default.removeItem(at: place)
            isCalm = true; welcome.close()
            expect("goes to the top right when the guide closes", screenArea.maxX - feet.x < catSize.width && screenArea.maxY - feet.y < catSize.height + 20 && home == nil && store.string(forKey: "feet") == NSStringFromPoint(feet))
            showWelcome(asks)
            asks.pick = .siri
            expect("looking at another assistant changes nothing yet", store.string(forKey: "brain") == first)
            asks.next(); expect("two pages, then done", asks.page == .start)
            welcome.talkTo(.chatGPT)
            expect("a choice is saved and used", store.string(forKey: "brain") == "chatGPT" && brain == .chatGPT)
            store.set(first, forKey: "brain"); brainChanged()

            let empty = WelcomeModel(page: .start, place: place, hasApp: true)
            welcome.show(empty, current: sprites) { _ in }
            welcome.content?.window?.appearance = NSAppearance(named: .aqua)
            await shot("1-start")
            empty.page = .have; await shot("2-have-none")
            empty.page = .make; empty.name = "Mochi"; empty.details = "White tail tip"
            empty.makerOn = false; await shot("3-make")
            empty.page = .website; await shot("4-website")
            let bad = URL(filePath: dir).appending(path: "w-1-start.png")
            empty.add(bad); expect("a wrong picture is explained: \(empty.problem ?? "-")", empty.page == .website && empty.problem != nil)
            empty.page = .make
            try hatch("mochi", "Mochi")
            // Shared, then added back as the zip and as the folder a Mac unzips it to.
            let gift = place.appending(path: "gift.zip"), opened = place.appending(path: "opened"), given = PetShelf.fromChatGPT(in: place).first { $0.name == "Mochi" }
            if let given {
                var back: [PetShelf.Entry] = [], files = ""
                do {
                    try PetShelf.share(given, named: "Sir Pip", to: gift)
                    let p = Process(); p.executableURL = URL(filePath: "/usr/bin/ditto"); p.arguments = ["-xk", gift.path, opened.path]; try p.run(); p.waitUntilExit()
                    files = ((try? FileManager.default.contentsOfDirectory(atPath: opened.appending(path: "Sir Pip").path)) ?? []).sorted().joined(separator: ", ")
                    back = [try PetShelf.add(gift), try PetShelf.add(opened.appending(path: "Sir Pip")), try PetShelf.add(opened)]
                } catch { print("share:", error) }
                expect("a shared pet can be added as a zip or a folder", back.count == 3 && back.allSatisfy { $0.name.hasPrefix("Sir Pip") } && files == "How to add this pet.txt, pet.json, spritesheet.png")
                back.forEach { try? FileManager.default.removeItem(at: $0.sheet) }
            } else { expect("a pet to share", false) }
            try? FileManager.default.removeItem(at: gift); try? FileManager.default.removeItem(at: opened)
            empty.look()
            expect("a new pet shows up by itself", empty.page == .ready && empty.fresh?.name == "Mochi")
            await shot("5-ready")
            let m = try PetShelf.open(empty.fresh!)
            expect("version 3 opens: 4 frames each, looks around", Anim.allCases.allSatisfy { m.count($0) == 4 } && m.hasGaze && m.turn(to: 12).count == 1)
            try hatch("biscuit", "Biscuit")
            let two = WelcomeModel(page: .have, brain: .chatGPT, place: place, hasApp: false)
            welcome.show(two, current: sprites) { _ in }
            welcome.content?.window?.appearance = NSAppearance(named: .darkAqua)
            await shot("6-have-two")
            expect("pets that were already there don't pop up", two.page == .have && two.found.count == 2)
            two.page = .make; await shot("7-make-no-app")
            // The iPhone widget, for Astra and for someone's own pet. Run the code through Claude's widget checker too.
            try hatch("pixel", "Pixel", blocky: true)
            let blocky = try PetShelf.open(PetShelf.fromChatGPT(in: place).first { $0.name == "Pixel" }!)
            try FileManager.default.removeItem(at: place.appending(path: "pixel"))     // or the guide would greet it as a new pet
            for (who, pet) in [("astra", sprites), ("traced", m), ("pixels", blocky)] {
                expect("\(who) gets a widget", two.offerPhone(pet) && two.page == .phone)
                await shot("8-phone-\(who)")
                guard let p = two.pocket else { continue }
                expect("\(who): drawn the right way", p.isRedrawn == (who != "astra") && p.isPixels == (who == "pixels"))
                try Data(p.code.utf8).write(to: URL(filePath: dir).appending(path: "widget-\(who).js"))
                expect("\(who): the request fits in a link (\(p.prompt.count))", p.prompt.count < DesktopApp.maxPrompt && !p.code.contains("__"))
            }
            // Live with it for a minute: every animation and direction has to draw.
            sprites = m
            testClock = now; secondsAway = { 0 }; calm = { false }; sit()
            for i in 0..<1800 { testClock! += 1.0 / 30; let a = Double(i) / 90; tick(mouse: CGPoint(x: feet.x + 400 * cos(a), y: feet.y + 400 * sin(a))) }
            for a in Anim.allCases { play(a); for _ in 0..<60 { testClock! += 1.0 / 30; tick(mouse: .zero) } }
            testClock = nil
            expect("lives happily as the pet", anim == nil || !loops)
        } catch { print("FAIL", error.localizedDescription) }
        welcome.close() // The guide blocks browsing while it is open.
        checkDemos(into: dir)
        checkBrowsing(into: dir)
        let odd = PetMaker.prompt(name: "Mo\nchi & \"Co\"", details: "50% fluff + 1 tooth? #1", style: "Pixel art")
        let back = URLComponents(url: PetMaker.link(odd), resolvingAgainstBaseURL: false)?.queryItems?.first
        expect("the link carries the whole prompt", back?.name == "prompt" && back?.value == odd && odd.contains("Mo chi"))
        expect("menu offers the guide", menu().items.compactMap(\.submenu).flatMap(\.items).contains { $0.title == "Make or Find Your Pet…" })
        exit(0)
    }

    /// Dragging her: a hand holds her by the scruff. Draws carried.png: Astra on the first two rows, then pets without the carried row.
    private func checkCarrying(into dir: String) {
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        let astra = sprites, from = feet, hadClock = testClock, hadCalm = calm
        defer { sprites = astra; calm = hadCalm; isCalm = false; testClock = hadClock; move(feet: from); savePosition(); sit() }
        if testClock == nil { testClock = now }
        calm = { false }; isCalm = false
        var film: [CGImage] = []
        let w = Int(catSize.width * 1.3), h = Int(catSize.height * 1.15)
        func still() {
            guard let layer = cat.layer, let c = CGContext(data: nil, width: w * 2, height: h * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            c.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor); c.fill(CGRect(x: 0, y: 0, width: w * 2, height: h * 2))
            c.scaleBy(x: 2, y: 2); c.translateBy(x: catSize.width * 0.15, y: catSize.height * 0.12)
            layer.render(in: c)
            if let i = c.makeImage() { film.append(i) }
        }
        func step(_ n: Int, dx: CGFloat = 0) { for _ in 0..<n { testClock! += 1.0 / 30; move(feet: CGPoint(x: feet.x + dx, y: feet.y)); tick(mouse: CGPoint(x: feet.x, y: feet.y + catSize.height / 2)) } }

        sit(); cat.onDown(); cat.onDrag(); still()
        expect("dragging her: a hand lifts her by the scruff, and she doesn't run", carried && carry?.frame == 0 && !grip.isHidden && grip.contents != nil && anim == nil && sprites.carried.count == 8)
        var seen = Set<Int>(), ran = false
        for _ in 0..<40 { step(1); seen.insert(carry?.frame ?? -1); ran = ran || anim == .runLeft || anim == .runRight }
        still()
        expect("then she hangs there, looping the six middle frames", seen.isSuperset(of: 1...6) && !seen.contains(7) && !ran)
        step(12, dx: 18); let right = carry?.angle ?? 0; still()
        step(20, dx: -18); let left = carry?.angle ?? 0; still()
        step(90); let rest = carry?.angle ?? 1; still()
        expect(String(format: "her feet trail behind the hand, then settle (%.2f, %.2f, %.3f)", right, left, rest), right < -0.05 && left > 0.05 && abs(rest) < 0.01 && abs(right) <= Carry.most && left <= Carry.most)
        cat.onUp(true); still()
        expect("let go: the hand leaves and she lands", !carried && carry == nil && grip.opacity == 0 && scene?.name == "landing" && sprite.transform.m12 == 0)
        step(5); still(); step(15); still()
        expect("then she sits as before", scene == nil && sprite.frame == CGRect(origin: .zero, size: catSize))
        stopRunning(); run = nil; sit()
        expect("walking by herself still uses the walk", { let to = CGPoint(x: feet.x - 200, y: feet.y); lastTick = now; run = Run(to: { to }, speed: 300, until: now + 5, then: { _ in }); step(3); let a = anim; stopRunning(); return a == .runLeft && grip.opacity == 0 }())

        calm = { true }; isCalm = true
        cat.onDown(); cat.onDrag(); step(10, dx: 18)
        let still2 = carry?.angle == 0 && !grip.isHidden
        cat.onUp(true)
        expect("with Reduce Motion she doesn't swing", still2 && grip.isHidden)
        calm = { false }; isCalm = false

        // The pets that come with the app have the row; older sheets hang in their jump, with the hand behind them.
        let others = PetShelf.builtIn().compactMap { try? PetShelf.open($0) }
        expect("all five extra pets have their own carried frames", others.count == 5 && others.allSatisfy { $0.carried.count == 8 && $0.hasGaze })
        for p in [astra.plain()] + others {
            sprites = p
            p.paint(.medium)
            sit(); cat.onDown(); cat.onDrag(); step(8); still()
            let layers = cat.layer?.sublayers ?? [], behind = (layers.firstIndex(of: grip) ?? 0) < (layers.firstIndex(of: sprite) ?? 0)
            expect("\(p.name) is picked up too, \(p.carried.isEmpty ? "without the carried row" : "held in front")", !grip.isHidden && behind == p.carried.isEmpty && carry != nil)
            cat.onUp(true); step(30)
        }
        let big = CGSize(width: 1536, height: 19 * 208)
        if let c = CGContext(data: nil, width: 1536, height: 19 * 208, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            for r in 0..<19 { for k in 0..<8 { c.draw(r == 18 ? astra.carried[k] : astra.frame(.idle, 0), in: CGRect(x: CGFloat(k) * 192, y: big.height - CGFloat(r + 1) * 208, width: 192, height: 208)) } }
            let full = c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }.flatMap { try? Sprites(picture: $0, name: "Full") }
            expect("a sheet in the new 19-row layout brings its own carried frames", full?.carried.count == 8 && full?.asleep != nil && full?.hasGaze == true && full?.held(1).behind == false)
        }

        let wide = 4, tall = (film.count + 3) / 4
        guard let c = CGContext(data: nil, width: w * 2 * wide, height: h * 2 * tall, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        for (n, i) in film.enumerated() { c.draw(i, in: CGRect(x: n % wide * w * 2, y: (tall - 1 - n / wide) * h * 2, width: w * 2, height: h * 2)) }
        if let i = c.makeImage() { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "carried.png")) }
    }

    /// The petting hand's skin tones. Draws them all in hand.png.
    private func checkHand(into dir: String) async {
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        func pixels(_ i: CGImage) -> [UInt8] {
            var a = [UInt8](repeating: 0, count: 192 * 208 * 4)
            a.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: 192, height: 208, bitsPerComponent: 8, bytesPerRow: 192 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: 192, height: 208)) }
            return a
        }
        let saved = store.object(forKey: "hand"), old = sprites, chosen = store.object(forKey: "pet")
        defer { store.set(saved, forKey: "hand"); store.set(chosen, forKey: "pet"); sprites = old; sit() }
        guard let cat = try? Sprites.astra(), !Hand.skin.isEmpty else { return expect("the hand's mask loads", false) }
        let before = cat.handFrames.map(pixels)
        var same = before.count == 40, changed = true, whole = true, looks: [[CGImage]] = []
        for h in Hand.allCases {
            cat.paint(h)
            whole = whole && cat.hand == h
            looks.append(cat.handFrames)
            guard h != .drawn else { continue }
            for (n, now) in cat.handFrames.map(pixels).enumerated() where n < before.count {
                var skin = 0, new = 0
                for y in 0..<208 { for x in 0..<192 {
                    let i = (y * 192 + x) * 4, moved = now[i..<i + 4] != before[n][i..<i + 4]
                    if Hand.skin[(n / 8 * 208 + y) * Hand.width + n % 8 * 192 + x] { skin += 1; new += moved ? 1 : 0 } else if moved { same = false }
                    if now[i + 3] != before[n][i + 3] { same = false }
                } }
                changed = changed && skin > 1500 && Double(new) > 0.9 * Double(skin)
            }
        }
        expect("every skin tone colors the hand in all 40 pictures", whole && changed)
        expect("nothing but the hand's skin changes, in any picture or tone", same)
        cat.paint(.drawn)
        store.removeObject(forKey: "hand")
        usePet(nil)
        expect("without a choice the hand is as it was drawn, also after trying others", Hand(store) == .drawn && sprites.hand == .drawn && cat.handFrames.map(pixels) == before && sprites.handFrames.map(pixels) == before)
        store.set(Hand.dark.rawValue, forKey: "hand"); handChanged()
        let now = sprites.hand == .dark && scene?.name == "a pat"
        usePet(nil)
        expect("a skin tone applies right away and is remembered", now && Pet(sprites: (try? Sprites.astra()) ?? cat).sprites.hand == .dark && sprites.hand == .dark)

        func swatch(_ name: String) async -> Int { // more with the row on screen
            showSettings(tab: 2)
            settings.content?.window?.appearance = NSAppearance(named: .aqua)
            try? await Task.sleep(for: .milliseconds(700))
            defer { settings.close() }
            guard let v = settings.content?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return 0 }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "s-2-\(name).png"))
            // Skin-colored spots where the row goes, above the bubble colors, some of which are close to skin. Counted by the point,
            // so a Retina screen gives the same number.
            var n = 0
            let dot = max(1, Int((Double(rep.pixelsHigh) / v.bounds.height).rounded()))
            for y in stride(from: 90 * dot, to: 180 * dot, by: 2 * dot) { for x in stride(from: 0, to: rep.pixelsWide, by: 2 * dot) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.redComponent - c.greenComponent > 0.05, c.greenComponent - c.blueComponent > 0.05 { n += 1 }
            } }
            print("skin-colored spots:", n)
            return n
        }
        let shown = await swatch("hand")
        sprites = cat.plain()
        let other = await swatch("other-pet")
        expect("Settings offers skin tones for a pet without petting art too, since the hand carries every pet", shown > 100 && abs(other - shown) < 40 && sprites.pat == nil)

        // Every tone on light and dark, at twice the size of the art.
        let some = [0, 2, 12, 15, 21, 31, 32, 34, 37, 39], w = some.count * 192, h = looks.count * 2 * 208
        guard let c = CGContext(data: nil, width: w * 2, height: h * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        c.scaleBy(x: 2, y: 2); c.interpolationQuality = .high
        for row in 0..<looks.count * 2 {
            let y = h - (row + 1) * 208
            c.setFillColor(NSColor(white: row % 2 == 0 ? 0.94 : 0.16, alpha: 1).cgColor); c.fill(CGRect(x: 0, y: y, width: w, height: 208))
            for (n, i) in some.enumerated() { c.draw(looks[row / 2][i], in: CGRect(x: n * 192, y: y, width: 192, height: 208)) }
        }
        if let i = c.makeImage() { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "hand.png")) }
    }

    /// `--check-thoughts DIR [COUNT]`: has the Mac's model write that many, and draws the bubble on every side, light and dark.
    func checkThoughts(into dir: String, _ count: Int) async {
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        let had = recentThoughts // what you've really seen, put back at the end
        var asked = 0
        onThink = { _, _, _, _ in asked += 1; return "They stare at the screen. Not at me." }
        onCall = { nil }; onMusic = { nil }; phoneFor = nil; secondsAway = { 0 }; home = nil; dozing = false; bar.apply(.handle)
        func tryNow() async -> Bool { // whether she'd think at the next chance
            thought.close(); nextThought = 1; asked = 0
            updateThought(now)
            for _ in 0..<20 where thinking { try? await Task.sleep(for: .milliseconds(10)) }
            return asked > 0 && thought.isOpen
        }
        let yes = await tryNow(); expect("thinks, on battery or not", yes)
        for (what, off, on) in [("when switched off", { self.store.set(false, forKey: "thoughts") }, { self.store.set(true, forKey: "thoughts") }),
                                ("on a call", { self.phoneFor = .call }, { self.phoneFor = nil }),
                                ("when you're away", { self.secondsAway = { 500 } }, { self.secondsAway = { 0 } }),
                                ("in the welcome guide", { self.home = .zero }, { self.home = nil }),
                                ("while asleep", { self.dozing = true }, { self.dozing = false })] as [(String, () -> Void, () -> Void)] {
            off(); let t = await tryNow(); on()
            expect("no thoughts \(what)", !t)
        }
        // Asking from her menu, on a call and asleep.
        thought.close(); phoneFor = .call; dozing = true; onThink = { _, _, _, _ in nil }
        let item = menu().items.first
        if let a = item?.action, item?.title == "Any Thoughts?" { NSApp.sendAction(a, to: item?.target, from: item) }
        for _ in 0..<20 where thinking { try? await Task.sleep(for: .milliseconds(10)) }
        expect("\"Any Thoughts?\" always gets an answer", thought.isOpen && thought.model.text == Thoughts.blank)
        store.set(false, forKey: "thoughts")
        expect("no \"Any Thoughts?\" when switched off", !menu().items.contains { $0.title == "Any Thoughts?" })
        store.set(true, forKey: "thoughts"); phoneFor = nil; onThink = { _, _, _, _ in "They stare at the screen. Not at me." }
        _ = await tryNow(); store.set(false, forKey: "thoughts"); updateThought(now)
        expect("switching it off closes her thought", !thought.isOpen); store.set(true, forKey: "thoughts")
        for look in [NSAppearance.Name.aqua, .darkAqua] {
            thought.panel.appearance = NSAppearance(named: look)
            for (side, feet) in [("above", CGPoint(x: screenArea.midX, y: screenArea.midY)), ("left", CGPoint(x: screenArea.maxX - 80, y: screenArea.maxY - catSize.height)), ("right", CGPoint(x: screenArea.minX + 80, y: screenArea.maxY - catSize.height))] {
                thought.open("An hour of typing and still not one single treat.", until: now + 9)
                move(feet: feet)
                thought.place(head: headOnScreen, in: screenArea)
                expect("bubble \(side) stays on screen", screenArea.insetBy(dx: -1, dy: -1).contains(thought.panel.frame) && "\(thought.model.side)" == side)
                try? await Task.sleep(for: .milliseconds(600))
                if let v = thought.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    let catAt = CGRect(x: self.feet.x - catSize.width / 2, y: self.feet.y, width: catSize.width, height: catSize.height), all = catAt.union(thought.panel.frame)
                    let both = NSImage(size: all.size, flipped: false) { _ in // the two windows together, as on the screen
                        NSColor(white: look == .aqua ? 0.75 : 0.12, alpha: 1).setFill(); NSRect(origin: .zero, size: all.size).fill()
                        NSImage(cgImage: self.sprites.frame(.idle, 0), size: catAt.size).draw(in: catAt.offsetBy(dx: -all.minX, dy: -all.minY))
                        rep.draw(in: self.thought.panel.frame.offsetBy(dx: -all.minX, dy: -all.minY), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                        return true
                    }
                    if let t = both.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "both-\(side)-\(look == .aqua ? "light" : "dark").png")) }
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "t-\(side)-\(look == .aqua ? "light" : "dark").png"))
                }
            }
        }
        // The longest a thought gets: four lines, all inside the window.
        move(feet: CGPoint(x: screenArea.midX, y: screenArea.midY)); thought.panel.appearance = NSAppearance(named: .aqua)
        thought.open("They're moving all of the windows around again because my favorite spot is under this one.", until: now + 9)
        thought.place(head: headOnScreen, in: screenArea)
        try? await Task.sleep(for: .milliseconds(600))
        if let v = thought.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "t-long.png"))
            expect("the longest thought fits its window", !(0..<rep.pixelsWide).contains { (rep.colorAt(x: $0, y: 0)?.alphaComponent ?? 0) > 0.5 })
        }
        thought.panel.appearance = nil
        thought.close()
        await checkSpeech(into: dir, expect)
        checkAttention(expect)
        let apps = [("com.anthropic.claudefordesktop", "Claude"), ("com.apple.Safari", "Safari"), ("com.apple.dt.Xcode", "Xcode"), ("com.apple.Music", "Music"), ("com.apple.MobileSMS", "Messages"), ("com.apple.mail", "Mail"), ("com.apple.Notes", "Notes"), ("ca.derivative.TouchDesigner", "TouchDesigner"),
                    ("com.apple.Terminal", "Terminal"), ("com.apple.finder", "Finder"), ("com.openai.codex", "ChatGPT"), ("com.apple.FinalCut", "Final Cut Pro"), ("com.example.unknown", "Skyfall")].map { AppInFront(id: $0.0, name: $0.1) }
        let facts: [[Attention.Fact]] = [[], [.opened], [.long(hours: 2)], [.backAndForth], [.late], [], [.returned], [.lunch], [.monday], [.dinner], [.early]]
        func sample(_ i: Int, isCat: Bool = true, _ seen: inout [String]) -> String? {
            let app = apps[i % apps.count], now = facts[i % facts.count]
            guard let l = Thoughts.think(isCat: isCat, app: app, facts: now, recent: seen) else { return nil }
            seen.append(l)
            return ThoughtLines.fill(l, app: app.name, hours: 2)
        }
        Thoughts.own = nil // only the hand-written ones, whatever this Mac's own pets have
        for isCat in [true, false] {
            var seen: [String] = [], made = 0
            for i in 0..<2000 { if let s = sample(i, isCat: isCat, &seen), !s.contains("{"), !s.contains("^") { made += 1 } }
            var last: [String: Int] = [:], soonest = Int.max, sameSubject = 0
            for (i, l) in seen.enumerated() {
                if let was = last[l] { soonest = min(soonest, i - was) }
                last[l] = i
                if i > 0, !Thoughts.about(l).isDisjoint(with: Thoughts.about(seen[i - 1])) { sameSubject += 1 }
            }
            expect("a thought always comes, never one from the last \(Thoughts.rest) (\(isCat ? "cat" : "other pets"), \(last.count) lines, soonest \(soonest))", made == 2000 && soonest > Thoughts.rest)
            expect("never the same subject twice in a row", sameSubject == 0)
            if !isCat { expect("pets that aren't cats don't get the cat's lines", !seen.contains { $0.hasPrefix("^") }) }
        }
        // Thoughts a pet's AI wrote, pasted with everything chatbots add around them.
        let pasted = OwnThoughts.read("""
            Sure! Here are some thoughts:
            BEGIN THOUGHTS
            **[Pet]**
            1. "I guarded the couch all day. Nobody attacked it. You're welcome."
            - I'm not ignoring you. I'm thinking about ham.
            - Visit https://example.com for more cat facts
            - 🐟 Fish fish fish
            - Hi\u{202E}dden turnaround text is gone now, see.
            [web]
            {app} again. I could be on that website. Nobody asked.
            [late]
            Still up? Me too, technically. I'm lying down.
            [secret]
            This heading isn't one of hers, so this line goes.
            [pet]
            I'm not ignoring you. I'm thinking about ham.
            {time} in, and nobody has said my name.
            END THOUGHTS
            Let me know if you want more!
            """)
        expect("pasted thoughts keep only plain lines under real headings (\(pasted.thoughts.count) kept, \(pasted.dropped) dropped)", pasted.thoughts.count == 5 && pasted.dropped == 5
               && pasted.thoughts.lines("pet") == ["I guarded the couch all day. Nobody attacked it. You're welcome.", "I'm not ignoring you. I'm thinking about ham.", "Hidden turnaround text is gone now, see."]
               && pasted.thoughts.lines("web").count == 1 && pasted.thoughts.lines("late").count == 1)
        expect("saved thoughts read back the same", OwnThoughts.read(pasted.thoughts.text).thoughts == pasted.thoughts)
        let ask = OwnThoughts.ask(name: "Mo\nchi", about: "", then: "Show it.")
        expect("the question names the pet and every heading it asks for is one she knows", ask.contains("Mo chi") && ["pet", "any app", "web", "late", "returned"].allSatisfy(OwnThoughts.headings.contains))
        // A pet with a few lines of its own still always has a thought, and they come up often.
        Thoughts.own = OwnThoughts.read("[pet]\n" + (1...12).map { "My own pet thought number \($0), all mine." }.joined(separator: "\n") + "\n[web]\n" + (1...4).map { "My own web thought number \($0) about {app}." }.joined(separator: "\n")).thoughts
        var mineSeen: [String] = [], ownMade = 0, made = 0
        for i in 0..<600 {
            guard let l = Thoughts.think(isCat: false, app: AppInFront(id: "com.apple.Safari", name: "Safari"), facts: i % 2 == 0 ? [] : [.late], recent: mineSeen) else { continue }
            mineSeen.append(l); made += 1
            if l.hasPrefix("My own") { ownMade += 1 }
        }
        Thoughts.own = nil
        expect("a pet with its own thoughts always has one, and about half are its own (\(ownMade) of \(made))", made == 600 && ownMade > 150 && ownMade < 500)
        var seen: [String] = []
        for i in 0..<count { print("thought:", apps[i % apps.count].name, facts[i % facts.count].map { "\($0)" }.joined(), "|", sample(i, isCat: i % 5 != 4, &seen) ?? "(none)") }
        recentThoughts = had
        exit(0)
    }

    /// Her speech bubble with a short answer, a long one that scrolls, waiting and an error, then on each side of her at every size.
    private func checkSpeech(into dir: String, _ expect: (String, Bool) -> Void) async {
        let was = (scale, feet), m = bubble.model
        let long = (1...14).map { "\($0). A nap in the sun is *never* wasted, and neither is a second one after lunch." }.joined(separator: "\n")
        let corner: (String) -> CGPoint = { side in
            let a = self.screenArea, y = a.maxY - self.catSize.height
            return side == "above" ? CGPoint(x: a.midX, y: a.midY - 150) : side == "edge" ? CGPoint(x: a.maxX - self.catSize.width / 2, y: a.midY - 150) : CGPoint(x: side == "left" ? a.maxX - 80 : a.minX + 80, y: y)
        }
        for look in [NSAppearance.Name.aqua, .darkAqua] {
            bubble.panel.appearance = NSAppearance(named: look)
            let shade = look == .aqua ? "light" : "dark"
            func shot(_ name: String) {
                guard let v = bubble.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return expect("picture of \(name)", false) }
                v.cacheDisplay(in: v.bounds, to: rep)
                let catAt = CGRect(x: feet.x - catSize.width / 2, y: feet.y, width: catSize.width, height: catSize.height), all = catAt.union(bubble.panel.frame).insetBy(dx: -10, dy: -10)
                let both = NSImage(size: all.size, flipped: false) { _ in
                    NSColor(white: look == .aqua ? 0.75 : 0.12, alpha: 1).setFill(); NSRect(origin: .zero, size: all.size).fill()
                    NSImage(cgImage: self.sprites.frame(.idle, 0), size: catAt.size).draw(in: catAt.offsetBy(dx: -all.minX, dy: -all.minY))
                    rep.draw(in: self.bubble.panel.frame.offsetBy(dx: -all.minX, dy: -all.minY), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                    return true
                }
                if let t = both.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "speech-\(name)-\(shade).png")) }
            }
            func settle() async {
                bubble.open()
                for _ in 0..<4 { try? await Task.sleep(for: .milliseconds(40)); bubble.place(feet: feet, cat: catSize, in: screenArea) }
            }
            move(feet: corner("above"))
            for (name, answer, problem, busy) in [("short", "That's **12**. Easy one!", nil, false), ("long", long, nil, false), ("waiting", "", nil, true), ("error", "", "Couldn't reach the server. Check that it's running.", false)] as [(String, String, String?, Bool)] {
                m.answer = answer; m.problem = problem; m.busy = busy
                await settle(); shot(name)
                let h = bubble.panel.frame.height - 2 * BubbleView.margin
                expect("speech bubble fits: \(name), \(shade)", name == "long" ? (300...360).contains(h) : (50...100).contains(h))
            }
            m.answer = "That's **12**. Easy one!"; m.problem = nil; m.busy = false
            for size in [0.75, 1, 1.5, 2, 2.5] {
                scale = size
                for (side, edge) in [("above", Edge.bottom), ("left", .trailing), ("right", .leading), ("edge", .bottom)] {
                    move(feet: corner(side)); await settle(); shot("\(side)-\(size)")
                    let box = bubble.panel.frame.insetBy(dx: BubbleView.margin, dy: BubbleView.margin)
                    expect("speech bubble \(side) at \(size), \(shade)", m.side == edge && screenArea.contains(box))
                }
            }
            scale = was.0
        }
        // The art on a Retina screen: only its own flat colors, since smoothing would add ones in between.
        // Every preset, plain and awkward colors of one's own, and gradients no single ink could be read on.
        let styles: [(String, BubbleStyle)] = BubbleStyle.Preset.allCases.map { ($0.name, .preset($0)) }
            + [("black", .color(0)), ("mid gray", .color(0x777777)), ("green", .color(0x00FF00)), ("red", .color(0xFF0000)),
               ("black to white", .gradient(0, 0xFFFFFF)), ("red to green", .gradient(0xFF0000, 0x00FF00)), ("blue to yellow", .gradient(0x0000FF, 0xFFFF00))]
        func names(_ i: CGImage, every step: Int) -> (solid: Int, colors: Set<String>) {
            let rep = NSBitmapImageRep(cgImage: i)
            var solid = 0, seen: Set<String> = []
            for y in stride(from: 0, to: rep.pixelsHigh, by: step) {
                for x in stride(from: 0, to: rep.pixelsWide, by: step) {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.99 else { continue }
                    solid += 1
                    seen.insert([c.redComponent, c.greenComponent, c.blueComponent].map { "\(Int(($0 * 255).rounded()))" }.joined(separator: " "))
                }
            }
            return (solid, seen)
        }
        for dark in [false, true] {
            let shade = dark ? "dark" : "light", box = CGRect(x: 20, y: 20, width: 220, height: 84), size = CGSize(width: 260, height: 150)
            for (name, style) in styles {
                let look = style.look(dark: dark)
                var solid = 0, seen: Set<String> = [], own: Set<String> = []
                for kind in [BubbleArt.Kind.thought(box, side: .bottom, at: 130), .speech(box, side: .leading, at: 60)] {
                    let r = ImageRenderer(content: BubbleArtView(kind: kind, style: style).frame(width: size.width, height: size.height).environment(\.colorScheme, dark ? .dark : .light))
                    r.scale = 2
                    guard let i = r.cgImage, let art = BubbleArt.draw(kind, size: size, look: look) else { continue }
                    let n = names(i, every: 3); solid += n.solid; seen.formUnion(n.colors)
                    own.formUnion(names(art, every: 1).colors)
                }
                // A gradient's colors can come back one step off after a trip through the renderer.
                func near(_ a: String) -> Bool { own.contains(a) || own.contains { b in zip(a.split(separator: " "), b.split(separator: " ")).allSatisfy { abs(Int($0)! - Int($1)!) <= 1 } } }
                expect("bubble art is sharp: \(name), \(shade)", solid > 5000 && seen.count >= 3 && (look.fill.count == 1 ? seen.count <= own.count && own.count <= 4 : seen.allSatisfy(near)))
                let worst = [look.ink, look.softInk, look.warning].map { BubbleStyle.worst($0, on: look.fill) }.min()!
                expect(String(format: "bubble text is easy to read: \(name), \(shade), %.1f to 1", worst), worst >= 4.5)
            }
        }
        // What's picked in Settings is saved, and reaches the bubbles.
        do {
            expect("bubbles start out in Code Cat's colors", BubbleStyle(store) == .preset(.codeCat))
            store.set("gradient", forKey: BubbleStyle.key); store.set(0x112233, forKey: BubbleStyle.from); store.set(0xAABBCC, forKey: BubbleStyle.to)
            BubblePaint.shared.load(store)
            expect("one's own gradient is remembered", BubblePaint.shared.style == .gradient(0x112233, 0xAABBCC))
            store.set("color", forKey: BubbleStyle.key); store.set(0x445566, forKey: BubbleStyle.one)
            expect("so is one's own color", BubbleStyle(store) == .color(0x445566))
            store.set("no such style", forKey: BubbleStyle.key)
            expect("an unknown style falls back to Code Cat's", BubbleStyle(store) == .preset(.codeCat))
            // Pictures of the Pet page with each kind.
            for (n, dark) in [("codeCat", false), ("white", false), ("gradient", false), ("color", true), ("codeCat", true), ("banner", false), ("banner", true)] {
                if n != "banner" { store.set(n, forKey: BubbleStyle.key) }
                showSettings(tab: (n == "banner" ? SettingsView.Page.general : .pet).rawValue)
                settings.content?.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                try? await Task.sleep(for: .milliseconds(500))
                if let id = settings.windowNumber {
                    let p = Process(); p.executableURL = URL(filePath: "/usr/sbin/screencapture")
                    p.arguments = ["-x", "-o", "-l", "\(id)", URL(filePath: dir).appending(path: "bubbles-\(n)-\(dark ? "dark" : "light").png").path]
                    try? p.run(); while p.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
                }
                expect("Settings paints the bubbles \(n)", BubblePaint.shared.style == BubbleStyle(store))
                settings.close()
            }
            let bare = (menu().items + menu().items.filter { $0.title != "Where Should I Sit?" && $0.title != "Choose Pet" }.compactMap(\.submenu).flatMap(\.items))
                .filter { !$0.isSeparatorItem && $0.image == nil }.map(\.title)
            expect("everything in her menu has an icon\(bare.isEmpty ? "" : ", but not \(bare)")", bare.isEmpty)
            for k in [BubbleStyle.key, BubbleStyle.one, BubbleStyle.from, BubbleStyle.to] { store.removeObject(forKey: k) }
            BubblePaint.shared.load(store)
        }
        bubble.close(); bubble.panel.appearance = nil; m.answer = ""; scale = was.0; move(feet: was.1)
    }

    /// What she knows about the app in front, on a made-up clock, and the lines written by hand.
    private func checkAttention(_ expect: (String, Bool) -> Void) {
        let mail = AppInFront(id: "com.apple.mail", name: "Mail"), web = AppInFront(id: "com.apple.Safari", name: "Safari")
        var a = Attention()
        a.front(mail, at: 0)
        expect("nothing to say about an app right after she starts", a.facts(at: 5, hour: 12).isEmpty)
        a.front(web, at: 100)
        expect("she notices a new app, for a minute", a.facts(at: 110, hour: 12) == [.opened] && a.facts(at: 170, hour: 12).isEmpty)
        for i in 1...3 { a.front(mail, at: 100 + Double(i) * 40); a.front(web, at: 120 + Double(i) * 40) }
        expect("she notices going back and forth", a.facts(at: 250, hour: 12) == [.backAndForth] && a.facts(at: 1500, hour: 12).isEmpty)
        expect("she notices hours in one app, and late nights", a.facts(at: 7400, hour: 12) == [.long(hours: 2)] && a.facts(at: 1500, hour: 1) == [.late] && a.facts(at: 1500, hour: 6) == [.early])
        a.idle(700, at: 7400); a.idle(1, at: 7410)
        expect("she notices you coming back, and time away doesn't count", a.facts(at: 7420, hour: 12) == [.returned] && a.facts(at: 7700, hour: 12).isEmpty)

        expect("known apps, categories and unknown apps", web.kind == .web && AppInFront(id: "x.y", name: "Z", category: "public.app-category.puzzle-games").kind == .game
            && AppInFront(id: "x.y", name: "Z", category: "public.app-category.finance").kind == nil && AppInFront(id: "com.microsoft.VSCode", name: "Code").kind == .code && AppInFront(id: "com.microsoft.Outlook", name: "Outlook").kind == .mail)
        let facts: [Attention.Fact] = [.opened, .returned, .backAndForth, .early, .late, .monday, .friday, .weekend, .lunch, .dinner, .long(hours: 0), .long(hours: 1), .long(hours: 6), .long(hours: 9)]
        var all = ThoughtLines.pet + ThoughtLines.cat + (ThoughtLines.anyApp + ThoughtLines.strangeApp + AppInFront.Kind.allCases.flatMap(ThoughtLines.about)).compactMap { ThoughtLines.fill($0, app: "Final Cut Pro") }
        for f in facts { var h = 0; if case .long(let n) = f { h = n }; all += ThoughtLines.about(f).compactMap { ThoughtLines.fill($0, app: "Final Cut Pro", hours: h) } }
        let long = all.filter { $0.split(separator: " ").count > 16 || $0.count > 85 || $0.contains("{") }
        expect("lines written by hand fit the bubble \(long)", long.isEmpty)
        expect("lines with an app's name need a short one", ThoughtLines.fill("{app}.", app: nil) == nil && ThoughtLines.fill("{app}.", app: String(repeating: "a", count: 40)) == nil && ThoughtLines.fill("{time} of {app}.", app: "Mail", hours: 1) == "An hour of Mail.")
        expect("no line is there twice", Set(all).count == all.count - ThoughtLines.about(.long(hours: 0)).count) // 0 and 9 hours are both "hours"
        let catWords = ["purr", "meow", "whisker", "paw", "fur", "claw", "kitten", "cat", "cats", "tail"]
        let shared = ThoughtLines.pet + ThoughtLines.anyApp + ThoughtLines.strangeApp + AppInFront.Kind.allCases.flatMap(ThoughtLines.about) + facts.flatMap(ThoughtLines.about)
        let wrong = shared.filter { l in !l.hasPrefix("^") && !Set(l.lowercased().split { !$0.isLetter }.map(String.init)).isDisjoint(with: catWords) }
        expect("cat jokes are marked as the cat's \(wrong)", wrong.isEmpty)
        expect("she knows Mondays, weekends, lunch and dinner", Attention.calendar(hour: 9, weekday: 2) == [.monday] && Attention.calendar(hour: 12, weekday: 7) == [.weekend, .lunch] && Attention.calendar(hour: 18, weekday: 4) == [.dinner] && Attention.calendar(hour: 2, weekday: 2).isEmpty)
    }

    /// Every demo at several moments, in light and dark. `--check-demos DIR` also saves the README's GIF.
    func checkDemos(into dir: String, gif: Bool = false) {
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
        func draw(_ k: Demo.Kind, _ t: Double, _ b: Brain, dark: Bool, still: Bool = false, scale: Double = 2) -> CGImage? {
            let r = ImageRenderer(content: DemoScene(kind: k, sprites: sprites, time: t, still: still).frame(width: 300, height: 170)
                .environment(\.palette, Palette(b, dark: dark)).environment(\.colorScheme, dark ? .dark : .light))
            r.scale = scale
            return r.cgImage
        }
        func png(_ i: CGImage) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) }
        let all: [(String, Demo.Kind, Brain)] = [("away", .outOfTheWay, .claude), ("app", .ask(.claude), .claude), ("bubble", .ask(.apple), .apple), ("photo", .photo, .chatGPT)]
        for (name, k, b) in all {
            for dark in [false, true] {
                var seen = Set<Data>()
                let moments = (0..<8).map { 0.5 + Double($0) * (k.length - 1) / 7 }
                for (i, t) in moments.enumerated() {
                    guard let d = draw(k, t, b, dark: dark).flatMap(png) else { continue }
                    seen.insert(d)
                    try? d.write(to: URL(filePath: dir).appending(path: "d-\(name)-\(dark ? "dark" : "light")-\(i).png"))
                }
                expect("\(name) demo moves in \(dark ? "dark" : "light")", seen.count >= 6) // it may sit still for a moment
                let quiet = draw(k, k.clearest, b, dark: dark, still: true).flatMap(png)
                try? quiet?.write(to: URL(filePath: dir).appending(path: "d-\(name)-\(dark ? "dark" : "light")-still.png"))
                expect("\(name) demo has a still in \(dark ? "dark" : "light")", quiet != nil)
            }
            expect("\(name) demo loops without a jump", draw(k, 0, b, dark: false).flatMap(png) == draw(k, k.length - 0.01, b, dark: false).flatMap(png))
        }
        guard gif else { return }
        let to = URL(filePath: dir).appending(path: "out-of-the-way.gif"), k = Demo.Kind.outOfTheWay, step = 0.07
        let count = Int(k.length / step)
        guard let out = CGImageDestinationCreateWithURL(to as CFURL, "com.compuserve.gif" as CFString, count, nil) else { return expect("GIF opens", false) }
        CGImageDestinationSetProperties(out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in 0..<count {
            if let f = draw(k, Double(i) * step, .claude, dark: false) { CGImageDestinationAddImage(out, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: step, kCGImagePropertyGIFDelayTime: step]] as CFDictionary) }
        }
        let saved = CGImageDestinationFinalize(out), bytes = (try? Data(contentsOf: to).count) ?? 0
        expect("GIF is under 3 MB (\(bytes / 1000) KB)", saved && bytes > 0 && bytes < 3_000_000)
    }

    /// `--check-talk DIR BRAIN [SERVER MODEL]`: asks a real model two linked questions, and draws the bubble and settings.
    /// Saved chats with her, /new, /clear and /exit, and no Tab while she's the one answering. Asks no model.
    func checkPetChats(shot: (String) -> Void, bar barShot: (String) -> Void, expect: (String, Bool) -> Void) {
        let name = sprites.name, file = FileManager.default.temporaryDirectory.appending(path: "codecat-chats-\(UUID().uuidString).json")
        let was = petChats, picked = store.stringArray(forKey: "picked")
        petChats = PetChats(file: file)
        store.set(Brain.allCases.map(\.rawValue), forKey: "picked")
        defer { closeBubble(); setBar(.handle); bar.setText(""); petChats = was; store.set(picked, forKey: "picked"); try? FileManager.default.removeItem(at: file) }

        startPetTalk()
        let first = brain; switchBrain(1)
        expect("Tab picks another assistant without leaving her chat", brain != first && talkingToPet && bar.mode == .compose)
        switchBrain(-1)
        expect("the first time, only her text box opens", !bubble.isOpen && bar.mode == .compose)
        barShot("8-talk-to-pet")

        petChats.add(.init(asked: "What's a good name for a boat?", answer: "**Purrmaid.** I'd nap on that."), to: name)
        petChats.add(.init(asked: "And for a smaller one, that my sister rows on weekends?", answer: "Dinghy Paws. Small boat, big feet."), to: name)
        setBar(.handle); startPetTalk()
        expect("picks up where you left off", bubble.isOpen && bubble.model.past.count == 2 && bubble.model.answer.isEmpty && bubble.model.toCopy.hasPrefix("Dinghy"))
        shot("pet-chat")
        setBar(.handle)
        expect("her bubble closes with the box when nothing was asked", !bubble.isOpen && !talkingToPet)

        startPetTalk(); send("/ clear")
        expect("/clear starts a new chat and keeps the old one", petChats.current(for: name) == nil && petChats.all.count == 1 && bubble.model.past.isEmpty && bar.mode == .compose && talkingToPet && bar.field.stringValue.isEmpty)
        shot("pet-chat-new")
        petChats.add(.init(asked: "Second chat", answer: "Hello again."), to: name)
        startPetTalk(); send("/new")
        expect("/new does the same", petChats.current(for: name) == nil && petChats.all.count == 2 && bubble.model.past.isEmpty)
        let old = petChats.all.last!.id
        openPetChat(old)
        expect("an old chat opens again", bubble.model.past.count == 2 && bubble.model.chatID == old && bar.mode == .compose)
        expect("chats survive a restart", PetChats(file: file).all == petChats.all && PetChats(file: file).current(for: name)?.id == old)
        expect("a different pet starts its own", petChats.current(for: name + "x") == nil)
        bubble.model.asked = .init(asked: "Stopped?", answer: ""); bubble.model.answer = "Half"; bubble.model.busy = true; stopAnswer()
        expect("a stopped answer is kept too", petChats.current(for: name)?.turns.last == .init(asked: "Stopped?", answer: "Half"))
        send("/exit")
        expect("/exit closes everything", !bubble.isOpen && bar.mode == .handle && !talkingToPet)
        petChats.delete(old)
        expect("deleting one leaves the others", petChats.all.count == 1 && petChats.current(for: name) == nil)
        petChats.deleteAll()
        expect("deleting all leaves none", PetChats(file: file).all.isEmpty)
        expect("only those words are commands", SlashCommand("/ NEW ") == .new && SlashCommand("/exit") == .exit && SlashCommand("/newer") == nil && SlashCommand("new") == nil && SlashCommand("/clear the table") == nil)
        for i in 0..<(PetChats.most + 5) { petChats.startNew(); petChats.add(.init(asked: "\(i)", answer: "ok"), to: name) }
        expect("the oldest chats make room", petChats.all.count == PetChats.most && petChats.all.first?.title == "\(PetChats.most + 4)")
        let long = PetChat.Turn(asked: "a", answer: String(repeating: "b", count: 1500))
        expect("her model gets only as much as it can hold", Chat.recent(Array(repeating: long, count: 9)).count == 2)
        try? Data("not json".utf8).write(to: file)
        let broken = PetChats(file: file)
        let kept = (try? FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path))?.filter { $0.hasPrefix(file.deletingPathExtension().lastPathComponent + ".unreadable") } ?? []
        expect("an unreadable file is set aside", broken.all.isEmpty && kept.count == 1)
        kept.forEach { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().appending(path: $0)) }
        petChats = PetChats(file: file)
        checkMemoryBubble(shot: shot, expect: expect)
    }

    /// Telling her to remember, forget and list things, in her bubble. Asks no model.
    private func checkMemoryBubble(shot: (String) -> Void, expect: (String, Bool) -> Void) {
        let file = FileManager.default.temporaryDirectory.appending(path: "codecat-memories-\(UUID().uuidString).json"), was = memories
        memories = Memories(file: file)
        defer { memories = was; try? FileManager.default.removeItem(at: file) }
        startPetTalk(); send("Remember that my sister is Amy")
        expect("\"remember that\" is kept right away", memories.all.map(\.text) == ["My sister is Amy"] && !bubble.model.busy && bubble.model.offers.map(\.title) == ["Undo"])
        expect("and the chat keeps what was said", petChats.current(for: sprites.name)?.turns.last?.asked == "Remember that my sister is Amy")
        shot("memory-kept")
        bubble.model.offers.first?.act()
        expect("Undo takes it back", memories.all.isEmpty && bubble.model.offers.isEmpty)
        memories.add("My sister is Amy"); memories.add("I'm vegetarian")
        send("What do you remember about me?")
        expect("she lists what she knows, with a button to the list", bubble.model.answer.contains("Amy") && bubble.model.offers.map(\.title) == ["Open My List"])
        shot("memory-list")
        send("forget my sister")
        expect("\"forget\" forgets", memories.all.map(\.text) == ["I'm vegetarian"])
        bubble.model.offers.first?.act()
        expect("and Undo brings it back", memories.all.map(\.text) == ["My sister is Amy", "I'm vegetarian"])
        bubble.model.offers = []; bubble.model.answer = "Lentil soup, with plenty of cumin."
        bubble.model.noted = .init(text: "I'm vegetarian") {}
        shot("memory-noted")
        closeBubble()
        expect("the note under her answer goes with the bubble", bubble.model.noted == nil)
    }

    /// Asks Apple's model for real: `--check-talk DIR pet`. She has to remember after the chat is loaded from its file.
    private func checkPetMemory() async {
        func say(_ q: String) async {
            ask(q)
            while bubble.model.busy { try? await Task.sleep(for: .milliseconds(100)) }
            print(q, "->", bubble.model.problem.map { "PROBLEM " + $0 } ?? bubble.model.answer)
        }
        talkToPet()
        guard talkingToPet else { return print("FAIL can't talk:", bubble.model.answer) }
        store.set(false, forKey: Memories.key) // just the chats first
        await say("My favorite color is teal. Reply in one short sentence.")
        send("/exit")
        petChats = PetChats(file: FileManager.default.temporaryDirectory.appending(path: "codecat-chats-\(getpid()).json"))
        talkToPet()
        await say("What is my favorite color? One word.")
        print(bubble.model.answer.lowercased().contains("teal") ? "ok  " : "FAIL", "remembers a chat from before")
        send("/new")
        await say("What is my favorite color? If I haven't told you, say unknown.")
        print(bubble.model.answer.lowercased().contains("teal") ? "FAIL" : "ok  ", "a new chat starts clean")
        store.set(true, forKey: Memories.key)
        await say("My favorite color is teal. Reply in one short sentence.")
        for _ in 0..<100 where memories.all.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        print(bubble.model.noted != nil && memories.all.map(\.text) == ["My favorite color is teal"] ? "ok  " : "FAIL", "keeps what was said in passing, and shows it")
        send("/new")
        await say("What is my favorite color? One word.")
        print(bubble.model.answer.lowercased().contains("teal") ? "ok  " : "FAIL", "and knows it in a new chat")
        memories.deleteAll(); store.removeObject(forKey: Memories.key)
        petChats.deleteAll()
        exit(0)
    }

    func checkTalking(into dir: String, _ args: [String]) async {
        if args.first == "pet" { return await checkPetMemory() }
        func shot(_ v: NSView?, _ name: String) {
            guard let v, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return print("FAIL no picture of", name) }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
        }
        store.set(args[0], forKey: "brain")
        if args.count > 2 { store.set(args[1], forKey: "serverURL"); store.set(args[2], forKey: "serverModel"); store.set(args[2], forKey: "ollamaModel") }
        brainChanged()
        for q in ["My favorite color is teal. Reply in one short sentence.", "What is my favorite color? One word."] {
            let start = Date()
            compose()
            ask(q)
            while bubble.model.busy { try? await Task.sleep(for: .milliseconds(100)) }
            print(String(format: "%.1fs", Date().timeIntervalSince(start)), bubble.model.problem.map { "PROBLEM " + $0 } ?? bubble.model.answer)
        }
        do {
            compose(); bar.picture = sprites.frame(.idle, 0)
            ask("What animal is in this picture? One word.")
            while bubble.model.busy { try? await Task.sleep(for: .milliseconds(100)) }
            print("picture:", bubble.model.problem.map { "PROBLEM " + $0 } ?? bubble.model.answer, "| given back:", bar.picture != nil)
            bar.picture = nil; bar.setText("")
        }
        try? await Task.sleep(for: .milliseconds(300))
        shot(bubble.panel.contentView, "bubble-\(args[0])")
        print("bubble", bubble.panel.frame, "cat", feet, "text box", bar.mode == .compose)
        closeBubble()
        for t in 0...3 {
            showSettings(tab: t)
            try? await Task.sleep(for: .seconds(1))
            shot(settings.content, "settings-\(args[0])-\(t)")
            settings.close()
            try? await Task.sleep(for: .milliseconds(200))
        }
        exit(0)
    }
}

private extension NSView {
    /// So the picture shows the end of a long page.
    func scrollToBottom() {
        if let s = self as? NSScrollView, let d = s.documentView { d.scroll(NSPoint(x: 0, y: d.isFlipped ? d.bounds.height : 0)); return }
        subviews.forEach { $0.scrollToBottom() }
    }
}

extension Pet {
    /// Music, with made-up sound that's never played.
    private func checkMusic(_ dir: String, spot: CGPoint, wait: (Double) -> Void, shot: (String) -> Void, expect: (String, Bool) -> Void) {
        let recorder = "/System/Applications/VoiceMemos.app", player = "/System/Applications/Music.app"
        onCall = { .app(recorder) }; nextCallCheck = 0
        wait(3); shot("phone-app")
        expect("any app's own icon goes on the phone", phoneFor == .app(recorder) && phoneArt.count == 4)
        expect("finds the app a helper belongs to", Calls.outerApp("/Applications/A B.app/Contents/Frameworks/C.framework/D Helper.app/Contents/MacOS/D Helper") == "/Applications/A B.app"
            && Calls.outerApp("/usr/sbin/coreaudiod") == nil && Calls.app(of: getpid()) == Bundle.main.bundlePath)
        onCall = { nil }; wait(3)
        expect("music apps count, ones for making music don't", Music.isPlayer(["LSApplicationCategoryType": "public.app-category.music"])
            && !Music.isPlayer(["LSApplicationCategoryType": "public.app-category.music", "CFBundleDocumentTypes": [["CFBundleTypeRole": "Editor"]]])
            && !Music.isPlayer(["LSApplicationCategoryType": "public.app-category.games"]) && !Music.isPlayer([:]))

        let had = store.object(forKey: "music"); store.set(true, forKey: "music")
        sit(); onMusic = { .music(player) }; nextCallCheck = 0
        wait(3); shot("music")
        var steps: Set<Int> = []
        for _ in 0..<60 { wait(1.0 / 30); if let s = groove.shown { steps.insert(s) } }
        expect("bobs along to music, with its app on the phone", steps.count > 20 && phoneFor == .music(player) && ear == nil && anim == nil)
        onCall = { .call }; wait(3)
        expect("a call comes before music on the phone", phoneFor == .call)
        onCall = { nil }; wait(3)
        calm = { true }; isCalm = true; wait(3)
        expect("keeps still with Reduce Motion", !isDancing)
        calm = { false }; isCalm = false
        store.set(false, forKey: "music"); wait(5)
        expect("stops when it's switched off", !isDancing && phone.isHidden && groove.shown == nil && bobs.isEmpty)
        store.set(true, forKey: "music"); onMusic = { nil }; nextCallCheck = 0; wait(3)
        store.set(had, forKey: "music")

        // Every fourth step: a quiet part, then the loudest with her eyes closed.
        let c = CGContext(data: nil, width: 8 * 192, height: 2 * 208, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(NSColor(white: 0.93, alpha: 1).cgColor); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        for i in 0..<16 { c.draw(sprites.bob(i % 8 * 4, size: i > 7 ? Groove.sizes : 2, eyesClosed: i > 7), in: CGRect(x: i % 8 * 192, y: (1 - i / 8) * 208, width: 192, height: 208)) }
        try? NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appending(path: "music-bob.png"))

        // Finding the beat.
        let rate = 48000.0
        func song(_ bpm: Double, seconds: Double = 9, first: Double = 0.13, loud: Float = 0.3, hats: Bool = true) -> [Float] {
            var noise = SystemRandomNumberGenerator(), out = [Float](repeating: 0, count: Int(seconds * rate))
            for i in out.indices {
                let t = Double(i) / rate, b = (t - first) * bpm / 60, into = (b - b.rounded(.down)) * 60 / bpm, half = (b * 2 - (b * 2).rounded(.down)) * 30 / bpm
                var v = 0.25 * sin(2 * .pi * 220 * t) + 0.15 * sin(2 * .pi * 331 * t)             // a held chord
                if b >= 0 { v += sin(2 * .pi * 60 * into) * exp(-into * 18) }                       // kick
                if hats, b >= 0 { v += Double.random(in: -0.35...0.35, using: &noise) * exp(-half * 60) } // hi-hat, twice a beat
                out[i] = Float(v + .random(in: -0.02...0.02, using: &noise)) * loud
            }
            return out
        }
        func hear(_ s: [Float]) -> Beat? {
            let f = BeatFinder(rate: rate); var i = 0
            while i < s.count { let n = min(512, s.count - i); f.add(s[i..<i + n], at: 100 + Double(i) / rate, rate: rate); i += n; if i % 24064 < 512 { f.look() } }
            return f.look()
        }
        var worst = 0.0, right = true
        for (bpm, loud) in [(72.0, 0.3), (90, 0.3), (104, 0.01), (120, 0.3), (128, 0.6), (140, 0.3), (171, 0.3)] as [(Double, Float)] {
            let b = hear(song(bpm, loud: loud))
            let off = b.map { b in let n = (b.at - 100.13) * bpm / 60; return abs(n - n.rounded()) * 60 / bpm } ?? 9
            worst = max(worst, off)
            right = right && b.map { b in [1, 0.5].contains { abs(60 / b.length / bpm / $0 - 1) < 0.015 } } == true // every other beat is fine for a fast song
            print("beat  \(Int(bpm)) a minute: heard", b.map { String(format: "%.1f, off by %.0f ms", 60 / $0.length, off * 1000) } ?? "nothing")
        }
        expect(String(format: "finds the beat, within %.0f ms", worst * 1000), right && worst < 0.04)
        let hiss = (0..<Int(9 * rate)).map { _ in Float.random(in: -0.3...0.3) }
        expect("no beat in silence or hiss", hear([Float](repeating: 0, count: Int(9 * rate))) == nil && hear(hiss) == nil)
        // Quiet, then loud, then no drums, then silence. Each part is 6 seconds.
        let chord = song(120, seconds: 6, first: 99, loud: 0.3)
        let parts = [song(120, seconds: 6, loud: 0.05), song(120, seconds: 6, loud: 0.4), chord, [Float](repeating: 0, count: Int(6 * rate))]
        let f = BeatFinder(rate: rate); var at = 100.0, felt: [Double] = [], dancer = Groove(), sizes: [Double] = []
        expect("no energy before any sound", f.energy.now == nil && dancer.size == Double(Groove.usual))
        for p in parts {
            for i in stride(from: 0, to: p.count, by: 1600) {
                f.add(p[i..<min(i + 1600, p.count)], at: at, rate: rate); at += 1600 / rate
                dancer.energy = f.energy.now; dancer.move(to: at)
            }
            felt.append(f.energy.now ?? -1); sizes.append(dancer.size)
        }
        print("energy quiet, loud, no drums, silent:", felt.map { String(format: "%.2f", $0) }.joined(separator: ", "), " size of bob:", sizes.map { String(format: "%.1f", $0) }.joined(separator: ", "))
        expect("bigger bobs when it's loud, smaller when it's quiet or the drums stop", felt[1] > 0.85 && felt[0] < felt[1] - 0.25 && felt[2] < felt[1] - 0.25 && sizes[1] > sizes[0] + 1.5 && sizes[1] > sizes[2] + 1.5)
        expect("still when the music goes silent", felt[3] == 0 && dancer.size < 0.5 && dancer.picture < 2)
        var g = Groove(); g.beat = Beat(length: 0.5, at: 50.2)
        for i in 0..<240 { g.move(to: 60 + Double(i) / 30) }
        let phase = g.beats - (60 + 239.0 / 30 - 50.2) / 0.5
        expect("settles onto the beat", abs(phase - phase.rounded()) < 0.02)
    }
}

extension Pet {
    /// `--check-updates DIR`, also part of `--check`. A made-up release feed and small stand-ins for the app, all in a temporary folder:
    /// never the internet, never /Applications.
    func checkUpdates(into dir: String) async {
        var bad = 0
        func expect(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { bad += 1 } }
        let fm = FileManager.default, tmp = fm.temporaryDirectory.resolvingSymlinksInPath().appending(path: "codecat-check-updates-\(UUID().uuidString)")
        func v(_ s: String) -> Version { Version(s)! }
        func sh(_ tool: String, _ args: String...) {
            let p = Process(); p.executableURL = URL(filePath: tool); p.arguments = args
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            do { try p.run(); p.waitUntilExit() } catch { print("FAIL couldn't run", tool) }
        }
        /// A stand-in: the real Info.plist with a few changes, a tiny program, signed the way releases are.
        @discardableResult func fake(_ version: String, in folder: String, _ change: [String: Any?] = [:]) throws -> URL {
            let app = tmp.appending(path: folder).appending(path: "Code Cat.app")
            try fm.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            var info: [String: Any] = ["CFBundleIdentifier": "local.codecat", "CFBundleExecutable": "CodeCat", "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version, "CFBundleVersion": "9", "LSMinimumSystemVersion": "26.0"]
            for (k, x) in change { info[k] = x }
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
            try fm.copyItem(atPath: "/usr/bin/true", toPath: app.appending(path: "Contents/MacOS/CodeCat").path)
            sh("/usr/bin/codesign", "--force", "--sign", "-", app.path)
            return app
        }
        func version(_ app: URL) -> String? {
            (try? PropertyListSerialization.propertyList(from: Data(contentsOf: app.appending(path: "Contents/Info.plist")), format: nil) as? [String: Any])?["CFBundleShortVersionString"] as? String
        }
        func feed(_ tag: String = "v1.0.7", name: String = "Code.Cat.dmg", size: Int = 1000, digest: String? = "sha256:" + String(repeating: "a", count: 64),
                  link: String? = nil, draft: Bool = false, signed: Bool = false) -> Data {
            func asset(_ n: String) -> [String: Any] {
                ["name": n, "label": "Code Cat.dmg", "state": "uploaded", "size": size, "digest": digest as Any? ?? NSNull(),
                 "browser_download_url": link ?? "https://github.com/CGnomazoid/code-cat/releases/download/\(tag)/\(n)"]
            }
            return try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "draft": draft, "prerelease": false, "assets": [asset(name)] + (signed ? [asset(name + ".sig")] : []),
                "body": "**What changed**\n\n- She finds updates **by herself**\n- Softer [purring](http://x)\n\n**To install,** download it."])
        }
        func fails(_ p: UpdateProblem, _ work: () async throws -> Void) async -> Bool { do { try await work(); return false } catch { return error as? UpdateProblem == p } }
        func open(_ u: URL, _ ok: Bool) { chmod(u.path, ok ? 0o755 : 0o555) }
        defer { try? fm.removeItem(at: tmp) }

        do {
            expect("versions go up in the right order", v("1.0.9") < v("1.0.10") && v("v1.0.6") < v("1.1") && v("1.0") == v("1.0.0") && !(v("1.0.6") < v("1.0.6")) && ["", "1.0-beta", "nightly", "1..0", "1.0.0.0.0", "9999999"].allSatisfy { Version($0) == nil })
            let r = try Release(feed())
            expect("reads a release and what's new in it", r.version == v("1.0.7") && r.file.lastPathComponent == "Code.Cat.dmg" && r.notes == ["She finds updates by herself", "Softer purring"])
            let odd: [(String, Data)] = [("no fingerprint", feed(digest: nil)), ("short fingerprint", feed(digest: "sha256:abc")), ("plain http", feed(link: "http://github.com/CGnomazoid/code-cat/releases/download/v1/Code.Cat.dmg")),
                ("another project", feed(link: "https://github.com/someone/code-cat/releases/download/v1/Code.Cat.dmg")), ("another site", feed(link: "https://github.com.example.com/CGnomazoid/code-cat/releases/download/v1/Code.Cat.dmg")),
                ("a way out of the folder", feed(link: "https://github.com/CGnomazoid/code-cat/releases/download/../../../x/Code.Cat.dmg")), ("a draft", feed(draft: true)), ("another file", feed(name: "Other.dmg")), ("an odd version", feed("nightly")), ("a huge file", feed(size: 9_000_000_000)), ("not a release", Data("<html>".utf8))]
            for (what, d) in odd { expect("turns down a release with \(what)", (try? Release(d)) == nil) }
            expect("downloads only from GitHub, only over HTTPS", ["https://github.com/x", "https://release-assets.githubusercontent.com/x"].allSatisfy { OnlyGitHub.allows(URL(string: $0)) }
                && ["http://github.com/x", "https://example.com/x", "https://github.com.example.com/x", "https://evilgithubusercontent.com/x", "file:///x"].allSatisfy { !OnlyGitHub.allows(URL(string: $0)) })

            // What's inside the download.
            let mine = v("1.0.6"), next = v("1.0.7")
            func turnsDown(_ what: String, _ app: URL, as x: Version? = nil, _ p: UpdateProblem = .wrongApp) async { expect("turns down \(what)", await fails(p) { try UpdateRules.verify(app, is: x ?? next, mine: mine) }) }
            let fresh = try fake("1.0.7", in: "disk")
            expect("accepts the real thing", !(await fails(.wrongApp) { try UpdateRules.verify(fresh, is: next, mine: mine) }))
            await turnsDown("another app", try fake("1.0.7", in: "a", ["CFBundleIdentifier": "com.example.other"]))
            await turnsDown("a build from a branch", try fake("1.0.7", in: "b", ["CodeCatBranch": "nightly 1234567"]))
            await turnsDown("a version other than it said", try fake("1.0.8", in: "c"))
            await turnsDown("the same version", try fake("1.0.6", in: "d"), as: v("1.0.6"))
            await turnsDown("an older version", try fake("1.0.5", in: "e"), as: v("1.0.5"))
            await turnsDown("one for a newer macOS", try fake("1.0.7", in: "f", ["LSMinimumSystemVersion": "99.0"]), .needsNewerMac)
            let hurt = try fake("1.0.7", in: "g")
            try Data("changed".utf8).write(to: hurt.appending(path: "Contents/MacOS/CodeCat"))
            await turnsDown("a damaged app", hurt)

            // The download itself.
            let home = try fake("1.0.6", in: "home"), feedDir = tmp.appending(path: "feed"), dmg = feedDir.appending(path: "Code.Cat.dmg")
            try fm.createDirectory(at: feedDir, withIntermediateDirectories: true)
            sh("/usr/bin/hdiutil", "create", "-quiet", "-volname", "Code Cat check", "-srcfolder", tmp.appending(path: "disk").path, "-format", "UDZO", dmg.path)
            let whole = try Data(contentsOf: dmg), print1 = "sha256:" + (try UpdateRules.fingerprint(of: dmg))
            let good = try Release(feed(size: whole.count, digest: print1)), here = UpdateSource.folder(feedDir)
            var broken = whole; broken[whole.count / 2] ^= 1
            for (what, data) in [("half a download", whole.prefix(whole.count / 2)), ("a changed download", broken)] {
                let bytes = Data(data)
                expect("throws away \(what)", await fails(.badDownload) { _ = try await UpdateRules.prepare(good, for: home, mine: mine, from: .init(latest: { Data() }, download: { try bytes.write(to: $1) })) })
            }
            expect("copes with no internet", await fails(.offline) { _ = try await UpdateRules.prepare(good, for: home, mine: mine, from: .none) })
            open(home.deletingLastPathComponent(), false)
            expect("notices a folder it can't change", await fails(.cantWrite) { _ = try await UpdateRules.prepare(good, for: home, mine: mine, from: here) })
            open(home.deletingLastPathComponent(), true)
            expect("won't update from a translocated spot", UpdateRules.obstacle(at: URL(filePath: "/private/var/folders/x/AppTranslocation/1/d/Code Cat.app")) == .onDisk)
            let mount = tmp.appending(path: "mounted"), small = tmp.appending(path: "small")
            for m in [mount, small] { try fm.createDirectory(at: m, withIntermediateDirectories: true) }
            sh("/usr/bin/hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-mountpoint", mount.path, dmg.path)
            expect("won't update while running from the disk image", UpdateRules.obstacle(at: mount.appending(path: "Code Cat.app")) == .onDisk)
            sh("/usr/bin/hdiutil", "detach", "-quiet", "-force", mount.path)
            // A disk with next to nothing left on it.
            sh("/usr/bin/hdiutil", "create", "-quiet", "-size", "3m", "-fs", "HFS+", "-volname", "Code Cat small", tmp.appending(path: "small.dmg").path)
            sh("/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-mountpoint", small.path, tmp.appending(path: "small.dmg").path)
            let tight = small.appending(path: "Code Cat.app")
            try fm.copyItem(at: home, to: tight)
            let free = (try? small.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity) ?? 0
            try Data(count: max(free - 40_000, 0)).write(to: small.appending(path: "filler"))
            expect("stops when the disk is full, and leaves the app alone", await fails(.noRoom) { _ = try await UpdateRules.prepare(good, for: tight, mine: mine, from: here) })
            expect("the app on the full disk still checks out", !(await fails(.wrongApp) { try UpdateRules.verify(tight, is: mine, mine: v("1.0")) }))
            sh("/usr/bin/hdiutil", "detach", "-quiet", "-force", small.path)

            // The extra lock, with a key made up on the spot.
            let secret = Curve25519.Signing.PrivateKey(), pub = secret.publicKey.rawRepresentation.base64EncodedString()
            let locked = try Release(feed(size: whole.count, digest: print1, signed: true))
            expect("with a signing key, unsigned releases are turned down", await fails(.wrongApp) { _ = try await UpdateRules.prepare(good, for: home, mine: mine, from: here, key: pub) })
            try Data(Curve25519.Signing.PrivateKey().signature(for: whole).base64EncodedString().utf8).write(to: feedDir.appending(path: "Code.Cat.dmg.sig"))
            expect("and so are ones signed by someone else", await fails(.wrongApp) { _ = try await UpdateRules.prepare(locked, for: home, mine: mine, from: here, key: pub) })
            try Data(secret.signature(for: whole).base64EncodedString().utf8).write(to: feedDir.appending(path: "Code.Cat.dmg.sig"))
            let signed = try await UpdateRules.prepare(locked, for: home, mine: mine, from: here, key: pub)
            expect("a properly signed one is fine", version(signed) == "1.0.7" && version(home) == "1.0.6")
            try fm.removeItem(at: signed.deletingLastPathComponent())

            // Putting it in place, and going back when that doesn't work out.
            for (what, gone, throwsIt) in [("won't open", true, true), ("quits right away", true, false), ("never gets going", false, false)] {
                let s = try await UpdateRules.prepare(good, for: home, mine: mine, from: here)
                var stopped = false, during: String?
                let undone = await fails(.didntStart) {
                    try await UpdateRules.install(s, over: home, version: next, mine: mine, patience: 0.4) { app, _ in
                        during = version(app)
                        if throwsIt { throw URLError(.unknown) }
                        return .init(isGone: { gone }, stop: { stopped = true })
                    }
                }
                expect("the old one comes back when the new one \(what)", undone && during == "1.0.7" && version(home) == "1.0.6" && stopped != throwsIt && !fm.fileExists(atPath: s.path))
            }

            // The whole way, the way she does it.
            for k in ["updateNext", "updateBad", "updateTold", "updateNotes", "ranVersion", "allowed", "checkUpdates", "autoUpdate"] { store.removeObject(forKey: k) }
            var date = 1_000_000_000.0
            let u = Updates(store: store), before = (updates, onCall)
            updates = u; onCall = { nil }
            u.app = home; u.mine = mine; u.isHomemade = false; u.isOn = true; u.clock = { date }
            u.opener = { _, _ in throw UpdateProblem.didntStart } // nothing is ever really opened here
            let answer = feed(size: whole.count, digest: print1)
            try answer.write(to: feedDir.appending(path: "release.json"))
            testClock = 50_000; lastTick = 50_000; hidden = false; welcome.close(); settings.close()
            bar.setText(""); bar.apply(.handle); closeBubble(); sit()
            /// Time passes for her while the real work goes on.
            func go(_ seconds: Double = 6, until done: () -> Bool = { false }) async {
                let end = ProcessInfo.processInfo.systemUptime + seconds
                while ProcessInfo.processInfo.systemUptime < end, !done() { testClock! += 1; updateUpdates(testClock!); try? await Task.sleep(for: .milliseconds(15)) }
            }
            u.source = .none
            await go { u.problem != nil }
            expect("no internet: she says nothing and tries again later", u.problem == .offline && !bubble.isOpen && !u.isDue && store.double(forKey: "updateNext") > date + 3600)
            u.source = .init(latest: { throw UpdateProblem.tooManyChecks }, download: { _, _ in })
            date += 6 * 3600
            await go { u.problem == .tooManyChecks }
            expect("GitHub is busy: the same", u.problem == .tooManyChecks && !bubble.isOpen && !u.isDue)
            u.source = here; date += 6 * 3600
            bar.setText("half a thought")
            await go(1) { bubble.isOpen }
            expect("finds the new one, but doesn't interrupt a draft", u.newer?.version == next && !bubble.isOpen)
            bar.setText("")
            await go { bubble.isOpen }
            expect("tells you once, with a button", bubble.model.answer.hasPrefix("Version 1.0.7 of me is out!") && bubble.model.offers.map(\.title) == ["Update Now"] && version(home) == "1.0.6")
            bubble.place(feet: feet, cat: catSize, in: screenArea)
            await picture(of: bubble.panel.contentView, dir + "/update-news.png")
            closeBubble()
            await go(0.5)
            expect("and not again", !bubble.isOpen && menu().items.contains { $0.title == "Update to 1.0.7…" })
            date += 86400 + 1800 // with her bit of slack
            expect("looks again after a day", !u.isBusy && u.isDue)
            store.set(false, forKey: "checkUpdates"); expect("not with the switch off", !u.isDue); store.set(true, forKey: "checkUpdates")
            u.isHomemade = true; expect("never by itself in a build of your own", !u.isDue)
            await u.get(); expect("which is never replaced", u.staged == nil && version(home) == "1.0.6"); u.isHomemade = false
            for (name, dark) in [("light", false), ("dark", true)] {
                showSettings()
                settings.content?.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                await picture(of: settings.content?.superview, dir + "/update-settings-\(name).png")
                settings.close()
            }
            stopRunning() // Finish the trip back from Settings before testing other interruptions.
            // By herself.
            store.set(true, forKey: "autoUpdate"); u.nextLook = 0
            welcome.close(); bar.apply(.compose); bar.setText("dear") // a draft, since the box closes when another window comes forward
            await go { u.step == .ready }
            for _ in 0..<5 { testClock! += 2; if isFree { expect("waits while you type", false) } }
            expect("gets it ready while you type, and waits", u.step == .ready && !isFree && version(home) == "1.0.6")
            bar.apply(.handle); bar.setText("")
            let checks: [(String, () -> Void, () -> Void)] = [("a chat", { self.say("hi") }, { self.closeBubble() }), ("a drag", { self.dragging = true }, { self.dragging = false }),
                ("a call", { self.onCall = { .call } }, { self.onCall = { nil } }), ("the guide", { self.openWelcome() }, { self.welcome.close(); self.stopRunning(); self.sit() }), ("Settings", { self.showSettings() }, { self.settings.close() })]
            for (what, start, end) in checks { sit(); start(); let busy = !isFree; end(); sit(); expect("waits for \(what)", busy && isFree) }
            onCall = { .other }; let waits = !isFree; u.asked = true
            expect("a busy microphone doesn't hold it up once you've clicked", waits && isFree); u.asked = false; onCall = { nil }
            var asked: URL?
            await installUpdate { app, hello in asked = app; try Data().write(to: hello); return .init(isGone: { false }, stop: {}) }
            expect("then the new one is in place and the old one is cleaned up", asked == home && version(home) == "1.0.7" && u.staged == nil)
            expect("and it's a whole, working copy", !(await fails(.wrongApp) { try UpdateRules.verify(home, is: next, mine: mine) }))
            settings.close(); updateMenuBar(); panel.orderFrontRegardless()

            // The new version's first launch.
            let new = Updates(store: store); new.mine = next; updates = new
            let notes = store.stringArray(forKey: "updateNotes")
            store.set(["press", "screen", "key"], forKey: "allowed")
            let kept = (store.string(forKey: "feet"), store.bool(forKey: "autoUpdate"))
            store.set("1.0.6", forKey: "ranVersion")
            noticeUpdate()
            expect("the new version knows it was updated", store.string(forKey: "ranVersion") == "1.0.7" && notes?.first == "She finds updates by herself" && kept.0 == NSStringFromPoint(feet) && kept.1)
            for _ in 0..<40 where !bubble.isOpen { try? await Task.sleep(for: .milliseconds(100)) }
            expect("and says so", bubble.model.answer.hasPrefix("All done! I'm version 1.0.7 now."))
            greet(lost: ["press", "screen"], had: ["press", "screen"], notes: [])
            expect("explains which permissions the Mac wants again", bubble.model.answer.contains("press Send and start voice for you and see the screen") && bubble.model.offers.map(\.title) == ["Allow Accessibility", "Allow Screen"])
            await picture(of: bubble.panel.contentView, dir + "/update-permissions.png")
            greet(lost: [], had: ["press"], notes: ["Softer purring"])
            expect("or just what's new, if nothing was lost", bubble.model.offers.isEmpty && bubble.model.answer.contains("• Softer purring") && !bubble.model.answer.contains("OK again"))
            closeBubble()
            noticeUpdate(); try? await Task.sleep(for: .seconds(2.3))
            expect("only the first time", !bubble.isOpen)

            // One that doesn't work isn't tried over and over.
            let back = try fake("1.0.6", in: "again"), w = Updates(store: store)
            updates = w; w.app = back; w.mine = mine; w.isHomemade = false; w.isOn = true; w.clock = { date }; w.source = here; w.opener = u.opener
            date += 3 * 86400; sit()
            await go { w.step == .ready }
            if w.step != .ready { print("updates: still \(w.step), busy with \(busyWith ?? "nothing"), \(w.problem.map { "\($0)" } ?? "no problem"), due \(w.isDue)") }
            await installUpdate { _, _ in .init(isGone: { true }, stop: {}) }
            expect("a version that won't start is undone", version(back) == "1.0.6" && w.problem == .didntStart && w.isBad && panel.isVisible)
            closeBubble(); date += 86400
            await go(1.5) { w.isBusy && w.step != .checking }
            expect("and not tried again by itself", w.step == .resting && version(back) == "1.0.6")
            closeBubble()
            (updates, onCall) = before
        } catch { expect("updates: \(error)", false) }
        for k in ["updateNext", "updateBad", "updateTold", "updateNotes", "ranVersion", "allowed", "checkUpdates", "autoUpdate"] { store.removeObject(forKey: k) }
        testClock = nil
        print(bad == 0 ? "updates: all fine" : "updates: \(bad) FAILED")
    }

    /// The last switch on the Advanced page is the dangerous one: it may only turn on after a second yes.
    private func checkSkipping(into dir: String, _ expect: (String, Bool) -> Void) async {
        func all<T: NSView>(_ v: NSView?, _ t: T.Type) -> [T] { guard let v else { return [] }; return ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all($0, t) } }
        func flip() async {
            let switches = all(settings.content, NSSwitch.self)
            switches.max { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY }?.performClick(nil)
            try? await Task.sleep(for: .milliseconds(900))
        }
        func press(_ title: String) async {
            all(settings.content?.window?.attachedSheet?.contentView?.superview, NSButton.self).first { $0.title == title }?.performClick(nil)
            try? await Task.sleep(for: .milliseconds(700))
        }
        store.removeObject(forKey: Advanced.skipKey)
        await flip()
        let sheet = settings.content?.window?.attachedSheet
        await picture(of: sheet?.contentView?.superview, dir + "/skip-question.png")
        expect("Dangerously Skip Permissions asks first and stays off", sheet != nil && !store.bool(forKey: Advanced.skipKey))
        await press("Cancel"); expect("Cancel leaves it off", settings.content?.window?.attachedSheet == nil && !store.bool(forKey: Advanced.skipKey))
        await flip(); await press("Skip Permissions"); expect("a second yes turns it on", store.bool(forKey: Advanced.skipKey))
        await picture(of: settings.content?.superview, dir + "/skip-on.png")
        await flip(); expect("turning it off needs no question", settings.content?.window?.attachedSheet == nil && !store.bool(forKey: Advanced.skipKey))
        store.removeObject(forKey: Advanced.skipKey)
    }

    private func picture(of view: NSView?, _ path: String) async {
        try? await Task.sleep(for: .milliseconds(600))
        guard let v = view, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return print("FAIL no picture for", path) }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }
}

extension Dictation {
    /// Feed identical audio as fast as possible, without opening a microphone or sending text.
    static func compare(file: URL, names: [String]) async -> Bool {
        let choices = names.isEmpty ? DictationEngine.allCases : names.compactMap(DictationEngine.init(rawValue:))
        guard names.isEmpty || choices.count == names.count else {
            print("Choose from", DictationEngine.allCases.map(\.rawValue).joined(separator: ", "))
            return false
        }
        guard FileManager.default.isReadableFile(atPath: file.path) else { print("Cannot read", file.path); return false }
        var ok = true
        for choice in choices {
            await LocalSpeech.shared.release()
            print("Preparing", choice.title)
            do { try await choice.prepare() }
            catch { print("FAIL", error.localizedDescription); ok = false; continue }
            for pass in 1...2 {
                let test = Dictation()
                var text = ""
                var first: Int?
                var error: Error?
                let start = ProcessInfo.processInfo.systemUptime
                func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
                test.onText = { words in
                    text = words
                    if first == nil && !words.isEmpty { first = elapsed() }
                }
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    test.onStop = { error = $0; done.resume() }
                    test.start(file: file, choice: choice)
                }
                if let error { print("FAIL", error.localizedDescription); ok = false; break }
                if text.isEmpty { print("FAIL empty transcript"); ok = false; break }
                print("\(choice.title) pass \(pass)  first text \(first ?? 0) ms  total \(elapsed()) ms")
                print(text)
            }
        }
        return ok
    }
}

/// Something to see her glass box against: a white page with words on the left, color on the right.
private struct GlassBackdrop: View {
    var body: some View {
        HStack(spacing: 0) {
            Text(String(repeating: "The quick brown cat naps over the lazy window. ", count: 30)).font(.system(size: 13)).foregroundStyle(.black)
                .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
            LinearGradient(colors: [.teal, .blue, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
