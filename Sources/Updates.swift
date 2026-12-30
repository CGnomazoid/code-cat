import AppKit
import AVFoundation
import CryptoKit
import Security
import ServiceManagement
import SwiftUI

// Finding, checking and installing new versions of Code Cat.
//
// The release has to come over HTTPS from this project's own page on GitHub, match the fingerprint GitHub lists for it,
// and hold Code Cat, undamaged and newer than this. That catches broken or swapped files.
// Releases are signed with a Developer ID and notarized, and once this copy is signed that way, the new one has to be
// signed by the same developer team too (`sameMaker`). So someone who took over the GitHub account alone couldn't push
// a different app. A copy that's ad hoc or self-signed (older releases, builds from source) checks everything but that,
// so the first Developer ID release still goes in over them. `UpdateRules.signingKey` is room for one more lock.

/// 1.0.10 is newer than 1.0.9.
struct Version: Comparable, CustomStringConvertible, Sendable {
    let parts: [Int]

    init?(_ s: String) {
        guard s.wholeMatch(of: #/v?\d{1,6}(\.\d{1,6}){0,3}/#) != nil else { return nil }
        var p = s.drop { $0 == "v" }.split(separator: ".").compactMap { Int($0) }
        while p.count > 1, p.last == 0 { p.removeLast() } // 1.0 is 1.0.0
        parts = p
    }
    static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
    var description: String { (parts.count == 1 ? parts + [0] : parts).map(String.init).joined(separator: ".") }
}

enum UpdateProblem: LocalizedError, Equatable {
    case offline, tooManyChecks, oddAnswer, badDownload, noRoom, cantWrite, onDisk, wrongApp, needsNewerMac, notSwapped, didntStart

    var errorDescription: String? {
        switch self {
        case .offline: "I couldn't reach GitHub. Check your internet and try again."
        case .tooManyChecks: "GitHub is busy right now. Try again in an hour."
        case .oddAnswer: "I couldn't make sense of GitHub's answer. Try again later."
        case .badDownload: "The download didn't arrive in one piece, so I threw it away. Try again."
        case .noRoom: "There isn't enough free space on your Mac for the update."
        case .cantWrite: "I'm not allowed to change the folder I'm in, so you'll have to put the new version there yourself."
        case .onDisk: "I can't update from here. Quit me, drag Code Cat into your Applications folder, and open it from there."
        case .wrongApp: "The download wasn't what I expected, so I threw it away and changed nothing."
        case .needsNewerMac: "The new version needs a newer macOS than this Mac has."
        case .notSwapped: "I couldn't put the new version in place, so I kept this one."
        case .didntStart: "The new version didn't open, so I put this one back."
        }
    }
}

struct Release: Equatable, Sendable {
    let version: Version
    let notes: [String]
    let file: URL
    let size: Int
    let sha256: String
    let signature: URL?

    static let page = URL(string: "https://github.com/CGnomazoid/code-cat/releases/latest")!
    private static let files = "/CGnomazoid/code-cat/releases/download/"

