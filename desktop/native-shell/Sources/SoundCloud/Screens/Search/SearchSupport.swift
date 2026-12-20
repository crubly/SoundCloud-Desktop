import Foundation
import Observation
import SwiftUI

// MARK: - stores/searchHistory.ts + stores/searchPrefs.ts

/// `sc-search-history.json` — `{ state: { queries: [...] }, version: 0 }`.
@MainActor
@Observable
final class SearchHistoryStore {
    static let shared = SearchHistoryStore()
    static let maxHistory = 20

    private(set) var queries: [String]
    @ObservationIgnored private let file = PersistFile("sc-search-history.json")

    private init() {
        queries = file.decode("queries", as: [String].self) ?? []
    }

    func addQuery(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let next = Array(([q] + queries.filter { $0 != q }).prefix(Self.maxHistory))
        guard next != queries else { return }
        queries = next
        file["queries"] = queries
    }

    func removeQuery(_ query: String) {
        queries.removeAll { $0 == query }
        file["queries"] = queries
    }

    func clearHistory() {
        queries = []
        file["queries"] = queries
    }
}

enum SearchSource: String { case sc, yt }

/// `sc-search-prefs.json` — `{ state: { source: "sc"|"yt", mode: "text" }, version: 0 }`.
@MainActor
@Observable
final class SearchPrefsStore {
    static let shared = SearchPrefsStore()

    var source: SearchSource {
        didSet {
            guard source != oldValue else { return }
            file["source"] = source.rawValue
            if file["mode"] == nil { file["mode"] = "text" }
        }
    }
    @ObservationIgnored private let file = PersistFile("sc-search-prefs.json")

    private init() {
        // merge(): anything but "yt" falls back to "sc".
        source = file.string("source") == "yt" ? .yt : .sc
    }
}

// MARK: - components/search/utils.ts

struct SearchGenreChip: Identifiable, Hashable {
    var id: String { key }
    let key: String
    let label: String
    let color: Color
}

enum SearchUtils {
    static let genres: [SearchGenreChip] = [
        .init(key: "lofi", label: "Lo-fi", color: Color(hex: "#8b9dc3")!),
        .init(key: "house", label: "House", color: Color(hex: "#ff7a59")!),
        .init(key: "phonk", label: "Phonk", color: Color(hex: "#c026d3")!),
        .init(key: "ambient", label: "Ambient", color: Color(hex: "#5eead4")!),
        .init(key: "rnb", label: "R&B", color: Color(hex: "#f0abfc")!),
        .init(key: "trap", label: "Trap", color: Color(hex: "#fb7185")!),
        .init(key: "jazz", label: "Jazz", color: Color(hex: "#fbbf24")!),
        .init(key: "techno", label: "Techno", color: Color(hex: "#60a5fa")!),
        .init(key: "indie", label: "Indie", color: Color(hex: "#a3e635")!),
        .init(key: "soul", label: "Soul", color: Color(hex: "#fca5a5")!),
        .init(key: "dnb", label: "DnB", color: Color(hex: "#34d399")!),
        .init(key: "hyperpop", label: "Hyperpop", color: Color(hex: "#e879f9")!),
    ]

