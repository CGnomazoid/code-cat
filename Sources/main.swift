import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var pet: Pet?

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        let checking = args.firstIndex(of: "--check") ?? args.firstIndex(of: "--check-talk") ?? args.firstIndex(of: "--check-welcome") ?? args.firstIndex(of: "--check-thoughts") ?? args.firstIndex(of: "--check-demos") ?? args.firstIndex(of: "--check-updates")
        do {
            let saved = checking == nil ? UserDefaults.standard.string(forKey: "pet") : nil
            let custom = saved.flatMap(PetShelf.saved)
            pet = Pet(sprites: try custom ?? Sprites.astra())
        } catch { fatalError(error.localizedDescription) }
        if let i = checking, i + 1 < args.count {
            Task {
                if args[i] == "--check-talk" { return await pet!.checkTalking(into: args[i + 1], Array(args.dropFirst(i + 2))) }
                if args[i] == "--check-welcome" { return await pet!.checkWelcome(into: args[i + 1]) }
                if args[i] == "--check-thoughts" { return await pet!.checkThoughts(into: args[i + 1], Int(args.last!) ?? 12) }
                if args[i] == "--check-demos" { pet!.checkDemos(into: args[i + 1], gif: true); exit(0) }
                if args[i] == "--check-updates" { await pet!.checkUpdates(into: args[i + 1]); exit(0) }
                await pet?.selfCheck(into: args[i + 1], audio: i + 2 < args.count ? args[i + 2] : nil)
            }
        } else {
            pet?.updateShortcut()
            pet?.updateMenuBar()
            pet?.welcomeOnce()
            pet?.noticeUpdate()
            Updates.sayHello()
        }
    }

    func applicationWillTerminate(_ n: Notification) { pet?.updates.tidy() }

    func application(_ app: NSApplication, open urls: [URL]) { urls.forEach { pet?.hear($0) } }
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