    /// GitHub's answer about the latest release. Anything unusual about it and there's no update.
    init(_ json: Data) throws {
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String, state: String, size: Int, digest: String?, browser_download_url: String }
            let tag_name: String, draft: Bool, prerelease: Bool, body: String?, assets: [Asset]
        }
        guard let a = try? JSONDecoder().decode(Answer.self, from: json), !a.draft, !a.prerelease, let v = Version(a.tag_name) else { throw UpdateProblem.oddAnswer }
        // GitHub turns the space in the file's name into a dot.
        func link(_ names: [String]) -> (Answer.Asset, URL)? {
            guard let x = a.assets.first(where: { names.contains($0.name) && $0.state == "uploaded" }), let u = URL(string: x.browser_download_url),
                  u.scheme == "https", u.host() == "github.com", u.path().hasPrefix(Self.files), !u.path().contains("..") else { return nil }
            return (x, u)
        }
        guard let (dmg, url) = link(["Code.Cat.dmg", "Code Cat.dmg"]), (1...300_000_000).contains(dmg.size),
              let d = dmg.digest?.lowercased(), d.wholeMatch(of: #/sha256:[0-9a-f]{64}/#) != nil else { throw UpdateProblem.oddAnswer }
        version = v; file = url; size = dmg.size; sha256 = String(d.dropFirst(7))
        signature = link(["Code.Cat.dmg.sig", "Code Cat.dmg.sig"])?.1
        // Only the list of changes. The rest of the text is about installing by hand.
        notes = (a.body ?? "").split(whereSeparator: \.isNewline).filter { $0.hasPrefix("- ") }.prefix(20).map {
            // Plain words only: no links or formatting, since she reads these out in her bubble.
            String($0.dropFirst(2).replacing(#/\]\([^)]*\)|https?:\/\/\S+/#, with: "").filter { !"*_`[]<>".contains($0) }.prefix(160))
        }
    }
}

/// Where releases come from. The self-check and `--check-update-from` use a folder instead of GitHub.
struct UpdateSource: Sendable {
    var latest: @Sendable () async throws -> Data
    var download: @Sendable (_ from: URL, _ to: URL) async throws -> Void

    static let none = UpdateSource(latest: { throw UpdateProblem.offline }, download: { _, _ in throw UpdateProblem.offline })

    static func folder(_ dir: URL) -> UpdateSource {
        UpdateSource(latest: { try Data(contentsOf: dir.appending(path: "release.json")) },
                     download: { try FileManager.default.copyItem(at: dir.appending(path: $0.lastPathComponent), to: $1) })
    }

    /// Nothing about the person or their Mac goes along: no account, cookies or version number.
    static let gitHub: UpdateSource = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 600
        c.httpShouldSetCookies = false
        c.httpAdditionalHeaders = ["User-Agent": "Code-Cat", "Accept-Language": "en"]
        let session = URLSession(configuration: c, delegate: OnlyGitHub(), delegateQueue: nil)
        @Sendable func check(_ r: URLResponse) throws {
            switch (r as? HTTPURLResponse)?.statusCode {
            case 200: break
            case 403, 429: throw UpdateProblem.tooManyChecks
            default: throw UpdateProblem.oddAnswer
            }
        }
        return UpdateSource(latest: {
            var q = URLRequest(url: URL(string: "https://api.github.com/repos/CGnomazoid/code-cat/releases/latest")!)
            q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            do {
                let (d, r) = try await session.data(for: q)
                try check(r)
                return d
            } catch is URLError { throw UpdateProblem.offline }
        }, download: { from, to in
            do {
                let (f, r) = try await session.download(from: from)
                defer { try? FileManager.default.removeItem(at: f) }
                try check(r)
                try FileManager.default.moveItem(at: f, to: to)
            } catch let e as URLError { throw e.code == .cannotWriteToFile ? UpdateProblem.noRoom : .offline }
        })
    }()
}

/// Downloads get passed on to GitHub's file server. Nowhere else, and never without HTTPS.
final class OnlyGitHub: NSObject, URLSessionTaskDelegate {
    static func allows(_ u: URL?) -> Bool {
        guard let u, u.scheme == "https", let h = u.host()?.lowercased() else { return false }
        return h == "github.com" || h == "api.github.com" || h.hasSuffix(".githubusercontent.com")
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
        done(Self.allows(q.url) ? q : nil)
    }
}

/// The careful part: nothing here touches the app that's in place until the new one has passed every check.
enum UpdateRules {
    static let bundleID = "local.codecat"

    /// Room for an extra lock: the public half of an Ed25519 key, base64, under `CodeCatUpdateKey` in Info.plist.
    /// With one there, only files signed with the private half (as `Code.Cat.dmg.sig`, base64) are installed. There is none yet.
    static let signingKey = Bundle.main.object(forInfoDictionaryKey: "CodeCatUpdateKey") as? String

    /// Why the app in this spot can't be replaced, if it can't.
    static func obstacle(at app: URL) -> UpdateProblem? {
        var s = statfs()
        // Opened from the disk image, or from the read-only spot macOS runs some downloads from.
        if app.path.contains("/AppTranslocation/") || (statfs(app.path, &s) == 0 && s.f_flags & UInt32(MNT_RDONLY) != 0) { return .onDisk }
        guard access(app.path, W_OK) == 0, access(app.deletingLastPathComponent().path, W_OK) == 0 else { return .cantWrite }
        return nil
    }

