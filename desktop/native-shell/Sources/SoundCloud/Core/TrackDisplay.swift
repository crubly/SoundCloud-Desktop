import Foundation

// Port of `src/lib/track-display/*` (clean / split / fold / display / links).
// One parse of a track for display: which title to show and which artists to
// list (each a link to its own artist/user page). Every component must use
// these instead of `track.title` / `track.user?.username` directly.

// MARK: - enrichment / _scd_meta models (stores/player.ts)

struct EnrichmentArtist: Decodable, Hashable {
    var id: String?
    var name: String
    var verified: Bool?
    var confidence: Double?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id")
        name = c.str("name") ?? ""
        verified = c.bool("verified")
        confidence = try? c.decodeIfPresent(Double.self, forKey: AnyCodingKey("confidence"))
    }
}

struct EnrichmentParticipant: Decodable, Hashable {
    var role: String
    var artist: EnrichmentArtist?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        role = c.str("role") ?? ""
        artist = c.obj("artist", EnrichmentArtist.self)
    }
}

struct EnrichmentAlbum: Decodable, Hashable {
    var id: String?
    var title: String?
    var coverUrl: String?
    var primaryArtist: EnrichmentArtist?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id")
        title = c.str("title")
        coverUrl = c.str("cover_url")
        primaryArtist = c.obj("primary_artist", EnrichmentArtist.self)
    }
}

/// `track.enrichment`
struct TrackEnrichment: Decodable, Hashable {
    var state: String?
    var availability: String?
    var uploadKind: String?
    var primaryArtist: EnrichmentArtist?
    var participants: [EnrichmentParticipant]
    var album: EnrichmentAlbum?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        state = c.str("state")
        availability = c.str("availability")
        uploadKind = c.str("upload_kind")
        primaryArtist = c.obj("primary_artist", EnrichmentArtist.self)
        participants = c.obj("participants", [Lenient<EnrichmentParticipant>].self)?.compactMap(\.value) ?? []
        album = c.obj("album", EnrichmentAlbum.self)
    }
}

/// `track._scd_meta`
struct TrackScdMeta: Decodable, Hashable {
    var storageState: String?
    var storageQuality: String?
    var indexState: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        storageState = c.str("storage_state")
        storageQuality = c.str("storage_quality")
        indexState = c.str("index_state")
    }
}

/// Side index urn → enrichment / _scd_meta. The shared `Track` model does not
/// decode these fields, so every fetch that wants them calls `ingest(data)`
/// on the raw payload (any shape: page, array, single track).
final class TrackExtrasIndex: @unchecked Sendable {
    static let shared = TrackExtrasIndex()
    private let lock = NSLock()
    private var enrichment: [String: TrackEnrichment] = [:]
    private var meta: [String: TrackScdMeta] = [:]

    func enrichment(_ urn: String) -> TrackEnrichment? {
        lock.lock(); defer { lock.unlock() }
        return enrichment[urn]
    }

    func meta(_ urn: String) -> TrackScdMeta? {
        lock.lock(); defer { lock.unlock() }
        return meta[urn]
    }

    func ingest(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return }
        ingest(object: obj)
    }

    func ingest(object: Any) {
        var e: [String: TrackEnrichment] = [:]
        var m: [String: TrackScdMeta] = [:]
        func walk(_ o: Any, depth: Int) {
            guard depth < 5 else { return }
            if let arr = o as? [Any] {
                for x in arr { walk(x, depth: depth + 1) }
            } else if let d = o as? [String: Any] {
                if let urn = d["urn"] as? String {
                    if let en = d["enrichment"] as? [String: Any],
                       let raw = try? JSONSerialization.data(withJSONObject: en),
                       let v = try? JSONDecoder().decode(TrackEnrichment.self, from: raw) { e[urn] = v }
                    if let me = d["_scd_meta"] as? [String: Any],
                       let raw = try? JSONSerialization.data(withJSONObject: me),
                       let v = try? JSONDecoder().decode(TrackScdMeta.self, from: raw) { m[urn] = v }
                }
                for key in ["collection", "tracks", "track", "items"] {
                    if let sub = d[key] { walk(sub, depth: depth + 1) }
                }
            }
        }
        walk(object, depth: 0)
        guard !e.isEmpty || !m.isEmpty else { return }
        lock.lock()
        enrichment.merge(e) { _, n in n }
        meta.merge(m) { _, n in n }
        lock.unlock()
    }
}

