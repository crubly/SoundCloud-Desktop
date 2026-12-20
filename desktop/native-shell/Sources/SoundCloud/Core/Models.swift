import Foundation

/// Lenient JSON helpers: SoundCloud payloads are inconsistent (ids as numbers
/// or strings, nulls everywhere), so models decode defensively.
struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { stringValue = String(intValue); self.intValue = intValue }
}

extension KeyedDecodingContainer where Key == AnyCodingKey {
    func str(_ k: String) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: AnyCodingKey(k)) { return s }
        if let i = try? decodeIfPresent(Int64.self, forKey: AnyCodingKey(k)) { return String(i) }
        return nil
    }
    func int(_ k: String) -> Int? {
        if let i = try? decodeIfPresent(Int.self, forKey: AnyCodingKey(k)) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: AnyCodingKey(k)) { return Int(d) }
        if let s = try? decodeIfPresent(String.self, forKey: AnyCodingKey(k)) { return Int(s) }
        return nil
    }
    func bool(_ k: String) -> Bool? { try? decodeIfPresent(Bool.self, forKey: AnyCodingKey(k)) }
    func obj<T: Decodable>(_ k: String, _ t: T.Type) -> T? { try? decodeIfPresent(T.self, forKey: AnyCodingKey(k)) }
}

struct UserLite: Codable, Hashable, Identifiable {
    var id: String { urn }
    var numericId: Int
    var urn: String
    var username: String
    var avatarUrl: String?
    var permalinkUrl: String?
    var verified: Bool?
    var followersCount: Int?
    var followingsCount: Int?
    var trackCount: Int?
    var playlistCount: Int?
    var city: String?
    var countryCode: String?
    var description: String?
    var likesCount: Int?

    enum CodingKeys: String, CodingKey {
        case urn, username, verified, city, description
        case numericId = "id"
        case avatarUrl = "avatar_url", permalinkUrl = "permalink_url"
        case followersCount = "followers_count", followingsCount = "followings_count"
        case trackCount = "track_count", playlistCount = "playlist_count"
        case countryCode = "country_code", likesCount = "likes_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        let rawId = c.str("id") ?? ""
        numericId = Int(rawId) ?? 0
        urn = c.str("urn") ?? (rawId.isEmpty ? UUID().uuidString : "soundcloud:users:\(rawId)")
        username = c.str("username") ?? ""
        avatarUrl = c.str("avatar_url")
        permalinkUrl = c.str("permalink_url")
        verified = c.bool("verified")
        followersCount = c.int("followers_count")
        followingsCount = c.int("followings_count")
        trackCount = c.int("track_count")
        playlistCount = c.int("playlist_count")
        city = c.str("city")
        countryCode = c.str("country_code")
        description = c.str("description")
        likesCount = c.int("likes_count") ?? c.int("public_favorites_count")
    }
}

struct Track: Codable, Hashable, Identifiable {
    var id: String { urn }
    var numericId: Int
    var urn: String
    var title: String
    var duration: Int // ms
    var artworkUrl: String?
    var permalinkUrl: String?
    var waveformUrl: String?
    var genre: String?
    var description: String?
    var createdAt: String?
    var playbackCount: Int?
    var likesCount: Int?
    var repostsCount: Int?
    var commentCount: Int?
    var access: String?
    var tagList: String?
    var language: String?
    var user: UserLite?

    enum CodingKeys: String, CodingKey {
        case urn, title, duration, genre, description, access, user, language
        case tagList = "tag_list"
        case numericId = "id"
        case artworkUrl = "artwork_url", permalinkUrl = "permalink_url", waveformUrl = "waveform_url"
        case createdAt = "created_at", playbackCount = "playback_count", likesCount = "likes_count"
        case repostsCount = "reposts_count", commentCount = "comment_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        numericId = c.int("id") ?? 0
        urn = c.str("urn") ?? "soundcloud:tracks:\(numericId)"
        title = c.str("title") ?? ""
        duration = c.int("full_duration").flatMap { $0 > 0 ? $0 : nil } ?? c.int("duration") ?? 0
        artworkUrl = c.str("artwork_url")
        permalinkUrl = c.str("permalink_url")
        waveformUrl = c.str("waveform_url")
        genre = c.str("genre")
        description = c.str("description")
        createdAt = c.str("created_at")
        playbackCount = c.int("playback_count")
        likesCount = c.int("likes_count") ?? c.int("favoritings_count")
        repostsCount = c.int("reposts_count")
        commentCount = c.int("comment_count")
        access = c.str("access")
        tagList = c.str("tag_list")
        language = c.str("language")
        user = c.obj("user", UserLite.self)
    }

    /// `parseTags` — space separated, `"multi word"` quoted.
    var tags: [String] {
        guard let raw = tagList, !raw.isEmpty else { return [] }
        var out: [String] = []
        var cur = ""
        var quoted = false
        for ch in raw {
            if ch == "\"" { quoted.toggle(); continue }
            if ch == " " && !quoted {
                if !cur.isEmpty { out.append(cur); cur = "" }
            } else { cur.append(ch) }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// Artwork fallback to the uploader avatar, like the web UI.
    var displayArtwork: String? { artworkUrl ?? user?.avatarUrl }
    var artistName: String { user?.username ?? "" }
    var durationSecs: Double { Double(duration) / 1000 }
}

struct Playlist: Codable, Hashable, Identifiable {
    var id: String { urn }
    var urn: String
    var title: String
    var kind: String?
    var artworkUrl: String?
    var description: String?
    var duration: Int?
    var trackCount: Int?
    var likesCount: Int?
    var releaseYear: Int?
    var setType: String?
    var tracks: [Track]?
    var user: UserLite?

    enum CodingKeys: String, CodingKey {
        case urn, title, kind, description, duration, tracks, user
        case artworkUrl = "artwork_url", trackCount = "track_count", likesCount = "likes_count"
        case releaseYear = "release_year", setType = "set_type"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        let rawId = c.str("id") ?? ""
        urn = c.str("urn") ?? "soundcloud:playlists:\(rawId)"
        title = c.str("title") ?? ""
        kind = c.str("kind")
        artworkUrl = c.str("artwork_url")
        description = c.str("description")
        duration = c.int("duration")
        trackCount = c.int("track_count")
        likesCount = c.int("likes_count")
        releaseYear = c.int("release_year")
        setType = c.str("set_type") ?? c.str("playlist_type")
        tracks = c.obj("tracks", [Track].self)
        user = c.obj("user", UserLite.self)
    }

    var displayArtwork: String? {
        artworkUrl ?? tracks?.first(where: { $0.artworkUrl != nil })?.artworkUrl
    }
}

struct Page<T: Decodable>: Decodable {
    var collection: [T]
    var hasMore: Bool
    var nextHref: String?

    enum CodingKeys: String, CodingKey { case collection, hasMore = "has_more", nextHref = "next_href" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Skip undecodable items instead of failing the whole page.
        let items = (try? c.decode([Lenient<T>].self, forKey: .collection)) ?? []
        collection = items.compactMap(\.value)
        nextHref = try? c.decodeIfPresent(String.self, forKey: .nextHref)
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? (nextHref != nil)
    }
}

struct Lenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

struct AuthPublicState: Decodable {
    var authenticated: Bool
    var premium: Bool?
}

struct TrackCacheInfo: Decodable {
    var path: String
    var quality: String?
    var source: String?
}

struct AudioLoadResult: Decodable {
    var durationSecs: Double?
    enum CodingKeys: String, CodingKey { case durationSecs = "duration_secs" }
}
