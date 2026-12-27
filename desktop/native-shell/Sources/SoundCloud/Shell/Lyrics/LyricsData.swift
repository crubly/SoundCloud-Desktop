import Foundation
import Observation

// Data for the fullscreen lyrics panel: `lib/lyrics.ts`, `lib/lyrics-timeline.ts`,
// `stores/lyrics.ts`, `useTrackComments`.

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
    /// `♪♪♪` instrumental-break marker.
    var pause = false
    /// Karaoke span end (next real verse start).
    var end: Double?
}

enum LyricsSource: String {
    case lrclib, musixmatch, genius, netease, self_gen, none, cache

    var label: String {
        switch self {
        case .lrclib: return "LRCLib"
        case .musixmatch: return "Musixmatch"
        case .genius: return "Genius"
        case .netease: return "NetEase"
        case .self_gen: return L("track.selfGenerated")
        case .cache: return L("track.cachedLyrics")
        case .none: return ""
        }
    }
}

struct LyricsResult: Equatable {
    var plain: String?
    var synced: [LyricLine]?
    var source: LyricsSource
}

/// `stores/lyrics.ts` (in-memory, survives open/close like zustand).
@MainActor
@Observable
final class LyricsUIState {
    static let shared = LyricsUIState()
    // Debug hooks for snapshot parity: SC_LYRICS_TAB=comments, SC_LYRICS_PANEL=closed, SC_LYRICS_MORE=1.
    var tab: String = ProcessInfo.processInfo.environment["SC_LYRICS_TAB"] ?? "lyrics" // "lyrics" | "comments"
    var rightPanelOpen = ProcessInfo.processInfo.environment["SC_LYRICS_PANEL"] != "closed"
    /// The controls' "more" popover.
    var moreOpen = ProcessInfo.processInfo.environment["SC_LYRICS_MORE"] != nil
}

/// Settings read straight from `sc-settings.json` (keys owned by stores/settings.ts).
enum LyricsSettings {
    private static func state() -> [String: Any] {
        PersistFile("sc-settings.json").state
    }
    static var visualizer: Bool { state()["lyricsVisualizer"] as? Bool ?? false }
    static var hideTuning: Bool { state()["fullscreenHideTuning"] as? Bool ?? true }
    static var touchBarLyricsAlways: Bool { state()["touchBarLyricsAlways"] as? Bool ?? true }
}

@MainActor
enum LyricsAPI {
    private static var cache: [String: LyricsResult] = [:]
    private static var custom: [String: LyricsResult] = [:]

    private struct Backend: Decodable {
        var syncedLrc: String?
        var plainText: String?
        var source: String?
    }

    /// `parseLRC` — `[mm:ss.xx] text`, empty lines dropped.
    static func parse(_ lrc: String) -> [LyricLine] {
        let re = try! NSRegularExpression(pattern: #"^\[(\d{2}):(\d{2})\.(\d{2,3})\]\s*(.*)"#)
        var out: [LyricLine] = []
        for raw in lrc.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            let ns = line as NSString
            guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let mm = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let ss = Double(ns.substring(with: m.range(at: 2))) ?? 0
            var frac = ns.substring(with: m.range(at: 3))
            while frac.count < 3 { frac += "0" }
            let text = ns.substring(with: m.range(at: 4)).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            out.append(LyricLine(id: out.count, time: mm * 60 + ss + (Double(frac) ?? 0) / 1000, text: text))
        }
        return out
    }

    /// `buildDisplayLines` — inserts ♪♪♪ markers for ≥4.5s gaps, sets karaoke ends.
    static func displayLines(_ lines: [LyricLine]) -> [LyricLine] {
        guard !lines.isEmpty else { return [] }
        var out: [LyricLine] = []
        for (i, cur) in lines.enumerated() {
            if i > 0 {
                let prev = lines[i - 1]
                if cur.time - prev.time >= 4.5 {
                    out.append(LyricLine(id: 0, time: prev.time + 0.5, text: "♪♪♪", pause: true))
                }
            } else if cur.time >= 4.5 {
                out.append(LyricLine(id: 0, time: 0.05, text: "♪♪♪", pause: true))
            }
            out.append(cur)
        }
        var nextReal: Double?
        for i in out.indices.reversed() where !out[i].pause {
            out[i].end = nextReal ?? out[i].time + 2.6
            nextReal = out[i].time
        }
        return out.enumerated().map { i, l in LyricLine(id: i, time: l.time, text: l.text, pause: l.pause, end: l.end) }
    }

