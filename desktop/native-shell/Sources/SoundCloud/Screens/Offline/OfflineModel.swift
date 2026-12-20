import AppKit
import Foundation
import Observation
import SwiftUI

// MARK: - Types (components/offline/types.ts + lib/cache.ts)

/// Rust `CacheInventoryEntry` (`track_cache_inventory`).
struct OfflineInventoryEntry: Decodable, Hashable {
    var urn: String
    var bytes: Int64
    var stage: String // "clean" | "raw"
    var liked: Bool
    var quality: String?
    var source: String?
    var durationMs: Int?
    var expectedDurationMs: Int?
    var modifiedAt: Int64?
}

/// Rust `TranscodeStatus` (`track_transcode_status`).
struct OfflineTranscodeStatus: Decodable, Equatable {
    var ffmpeg: String // ready | preparing | unavailable
    var incoming: Int
    var incomingBytes: Int64
    var transcoding: Int
    var transcodingUrns: [String]
    var clean: Int
    var cleanBytes: Int64
}

/// `track:cache-likes-progress` payload.
struct OfflineCacheLikesProgress: Decodable, Equatable {
    var phase: String // start | progress | done | cancelled
    var total: Int
    var done: Int
    var failed: Int
    var skipped: Int
    var urn: String?
}

enum OfflineSection: String { case likes, cached }

enum OfflineSort: String, CaseIterable {
    case custom, recent, title, artist, duration, size

    func labelKey(_ section: OfflineSection) -> String {
        if self == .custom { return section == .likes ? "offline.sortLiked" : "offline.sortCustom" }
        return "offline.sort_\(rawValue)"
    }
}

/// A library row: track metadata + file facts. `inv == nil` → liked without
/// a file; `stub` → file with no offline-index record.
struct OfflineEntry: Identifiable, Hashable {
    var id: String { urn }
    let urn: String
    let track: Track
    let inv: OfflineInventoryEntry?
    var stub = false
}

// MARK: - Pure helpers (components/offline/lib.ts)

enum OfflineLib {
    static func isTruncated(_ inv: OfflineInventoryEntry?) -> Bool {
        guard let inv, let d = inv.durationMs, d > 0, let e = inv.expectedDurationMs, e > 0 else { return false }
        let tol = max(4000, Double(e) * 0.04)
        return Double(d) + tol < Double(e)
    }

    static func effectiveDurationMs(_ e: OfflineEntry) -> Int { e.inv?.durationMs ?? e.track.duration }

    static func stubTrack(_ inv: OfflineInventoryEntry) -> Track? {
        SearchTrackFactory.decode([
            "id": 0,
            "urn": inv.urn,
            "title": inv.urn.split(separator: ":").last.map(String.init) ?? inv.urn,
            "duration": inv.durationMs ?? 0,
            "user": ["id": 0, "urn": "", "username": "", "avatar_url": ""],
        ])
    }

    static func filter(_ entries: [OfflineEntry], _ query: String) -> [OfflineEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter { $0.track.title.lowercased().contains(q) || $0.track.artistName.lowercased().contains(q) }
    }

    private static func recent(_ e: OfflineEntry) -> Int64 { e.inv?.modifiedAt ?? 0 }

    static func sort(_ entries: [OfflineEntry], _ mode: OfflineSort, customOrder: [String]?) -> [OfflineEntry] {
        switch mode {
        case .custom:
            guard let customOrder else { return entries }
            var idx: [String: Int] = [:]
            for (i, u) in customOrder.enumerated() where idx[u] == nil { idx[u] = i }
            return entries.enumerated().sorted { a, b in
                switch (idx[a.element.urn], idx[b.element.urn]) {
                case let (ai?, bi?): return ai < bi
                case (_?, nil): return true
                case (nil, _?): return false
                default:
                    let ra = recent(a.element), rb = recent(b.element)
                    return ra != rb ? ra > rb : a.offset < b.offset
                }
            }.map(\.element)
        case .recent:
            return stable(entries) { recent($0) > recent($1) ? .orderedAscending : recent($0) < recent($1) ? .orderedDescending : .orderedSame }
        case .title:
            return stable(entries) { $0.track.title.localizedCompare($1.track.title) }
        case .artist:
            return stable(entries) {
                let c = $0.track.artistName.localizedCompare($1.track.artistName)
                return c != .orderedSame ? c : $0.track.title.localizedCompare($1.track.title)
            }
        case .duration:
            return stable(entries) {
                let a = effectiveDurationMs($0), b = effectiveDurationMs($1)
                return a > b ? .orderedAscending : a < b ? .orderedDescending : .orderedSame
            }
        case .size:
            return stable(entries) {
                let a = $0.inv?.bytes ?? 0, b = $1.inv?.bytes ?? 0
                return a > b ? .orderedAscending : a < b ? .orderedDescending : .orderedSame
            }
        }
    }