extension Track {
    var enrichment: TrackEnrichment? { TrackExtrasIndex.shared.enrichment(urn) }
    var scdMeta: TrackScdMeta? { TrackExtrasIndex.shared.meta(urn) }
}

// MARK: - clean.ts / split.ts / fold.ts

enum TrackDisplayText {
    private static let roleTagHead: Set<String> = [
        "cover", "covers", "remix", "rmx", "edit", "version", "mix", "feat", "feat.", "ft", "ft.",
        "featuring", "prod", "prod.", "produced", "with", "vs", "vs.", "instrumental", "acoustic",
        "live", "demo", "bootleg", "flip", "mashup", "original", "extended", "radio", "free",
        "official", "premiere", "exclusive", "lyrics", "lyric", "visualizer", "hq", "hd",
    ]
    private static let roleTagTail: Set<String> = [
        "remix", "rmx", "edit", "mix", "version", "cover", "bootleg", "flip", "mashup",
        "instrumental", "acoustic",
    ]

    static func looksLikeRoleTag(_ inner: String) -> Bool {
        let parts = inner.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = parts.first, let last = parts.last else { return false }
        return roleTagHead.contains(first) || roleTagTail.contains(last)
    }

    /// "МОКЕРИ (moxckery)" → "МОКЕРИ".
    static func stripTranslitParens(_ s: String) -> String {
        if s.isEmpty { return "" }
        let trimmed = s.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        guard trimmed.hasSuffix(")") else { return s }
        let ns = trimmed as NSString
        let open = ns.range(of: "(", options: .backwards).location
        guard open != NSNotFound, open > 0 else { return s }
        let outer = (ns.substring(to: open) as String)
            .replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        let inner = ns.substring(with: NSRange(location: open + 1, length: ns.length - open - 2))
        guard !outer.isEmpty, !inner.isEmpty else { return s }
        if looksLikeRoleTag(inner) { return s }
        let outerHasNonLatin = outer.unicodeScalars.contains { $0.value > 0x02AF && $0.properties.isAlphabetic }
        let innerLatinOnly = inner.range(of: "^[A-Za-z\\s\\-'`.]+$", options: .regularExpression) != nil
            && inner.range(of: "[A-Za-z]", options: .regularExpression) != nil
        return outerHasNonLatin && innerLatinOnly ? outer : s
    }

    private static let tagPattern = try! NSRegularExpression(
        pattern: "\\s*[(\\[][^)\\]]*(?:prod\\.?|produced\\s+by|prod\\s+by|feat\\.?|featuring|ft\\.?|with|remix|rmx|edit|version|cover|instrumental|free\\s+(?:dl|download)|out\\s+now|original\\s+mix|extended\\s+mix|radio\\s+edit|premiere|exclusive|hd|hq|official(?:\\s+(?:audio|video))?|lyrics|lyric\\s+video|visualizer)\\b[^)\\]]*[)\\]]",
        options: [.caseInsensitive])
    private static let multiSpace = try! NSRegularExpression(pattern: "\\s{2,}")

    /// Drop role/noise tags in brackets: "(prod. X)", "[Free DL]", "(remix)"…
    static func stripInlineTags(_ title: String) -> String {
        if title.isEmpty { return "" }
        var prev = title
        for _ in 0..<4 {
            var next = tagPattern.stringByReplacingMatches(
                in: prev, range: NSRange(location: 0, length: (prev as NSString).length), withTemplate: "")
            next = multiSpace.stringByReplacingMatches(
                in: next, range: NSRange(location: 0, length: (next as NSString).length), withTemplate: " ")
            next = next.trimmingCharacters(in: .whitespacesAndNewlines)
            if next == prev { break }
            prev = next
        }
        return prev.isEmpty ? title : prev
    }

