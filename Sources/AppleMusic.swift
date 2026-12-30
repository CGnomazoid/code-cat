import AppKit
import MusicKit

/// Songs that aren't in their library: played from Apple Music's catalog with MusicKit, inside Code Cat.
///
/// - It asks for Apple Music access only the first time someone asks her to play something that isn't in their library,
///   and only with Do things on your Mac on. Saying no is fine: she opens the song in Music instead.
/// - It needs an Apple Music subscription to play, and the app's bundle ID registered with the MusicKit App Service
///   (MUSICKIT.md has the steps). Without those, MusicKit fails and she opens the exact song in Music.
/// - MusicKit's player on the Mac is ApplicationMusicPlayer, which plays from Code Cat itself, not the Music app, so
///   pause and skip go to whichever one is playing.
@MainActor
enum CatalogMusic {
    private static var ours = false  // Code Cat's own player has something queued

    static var isPlaying: Bool { ours && ApplicationMusicPlayer.shared.state.playbackStatus == .playing }

    /// Plays the best match from the catalog. Nil when MusicKit can't: no access, no subscription, not set up, or nothing found.
    static func play(_ what: String) async -> String? {
        var status = MusicAuthorization.currentStatus
        if status == .notDetermined { status = await MusicAuthorization.request() }
        guard status == .authorized else { return nil }
        guard let sub = try? await MusicSubscription.current, sub.canPlayCatalogContent else { return nil }
        var req = MusicCatalogSearchRequest(term: what, types: [Song.self, Album.self, Playlist.self, Artist.self])
        req.limit = 3
        guard let r = try? await req.response() else { return nil }
        let want = what.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let player = ApplicationMusicPlayer.shared
        do {
            // A name that is exactly an artist's or a playlist's means that; anything else, the top song.
            if let a = r.artists.first(where: { $0.name.lowercased() == want }),
               let top = try? await a.with([.topSongs]).topSongs, !top.isEmpty {
                player.queue = ApplicationMusicPlayer.Queue(for: top)
                try await player.play(); ours = true
                return "Playing \(a.name)'s top songs from Apple Music."
            }
            if let p = r.playlists.first(where: { $0.name.lowercased() == want }) {
                player.queue = [p]
                try await player.play(); ours = true
                return "Playing the playlist \(p.name) from Apple Music."
            }
            if let s = r.songs.first {
                player.queue = [s]
                try await player.play(); ours = true
                return "Playing \(s.title) by \(s.artistName) from Apple Music."
            }
            if let al = r.albums.first {
                player.queue = [al]
                try await player.play(); ours = true
                return "Playing the album \(al.title) by \(al.artistName) from Apple Music."
            }
        } catch { return nil }
        return nil
    }

    static func pause() { ApplicationMusicPlayer.shared.pause() }
    static func next() async -> Bool { (try? await ApplicationMusicPlayer.shared.skipToNextEntry()) != nil }
    static func previous() async -> Bool { (try? await ApplicationMusicPlayer.shared.skipToPreviousEntry()) != nil }

    /// The exact song in Apple's catalog, from the free iTunes Search API. No account or key.
    static func find(_ what: String) async -> (title: String, artist: String?, link: URL)? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: what), .init(name: "media", value: "music"), .init(name: "entity", value: "song"),
                        .init(name: "limit", value: "1"), .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        guard let url = c.url, let s = await Lookups.get(url, accept: "application/json"),
              let d = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any],
              let hit = (d["results"] as? [[String: Any]])?.first,
              var page = (hit["trackViewUrl"] as? String).flatMap(URLComponents.init(string:)) else { return nil }
        page.scheme = "music"; page.host = "music.apple.com" // opens in the Music app, not the browser
        guard let link = page.url else { return nil }
        return (hit["trackName"] as? String ?? what, hit["artistName"] as? String, link)
    }

    /// Without MusicKit: Music opens on that exact song, ready to play.
    static func openInMusic(_ what: String) async -> String? {
        guard let hit = await find(what), NSWorkspace.shared.open(hit.link) else { return nil }
        return "Opened \(hit.title)\(hit.artist.map { " by \($0)" } ?? "") in Music. It isn't in their library, so they press play there."
    }

    /// For --check-actions: what MusicKit would be allowed to do, and the song it would open. Asks nothing, plays nothing.
    static func check(_ what: String) async -> String {
        let access = switch MusicAuthorization.currentStatus {
        case .authorized: "allowed"
        case .denied: "denied"
        case .restricted: "restricted"
        case .notDetermined: "not asked yet"
        @unknown default: "unknown"
        }
        let hit = await find(what)
        return "Apple Music access: \(access). Catalog match for “\(what)”: " + (hit.map { "\($0.title)\($0.artist.map { " by \($0)" } ?? ""), \($0.link.absoluteString)" } ?? "none (the iTunes Search API didn't answer)")
    }
}