    static func hasRoom(near u: URL, for bytes: Int) -> Bool {
        guard let free = try? u.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity else { return true }
        return free > bytes
    }

    static func fingerprint(of file: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: file)
        defer { try? h.close() }
        var sum = SHA256()
        while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { sum.update(data: d) }
        return sum.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func isSigned(_ file: URL, _ signature: Data, by key: String) -> Bool {
        guard let k = Data(base64Encoded: key).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }), let d = try? Data(contentsOf: file),
              let s = Data(base64Encoded: String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return k.isValidSignature(s, for: d)
    }

    /// Downloads, checks and unpacks a release beside `app`, on the same disk. Returns the checked copy.
    static func prepare(_ r: Release, for app: URL, mine: Version, from source: UpdateSource, key: String? = signingKey) async throws -> URL {
        if let o = obstacle(at: app) { throw o }
        let fm = FileManager.default, work = fm.temporaryDirectory.appending(path: "codecat-update-\(UUID().uuidString)")
        guard hasRoom(near: app, for: r.size * 8), hasRoom(near: fm.temporaryDirectory, for: r.size * 8) else { throw UpdateProblem.noRoom }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: work) }
            let dmg = work.appending(path: "download.dmg")
            try await source.download(r.file, dmg)
            guard try dmg.resourceValues(forKeys: [.fileSizeKey]).fileSize == r.size, try fingerprint(of: dmg) == r.sha256 else { throw UpdateProblem.badDownload }
            if let key {
                let sig = work.appending(path: "download.sig")
                guard let u = r.signature else { throw UpdateProblem.wrongApp }
                try await source.download(u, sig)
                guard isSigned(dmg, try Data(contentsOf: sig), by: key) else { throw UpdateProblem.wrongApp }
            }
            return try await unpack(dmg, r, for: app, mine: mine)
        } catch let p as UpdateProblem { throw p } catch { throw isFull(error) ? UpdateProblem.noRoom : .notSwapped }
    }

    private static func isFull(_ e: Error) -> Bool {
        let e = e as NSError
        if e.domain == NSCocoaErrorDomain, e.code == NSFileWriteOutOfSpaceError { return true }
        if e.domain == NSPOSIXErrorDomain, e.code == Int(ENOSPC) { return true }
        return (e.userInfo[NSUnderlyingErrorKey] as? Error).map(isFull) ?? false
    }

    private static func unpack(_ dmg: URL, _ r: Release, for app: URL, mine: Version) async throws -> URL {
        let fm = FileManager.default, disk = dmg.deletingLastPathComponent().appending(path: "disk")
        try fm.createDirectory(at: disk, withIntermediateDirectories: true)
        guard await run("/usr/bin/hdiutil", ["attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", disk.path, dmg.path]) else { throw UpdateProblem.badDownload }
        var staged: URL?
        do {
            let from = disk.appending(path: "Code Cat.app")
            guard (try? fm.attributesOfItem(atPath: from.path)[.type] as? FileAttributeType) == .typeDirectory else { throw UpdateProblem.wrongApp }
            // On the app's own disk, so the swap is a single step.
            let beside = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            staged = beside
            try fm.copyItem(at: from, to: beside.appending(path: "Code Cat.app"))
            try verify(beside.appending(path: "Code Cat.app"), is: r.version, mine: mine, replacing: app)
        } catch {
            if let staged { try? fm.removeItem(at: staged) }
            await eject(disk)
            throw error
        }
        await eject(disk)
        return staged!.appending(path: "Code Cat.app")
    }

    private static func eject(_ disk: URL) async {
        for more in [[], ["-force"]] { if await run("/usr/bin/hdiutil", ["detach", "-quiet", disk.path] + more) { return } }
    }

    /// It's Code Cat, it's the version it claims, it's newer, this Mac can open it, and nothing in it is damaged.
    static func verify(_ app: URL, is version: Version, mine: Version, replacing old: URL? = nil) throws {
        guard let d = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleID, info["CodeCatBranch"] == nil,
              let v = (info["CFBundleShortVersionString"] as? String).flatMap(Version.init), v == version, v > mine else { throw UpdateProblem.wrongApp }
        let need = (info["LSMinimumSystemVersion"] as? String).flatMap(Version.init), os = ProcessInfo.processInfo.operatingSystemVersion
        if let need, let have = Version("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"), have < need { throw UpdateProblem.needsNewerMac }
        var code: SecStaticCode?
        let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidityWithErrors(code, strict, old.flatMap(sameMaker), nil) == errSecSuccess else { throw UpdateProblem.wrongApp }
    }

    /// When this copy is signed with a Developer ID, the next one has to meet its designated requirement: same bundle ID,
    /// signed by Apple's Developer ID chain for the same team. Nil for ad-hoc and self-signed copies, which have no team.
    static func sameMaker(as app: URL) -> SecRequirement? {
        var code: SecStaticCode?, info: CFDictionary?, need: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] != nil else { return nil }
        SecCodeCopyDesignatedRequirement(code, [], &need)
        return need
    }

    /// Trades places in one step, so there's always a whole app in the spot. The same call puts things back.
    static func swap(_ a: URL, _ b: URL) throws {
        if renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0 { return }
        guard errno == ENOTSUP || errno == EINVAL else { throw UpdateProblem.notSwapped }
        // Disks that can't do that: move one aside, and move it back if the other won't go in.
        let aside = b.path + ".old"
        guard rename(b.path, aside) == 0 else { throw UpdateProblem.notSwapped }
        guard rename(a.path, b.path) == 0 else { rename(aside, b.path); throw UpdateProblem.notSwapped }
        rename(aside, a.path)
    }

    struct Launched { var isGone: () -> Bool; var stop: () -> Void }

    /// Puts the new version in place and opens it. It has to report back that it's up; otherwise the old one returns.
    @MainActor
    static func install(_ staged: URL, over app: URL, version: Version, mine: Version, patience: Double = 30,
                        beforeLaunch: () -> Void = {}, launch: (URL, _ hello: URL) async throws -> Launched) async throws {
        let folder = staged.deletingLastPathComponent(), hello = folder.appending(path: "hello")
        do {
            if let o = obstacle(at: app) { throw o }
            try verify(staged, is: version, mine: mine, replacing: app) // it may have waited a while
            try swap(staged, app)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        // From here until the end, the folder holds the old version: only deleted once a whole app is back in place.
        var new: Launched?
        do {
            try verify(app, is: version, mine: mine)
            beforeLaunch()
            new = try await launch(app, hello)
            let end = ProcessInfo.processInfo.systemUptime + patience
            while !FileManager.default.fileExists(atPath: hello.path) {
                guard new?.isGone() == false, ProcessInfo.processInfo.systemUptime < end else { throw UpdateProblem.didntStart }
                try await Task.sleep(for: .milliseconds(100))
            }
        } catch {
            new?.stop()
            try swap(staged, app)
            try? FileManager.default.removeItem(at: folder)
            throw UpdateProblem.didntStart
        }
        try? FileManager.default.removeItem(at: folder)
    }

    private static func run(_ tool: String, _ args: [String]) async -> Bool {
        let p = Process()
        p.executableURL = URL(filePath: tool)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { done in
            p.terminationHandler = { done.resume(returning: $0.terminationStatus == 0) }
            do { try p.run() } catch { p.terminationHandler = nil; return done.resume(returning: false) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 120) { if p.isRunning { p.terminate() } }
        }
    }
}

