import AppKit

/// Settings > Support the Developer: she comes down off her perch to the middle of the page and asks for treats,
/// then hops back up when you go to another page, or goes home when Settings closes.
extension Pet {
    static let pleas = [
        "Pleeease? Treats keep me going.",
        "Just one little treat? I've been very good today.",
        "I sat so nicely. Doesn't that deserve a treat?",
        "I'll keep looking at you like this. For treats.",
        "Every coffee becomes a treat. That's just science.",
    ]

    /// Settings tells her which page is showing.
    func settingsPage(_ p: SettingsView.Page) {
        if p == .support { beg() } else if begging { stopBegging() }
    }

    func beg() {
        guard !begging, !hidden, home == nil, !carried, !dragging, let f = settings.frame else { return }
        begging = true
        closeBubble(); thought.close(); stopRunning()
        if roaming.perch != nil { getDown() }
        roaming.placed = now // she chose this spot
        // Below the words and the button, in the middle of the page.
        let page = CGPoint(x: f.minX + SettingsView.sidebar + (f.width - SettingsView.sidebar) / 2, y: f.minY + 24)
        stepAside(to: page, in: screenArea(at: CGPoint(x: page.x, y: page.y + catSize.height / 2))) { [weak self] in
            guard let self, self.begging else { return }
            self.play(.waiting, loop: true)
            self.say(Self.pleas.randomElement()!)
        }
    }

    /// Another page: back up on top of Settings.
    func stopBegging() {
        guard begging else { return }
        begging = false
        closeBubble()
        sit()
        perchOnSettings()
    }
}