    static let titleSeparators = [" - ", " — ", " – ", " -- ", " ‒ ", " − ", " ─ "]

    private static let splitter = try! NSRegularExpression(
        pattern: "\\s*[,;]\\s*|\\s+(?:x|х|×|✕|✖|⨯|\\+|vs\\.?|&|and|w/|feat\\.?|ft\\.?|featuring|/)\\s+",
        options: [.caseInsensitive])

    struct NamePart {
        let text: String
        /// UTF-16 offsets into the source string.
        let start: Int
        let end: Int
    }

    static func splitNamesWithOffsets(_ s: String) -> [NamePart] {
        let ns = s as NSString
        var parts: [NamePart] = []
        var cursor = 0
        for m in splitter.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            pushTrimmed(&parts, ns, cursor, m.range.location)
            cursor = m.range.location + m.range.length
        }
        pushTrimmed(&parts, ns, cursor, ns.length)
        return parts
    }

    static func splitNames(_ s: String) -> [String] { splitNamesWithOffsets(s).map(\.text) }

    private static func pushTrimmed(_ parts: inout [NamePart], _ s: NSString, _ from: Int, _ to: Int) {
        var start = from, end = to
        let ws = CharacterSet.whitespacesAndNewlines
        func isWS(_ i: Int) -> Bool {
            guard let u = UnicodeScalar(s.character(at: i)) else { return false }
            return ws.contains(u)
        }
        while start < end && isWS(start) { start += 1 }
        while end > start && isWS(end - 1) { end -= 1 }
        if end > start {
            parts.append(NamePart(text: s.substring(with: NSRange(location: start, length: end - start)), start: start, end: end))
        }
    }

    private static let smallCaps: [Character: Character] = [
        "ᴀ": "a", "ʙ": "b", "ᴄ": "c", "ᴅ": "d", "ᴇ": "e", "ꜰ": "f", "ɢ": "g", "ʜ": "h", "ɪ": "i",
        "ᴊ": "j", "ᴋ": "k", "ʟ": "l", "ᴍ": "m", "ɴ": "n", "ᴏ": "o", "ᴘ": "p", "ꞯ": "q", "ʀ": "r",
        "ꜱ": "s", "ᴛ": "t", "ᴜ": "u", "ᴠ": "v", "ᴡ": "w", "ʏ": "y", "ᴢ": "z", "$": "s",
    ]
    private static let invisible: Set<UInt32> = Set(Array(UInt32(0x200B)...UInt32(0x200F)) + [0xFEFF, 0x2060, 0xFFFC, 0x00AD])

    /// Canonical name key — mirror of the backend `normalize_name`.
    static func foldName(_ s: String?) -> String {
        guard let s, !s.isEmpty else { return "" }
        var folded = ""
        for u in s.decomposedStringWithCompatibilityMapping.unicodeScalars {
            switch u.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: continue
            default: break
            }
            if invisible.contains(u.value) { continue }
            let ch = Character(u)
            folded.append(smallCaps[ch] ?? ch)
        }
        folded = folded.lowercased()
        var out = ""
        var prevSpace = true
        for u in folded.unicodeScalars {
            let cat = u.properties.generalCategory
            let isLetterOrNumber: Bool = {
                switch cat {
                case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                     .decimalNumber, .letterNumber, .otherNumber: return true
                default: return false
                }
            }()
            if u == "&" {
                if !prevSpace { out += " " }
                out += "and "
                prevSpace = true
            } else if isLetterOrNumber {
                out.unicodeScalars.append(u)
                prevSpace = false
            } else if u == "'" || u == "’" || u == "ʼ" || u == "`" {
                // apostrophes collapse: Don't == Dont
            } else if !prevSpace {
                out += " "
                prevSpace = true
            }
        }
        out = out.trimmingCharacters(in: .whitespaces)
        return out.hasPrefix("the ") ? String(out.dropFirst(4)) : out
    }
}

