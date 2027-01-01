import AppKit
import FoundationModels

/// What's This?: drop her on a window, or right-click her and choose it, and she reads that window and explains it,
/// with a fix if it shows a problem. She reads it with Accessibility (Read what's on screen), or from a screenshot
/// with Peek at the screen. The answer comes from Apple's model on this Mac, so the window's words stay here.
extension Pet {
    var canExplain: Bool { Reach.canRead || Reach.canSee }

    /// Right-click > What's This?: the window you were using.
    @objc func explainFrontWindow() {
        guard let app = AX.frontApp() else { play(.sad); return say("Click the window you want me to look at, then ask again.") }
        explain(app, frame: ScreenText.frontWindowFrame(without: ownPanels))
    }

    /// Just dropped: if she landed on someone else's window, she offers to explain it. Gone again after a few seconds if untouched.
    func offerExplain() {
        guard store.bool(forKey: "offerExplain"), canExplain, SystemLanguageModel.default.isAvailable, !bubble.isOpen, !teacher.recording else { return }
        let middle = CGPoint(x: feet.x, y: feet.y + catSize.height / 2)
        guard let w = windowsNow().first(where: { $0.frame.contains(middle) }), w.isNormal || w.frame.width < 700,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: w.app).first, app.processIdentifier != getpid() else { return }
        let question = "Want me to explain this \(app.localizedName ?? "") window?"
        play(.curious)
        say(question, offers: [
            .init(title: "Explain It") { [weak self] in self?.explain(app, frame: w.frame) },
            .init(title: "No Thanks") { [weak self] in self?.closeBubble() }])
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.bubble.isOpen, self.bubble.model.answer == question, !self.bubble.model.busy else { return }
                self.closeBubble()
            }
        }
    }

    func explain(_ app: NSRunningApplication, frame: CGRect?) {
        Task { @MainActor in
            let name = app.localizedName ?? "that"
            var words = ""
            if Reach.canRead, AX.mayUse(app.bundleIdentifier),
               let w = frame.flatMap({ AX.window(of: app, at: $0) }) ?? AX.frontWindow(of: app) {
                words = (AX.string(w, "AXTitle").map { "Window title: \($0)\n" } ?? "") + AX.text(of: w, limit: 2400)
            } else if Reach.canSee {
                words = String(await ScreenText.lines(in: frame, without: ownPanels).map(\.text).joined(separator: "\n").prefix(2400))
            }
            guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                play(.sad)
                return say(canExplain ? "I couldn't read anything in that window." : "I can't read windows yet. Turn on Read what's on screen in Settings > Advanced, and I'll explain them for you.",
                           offers: canExplain ? [] : [.init(title: "Open Advanced") { [weak self] in self?.openAdvanced() }])
            }
            guard SystemLanguageModel.default.isAvailable else {
                play(.sad)
                return say("Explaining windows needs Apple Intelligence, which is off or not on this Mac.")
            }
            startPetTalk()
            ask("What's this \(name) window?", context: """
                Here are the words in the \(name) window, read from the screen just now:
                \(words)

                In two to four plain sentences, say what this window is and what it's asking or showing. If it shows an error or a problem, say the most likely fix. Don't click anything unless they ask.
                """)
        }
    }
}