/// What she knows about new versions. Settings shows it, and `Pet.updateUpdates` keeps it going.
@MainActor @Observable
final class Updates {
    enum Step { case resting, checking, downloading, ready, installing }
    private(set) var step = Step.resting
    private(set) var latest: Release?
    private(set) var problem: UpdateProblem?
    /// They clicked Update, so she does it even with automatic updates off.
    var asked = false

    @ObservationIgnored let store: UserDefaults
    @ObservationIgnored var source: UpdateSource
    @ObservationIgnored var app = Bundle.main.bundleURL.resolvingSymlinksInPath()
    @ObservationIgnored var mine = Version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ?? Version("0")!
    /// Copies built from source behave exactly like downloaded ones (build.sh stamps the newest release's version),
    /// so this is only for the self-check, which uses it to try a copy that is never replaced.
    @ObservationIgnored var isHomemade = false
    @ObservationIgnored var clock: () -> Double = { Date().timeIntervalSince1970 }
    /// Whether she looks by herself. Off during self-checks.
    @ObservationIgnored var isOn: Bool
    @ObservationIgnored private(set) var staged: URL?
    @ObservationIgnored var nextLook = 0.0
    @ObservationIgnored var nextNote = 0.0
    @ObservationIgnored var waitingFor: String?
    /// From `--check-update-from FOLDER`, handed on to the version that replaces this one.
    @ObservationIgnored var passOn: [String] = []
    /// Stands in for opening the new version, in the self-check.
    @ObservationIgnored var opener: ((URL, URL) async throws -> UpdateRules.Launched)?

