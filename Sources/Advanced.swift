import AppKit
import ApplicationServices
import AVFoundation

/// The few things that need a macOS permission. Each one is off until it's turned on in Settings > Advanced,
/// and only then does the Mac ask, for that one permission. Without them she still does everything else:
/// floats, walks, moves out of the way, reacts, thinks, takes screenshots through macOS's own picker,
/// and hands messages over on the clipboard with a new chat open.
@MainActor
enum Advanced {
    enum Feature: String, CaseIterable, Identifiable {
        /// Keys kept as they were, so "beat" stays on for people who had it on.
        case press = "advPress", screen = "advScreen", dictation = "advDictation", music = "beat", browse = "advBrowse", actions = "advActions", read = "advRead", hands = "advHands", terminal = "advTerminal"
        var id: String { rawValue }

        var title: String {
            let g = Gender.current
            return switch self {
            case .press: "Paste and send for you"
            case .screen: "Peek at the screen"
            case .dictation: "Dictate in \(g.hers) text box"
            case .music: "React to the music"
            case .browse: "Browse along with you"
            case .actions: "Do things on your Mac"
            case .read: "Read what's on screen"
            case .hands: "Click and type for you"
            case .terminal: "Look with Terminal commands"
            }
        }

        var about: String {
            let g = Gender.current
            return switch self {
            case .press: "\(g.She) pastes your message and screenshot into Claude or ChatGPT, presses Return, and can start voice mode."
            case .screen: "Drag out any part of the screen for a screenshot, and find empty spots inside windows when \(g.she) moves out of the way."
            case .dictation: "Speak into \(g.hers) own text box, turned into text on this Mac. Without it, the mic button uses your Mac's Dictation."
            case .music: "\(g.She) bobs to the real beat of your music app: gently when it's quiet, bigger when it's loud. Nothing is saved."
            case .browse: "When you stay on a page for a bit, \(g.she) pulls out \(g.hers) phone and browses that site too. On YouTube, Netflix and other streaming sites, \(g.she) turns it sideways and watches a string toy."
            case .actions: "When you talk to \(g.her), \(g.she) can open apps, websites and parts of System Settings, show a folder, search the web or YouTube, show directions in Maps, write a note, take a picture of the screen, turn the screen off, switch Dark or Light Mode, change the volume, play and skip songs in Music, and run your shortcuts, like ones for Home scenes. \(g.She) asks only before running a shortcut."
            case .read: "When you ask, \(g.she) finds a button or menu by name, runs over and points at it, and reads the front window to answer questions about it. Drop \(g.her) on a window and \(g.she) can explain it. Nothing leaves your Mac, unless you let a model on a server use your Mac in Settings."
            case .hands: "\(g.She) runs over and clicks buttons and menu items for you, types into the box you're in, presses shortcuts, arranges windows, and can learn a task by watching you do it once. \(g.She) asks before anything that sends, deletes, buys or quits, never types passwords, and stops when you press Escape or click \(g.her)."
            case .terminal: "Ask about your files and folders, like what's newest in Downloads, and \(g.she) writes a short Terminal command to find out. \(g.She) shows you each command and waits for Run It. Commands can only look: they can't change or delete anything, or go online."
            }
        }

        /// What the Mac calls the permission, so they know it when they see it.
        var permission: String {
            switch self {
            case .press: "Accessibility"
            case .screen: "Screen Recording"
            case .dictation: "Microphone"
            case .music: "System Audio Recording"
            case .browse: "Automation"
            case .actions: "Automation, only for Dark Mode, Music and Notes"
            case .read, .hands: "Accessibility"
            case .terminal: "Files and Folders, the first time \(Gender.current.she) looks in Desktop, Documents or Downloads"
            }
        }

        /// As in the preference `allowed`, which tells an update what it lost.
        var allowedName: String? {
            switch self {
            case .press: "press"
            case .screen: "screen"
            case .dictation: "microphone"
            case .music, .browse, .actions, .read, .hands, .terminal: nil
            }
        }
    }

    /// "Dangerously Skip Permissions": every question she'd ask before acting counts as a yes. Off until they turn it on and
    /// say they're sure. Only her questions go: the command checker, the sandbox and staying out of password windows don't.
    static let skipKey = "advSkipAsking"
    static func skipsAsking(_ store: UserDefaults) -> Bool { store.bool(forKey: skipKey) && !ShowOff.running } // the show says no for them

    static func isOn(_ f: Feature, _ store: UserDefaults) -> Bool { store.bool(forKey: f.rawValue) }

    /// Whether the Mac allows it now. Never asks. The music tap has no way to check, so it counts as allowed
    /// and simply hears nothing if they said no.
    static func allowed(_ f: Feature) -> Bool {
        switch f {
        case .press: AXIsProcessTrusted()
        case .screen: CGPreflightScreenCaptureAccess()
        case .dictation: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .read, .hands: AX.asksPerApp || AXIsProcessTrusted() // from 27.3 it can be just some apps, so each one is checked when she needs it
        case .music, .browse, .actions, .terminal: true // asked per browser or app; one that says no simply does nothing
        }
    }

    /// On and allowed: the only time she uses it.
    static func ready(_ f: Feature, _ store: UserDefaults) -> Bool { isOn(f, store) && allowed(f) }

    /// Notes when it was turned on, so it isn't turned off again while they're still in System Settings.
    static func noteAsked(_ f: Feature, _ store: UserDefaults) { store.set(Date().timeIntervalSince1970, forKey: f.rawValue + "Asked") }

    /// Every couple of seconds: a feature whose permission was taken away turns itself off and she goes back
    /// to the way without it. Not while they're allowing it, and not for ten minutes after they turned it on.
    /// Screen Recording only counts once she's been reopened, so it gets a day.
    static func tidy(_ store: UserDefaults, busy: Bool) {
        guard !busy else { return }
        let now = Date().timeIntervalSince1970
        for f in Feature.allCases where ![.music, .browse, .actions, .terminal].contains(f) && isOn(f, store) && !allowed(f) {
            guard now - store.double(forKey: f.rawValue + "Asked") > (f == .screen ? 86_400 : 600) else { continue }
            store.set(false, forKey: f.rawValue)
            record.notice("\(f.title, privacy: .public): turned off, \(f.permission, privacy: .public) isn't allowed")
        }
    }

    /// Once, for people who allowed things before there was an Advanced page: what's already allowed stays on.
    static func carryOver(_ store: UserDefaults) {
        guard !store.bool(forKey: "advancedSetUp") else { return }
        store.set(true, forKey: "advancedSetUp")
        if [DesktopApp.claude, .chatGPT, .siri].contains(where: \.trusted) { store.set(true, forKey: Feature.press.rawValue) }
        if allowed(.screen) { store.set(true, forKey: Feature.screen.rawValue) }
        if allowed(.dictation) { store.set(true, forKey: Feature.dictation.rawValue) }
    }
}