    private static func stable(_ e: [OfflineEntry], _ cmp: (OfflineEntry, OfflineEntry) -> ComparisonResult) -> [OfflineEntry] {
        e.enumerated().sorted { a, b in
            let c = cmp(a.element, b.element)
            return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
        }.map(\.element)
    }

    /// `formatBytes` (lib/formatters.ts).
    static func formatBytes(_ bytes: Int64) -> String {
        let b = Double(bytes)
        if bytes <= 0 { return "0 B" }
        if b < 1024 { return "\(bytes) B" }
        if b < 1024 * 1024 { return String(format: "%.1f KB", b / 1024) }
        if b < 1024 * 1024 * 1024 { return String(format: "%.1f MB", b / (1024 * 1024)) }
        return String(format: "%.2f GB", b / (1024 * 1024 * 1024))
    }

    /// `dur(ms)` — m:ss.
    static func dur(_ ms: Int) -> String {
        let s = max(0, ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - offline-index.json (lib/offline-index.ts)

enum OfflineIndexFile {
    static var url: URL { CoreBridge.dirs.data.appendingPathComponent("offline-index.json") }

    struct Snapshot {
        var likedUrns: [String] = []
        var tracksByUrn: [String: Track] = [:]
        var cacheOrder: [String] = []
    }

    static func read() -> Snapshot {
        guard let data = try? Data(contentsOf: url) else { return Snapshot() }
        struct Raw: Decodable {
            var likedUrns: [String]?
            var tracksByUrn: [String: Lenient<Track>]?
            var cacheOrder: [String]?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return Snapshot() }
        return Snapshot(
            likedUrns: raw.likedUrns ?? [],
            tracksByUrn: (raw.tracksByUrn ?? [:]).compactMapValues(\.value),
            cacheOrder: raw.cacheOrder ?? []
        )
    }

    /// Updates only `cacheOrder`, preserving the rest of the file.
    static func saveCacheOrder(_ urns: [String]) {
        let url = url
        DispatchQueue.global(qos: .utility).async {
            var obj: [String: Any] = [:]
            if let d = try? Data(contentsOf: url),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { obj = o }
            if obj["likedUrns"] == nil { obj["likedUrns"] = [String]() }
            if obj["tracksByUrn"] == nil { obj["tracksByUrn"] = [String: Any]() }
            if obj["updatedAt"] == nil { obj["updatedAt"] = NSNull() }
            obj["cacheOrder"] = urns
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let out = try? JSONSerialization.data(withJSONObject: obj) {
                try? out.write(to: url, options: .atomic)
            }
        }
    }
}

// MARK: - useOfflineLibrary + useForgeStatus + useCacheLikes + useAuthStatus

@MainActor
@Observable
final class OfflineLibrary {
    private(set) var loading = true
    private(set) var online = true
    private(set) var pendingSync = 0
    private(set) var failedSync = 0

    private(set) var likedTracks: [Track] = []
    private(set) var inventory: [OfflineInventoryEntry] = []
    private(set) var resolvedTracks: [String: Track] = [:]
    private(set) var cacheOrder: [String] = []
    private(set) var downloads: [String: Double] = [:]

    private(set) var forge: OfflineTranscodeStatus?
    private(set) var caching = false
    private(set) var cacheProgress: OfflineCacheLikesProgress?

    // Derived (recomputed on change).
    private(set) var likesEntries: [OfflineEntry] = []
    private(set) var cachedEntries: [OfflineEntry] = []
    private(set) var totalBytes: Int64 = 0
    private(set) var likedBytes: Int64 = 0
    private(set) var likedCachedCount = 0

    @ObservationIgnored private var subs: [CoreBridge.Subscription] = []
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var pendingDownloads: [String: Double] = [:]
    @ObservationIgnored private var flushWork: DispatchWorkItem?
    @ObservationIgnored private var refreshWork: DispatchWorkItem?
    @ObservationIgnored private var index = OfflineIndexFile.Snapshot()
    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        let core = CoreBridge.shared

        subs.append(core.on("track:download-progress") { [weak self] data in
            struct P: Decodable { var urn: String; var progress: Double }
            guard let p = try? JSONDecoder().decode(P.self, from: data) else { return }
            MainActor.assumeIsolated { self?.queueDownload(p.urn, p.progress) }
        })
        subs.append(core.on("track:cache-likes-progress") { [weak self] data in
            guard let p = try? JSONDecoder().decode(OfflineCacheLikesProgress.self, from: data) else { return }
            MainActor.assumeIsolated { self?.handleCacheProgress(p) }
        })

        tasks.append(Task { [weak self] in
            let snap = await Task.detached { OfflineIndexFile.read() }.value
            guard let self else { return }
            self.index = snap
            self.likedTracks = snap.likedUrns.compactMap { snap.tracksByUrn[$0] }
            self.cacheOrder = snap.cacheOrder
            await self.refreshInventory()
            self.loading = false
            // Online: adopt the synced likes list (React: fetchAllLikedTracks).
            if self.online {
                let liked = LikesStore.shared.tracks
                if !liked.isEmpty { self.likedTracks = liked; self.rebuild() }
            }
        })
        tasks.append(Task { [weak self] in
            if let running: Bool = try? await CoreBridge.shared.invoke("track_cache_likes_running"), running {
                self?.caching = true
            }
        })
        // Forge poll (2.5s).
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                if let s: OfflineTranscodeStatus = try? await CoreBridge.shared.invoke("track_transcode_status") {
                    guard let self else { return }
                    self.applyForge(s)
                }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        })
        // Auth status / connectivity poll (30s).
        tasks.append(Task { [weak self] in
            struct Status: Decodable {
                var pendingSyncCount: Int?
                var failedSyncCount: Int?
            }
            while !Task.isCancelled {
                let s: Status? = try? await API.shared.get("/auth/status")
                guard let self else { return }
                self.online = s != nil
                self.pendingSync = s?.pendingSyncCount ?? 0
                self.failedSync = s?.failedSyncCount ?? 0
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        })
    }

    func stop() {
        subs.forEach { $0.cancel() }
        subs = []
        tasks.forEach { $0.cancel() }
        tasks = []
        flushWork?.cancel()
        refreshWork?.cancel()
        started = false
    }

    private func applyForge(_ s: OfflineTranscodeStatus) {
        guard s != forge else { return }
        let prev = forge
        forge = s
        // The forge moves files A → B: pull a fresh inventory on count changes.
        if let prev, prev.incoming != s.incoming || prev.clean != s.clean {
            Task { await refreshInventory() }
        }
    }

    func refreshInventory() async {
        guard let inv: [OfflineInventoryEntry] = try? await CoreBridge.shared.invoke("track_cache_inventory") else { return }
        inventory = inv
        var resolved: [String: Track] = [:]
        for e in inv { if let t = index.tracksByUrn[e.urn] { resolved[e.urn] = t } }
        resolvedTracks = resolved
        let landed = Set(inv.map(\.urn))
        if downloads.keys.contains(where: landed.contains) {
            downloads = downloads.filter { !landed.contains($0.key) }
        }
        rebuild()
    }

    private func queueDownload(_ urn: String, _ p: Double) {
        pendingDownloads[urn] = p
        guard flushWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flushDownloads() }
        }
        flushWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func flushDownloads() {
        flushWork = nil
        guard !pendingDownloads.isEmpty else { return }
        var next = downloads
        var finished = false
        for (urn, p) in pendingDownloads {
            if p >= 1 { next[urn] = nil; finished = true } else { next[urn] = p }
        }
        pendingDownloads = [:]
        downloads = next
        if finished {
            refreshWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { _ = Task { await self?.refreshInventory() } }
            }
            refreshWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
        }
    }

    private func handleCacheProgress(_ p: OfflineCacheLikesProgress) {
        switch p.phase {
        case "start":
            caching = true
            var q = p
            q.done = 0; q.failed = 0; q.skipped = 0
            cacheProgress = q
        case "progress":
            cacheProgress = p
        default:
            caching = false
            cacheProgress = nil
            Task { await refreshInventory() }
        }
    }

    private func rebuild() {
        let invByUrn = Dictionary(inventory.map { ($0.urn, $0) }, uniquingKeysWith: { a, _ in a })
        var trackByUrn = resolvedTracks
        for t in likedTracks { trackByUrn[t.urn] = t }
        likesEntries = likedTracks.map { OfflineEntry(urn: $0.urn, track: $0, inv: invByUrn[$0.urn]) }
        cachedEntries = inventory.compactMap { inv in
            if let t = trackByUrn[inv.urn] { return OfflineEntry(urn: inv.urn, track: t, inv: inv) }
            guard let stub = OfflineLib.stubTrack(inv) else { return nil }
            return OfflineEntry(urn: inv.urn, track: stub, inv: inv, stub: true)
        }
        var total: Int64 = 0, liked: Int64 = 0
        for e in inventory {
            total += e.bytes
            if e.liked { liked += e.bytes }
        }
        totalBytes = total
        likedBytes = liked
        likedCachedCount = likedTracks.reduce(0) { $0 + (invByUrn[$1.urn] != nil ? 1 : 0) }
    }

    // MARK: actions

    func removeCached(_ urn: String) {
        Task {
            do {
                _ = try await CoreBridge.shared.invokeRaw("track_remove_cached", ["urn": urn])
            } catch {
                NSLog("[Offline] Failed to remove cached track: \(error.localizedDescription)")
                return
            }
            inventory.removeAll { $0.urn == urn }
            rebuild()
        }
    }

    func reorderCached(_ urns: [String]) {
        cacheOrder = urns
        OfflineIndexFile.saveCacheOrder(urns)
    }

    func download(_ entry: OfflineEntry) {
        Task {
            do {
                _ = try await SearchPreview.ensureCached(entry.track)
                await refreshInventory()
            } catch {
                NSLog("[Offline] Failed to cache track: \(error.localizedDescription)")
            }
        }
    }

    /// `startCacheLikes` (lib/likes-cache.ts).
    func startCacheLikes() {
        caching = true
        let tracks = LikesStore.shared.tracks.isEmpty ? likedTracks : LikesStore.shared.tracks
        let hq = SettingsStore.shared.highQualityStreaming
        let entries = tracks.map { SearchPreview.cacheRequest($0, hq: hq) }
        guard !entries.isEmpty else { caching = false; return }
        Task {
            do {
                _ = try await CoreBridge.shared.invokeRaw("track_cache_likes", ["entries": entries])
            } catch {
                caching = false
                cacheProgress = nil
            }
        }
    }

    func cancelCacheLikes() {
        CoreBridge.shared.send("track_cancel_cache_likes")
    }

    /// "Save to file" — copies the cached audio out via a save panel.
    /// (React opens DownloadTrackModal; native keeps it to a plain export.)
    func saveToFile(_ entry: OfflineEntry) {
        Task {
            guard let info = try? await SearchPreview.ensureCached(entry.track) else {
                Toasts.shared.show(L("track.loadError"), error: true)
                return
            }
            let src = URL(fileURLWithPath: info.path)
            let artist = entry.track.artistName
            var name = artist.isEmpty ? entry.track.title : "\(artist) - \(entry.track.title)"
            name = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            let panel = NSSavePanel()
            panel.nameFieldStringValue = src.pathExtension.isEmpty ? name : "\(name).\(src.pathExtension)"
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let dest = panel.url else { return }
            do {
                if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
                try FileManager.default.copyItem(at: src, to: dest)
            } catch {
                Toasts.shared.show(error.localizedDescription, error: true)
            }
        }
    }
}