    init(store: UserDefaults) {
        self.store = store
        let args = CommandLine.arguments, checking = args.contains { $0.hasPrefix("--check") }
        source = checking ? .none : .gitHub
        isOn = !checking
        store.register(defaults: ["checkUpdates": true, "autoUpdate": false])
        // Tries the whole thing with releases from a folder. Only for a copy that is itself in that folder.
        if let i = args.firstIndex(of: "--check-update-from"), i + 1 < args.count {
            let dir = URL(filePath: args[i + 1]).resolvingSymlinksInPath()
            if app.path.hasPrefix(dir.path + "/") { source = .folder(dir); isOn = true; passOn = ["--check-update-from", dir.path] }
        }
    }

    var newer: Release? { latest.flatMap { $0.version > mine ? $0 : nil } }
    var obstacle: UpdateProblem? { UpdateRules.obstacle(at: app) }
    var isBusy: Bool { step != .resting }
    /// This version was tried and didn't work out, so she doesn't try it again by herself.
    var isBad: Bool { newer.map { store.string(forKey: "updateBad") == "\($0.version)" } ?? false }

    /// About once a day. After trouble, a few hours. Survives the Mac's clock being changed.
    var isDue: Bool {
        let next = store.double(forKey: "updateNext"), t = clock()
        return store.bool(forKey: "checkUpdates") && !isHomemade && (t >= next || next > t + 2 * 86400)
    }

    func check() async {
        guard step == .resting else { return }
        step = .checking; problem = nil
        var wait = 4.0 * 3600
        do { latest = try Release(await source.latest()); wait = 86400 } catch { problem = error as? UpdateProblem ?? .offline }
        store.set(clock() + wait + .random(in: 0...1800), forKey: "updateNext")
        step = .resting
        if let problem { record.info("update check: \("\(problem)", privacy: .public)") }
    }

    /// Downloads and checks the new version. It goes in when `Pet` finds a quiet moment.
    func get() async {
        // A copy someone built themselves is only replaced when they press Update Now.
        guard step == .resting, !isHomemade || asked, let r = newer else { return }
        step = .downloading; problem = nil
        do { staged = try await UpdateRules.prepare(r, for: app, mine: mine, from: source); step = .ready }
        catch { fail(error); if problem == .wrongApp || problem == .needsNewerMac { store.set("\(r.version)", forKey: "updateBad") } }
    }

    /// Only returns if it didn't work, and then this version is back in place.
    func install(patience: Double = 30, beforeLaunch: () -> Void, launch: (URL, URL) async throws -> UpdateRules.Launched) async -> Bool {
        guard step == .ready, let staged, let r = newer else { return false }
        step = .installing
        do {
            try await UpdateRules.install(staged, over: app, version: r.version, mine: mine, patience: patience, beforeLaunch: beforeLaunch, launch: launch)
            self.staged = nil
            return true
        } catch {
            store.set("\(r.version)", forKey: "updateBad")
            self.staged = nil
            fail(error)
            return false
        }
    }

    private func fail(_ e: Error) {
        problem = e as? UpdateProblem ?? .notSwapped
        step = .resting
        nextLook = 0
        store.set(max(store.double(forKey: "updateNext"), clock() + 4 * 3600), forKey: "updateNext")
        record.error("update: \("\(self.problem!)", privacy: .public)")
    }