    private static func result(_ b: Backend?) -> LyricsResult? {
        guard let b else { return nil }
        let synced = b.syncedLrc.map(parse)
        return LyricsResult(plain: b.plainText, synced: (synced?.isEmpty ?? true) ? nil : synced, source: LyricsSource(rawValue: b.source ?? "") ?? .none)
    }

    static func forTrack(_ track: Track) async -> LyricsResult? {
        if let c = custom[track.urn] ?? cache[track.urn] { return c }
        let b: Backend? = try? await API.shared.get("/lyrics/\(API.enc(track.urn))")
        let r = result(b)
        if let r { cache[track.urn] = r }
        return r
    }

    static func search(artist: String, title: String, durationMs: Int, urn: String) async -> LyricsResult? {
        var qs = "artist=\(API.enc(artist))&title=\(API.enc(title))"
        if durationMs > 0 { qs += "&duration=\(durationMs)" }
        let b: Backend? = try? await API.shared.get("/lyrics/search?\(qs)")
        let r = result(b)
        if let r { custom[urn] = r }
        return r
    }
}

// MARK: Comments

struct LyricsComment: Decodable, Identifiable, Equatable {
    var id: Int
    var body: String
    var createdAt: String?
    var timestamp: Int?
    var username: String
    var avatarUrl: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.int("id") ?? Int.random(in: 1..<Int.max)
        body = c.str("body") ?? ""
        createdAt = c.str("created_at")
        timestamp = c.int("timestamp")
        let u = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("user"))
        username = u?.str("username") ?? ""
        avatarUrl = u?.str("avatar_url")
    }
}

@MainActor
@Observable
final class LyricsCommentsModel {
    var comments: [LyricsComment] = []
    var loading = false
    @ObservationIgnored private var urn: String?

    /// `useTrackComments` (limit 20, maxPages 6) — the rail fetches every page.
    func load(_ urn: String) async {
        guard urn != self.urn else { return }
        self.urn = urn
        comments = []
        loading = true
        defer { if self.urn == urn { loading = false } }
        struct P: Decodable {
            var collection: [Lenient<LyricsComment>]?
            var page: Int?
            var hasMore: Bool?
            enum CodingKeys: String, CodingKey { case collection, page, hasMore = "has_more" }
        }
        var pages: [[LyricsComment]] = []
        var page = 1
        while page <= 60 {
            guard let p: P = try? await API.shared.get("/tracks/\(API.enc(urn))/comments?limit=20&page=\(page)"),
                  self.urn == urn else { break }
            pages.append((p.collection ?? []).compactMap(\.value))
            if pages.count > 6 { pages.removeFirst() }
            comments = Self.timed(pages.flatMap { $0 })
            guard p.hasMore == true else { break }
            page = (p.page ?? page) + 1
        }
    }

    static func timed(_ all: [LyricsComment]) -> [LyricsComment] {
        all.filter { $0.timestamp != nil && !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { ($0.timestamp ?? 0) < ($1.timestamp ?? 0) }
    }
}

/// `ago()` from formatters.ts.
func lyricsAgo(_ s: String?) -> String {
    guard let d = homeParseDate(s) else { return "" }
    let sec = Int(Date().timeIntervalSince(d))
    if sec < 60 { return "now" }
    let m = sec / 60
    if m < 60 { return "\(m)m" }
    let h = m / 60
    if h < 24 { return "\(h)h" }
    let dd = h / 24
    if dd < 7 { return "\(dd)d" }
    let w = dd / 7
    if w < 5 { return "\(w)w" }
    let mo = dd / 30
    if mo < 12 { return "\(mo)mo" }
    return "\(dd / 365)y"
}

/// `durLong(ms)`.
func lyricsDurLong(_ ms: Int) -> String {
    let t = ms / 1000
    let h = t / 3600, m = (t % 3600) / 60, s = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