    private static let scURL = try! NSRegularExpression(
        pattern: #"^https?://(www\.|m\.|on\.)?soundcloud\.com/.+"#, options: [.caseInsensitive])
    private static let ytURL = try! NSRegularExpression(
        pattern: #"youtu(\.be/|be\.com/)"#, options: [.caseInsensitive])
    private static let httpPrefix = try! NSRegularExpression(pattern: #"^https?://"#, options: [.caseInsensitive])

    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    static func isSoundCloudURL(_ input: String) -> Bool {
        matches(scURL, input.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func isYouTubeURL(_ input: String) -> Bool {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return matches(httpPrefix, t) && matches(ytURL, t)
    }

    /// Positional hero stride — loading skeleton only.
    static func isHeroIndex(_ i: Int) -> Bool { i > 0 && (i + 4) % 9 == 0 }

    /// ~2 heroes per 10 tiles (append-only lists).
    static func isHeroPos(_ i: Int) -> Bool { let m = i % 10; return m == 2 || m == 7 }

    /// FNV-1a over UTF-16 code units (same as JS `charCodeAt`).
    static func hashStr(_ s: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for c in s.utf16 {
            h ^= UInt32(c)
            h = h &* 16_777_619
        }
        return h
    }
}

// MARK: - perf profile (lib/perf.ts)

struct SearchPerf {
    let mode: String
    static var current: SearchPerf { SearchPerf(mode: SettingsStore.shared.perfMode) }
    func blur(_ px: CGFloat) -> CGFloat {
        switch mode {
        case "light": return 0
        case "medium": return (px * 0.5).rounded()
        default: return px
        }
    }
    var idleAnim: Bool { mode != "light" }
    var glow: Bool { mode != "light" && mode != "medium" }
    var bloom: Bool { mode != "light" }
}

/// `--color-accent-hover` / `-contrast` derived like `applyAccentVars`.
enum SearchAccent {
    static func components(_ hex: String) -> (Double, Double, Double) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count >= 6, let v = UInt64(s.prefix(6), radix: 16) else { return (255, 85, 0) }
        return (Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF))
    }

    static var hover: Color {
        let (r, g, b) = components(SettingsStore.shared.accentHex)
        return .rgb(min(255, r + 26), min(255, g + 26), min(255, b + 26))
    }

    static var contrast: Color {
        let (r, g, b) = components(SettingsStore.shared.accentHex)
        return 0.299 * r + 0.587 * g + 0.114 * b > 160 ? .black : .white
    }
}

// MARK: - Track builders

enum SearchTrackFactory {
    static let ytPrefix = "youtube:tracks:"

    static func decode(_ obj: [String: Any]) -> Track? {
        guard let d = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
        return try? JSONDecoder().decode(Track.self, from: d)
    }

    private static func numericId(_ key: String) -> Int {
        var h: Int32 = 0
        for c in key.utf16 { h = h &* 31 &+ Int32(c) }
        return Int(abs(Int64(h)))
    }

    /// `buildYouTubeTrack` from lib/youtube.ts.
    static func youtube(_ item: SearchYTItem) -> Track? {
        let channel = item.channel?.trimmingCharacters(in: .whitespaces).nonEmpty ?? "YouTube"
        let channelKey = item.channelId?.trimmingCharacters(in: .whitespaces).nonEmpty ?? channel
        var user: [String: Any] = [
            "id": numericId(channelKey),
            "urn": "youtube:users:\(channelKey)",
            "username": channel,
            "avatar_url": "",
        ]
        if let cid = item.channelId { user["permalink_url"] = "https://www.youtube.com/channel/\(cid)" }
        return decode([
            "id": numericId(item.id),
            "urn": "\(ytPrefix)\(item.id)",
            "title": item.title,
            "duration": item.durationMs ?? 0,
            "artwork_url": "https://i.ytimg.com/vi/\(item.id)/hqdefault.jpg",
            "permalink_url": "https://www.youtube.com/watch?v=\(item.id)",
            "user": user,
        ])
    }
}

extension String {
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}

struct SearchYTItem: Decodable, Hashable {
    var id: String
    var title: String
    var durationMs: Int?
    var channel: String?
    var channelId: String?
}

// MARK: - Hover preview (lib/audioPreview.ts)

/// Single-track hover sampler over the Rust preview player
/// (`audio_preview_play` / `audio_preview_stop`).
@MainActor
@Observable
final class SearchPreview {
    static let shared = SearchPreview()
    static let windowSecs: Double = 15

    private(set) var activeUrn: String?
    @ObservationIgnored private var pendingUrn: String?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var windowTask: Task<Void, Never>?
    @ObservationIgnored private var startGen = 0

    private func canPreview(_ urn: String) -> Bool {
        let p = PlayerStore.shared
        return !p.isPlaying && p.currentTrack?.urn != urn && NSApp.isActive
    }

    func start(_ track: Track) {
        let urn = track.urn
        guard activeUrn != urn, pendingUrn != urn, !urn.hasPrefix(SearchTrackFactory.ytPrefix) else { return }
        hoverTask?.cancel()
        pendingUrn = urn
        hoverTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled, self.pendingUrn == urn else { return }
            guard self.canPreview(urn) else { self.pendingUrn = nil; return }
            self.startGen += 1
            let gen = self.startGen
            do {
                let info = try await SearchPreview.ensureCached(track)
                guard gen == self.startGen, self.pendingUrn == urn, self.canPreview(urn) else { return }
                let volume = PlayerStore.shared.volume / 100 * 0.85
                _ = try await CoreBridge.shared.invokeRaw("audio_preview_play", [
                    "path": info.path, "volume": volume, "gen": gen,
                ])
                if gen != self.startGen {
                    CoreBridge.shared.send("audio_preview_stop", ["fadeMs": 0, "gen": gen])
                    return
                }
                self.activeUrn = urn
                self.pendingUrn = nil
                self.windowTask?.cancel()
                self.windowTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(SearchPreview.windowSecs * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    self?.stop()
                }
            } catch {
                if self.pendingUrn == urn { self.pendingUrn = nil }
            }
        }
    }

    func stop() { end(fadeMs: 500) }
    func hardStop() { end(fadeMs: 0) }

    private func end(fadeMs: Int) {
        hoverTask?.cancel(); hoverTask = nil
        windowTask?.cancel(); windowTask = nil
        startGen += 1
        pendingUrn = nil
        if activeUrn != nil {
            activeUrn = nil
            CoreBridge.shared.send("audio_preview_stop", ["fadeMs": fadeMs, "gen": 0])
        }
    }

    static func cacheRequest(_ t: Track, hq: Bool) -> [String: Any] {
        [
            "urn": t.urn,
            "urls": [API.shared.streamURL(urn: t.urn, hq: hq)],
            "downloadUrls": [API.shared.downloadURL(urn: t.urn)],
            "storageUrls": [String](),
            "sessionId": "sc-session",
            "hq": hq,
            "durationMs": t.duration,
        ]
    }

    /// `ensureTrackCached` (lib/cache.ts) at the user's normal quality.
    static func ensureCached(_ t: Track) async throws -> TrackCacheInfo {
        let core = CoreBridge.shared
        if let info: TrackCacheInfo = try? await core.invoke("track_get_cache_info", ["urn": t.urn]) {
            return info
        }
        let hq = SettingsStore.shared.highQualityStreaming
        return try await core.invoke("track_ensure_cached", ["request": cacheRequest(t, hq: hq)])
    }
}

// MARK: - YouTube pipeline state (yt:progress + track:download-progress)

@MainActor
@Observable
final class SearchYouTubePipeline {
    static let shared = SearchYouTubePipeline()

    /// Video id currently being prepared.
    private(set) var activeId: String?
    private(set) var stage: String?
    private(set) var progress: Double?
    @ObservationIgnored private var subs: [CoreBridge.Subscription] = []

    private init() {
        subs.append(CoreBridge.shared.on("yt:progress") { [weak self] data in
            struct P: Decodable { var id: String; var stage: String }
            guard let p = try? JSONDecoder().decode(P.self, from: data) else { return }
            MainActor.assumeIsolated {
                guard let self, p.id == self.activeId else { return }
                self.stage = (p.stage == "done" || p.stage == "error") ? nil : p.stage
            }
        })
        subs.append(CoreBridge.shared.on("track:download-progress") { [weak self] data in
            struct P: Decodable { var urn: String; var progress: Double }
            guard let p = try? JSONDecoder().decode(P.self, from: data) else { return }
            MainActor.assumeIsolated {
                guard let self, let id = self.activeId, p.urn == SearchTrackFactory.ytPrefix + id else { return }
                self.progress = p.progress >= 1 ? nil : p.progress
            }
        })
    }

    static func stageKey(_ stage: String?) -> String {
        switch stage {
        case "setup": return "yt.state.setup"
        case "convert": return "yt.state.convert"
        default: return "yt.state.download"
        }
    }

    var stageLabel: String {
        var s = L(Self.stageKey(stage))
        if stage == "download", let p = progress, p > 0 { s += " · \(Int((p * 100).rounded()))%" }
        return s
    }

    /// Download + convert via `yt_ensure_audio`.
    /// TODO(native): hand the resulting file to `PlayerStore` once it supports
    /// `youtube:tracks:*` URNs (the React player plays it via `audio_load_file`).
    @discardableResult
    func prepare(_ id: String) async -> Bool {
        activeId = id
        stage = nil
        progress = nil
        defer {
            if activeId == id { activeId = nil; stage = nil; progress = nil }
        }
        do {
            _ = try await CoreBridge.shared.invokeRaw("yt_ensure_audio", ["id": id])
            return true
        } catch {
            NSLog("[search] yt_ensure_audio failed: \(error.localizedDescription)")
            Toasts.shared.show(L("track.loadError"), error: true)
            return false
        }
    }
}

// MARK: - Small shared visuals

/// `animate-spin` Loader2.
struct SearchSpinner: View {
    var size: CGFloat = 18
    var color: Color
    @State private var spin = false

    var body: some View {
        Icon("Loader2", size: size)
            .foregroundStyle(color)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true }
            }
    }
}