    /// Quitting before a prepared version went in: nothing is left lying around.
    func tidy() {
        if step == .ready, let staged { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
    }

    func launch(_ app: URL, _ hello: URL) async throws -> UpdateRules.Launched {
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true
        c.activates = false
        c.addsToRecentItems = false
        c.promptsUserIfNeeded = false
        c.arguments = ["--hello", hello.path] + passOn
        let new = try await NSWorkspace.shared.openApplication(at: app, configuration: c)
        return .init(isGone: { new.isTerminated }, stop: { new.forceTerminate() })
    }

    /// The new version tells the old one that it's up and running, so the old one can leave.
    static func sayHello(_ args: [String] = CommandLine.arguments) {
        guard let i = args.firstIndex(of: "--hello"), i + 1 < args.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            try? Data().write(to: URL(filePath: args[i + 1]), options: .withoutOverwriting)
        }
    }
}

// MARK: - Her part

extension Pet {
    /// What macOS lets her do, by the names used in the preference `allowed`.
    /// macOS ties these to the app's signature. Developer ID releases keep them across updates; an ad-hoc copy is different
    /// in every version, so updating one loses them. The move from self-signed to Developer ID loses them once.
    static func allowedNow(brain: Brain) -> [String] {
        var a: [String] = []
        if [brain.app, .claude, .chatGPT, .siri].contains(where: { $0?.trusted == true }) { a.append("press") }
        if Screenshot.isAllowed { a.append("screen") }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { a.append("microphone") }
        if Keychain.hasKey { a.append("key") }
        if SMAppService.mainApp.status == .enabled { a.append("login") }
        return a
    }

    /// What an update would interrupt, if anything. If they clicked Update in Settings, that window may be open.
    var busyWith: String? {
        if hidden { return "hidden" }
        if dragging || pose != nil || run != nil || playing != nil || goingHome != nil || (anim != nil && loops) { return "moving or being petted" }
        if bar.mode != .handle || !bar.field.stringValue.isEmpty || bar.picture != nil || dictation.listening { return "buttons or text box" }
        if (bubble.isOpen && bubble.model.answer != Self.fetching) || chat != nil { return "speech bubble" }
        if welcome.isOpen || AccessGuide.isOpen || (!updates.asked && settings.isOpen) || NSApp.modalWindow != nil || RunLoop.main.currentMode == .eventTracking { return "a window or menu" }
        // Some people's microphone is always in use, so once they've clicked Update, only a real call counts.
        switch onCall() {
        case nil: return nil
        case .call, .ai: return "a call"
        default: return updates.asked ? nil : "microphone in use"
        }
    }
    var isFree: Bool { busyWith == nil }

    static let fetching = "I'm getting my new version. I'll be gone for a moment, then right back."

    func updateUpdates(_ t: Double) {
        guard updates.isOn, t >= updates.nextLook else { return }
        updates.nextLook = t + (updates.step == .ready ? 1 : 5)
        if t >= updates.nextNote { updates.nextNote = t + 60; noteAllowed() }
        switch updates.step {
        case .ready:
            let why = busyWith
            if why == nil { Task { await installUpdate() } } else if why != updates.waitingFor { record.info("update ready, waiting: \(why!, privacy: .public)") }
            updates.waitingFor = why
        case .resting:
            if updates.isDue { Task { await updates.check(); updates.nextLook = 0 }; return }
            guard let r = updates.newer, !updates.isHomemade else { return }
            if store.bool(forKey: "autoUpdate"), store.bool(forKey: "checkUpdates"), !updates.isBad, updates.obstacle == nil {
                // After a failed download, the next check is the next chance.
                if updates.problem == nil { Task { await updates.get(); updates.nextLook = 0 } }
            } else if store.bool(forKey: "checkUpdates"), store.string(forKey: "updateTold") != "\(r.version)", isFree, !settings.isOpen { announce(r) }
        default: break
        }
    }

    private func news(_ notes: [String]) -> String { notes.isEmpty ? "" : "\n\nWhat's new:\n" + notes.prefix(3).map { "• \($0)" }.joined(separator: "\n") }

    /// Once for each version.
    func announce(_ r: Release) {
        store.set("\(r.version)", forKey: "updateTold")
        play(.wave)
        if let o = updates.obstacle {
            say("Version \(r.version) of me is out! \(o.localizedDescription)", offers: [.init(title: "Get It…") { NSWorkspace.shared.open(Release.page) }])
        } else {
            say("Version \(r.version) of me is out!" + news(r.notes), offers: [.init(title: "Update Now") { [weak self] in self?.updateNow(fromBubble: true) }])
        }
    }

