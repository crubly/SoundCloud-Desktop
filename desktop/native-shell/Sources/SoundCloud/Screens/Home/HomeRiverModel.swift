import Foundation
import Observation

// Data layer for the Home river: `useClusterWave` (`/recommendations`),
// `useInfiniteWave` (`/recommendations/wave`), `useDiscoverFeed`
// (related pool from liked tracks) and the soundwave settings.

struct HomeNeighbor: Decodable, Hashable {
    var artistId: String
    var artistName: String
    var avatarUrl: String?
    var trackId: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        artistId = c.str("artist_id") ?? ""
        artistName = c.str("artist_name") ?? ""
        avatarUrl = c.str("avatar_url")
        trackId = c.str("track_id") ?? ""
    }
}

struct HomeCluster: Identifiable {
    let id: String
    var tracks: [Track]
    var neighbors: [HomeNeighbor]?

    /// Neighbor ↔ its seed track (ArtistWire / NeighborsRow pairing).
    var pairs: [(neighbor: HomeNeighbor, track: Track)] {
        var byId: [String: Track] = [:]
        for t in tracks { if let id = t.urn.split(separator: ":").last { byId[String(id)] = t } }
        return (neighbors ?? []).compactMap { n in byId[n.trackId].map { (n, $0) } }
    }
}

private struct HomeClusterDTO: Decodable {
    var id: String
    var trackIds: [String]
    var neighbors: [HomeNeighbor]?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? ""
        var ids: [String] = []
        if var arr = try? c.nestedUnkeyedContainer(forKey: AnyCodingKey("track_ids")) {
            while !arr.isAtEnd {
                if let s = try? arr.decode(String.self) { ids.append(s) }
                else if let i = try? arr.decode(Int64.self) { ids.append(String(i)) }
                else { _ = try? arr.decode(Lenient<String>.self) }
            }
        }
        trackIds = ids
        neighbors = (try? c.decodeIfPresent([Lenient<HomeNeighbor>].self, forKey: AnyCodingKey("neighbors")))?.compactMap(\.value)
    }
}

private struct HomeClusterResponse: Decodable {
    var clusters: [Lenient<HomeClusterDTO>]?
}

@MainActor
@Observable
final class HomeRiverModel {
    static let shared = HomeRiverModel()

    static let knownIds: Set<String> = [
        "wave", "essence", "vibe", "neighbors", "deep", "for_you", "top_artists", "adjacent",
        "fresh_drops", "same_vibe", "deep_cuts", "same_artist", "featured_with", "fans_also",
    ]

    // MARK: settings (sc-settings.json, same keys as stores/settings.ts)

    var languages: [String] = [] { didSet { if oldValue != languages { writeSetting("soundwaveLanguages", languages); reload() } } }
    var hideLiked = false { didSet { if oldValue != hideLiked { writeSetting("soundwaveHideLiked", hideLiked) } } }
    var hideListened = true { didSet { if oldValue != hideListened { writeSetting("soundwaveHideListened", hideListened); reload() } } }

    // MARK: cluster wave

    var clusters: [HomeCluster] = []
    var allTracks: [Track] = []
    var isLoading = true
    var isFetching = false
    @ObservationIgnored private var loadedKey: String?
    @ObservationIgnored private var loadedAt = Date.distantPast
    @ObservationIgnored private var generation = 0

    // MARK: discover feed (ArchiveStation)

    var recommended: [Track] = []
    var discoverLoading = false
    @ObservationIgnored private var discoverSeeded = false

    // MARK: infinite wave

    @ObservationIgnored private var owned = Set<String>()
    @ObservationIgnored private var cursor = ""
    @ObservationIgnored private var refilling = false

    private init() {
        let f = PersistFile("sc-settings.json")
        languages = f.decode("soundwaveLanguages", as: [String].self) ?? []
        hideLiked = f.bool("soundwaveHideLiked") ?? false
        hideListened = f.bool("soundwaveHideListened") ?? true
    }