// MARK: - display.ts / links.ts

/// `TrackDisplay`
struct TrackDisplayInfo: Hashable {
    var title: String
    var artistNames: [String]
    var artistLine: String
    var fromTitleSplit: Bool
}

/// `ArtistDisplay`
struct ArtistDisplayInfo: Hashable {
    var primary: String
    var uploader: String?
    var isEnriched: Bool
    var verified: Bool
    var confidence: Double?
    var pending: Bool
    var uploadKind: String?
    /// 'indexed' | 'wanted' | …
    var availability: String
}

/// `ArtistLinkItem` — a name in the artists line + its route (nil = plain text).
struct ArtistLinkItem: Hashable {
    var name: String
    var target: Route?
}

enum TrackDisplayParser {
    private static let maxTitleArtists = 6
    private typealias T = TrackDisplayText

    private struct Known {
        var strong = Set<String>()
        var all = Set<String>()
        var full = Set<String>()
    }

    private static func knownNames(_ track: Track, _ en: TrackEnrichment?) -> Known {
        var k = Known()
        func add(_ name: String?, _ strong: Bool) {
            guard let name, !name.isEmpty else { return }
            let fullKey = T.foldName(name)
            if !fullKey.isEmpty {
                k.full.insert(fullKey); k.all.insert(fullKey)
                if strong { k.strong.insert(fullKey) }
            }
            for part in T.splitNamesWithOffsets(name) {
                let pk = T.foldName(part.text)
                if pk.isEmpty { continue }
                k.all.insert(pk)
                if strong { k.strong.insert(pk) }
            }
        }
        add(en?.primaryArtist?.name, true)
        for p in en?.participants ?? [] { add(p.artist?.name, true) }
        add(track.user?.username.trimmingCharacters(in: .whitespaces), false)
        return k
    }

    static func coPrimaryNames(_ en: TrackEnrichment?) -> [String] {
        (en?.participants ?? []).filter { $0.role == "primary" && !($0.artist?.name ?? "").isEmpty }.compactMap { $0.artist?.name }
    }

    static func featuredNames(_ en: TrackEnrichment?) -> [String] {
        (en?.participants ?? []).filter { $0.role == "featured" && !($0.artist?.name ?? "").isEmpty }.compactMap { $0.artist?.name }
    }

    static func dedupeByFold(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { n in
            let k = T.foldName(n)
            return !k.isEmpty && seen.insert(k).inserted
        }
    }

    private static func glueKnownAdjacent(_ raw: String, _ parts: [T.NamePart], _ full: Set<String>) -> [String] {
        let ns = raw as NSString
        var out: [String] = []
        var i = 0
        while i < parts.count {
            var matched = -1
            var j = min(parts.count - 1, i + 3)
            while j > i {
                let span = ns.substring(with: NSRange(location: parts[i].start, length: parts[j].end - parts[i].start))
                if full.contains(T.foldName(span)) { matched = j; break }
                j -= 1
            }
            if matched > i {
                out.append(ns.substring(with: NSRange(location: parts[i].start, length: parts[matched].end - parts[i].start)))
                i = matched + 1
            } else {
                out.append(parts[i].text)
                i += 1
            }
        }
        return out
    }

    private static func info(_ title: String, _ names: [String], split: Bool) -> TrackDisplayInfo {
        TrackDisplayInfo(title: title, artistNames: names, artistLine: names.joined(separator: ", "), fromTitleSplit: split)
    }