    func updateNow(fromBubble: Bool = false) {
        updates.asked = true
        if fromBubble { say(Self.fetching) }
        Task {
            await updates.get()
            updates.nextLook = 0
            if fromBubble, let p = updates.problem { say(p.localizedDescription) }
            if updates.step == .resting { updates.asked = false }
        }
    }

    func installUpdate(launch: ((URL, URL) async throws -> UpdateRules.Launched)? = nil) async {
        guard updates.step == .ready else { return }
        let asked = updates.asked
        savePosition()
        noteAllowed()
        store.set(updates.newer?.notes, forKey: "updateNotes")
        let done = await updates.install(beforeLaunch: {
            closeBubble(); thought.close(); settings.close()
            menuBar.show(false)
            panel.orderOut(nil)
        }, launch: launch ?? updates.opener ?? updates.launch)
        if done { return launch == nil && updates.opener == nil ? NSApp.terminate(nil) : () }
        // Still here: carry on as before.
        store.set("\(updates.mine)", forKey: "ranVersion")
        store.removeObject(forKey: "updateNotes")
        updates.asked = false
        updateMenuBar()
        panel.orderFrontRegardless()
        play(.sad)
        if asked, let p = updates.problem { say(p.localizedDescription) }
    }

    /// Remembered so the next version can tell what it lost.
    func noteAllowed() {
        let a = Self.allowedNow(brain: brain)
        if store.stringArray(forKey: "allowed") != a { store.set(a, forKey: "allowed") }
    }