    /// Shared in-memory settings file (see PersistFile) — no clobbering.
    private func writeSetting(_ key: String, _ value: Any) {
        PersistFile("sc-settings.json")[key] = value
    }

    private var langsSorted: [String] { languages.sorted() }

    private var url: String {
        var qs: [String] = []
        if !langsSorted.isEmpty { qs.append("languages=\(API.enc(langsSorted.joined(separator: ",")))") }
        qs.append("hide_listened=\(hideListened ? "1" : "0")")
        return "/recommendations?" + qs.joined(separator: "&")
    }

    // MARK: filters

    var filteredAllTracks: [Track] {
        guard hideLiked else { return allTracks }
        let likes = LikesStore.shared
        return allTracks.filter { !likes.isLiked($0.urn) }
    }

    var filteredClusters: [HomeCluster] {
        guard hideLiked else { return clusters }
        let likes = LikesStore.shared
        return clusters.compactMap { c in
            var byId: [String: Track] = [:]
            for t in c.tracks { if let id = t.urn.split(separator: ":").last { byId[String(id)] = t } }
            var out = c
            out.tracks = c.tracks.filter { !likes.isLiked($0.urn) }
            out.neighbors = c.neighbors?.filter { n in
                guard let t = byId[n.trackId] else { return true }
                return !likes.isLiked(t.urn)
            }
            return out.tracks.isEmpty ? nil : out
        }
    }

    // MARK: loading

    /// `useClusterWave` — staleTime 30s.
    func load(force: Bool = false) async {
        guard AuthStore.shared.isAuthenticated else { return }
        let key = url
        if !force, key == loadedKey, Date().timeIntervalSince(loadedAt) < 30 { return }
        generation += 1
        let gen = generation
        if key != loadedKey { isLoading = true }
        isFetching = true
        defer { if gen == generation { isFetching = false } }

        let dto: HomeClusterResponse = (try? await API.shared.get(key)) ?? HomeClusterResponse(clusters: [])
        let raw = (dto.clusters ?? []).compactMap(\.value)
        var ids: [String] = []
        var seenIds = Set<String>()
        for c in raw { for id in c.trackIds where seenIds.insert(id).inserted { ids.append(id) } }
        let byId = await Self.hydrate(ids)
        guard gen == generation else { return }

        var out: [HomeCluster] = []
        for c in raw where Self.knownIds.contains(c.id) {
            let tracks = c.trackIds.compactMap { byId[$0] }
            if tracks.isEmpty { continue }
            let nb = c.neighbors?.filter { byId[$0.trackId] != nil }
            out.append(HomeCluster(id: c.id, tracks: tracks, neighbors: (nb?.isEmpty ?? true) ? nil : nb))
        }
        // Round-robin interleave → allTracks.
        var all: [Track] = []
        var seen = Set<String>()
        var cursors = Array(repeating: 0, count: out.count)
        var advanced = true
        while advanced {
            advanced = false
            for ci in out.indices {
                while cursors[ci] < out[ci].tracks.count {
                    let t = out[ci].tracks[cursors[ci]]
                    cursors[ci] += 1
                    if seen.insert(t.urn).inserted { all.append(t); advanced = true; break }
                }
            }
        }
        clusters = out
        allTracks = all
        loadedKey = key
        loadedAt = Date()
        isLoading = false
        if let wave = out.first(where: { $0.id == "wave" }) { for t in wave.tracks { owned.insert(t.urn) } }
    }

    func reload() { Task { await load(force: true) } }

    /// `hydrateByIds` — `/tracks/soundcloud:tracks:{id}` per id, concurrently.
    static func hydrate(_ ids: [String]) async -> [String: Track] {
        await withTaskGroup(of: (String, Track?).self) { group in
            for id in ids {
                group.addTask {
                    let t: Track? = try? await API.shared.get("/tracks/\(API.enc("soundcloud:tracks:\(id)"))")
                    return (id, t)
                }
            }
            var out: [String: Track] = [:]
            for await (id, t) in group { if let t { out[id] = t } }
            return out
        }
    }