    private static func splitTitleAuthors(_ track: Track, _ en: TrackEnrichment?) -> TrackDisplayInfo {
        let cleaned = T.stripTranslitParens(T.stripInlineTags(track.title))
        let known = knownNames(track, en)
        let ns = cleaned as NSString

        for sep in T.titleSeparators {
            let r = ns.range(of: sep)
            guard r.location != NSNotFound, r.location > 0 else { continue }
            let left = ns.substring(to: r.location).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = ns.substring(from: r.location + r.length).trimmingCharacters(in: .whitespacesAndNewlines)
            if right.isEmpty { continue }
            let parts = T.splitNamesWithOffsets(left)
            if parts.isEmpty || parts.count > maxTitleArtists { continue }
            let names = glueKnownAdjacent(left, parts, known.full)
            let confirmed = names.contains { known.strong.contains(T.foldName($0)) }
                || names.allSatisfy { known.all.contains(T.foldName($0)) }
            if confirmed { return info(right, dedupeByFold(names), split: true) }
        }

        // Inverted "Track - Artist".
        for sep in T.titleSeparators {
            let r = ns.range(of: sep)
            guard r.location != NSNotFound, r.location > 0 else { continue }
            let left = ns.substring(to: r.location).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = ns.substring(from: r.location + r.length).trimmingCharacters(in: .whitespacesAndNewlines)
            if left.isEmpty || right.isEmpty { continue }
            let parts = T.splitNamesWithOffsets(right)
            if parts.isEmpty || parts.count > maxTitleArtists { continue }
            let names = glueKnownAdjacent(right, parts, known.full)
            if names.allSatisfy({ known.all.contains(T.foldName($0)) }) {
                return info(left, dedupeByFold(names), split: true)
            }
        }

        // Bare hyphen ("Уннв-Без даты") only when the left side is a known artist.
        let bare = ns.range(of: "-")
        if bare.location != NSNotFound, bare.location > 0, bare.location + 1 < ns.length,
           ns.substring(with: NSRange(location: bare.location + 1, length: 1)) != "-" {
            let left = ns.substring(to: bare.location).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = ns.substring(from: bare.location + 1).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty, !right.isEmpty, known.all.contains(T.foldName(left)) {
                return info(right, [left], split: true)
            }
        }

        let uploader = track.user?.username.trimmingCharacters(in: .whitespaces) ?? ""
        var enriched: [String] = []
        if let p = en?.primaryArtist?.name, !p.isEmpty { enriched = [p] + coPrimaryNames(en) }
        let names = dedupeByFold(!enriched.isEmpty ? enriched : uploader.isEmpty ? [] : [uploader])
        return info(cleaned, names, split: false)
    }

    // Cache keyed by urn, revalidated by the inputs (title/user/enrichment).
    private struct CacheKey: Hashable {
        let title: String
        let user: String
        let enrichment: TrackEnrichment?
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var displayCache: [String: (CacheKey, TrackDisplayInfo)] = [:]
    nonisolated(unsafe) private static var linksCache: [String: (CacheKey, [ArtistLinkItem])] = [:]

    private static func key(_ t: Track) -> CacheKey {
        CacheKey(title: t.title, user: (t.user?.urn ?? "") + "\u{1}" + (t.user?.username ?? ""), enrichment: t.enrichment)
    }

    static func trackDisplay(_ track: Track) -> TrackDisplayInfo {
        let k = key(track)
        lock.lock()
        if let hit = displayCache[track.urn], hit.0 == k { lock.unlock(); return hit.1 }
        lock.unlock()
        let base = splitTitleAuthors(track, k.enrichment)
        let names = dedupeByFold(base.artistNames + featuredNames(k.enrichment))
        let d = info(base.title, names, split: base.fromTitleSplit)
        lock.lock(); displayCache[track.urn] = (k, d); lock.unlock()
        return d
    }