    /// At launch: was this just updated, by her or by hand?
    func noticeUpdate() {
        let before = store.string(forKey: "ranVersion").flatMap(Version.init), had = store.stringArray(forKey: "allowed") ?? []
        let notes = store.stringArray(forKey: "updateNotes") ?? []
        // Only what's turned on in Advanced is worth asking for again. Read now, before a lost one turns itself off.
        let using = Set(Advanced.Feature.allCases.filter { Advanced.isOn($0, store) }.compactMap(\.allowedName))
        // The release's own note (Resources/whats-new.txt, written by release.sh), once per version,
        // for people who had an older copy. New installs never see it. When a release keeps the last
        // release's line, whats-new-since.txt says which version first said it, so anyone coming from
        // that version or later has already heard it.
        let heard = before.flatMap { b in Self.whatsNewSince.map { b >= $0 } } ?? false
        let note = Self.whatsNew.flatMap { store.string(forKey: "whatsNewShown") != "\(updates.mine)" && (before != nil || store.bool(forKey: "welcomed")) && !heard ? $0 : nil }
        store.set("\(updates.mine)", forKey: "whatsNewShown")
        store.set("\(updates.mine)", forKey: "ranVersion")
        store.removeObject(forKey: "updateNotes")
        guard let before, before < updates.mine else {
            if let note {
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    guard !welcome.isOpen, bar.mode != .compose else { return }
                    play(.wave)
                    say(note)
                }
            }
            return
        }
        updates.nextNote = now + 60 // not before it's been compared
        Task {
            try? await Task.sleep(for: .seconds(2)) // after the wave
            let have = Self.allowedNow(brain: brain)
            if had.contains("login"), !have.contains("login") { try? SMAppService.mainApp.register() } // they had it on
            guard !welcome.isOpen, bar.mode != .compose else { return }
            greet(lost: had.filter { !have.contains($0) && (using.contains($0) || ["key", "login"].contains($0)) }, had: had, notes: notes, note: note)
        }
    }

    /// Says she's new, and kindly explains what the Mac wants to be asked again.
    /// What this release wants to tell people, if it says anything. Plain text, kept short.
    static var whatsNew: String? {
        guard let u = Bundle.main.url(forResource: "whats-new", withExtension: "txt"),
              let t = try? String(contentsOf: u, encoding: .utf8) else { return nil }
        let s = String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        return s.isEmpty ? nil : s
    }

    /// The version that first said this release's note (Resources/whats-new-since.txt), if release.sh kept an older line.
    static var whatsNewSince: Version? {
        guard let u = Bundle.main.url(forResource: "whats-new-since", withExtension: "txt"),
              let t = try? String(contentsOf: u, encoding: .utf8) else { return nil }
        return Version(t.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func greet(lost: [String], had: [String], notes: [String], note: String? = nil) {
        var s = "All done! I'm version \(updates.mine) now.", offers: [BubbleText.Offer] = []
        let words = [("press", "press Send and start voice for you"), ("screen", "see the screen"), ("microphone", "hear you when you dictate")].filter { lost.contains($0.0) }.map(\.1)
        if words.isEmpty { s += news(notes) } else {
            s += "\n\nYour Mac sees this version of me as a new app, so I need your OK again to \(words.formatted(.list(type: .and).locale(Locale(identifier: "en")))). Nothing went wrong, and your settings are all still here."
            if lost.contains("press") {
                s += "\n\nIf I'm already on the Accessibility list, take me off it and add me again."
                offers.append(.init(title: "Allow Accessibility", stays: true) { [weak self] in self?.turnOn(.press) })
            }
            if lost.contains("screen") { offers.append(.init(title: "Allow Screen", stays: true) { [weak self] in self?.turnOn(.screen) }) }
            if words.count == 1, lost.contains("microphone") { s += " Your Mac will ask the next time you dictate." }
        }
        if had.contains("key"), brain == .server {
            s += "\n\nYour Mac may also ask for your password before I can read the key you saved for your server. If you'd rather not, say no and type the key in again in Settings."
        }
        if let note { s += "\n\n" + note } // the release's own words, last
        say(s, offers: offers)
    }

    @objc func checkForUpdates() {
        settings.close() // opens fresh, on the right tab
        showSettings(tab: SettingsView.Page.updates.rawValue)
        if updates.newer == nil { Task { await updates.check() } }
    }
}

// MARK: - Settings

struct UpdateSettings: View {
    let updates: Updates
    let update: () -> Void
    @AppStorage("checkUpdates") private var checks = true
    @AppStorage("autoUpdate") private var auto = false
    private let g = Gender.current

    private var status: String {
        switch updates.step {
        case .checking: return "Checking…"
        case .downloading: return "Getting version \(updates.newer.map { "\($0.version)" } ?? "")…"
        case .ready: return "Version \(updates.newer.map { "\($0.version)" } ?? "") is ready. I'll switch as soon as you're not using me or your microphone."
        case .installing: return "Switching to the new version…"
        case .resting: break
        }
        if let p = updates.problem { return p.localizedDescription }
        if let r = updates.newer {
            return "Version \(r.version) is out." + (updates.obstacle.map { " " + $0.localizedDescription } ?? "")
        }
        return updates.latest == nil ? "This is the version you have." : "You're up to date."
    }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Code Cat \(updates.mine.description)")
                    Text(status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if updates.step == .ready, !updates.asked { Button("Switch Now") { updates.asked = true } }
                else if updates.isBusy { ProgressView().controlSize(.small) }
                else if updates.newer != nil {
                    if updates.obstacle != nil { Button("Get It…") { NSWorkspace.shared.open(Release.page) }.mainButton() }
                    else { Button("Update Now", action: update).mainButton() }
                } else { Button("Check for Updates") { Task { await updates.check() } } }
            }
            if let r = updates.latest, !r.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What's new in \(r.version.description)").font(.callout.weight(.medium))
                    ForEach(Array(r.notes.prefix(5).enumerated()), id: \.offset) { Text(verbatim: "• " + $0.element).font(.callout).foregroundStyle(.secondary) }
                    if r.notes.count > 5 { Link("See everything…", destination: Release.page).font(.callout) }
                }
            }
            if !updates.isHomemade {
                Toggle("Check for updates once a day", isOn: $checks)
                if checks {
                    Toggle(isOn: $auto) {
                        Text("Update automatically")
                        Text("New versions install by themselves when you're not using \(g.her), and \(g.she) comes right back.")
                    }
                }
            }
        } header: { Text("Updates") } footer: {
            Text("\(g.She) asks GitHub which version is newest. Nothing about you is sent. After an update, your Mac asks you again for permissions like Accessibility, because it treats each version as a new app.")
        }
    }
}
