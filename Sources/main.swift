import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var pet: Pet?

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        Backstage.enter(args)
        Reset.onLaunch(args) // after a reset from the Developer page, before any setting is read
        if let i = args.firstIndex(of: "--compare-dictation") {
            guard i + 1 < args.count else { print("Provide an audio file"); exit(2) }
            Task {
                let ok = await Dictation.compare(file: URL(fileURLWithPath: args[i + 1]), names: Array(args.dropFirst(i + 2)))
                exit(ok ? 0 : 1)
            }
            return
        }
        if args.contains("--check-actions") {
            let i = args.firstIndex(of: "--ask")
            Task { if let i { await MacActions.rehearse(Array(args.dropFirst(i + 1))) } else { await MacActions.selfCheck() }; exit(0) }
            return
        }
        if let i = args.firstIndex(of: "--check-clicking") {
            Task { exit(await ClickTest.run(Array(args.dropFirst(i + 1))) ? 0 : 1) }
            return
        }
        if let i = args.firstIndex(of: "--check-tasks") {
            Task { exit(await TaskTest.run(Array(args.dropFirst(i + 1))) ? 0 : 1) }
            return
        }
        if let i = args.firstIndex(of: "--check-terminal") {
            Task { exit(await Terminal.selfCheck(Array(args.dropFirst(i + 1))) ? 0 : 1) }
            return
        }
        if let i = args.firstIndex(of: "--check-router") {
            Task { exit(await Router.selfCheck(Array(args.dropFirst(i + 1))) ? 0 : 1) }
            return
        }
        if let i = args.firstIndex(of: "--check-memory") {
            Task { exit(await Memories.selfCheck(Array(args.dropFirst(i + 1))) ? 0 : 1) }
            return
        }
        if let i = args.firstIndex(of: "--check-hands") {
            Task { await Reach.selfCheck(Array(args.dropFirst(i + 1))) }
            return
        }
        if let i = args.firstIndex(of: "--show-off"), i + 1 < args.count, args[i + 1] == "rehearse" {
            Task { exit(await ShowOff.rehearse() ? 0 : 1) }
            return
        }
        if let i = args.firstIndex(of: "--check-lookups") {
            Task { await Lookups.selfCheck(Array(args.dropFirst(i + 1))); exit(0) }
            return
        }
        let checking = args.firstIndex(of: "--check") ?? args.firstIndex(of: "--check-talk") ?? args.firstIndex(of: "--check-welcome") ?? args.firstIndex(of: "--check-thoughts") ?? args.firstIndex(of: "--check-demos") ?? args.firstIndex(of: "--check-updates") ?? args.firstIndex(of: "--check-files") ?? args.firstIndex(of: "--check-browse")
        // A check this build doesn't know would otherwise open a real pet, next to the one that's already there.
        if checking == nil, let odd = args.first(where: { $0.hasPrefix("--check") || $0.hasPrefix("--compare") }) {
            print("FAIL this build has no \(odd). Was it built since that was added?")
            exit(2)
        }
        do {
            var saved = checking == nil ? UserDefaults.standard.string(forKey: "pet") : nil
            if let s = saved, PetShelf.current(s) != s { saved = PetShelf.current(s); UserDefaults.standard.set(saved, forKey: "pet") }
            let custom = saved.flatMap(PetShelf.saved)
            pet = Pet(sprites: try custom ?? Sprites.astra())
        } catch { fatalError(error.localizedDescription) }
        if let i = checking, i + 1 < args.count {
            ready = true
            Task {
                if args[i] == "--check-talk" { return await pet!.checkTalking(into: args[i + 1], Array(args.dropFirst(i + 2))) }
                if args[i] == "--check-welcome" { return await pet!.checkWelcome(into: args[i + 1]) }
                if args[i] == "--check-thoughts" { return await pet!.checkThoughts(into: args[i + 1], Int(args.last!) ?? 12) }
                if args[i] == "--check-files" { await pet!.checkPetFiles(into: args[i + 1]) { print($1 ? "ok  " : "FAIL", $0) }; exit(0) }
                if args[i] == "--check-demos" { pet!.checkDemos(into: args[i + 1], gif: true); exit(0) }
                if args[i] == "--check-browse" { await pet!.checkBrowsingLive(into: args[i + 1]); exit(0) }
                if args[i] == "--check-updates" { await pet!.checkUpdates(into: args[i + 1]); exit(0) }
                await pet?.selfCheck(into: args[i + 1], audio: i + 2 < args.count && !args[i + 2].hasPrefix("--") ? args[i + 2] : nil, parts: CheckPart.chosen(args))
            }
        } else {
            pet?.updateMenuBar()
            pet?.updateHidden() // still tucked in the menu bar from last time?
            pet?.welcomeOnce()
            pet?.noticeUpdate()
            Updates.sayHello()
            // --do "open Calculator and work out 12 × 7": one request to the assistant that's picked, for real. Prints how it went.
            if let i = args.firstIndex(of: "--do"), i + 1 < args.count, let pet {
                Task {
                    setvbuf(stdout, nil, _IOLBF, 0)
                    ServerHands.trace = { print("step:", $0) }
                    try? await Task.sleep(for: .seconds(1.5))
                    pet.ask(args[i + 1]) { answer, problem in
                        print(answer.map { "says: \($0)" } ?? "FAIL \(problem.map(Pet.plain) ?? "no answer")")
                        print("did:\n\(Reach.whatIDid)")
                        exit(problem == nil ? 0 : 1)
                    }
                }
            }
            if args.contains("--show-off"), let pet { Task { try? await Task.sleep(for: .seconds(1.5)); await ShowOff.perform(pet) } }
        }
        ready = true
        let early = waiting; waiting = []
        // After launching, so the question doesn't hold it up.
        if !early.isEmpty { DispatchQueue.main.async { [self] in open(early) } }
    }

    func applicationWillTerminate(_ n: Notification) { pet?.updates.tidy() }

    /// Opening a pet file can start the app, and then the file comes before she's here.
    private var waiting: [URL] = [], ready = false
    func application(_ app: NSApplication, open urls: [URL]) { if ready { open(urls) } else { waiting += urls } }
    private func open(_ urls: [URL]) {
        urls.filter { !$0.isFileURL }.forEach { pet?.hear($0) }
        let files = urls.filter(\.isFileURL)
        if !files.isEmpty { pet?.meet(files) }
    }
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