    // MARK: infinite wave refill (`useInfiniteWave`, seedKind "user")

    func maybeRefill() {
        let p = PlayerStore.shared
        guard AuthStore.shared.isAuthenticated, let cur = p.currentTrack, owned.contains(cur.urn) else { return }
        let remaining = p.queue.count - p.queueIndex - 1
        guard remaining <= 5, p.isPlaying || remaining <= 0, !refilling else { return }
        refilling = true
        Task {
            defer { refilling = false }
            var qs = ["limit=20"]
            if !cursor.isEmpty { qs.append("cursor=\(API.enc(cursor))") }
            if !langsSorted.isEmpty { qs.append("languages=\(API.enc(langsSorted.joined(separator: ",")))") }
            qs.append("hide_listened=\(hideListened ? "1" : "0")")
            struct Payload: Decodable {
                struct Rec: Decodable {
                    var id: String
                    init(from decoder: Decoder) throws {
                        let c = try decoder.container(keyedBy: AnyCodingKey.self)
                        id = c.str("id") ?? ""
                    }
                }
                var tracks: [Lenient<Rec>]?
                var cursor: String?
            }
            guard let payload: Payload = try? await API.shared.get("/recommendations/wave?" + qs.joined(separator: "&")) else { return }
            if let c = payload.cursor, !c.isEmpty { cursor = c }
            let ids = (payload.tracks ?? []).compactMap(\.value?.id).filter { !$0.isEmpty }
            let byId = await Self.hydrate(ids)
            let likes = LikesStore.shared
            let existing = Set(PlayerStore.shared.queue.map(\.urn))
            let fresh = ids.compactMap { byId[$0] }.filter { !existing.contains($0.urn) && (!hideLiked || !likes.isLiked($0.urn)) }
            guard !fresh.isEmpty else { return }
            PlayerStore.shared.queue.append(contentsOf: fresh)
            for t in fresh { owned.insert(t.urn) }
        }
    }

    // MARK: artist queue (`resolveArtistQueue`)

    func artistQueue(for track: Track) async -> [Track] {
        let trackId = track.urn.split(separator: ":").last.map(String.init)
        var artistId: String?
        for c in filteredClusters {
            for n in c.neighbors ?? [] where n.trackId == trackId { artistId = n.artistId }
        }
        guard let artistId else { return [track] }
        guard let page: Page<Track> = try? await API.shared.get("/artists/\(API.enc(artistId))/tracks?role=primary&sort=popular&limit=60") else { return [track] }
        var seen: Set<String> = [track.urn]
        var out = [track]
        for t in page.collection where seen.insert(t.urn).inserted { out.append(t) }
        return out
    }

    // MARK: discover feed

    /// `useRelatedPool` + `useRecommendedTracks(pool, 40)`.
    func loadDiscover(liked: [Track]) async {
        guard !discoverSeeded, !liked.isEmpty else { return }
        discoverSeeded = true
        discoverLoading = true
        defer { discoverLoading = false }
        // Reservoir sample of 30 seeds.
        var sample = Array(liked.prefix(30))
        if liked.count > 30 {
            for i in 30..<liked.count {
                let j = Int.random(in: 0...i)
                if j < 30 { sample[j] = liked[i] }
            }
        }
        let likedUrns = Set(liked.map(\.urn))
        let pages = await withTaskGroup(of: [Track].self) { group in
            for s in sample {
                group.addTask {
                    let p: Page<Track>? = try? await API.shared.get("/tracks/\(API.enc(s.urn))/related?limit=20&page=0")
                    return p?.collection ?? []
                }
            }
            var all: [[Track]] = []
            for await r in group { all.append(r) }
            return all
        }
        var freq: [String: (count: Int, order: Int, track: Track)] = [:]
        var order = 0
        for page in pages {
            for t in page where !likedUrns.contains(t.urn) {
                if freq[t.urn] != nil { freq[t.urn]!.count += 1 } else { freq[t.urn] = (1, order, t); order += 1 }
            }
        }
        recommended = freq.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
            .prefix(40).map(\.track)
    }
}