    static func artistLinkItems(_ track: Track) -> [ArtistLinkItem] {
        let k = key(track)
        lock.lock()
        if let hit = linksCache[track.urn], hit.0 == k { lock.unlock(); return hit.1 }
        lock.unlock()
        let display = trackDisplay(track)
        var targets: [String: Route] = [:]
        func put(_ name: String?, _ target: Route?) {
            guard let name, !name.isEmpty, let target else { return }
            let fk = T.foldName(name)
            if !fk.isEmpty, targets[fk] == nil { targets[fk] = target }
            for part in T.splitNames(name) {
                let pk = T.foldName(part)
                if !pk.isEmpty, targets[pk] == nil { targets[pk] = target }
            }
        }
        let en = k.enrichment
        if let p = en?.primaryArtist, let id = p.id, !id.isEmpty { put(p.name, .artist(id)) }
        for p in en?.participants ?? [] {
            if let a = p.artist, let id = a.id, !id.isEmpty { put(a.name, .artist(id)) }
        }
        if let u = track.user, !u.urn.isEmpty { put(u.username, .user(u.urn)) }
        let items = display.artistNames.map { ArtistLinkItem(name: $0, target: targets[T.foldName($0)]) }
        lock.lock(); linksCache[track.urn] = (k, items); lock.unlock()
        return items
    }

    static func artistDisplay(_ track: Track) -> ArtistDisplayInfo {
        let en = track.enrichment
        let real = en?.primaryArtist
        let uploader = track.user?.username ?? ""
        let availability = en?.availability ?? "indexed"
        let pending = en?.state == "pending" || (en == nil && availability == "indexed")
        let uploadKind = en?.uploadKind.flatMap { $0 != "unknown" && !$0.isEmpty ? $0 : nil }
        let display = trackDisplay(track)
        let isEnriched = !(real?.name.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
        if display.artistLine.isEmpty {
            return ArtistDisplayInfo(primary: uploader, uploader: nil, isEnriched: false, verified: false,
                                     confidence: nil, pending: pending, uploadKind: uploadKind, availability: availability)
        }
        let shown = display.artistNames.contains { T.foldName($0) == T.foldName(uploader) }
        return ArtistDisplayInfo(
            primary: display.artistLine,
            uploader: shown || uploader.isEmpty || availability != "indexed" ? nil : uploader,
            isEnriched: isEnriched,
            verified: real?.verified == true,
            confidence: real?.confidence,
            pending: isEnriched ? false : pending,
            uploadKind: uploadKind,
            availability: availability)
    }
}

extension Track {
    /// `useDisplayTitle(track)` — cleaned title (tags stripped, artists split off).
    var displayTitle: String { TrackDisplayParser.trackDisplay(self).title }
    /// `useTrackDisplay(track)`
    var trackDisplay: TrackDisplayInfo { TrackDisplayParser.trackDisplay(self) }
    /// `useArtistDisplay(track)`
    var artistDisplay: ArtistDisplayInfo { TrackDisplayParser.artistDisplay(self) }
    /// `useArtistLinkItems(track)`
    var artistLinkItems: [ArtistLinkItem] { TrackDisplayParser.artistLinkItems(self) }
    /// Joined artists line ("МОКЕРИ, Psychosis").
    var artistLine: String { TrackDisplayParser.trackDisplay(self).artistLine }
    /// `enrichment.upload_kind` unless 'unknown'.
    var uploadKind: String? { artistDisplay.uploadKind }
    /// `artistDisplay.availability !== 'indexed'`
    var isWanted: Bool { artistDisplay.availability != "indexed" }
    /// `enrichment.album.title`
    var albumTitle: String? { enrichment?.album?.title }
    /// `getArtistTarget(track)` — first linked artist, else uploader.
    var artistTarget: Route? {
        if let t = artistLinkItems.first(where: { $0.target != nil })?.target { return t }
        if let u = user, !u.urn.isEmpty { return .user(u.urn) }
        return nil
    }
}

/// `dur(ms)` — "m:ss" (minutes never roll into hours).
func trackDur(_ ms: Int) -> String {
    let s = max(0, ms / 1000)
    return "\(s / 60):" + String(format: "%02d", s % 60)
}