/// `.skeleton-shimmer` — opacity 1 ↔ .45 over 1.6s.
struct SearchSkeletonPulse: ViewModifier {
    @State private var dim = false
    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.45 : 1)
            .onAppear {
                guard SearchPerf.current.idleAnim else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// simple-icons YouTube glyph (lib/icons.tsx `Youtube`).
struct SearchYouTubeIcon: View {
    var size: CGFloat = 16
    var body: some View {
        SVGShape(paths: [
            "M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z",
        ])
        .fill(style: FillStyle(eoFill: true))
        .frame(width: size, height: size)
    }
}

/// The glass plaque used by EmptyState / ResolveCard.
struct SearchGlassPlaque: ViewModifier {
    func body(content: Content) -> some View {
        let b = SearchPerf.current.blur(40)
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        content
            .background {
                ZStack {
                    if b > 0 {
                        shape.fill(LinearGradient(
                            colors: [Theme.white(0.06), Theme.white(0.02)],
                            startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1)))
                    } else {
                        shape.fill(Color.rgb(18, 18, 22, 0.85))
                    }
                }
                .overlay(alignment: .top) {
                    // inset 0 1px 0 white/.06
                    shape.strokeBorder(
                        LinearGradient(colors: [Theme.white(0.06), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.04)),
                        lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.4), radius: 40, y: 30)
            }
            .overlay(shape.strokeBorder(Theme.white(0.1), lineWidth: 0.5))
    }
}
