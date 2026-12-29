import Foundation
import Observation

// Data for the fullscreen lyrics panel: `lib/lyrics.ts`, `lib/lyrics-timeline.ts`,
// `stores/lyrics.ts`, `useTrackComments`.

struct LyricSpan: Codable, Equatable {
    let start: Double
    let end: Double
    let text: String
}

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
    /// `♪♪♪` instrumental-break marker.
    var pause = false
    /// Karaoke span end (next real verse start or explicit stop tag).
    var end: Double?
    /// Optional Enhanced LRC (`<mm:ss.xx>`) syllable/word timing spans.
    var spans: [LyricSpan]? = nil
}

enum LyricsSource: String {
    case lrclib, musixmatch, genius, netease, self_gen, none, cache, custom

    var label: String {
        switch self {
        case .lrclib: return "LRCLib"
        case .musixmatch: return "Musixmatch"
        case .genius: return "Genius"
        case .netease: return "NetEase"
        case .self_gen: return L("track.selfGenerated")
        case .cache: return L("track.cachedLyrics")
        case .custom: return L("track.customLyrics", fallback: "LRC")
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
    private static let persistFile = PersistFile("sc-lyrics-cache.json")
    private static let ttlMs: Double = 30 * 24 * 60 * 60 * 1000

    private struct Backend: Decodable {
        var syncedLrc: String?
        var plainText: String?
        var source: String?
    }

    private struct PersistedLine: Codable {
        var time: Double
        var text: String
        var end: Double?
        var spans: [LyricSpan]?
    }

    private struct PersistedResult: Codable {
        var plain: String?
        var synced: [PersistedLine]?
        var source: String
        var language: String?
    }

    private struct PersistedEntry: Codable {
        var result: PersistedResult
        var savedAt: Double
        var custom: Bool?
    }

    /// `parseLRC` — supports `[m:ss.xx]`, `[mm:ss.xxx]`, `[mm:ss:xx]`, `[mm:ss]`,
    /// multiple timestamps per line, `[offset:ms]`, CRLF, UTF-8 BOM, empty stop-timestamps,
    /// and Enhanced LRC syllable/word tags (`<mm:ss.xx>`).
    static func parse(_ lrc: String) -> [LyricLine] {
        let cleaned = lrc
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let offsetRe = try! NSRegularExpression(pattern: #"^\[offset:\s*([+-]?\d+)\s*\]$"#, options: [.caseInsensitive])
        let tsRe = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#)
        let wordTagRe = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>"#)

        func parseTime(_ ns: NSString, _ m: NSTextCheckingResult) -> Double {
            let mm = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let ss = Double(ns.substring(with: m.range(at: 2))) ?? 0
            var fracSec: Double = 0
            if m.range(at: 3).location != NSNotFound {
                var frac = ns.substring(with: m.range(at: 3))
                while frac.count < 3 { frac += "0" }
                fracSec = (Double(frac) ?? 0) / 1000.0
            }
            return mm * 60 + ss + fracSec
        }

        var offsetSec: Double = 0
        var entries: [(time: Double, text: String, end: Double?, spans: [LyricSpan]?, order: Int)] = []
        var order = 0

        for raw in cleaned.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let ns = line as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            if let om = offsetRe.firstMatch(in: line, range: fullRange),
               let ms = Double(ns.substring(with: om.range(at: 1))) {
                offsetSec = ms / 1000.0
                continue
            }

            let matches = tsRe.matches(in: line, range: fullRange)
            guard !matches.isEmpty else { continue }

            // Collect leading consecutive timestamps on the line.
            var times: [Double] = []
            var cursor = 0
            for m in matches {
                if m.range.location != cursor { break }
                times.append(parseTime(ns, m))
                cursor = m.range.location + m.range.length
            }
            guard !times.isEmpty else { continue }

            let rawText = ns.substring(from: cursor)
            let rawNs = rawText as NSString
            let wordMatches = wordTagRe.matches(in: rawText, range: NSRange(location: 0, length: rawNs.length))

            if !wordMatches.isEmpty {
                // Parse Enhanced LRC `<mm:ss.xx>` syllable/word spans.
                var parsedSpans: [(start: Double, end: Double?, text: String)] = []
                var pos = 0
                var currentStart = max(0, times[0] - offsetSec)
                var trailingEnd: Double? = nil

                for wm in wordMatches {
                    let tagTime = max(0, parseTime(rawNs, wm) - offsetSec)
                    if wm.range.location > pos {
                        let seg = rawNs.substring(with: NSRange(location: pos, length: wm.range.location - pos))
                        if !seg.isEmpty {
                            parsedSpans.append((start: currentStart, end: max(currentStart, tagTime), text: seg))
                        }
                    }
                    currentStart = tagTime
                    trailingEnd = tagTime
                    pos = wm.range.location + wm.range.length
                }
                if pos < rawNs.length {
                    let tail = rawNs.substring(from: pos)
                    if !tail.trimmingCharacters(in: .whitespaces).isEmpty {
                        parsedSpans.append((start: currentStart, end: nil, text: tail))
                        trailingEnd = nil
                    }
                }
                // Trim leading/trailing whitespace spans and build full text.
                let joined = parsedSpans.map(\.text).joined().trimmingCharacters(in: .whitespaces)
                let finalSpans: [LyricSpan] = parsedSpans.map { s in
                    LyricSpan(start: s.start, end: s.end ?? (s.start + 0.35), text: s.text)
                }
                let baseTime = max(0, times[0] - offsetSec)
                for t in times {
                    let adjTime = max(0, t - offsetSec)
                    let delta = adjTime - baseTime
                    let shiftedSpans: [LyricSpan]? = finalSpans.isEmpty ? nil : finalSpans.map { s in
                        LyricSpan(start: max(0, s.start + delta), end: max(0, s.end + delta), text: s.text)
                    }
                    let shiftedEnd = trailingEnd.map { max(adjTime, $0 + delta) }
                    entries.append((time: adjTime, text: joined, end: shiftedEnd, spans: shiftedSpans, order: order))
                    order += 1
                }
            } else {
                let stripped = rawText.trimmingCharacters(in: .whitespaces)
                for t in times {
                    entries.append((time: max(0, t - offsetSec), text: stripped, end: nil, spans: nil, order: order))
                    order += 1
                }
            }
        }

        entries.sort { a, b in
            a.time == b.time ? a.order < b.order : a.time < b.time
        }
        var out: [LyricLine] = []
        for e in entries {
            if e.text.isEmpty {
                if let lastIdx = out.indices.last, out[lastIdx].end == nil, e.time > out[lastIdx].time {
                    out[lastIdx].end = e.time
                }
                continue
            }
            out.append(LyricLine(id: out.count, time: e.time, text: e.text, pause: false, end: e.end, spans: e.spans))
        }
        return out
    }

    private static func loadPersisted(_ urn: String) -> LyricsResult? {
        guard let entries = persistFile.decode("entries", as: [String: PersistedEntry].self),
              let entry = entries[urn] else { return nil }
        let isCustom = entry.custom == true || entry.result.source == LyricsSource.custom.rawValue
        let isLiked = LikesStore.shared.likedUrns.contains(urn)
        let nowMs = Date().timeIntervalSince1970 * 1000
        if !isCustom && !isLiked && (nowMs - entry.savedAt) > ttlMs {
            return nil
        }
        let synced = entry.result.synced?.enumerated().map { i, l in
            LyricLine(id: i, time: l.time, text: l.text, end: l.end, spans: l.spans)
        }
        let nonEmptySynced = (synced?.isEmpty ?? true) ? nil : synced
        guard nonEmptySynced != nil || !(entry.result.plain ?? "").isEmpty else { return nil }
        return LyricsResult(
            plain: entry.result.plain,
            synced: nonEmptySynced,
            source: isCustom ? .custom : .cache
        )
    }

    private static func savePersisted(_ urn: String, _ result: LyricsResult, isCustom: Bool) {
        var entries = persistFile.decode("entries", as: [String: PersistedEntry].self) ?? [:]
        let persisted = PersistedResult(
            plain: result.plain,
            synced: result.synced?.map { PersistedLine(time: $0.time, text: $0.text, end: $0.end, spans: $0.spans) },
            source: isCustom ? LyricsSource.custom.rawValue : result.source.rawValue,
            language: nil
        )
        entries[urn] = PersistedEntry(
            result: persisted,
            savedAt: Date().timeIntervalSince1970 * 1000,
            custom: isCustom ? true : nil
        )
        persistFile.encode("entries", entries)
    }

    static func importLrc(rawText: String, urn: String) -> LyricsResult? {
        let trimmed = rawText
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let synced = parse(trimmed)
        let res: LyricsResult
        if !synced.isEmpty {
            res = LyricsResult(
                plain: synced.map(\.text).joined(separator: "\n"),
                synced: synced,
                source: .custom
            )
        } else {
            res = LyricsResult(plain: trimmed, synced: nil, source: .custom)
        }
        custom[urn] = res
        cache[urn] = res
        savePersisted(urn, res, isCustom: true)
        return res
    }

    /// `buildDisplayLines` — respects explicit `line.end` (Enhanced LRC / empty stop tags),
    /// only inserts ♪♪♪ for real instrumental breaks (≥ 6.5s gap or ≥ 3.5s after explicit end),
    /// and preserves Enhanced LRC `spans`.
    static func displayLines(_ lines: [LyricLine]) -> [LyricLine] {
        guard !lines.isEmpty else { return [] }
        let pauseGapThreshold = 6.5
        let minPauseShow = 3.5
        let minEst = 2.0
        let maxEst = 4.8

        var rates: [Double] = []
        if lines.count > 1 {
            for i in 0..<(lines.count - 1) {
                let gap = (lines[i].end ?? lines[i + 1].time) - lines[i].time
                let len = lines[i].text.trimmingCharacters(in: .whitespaces).count
                if len >= 4 && gap >= 0.8 && gap <= 6.0 {
                    rates.append(gap / Double(len))
                }
            }
        }
        let secPerChar: Double
        if rates.isEmpty {
            secPerChar = 0.085
        } else {
            rates.sort()
            secPerChar = min(0.16, max(0.04, rates[rates.count / 2]))
        }

        var out: [LyricLine] = []
        if lines[0].time >= 4.5 {
            out.append(LyricLine(id: 0, time: 0.05, text: "♪♪♪", pause: true))
        }

        for i in lines.indices {
            let cur = lines[i]
            let next: LyricLine? = (i + 1 < lines.count) ? lines[i + 1] : nil
            let estDur = min(maxEst, max(minEst, Double(cur.text.trimmingCharacters(in: .whitespaces).count) * secPerChar))

            let lineEnd: Double
            if let explicitEnd = cur.end, explicitEnd > cur.time {
                lineEnd = next.map { min(explicitEnd, $0.time) } ?? explicitEnd
            } else if let next {
                let gap = next.time - cur.time
                lineEnd = gap >= pauseGapThreshold ? min(next.time, cur.time + estDur) : next.time
            } else {
                lineEnd = cur.time + estDur
            }

            out.append(LyricLine(id: 0, time: cur.time, text: cur.text, pause: false, end: lineEnd, spans: cur.spans))

            if let next, next.time - lineEnd >= minPauseShow {
                out.append(LyricLine(id: 0, time: lineEnd, text: "♪♪♪", pause: true))
            }
        }

        return out.enumerated().map { i, l in LyricLine(id: i, time: l.time, text: l.text, pause: l.pause, end: l.end, spans: l.spans) }
    }

    private static func result(_ b: Backend?) -> LyricsResult? {
        guard let b else { return nil }
        let synced = b.syncedLrc.map(parse)
        return LyricsResult(plain: b.plainText, synced: (synced?.isEmpty ?? true) ? nil : synced, source: LyricsSource(rawValue: b.source ?? "") ?? .none)
    }

    private static func fetchFromLanPeers(_ urn: String) async -> LyricsResult? {
        guard let entry = (try? await CoreBridge.shared.invoke("lan_fetch_peer_lyrics", ["urn": urn], as: PersistedEntry?.self)) ?? nil else {
            return nil
        }
        let isCustom = entry.custom == true || entry.result.source == LyricsSource.custom.rawValue
        let synced = entry.result.synced?.enumerated().map { i, l in
            LyricLine(id: i, time: l.time, text: l.text, end: l.end, spans: l.spans)
        }
        let nonEmptySynced = (synced?.isEmpty ?? true) ? nil : synced
        guard nonEmptySynced != nil || !(entry.result.plain ?? "").isEmpty else { return nil }
        let res = LyricsResult(
            plain: entry.result.plain,
            synced: nonEmptySynced,
            source: isCustom ? .custom : .cache
        )
        custom[urn] = res
        cache[urn] = res
        savePersisted(urn, res, isCustom: isCustom)
        return res
    }

    static func forTrack(_ track: Track) async -> LyricsResult? {
        if let c = custom[track.urn], c.source == .custom { return c }
        let persisted = loadPersisted(track.urn)
        if let persisted, persisted.source == .custom {
            custom[track.urn] = persisted
            cache[track.urn] = persisted
            return persisted
        }
        if let fromPeer = await fetchFromLanPeers(track.urn) {
            return fromPeer
        }
        if let c = custom[track.urn] ?? cache[track.urn] { return c }
        if let persisted {
            cache[track.urn] = persisted
            return persisted
        }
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
        if let r {
            custom[urn] = r
            cache[urn] = r
            savePersisted(urn, r, isCustom: false)
        }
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
