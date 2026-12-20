import AppKit
import SwiftUI

/// Dev aid: render routes of the native UI to PNGs without bothering the user.
///
///   SC_SNAPSHOT_DIR=/tmp/nat SC_SNAPSHOT_ROUTES="/home,/library/likes" \
///     [SC_SNAPSHOT_SIZE=1240x820] [SC_SNAPSHOT_WAIT=3] [SC_SNAPSHOT_OVERLAY=queue|lyrics] SoundCloud
///
/// Paths use the React router's URLs (`/home`, `/library/likes`, `/track/<urn>`,
/// `/user/<urn>`, `/playlist/<urn>`, `/settings`, `/search?q=lofi` …). Files are
/// named after the path. The window is transparent to the user (alpha 0) and the
/// app quits when done. `SC_DEBUG_PLAY=1` plays a liked track and logs the clock.
@MainActor
enum DebugSnapshots {
    static func runIfRequested() {
        let env = ProcessInfo.processInfo.environment
        if env["SC_DEBUG_PLAY"] != nil { debugPlay() }
        guard let dir = env["SC_SNAPSHOT_DIR"] else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let paths = (env["SC_SNAPSHOT_ROUTES"] ?? "/home").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
        let size = (env["SC_SNAPSHOT_SIZE"] ?? "1240x820").split(separator: "x").compactMap { Double($0) }
        let wait = Double(env["SC_SNAPSHOT_WAIT"] ?? "3") ?? 3
        let overlay = env["SC_SNAPSHOT_OVERLAY"]

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if let w = mainWindow() {
                w.alphaValue = env["SC_SNAPSHOT_VISIBLE"] != nil ? 1 : 0
                w.ignoresMouseEvents = true
                if size.count == 2 { w.setContentSize(NSSize(width: size[0], height: size[1])) }
            }
            for path in paths {
                let (route, query) = parse(path)
                if let q = query { SearchQuery.shared.q = q }
                Router.shared.go(route)
                if let overlay { NotificationCenter.default.post(name: .debugOverlay, object: overlay) }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                let name = path.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "-")
                    .replacingOccurrences(of: "?", with: "_").replacingOccurrences(of: "=", with: "-")
                capture(to: "\(dir)/\(name.isEmpty ? "_" : name)\(overlay.map { "+\($0)" } ?? "").png")
            }
            NSApp.terminate(nil)
        }
    }

    static func parse(_ raw: String) -> (Route, String?) {
        let parts = raw.split(separator: "?", maxSplits: 1).map(String.init)
        let path = parts.first ?? "/"
        let query = parts.count > 1 ? parts[1].split(separator: "&").first { $0.hasPrefix("q=") }.map {
            String($0.dropFirst(2)).removingPercentEncoding ?? String($0.dropFirst(2))
        } : nil
        let seg = path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
        let route: Route
        switch (seg.first ?? "", seg.count > 1 ? seg[1] : "") {
        case ("home", _), ("", _): route = .home
        case ("new", _): route = .new
        case ("radio", _): route = .radio
        case ("search", _): route = .search
        case ("offline", _): route = .offline
        case ("settings", _): route = .settings
        case ("library", "artists"): route = .libraryArtists
        case ("library", "albums"): route = .libraryAlbums
        case ("library", "songs"): route = .librarySongs
        case ("library", "playlists"): route = .libraryPlaylists
        case ("library", _): route = .libraryLikes
        case ("track", let id): route = .track(id)
        case ("user", let id): route = .user(id)
        case ("artist", let id): route = .artist(id)
        case ("album", let id): route = .album(id)
        case ("playlist", let id): route = .playlist(id)
        default: route = .home
        }
        return (route, query)
    }

    private static func mainWindow() -> NSWindow? {
        NSApp.windows.first { $0.contentView != nil && $0.frame.width > 600 && !($0 is NSPanel) }
    }

    static func capture(to path: String) {
        guard let window = mainWindow(),
              let view = window.contentView?.superview ?? window.contentView else { return }
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: rep)
        let img = NSImage(size: bounds.size)
        img.lockFocus()
        NSColor.black.setFill()
        bounds.fill()
        rep.draw(in: bounds)
        img.unlockFocus()
        guard let tiff = img.tiffRepresentation, let bmp = NSBitmapImageRep(data: tiff),
              let png = bmp.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private static func debugPlay() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let liked = LikesStore.shared.tracks
            guard let t = liked.dropFirst(2).first else { NSLog("[debug] no liked tracks"); return }
            NSLog("[debug] play \(t.title)")
            PlayerStore.shared.play(t, queue: liked)
            for _ in 0..<8 {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                let c = PlaybackClock.shared
                NSLog("[debug] t=\(c.time) d=\(c.duration) playing=\(PlayerStore.shared.isPlaying)")
            }
            PlayerStore.shared.pause()
        }
    }
}

extension Notification.Name {
    static let debugOverlay = Notification.Name("sc.debugOverlay")
}
