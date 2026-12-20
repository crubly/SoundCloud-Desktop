import Foundation
import Observation
import SwiftUI

/// One wall tile (`WallItem` in components/search/utils.ts).
struct SearchWallItem: Identifiable, Hashable {
    enum Kind: String { case wave, lexical, vibe, lyric }
    var id: String { track.urn }
    let track: Track
    let kind: Kind
    var hero = false
}

/// Compact entity chip above the wall (EntityStrip `EntityItem`).
struct SearchEntity: Identifiable, Hashable {
    let id: String
    let label: String
    var sub: String?
    let image: String?
    let round: Bool
    let route: Route
}

struct SearchDiveSeed: Equatable {
    let urn: String
    let title: String
}

/// Port of `useSearchWall` (SC text search + "dive" smart-wave), plus the
/// YouTube search pager from `lib/youtube.ts`.
@MainActor
@Observable
final class SearchWallModel {
    // SoundCloud wall
    private(set) var items: [SearchWallItem] = []
    private(set) var entities: [SearchEntity] = []
    private(set) var isLoading = false
    private(set) var entitiesLoading = false
    private(set) var hasMore = false
    private(set) var isFetchingMore = false

    @ObservationIgnored private var key = ""
    @ObservationIgnored private var page = 0
    @ObservationIgnored private var seen = Set<String>()
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Called whenever `(query, dive)` changes. `query` is already debounced.
    func update(query: String, dive: SearchDiveSeed?) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasQuery = trimmed.count >= 2
        let newKey = dive.map { "dive:\($0.urn)" } ?? (hasQuery ? "q:\(trimmed)" : "")
        guard newKey != key else { return }
        key = newKey
        task?.cancel()
        items = []
        entities = []
        seen = []
        page = 0
        hasMore = false
        isFetchingMore = false
        isLoading = false
        entitiesLoading = false

        if let dive {
            isLoading = true
            let k = newKey
            task = Task { [weak self] in
                let tracks = await Self.smartWaveFromTrack(dive.urn)
                guard let self, !Task.isCancelled, self.key == k else { return }
                self.items = self.tiles(tracks, kind: .vibe)
                self.isLoading = false
            }
        } else if hasQuery {
            isLoading = true
            entitiesLoading = true
            let k = newKey
            let e = API.enc(trimmed)
            task = Task { [weak self] in
                async let t: Page<Track>? = try? API.shared.get("/tracks?limit=20&page=0&q=\(e)")
                async let p: Page<Playlist>? = try? API.shared.get("/playlists?limit=20&page=0&q=\(e)")
                async let u: Page<UserLite>? = try? API.shared.get("/users?limit=20&page=0&q=\(e)")
                let tracks = await t
                guard let self, !Task.isCancelled, self.key == k else { return }
                self.items = self.tiles(tracks?.collection ?? [], kind: .lexical)
                self.hasMore = tracks?.hasMore ?? false
                self.isLoading = false
                let (pp, uu) = await (p, u)
                guard !Task.isCancelled, self.key == k else { return }
                var out: [SearchEntity] = []
                for pl in (pp?.collection ?? []).prefix(6) {
                    out.append(SearchEntity(id: "scp-\(pl.urn)", label: pl.title, sub: pl.user?.username,
                                            image: pl.artworkUrl, round: false, route: .playlist(pl.urn)))
                }
                for us in (uu?.collection ?? []).prefix(6) {
                    out.append(SearchEntity(id: "scu-\(us.urn)", label: us.username, sub: nil,
                                            image: us.avatarUrl, round: true, route: .user(us.urn)))
                }
                self.entities = out
                self.entitiesLoading = false
            }
        }
    }

    func loadMore() {
        guard key.hasPrefix("q:"), hasMore, !isFetchingMore else { return }
        let q = String(key.dropFirst(2))
        let k = key
        let next = page + 1
        isFetchingMore = true
        Task { [weak self] in
            let res: Page<Track>? = try? await API.shared.get("/tracks?limit=20&page=\(next)&q=\(API.enc(q))")
            guard let self, self.key == k else { return }
            self.isFetchingMore = false
            guard let res else { return }
            self.page = next
            let fresh = self.tiles(res.collection, kind: .lexical, offset: self.items.count)
            self.items.append(contentsOf: fresh)
            self.hasMore = res.hasMore
        }
    }

    private func tiles(_ tracks: [Track], kind: SearchWallItem.Kind, offset: Int = 0) -> [SearchWallItem] {
        var out: [SearchWallItem] = []
        for t in tracks where !t.urn.isEmpty && seen.insert(t.urn).inserted {
            out.append(SearchWallItem(track: t, kind: kind, hero: SearchUtils.isHeroPos(offset + out.count)))
        }
        return out
    }

    /// `useSmartWave({ seedKind: 'track', limit: 32 })` + `hydrateByIds`.
    static func smartWaveFromTrack(_ urn: String) async -> [Track] {
        struct Rec: Decodable {
            let id: String
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: AnyCodingKey.self)
                id = c.str("id") ?? ""
            }
        }
        struct Payload: Decodable { var tracks: [Lenient<Rec>]? }
        let seedId = urn.split(separator: ":").last.map(String.init) ?? urn
        var qs = "limit=32"
        if let hide = hideListened { qs += "&hide_listened=\(hide ? "1" : "0")" }
        let payload: Payload? = try? await API.shared.get("/recommendations/wave/from-track/\(API.enc(seedId))?\(qs)")
        let ids = (payload?.tracks ?? []).compactMap(\.value?.id).filter { !$0.isEmpty }
        guard !ids.isEmpty else { return [] }
        return await withTaskGroup(of: (Int, Track?).self) { group in
            for (i, id) in ids.enumerated() {
                group.addTask {
                    let t: Track? = try? await API.shared.get("/tracks/\(API.enc("soundcloud:tracks:\(id)"))")
                    return (i, t)
                }
            }
            var res = [Track?](repeating: nil, count: ids.count)
            for await (i, t) in group { res[i] = t }
            return res.compactMap { $0 }
        }
    }

    /// `settings.soundwaveHideListened` (read-only; owned by SettingsStore's file).
    private static var hideListened: Bool? {
        PersistFile("sc-settings.json").bool("soundwaveHideListened")
    }
}

/// `useYouTubeSearch` — re-query with a bigger limit (yt-dlp has no cursor).
@MainActor
@Observable
final class SearchYouTubeModel {
    static let pageSize = 24
    static let maxLimit = 50

    private(set) var items: [Track] = []
    private(set) var isLoading = false
    private(set) var isError = false
    private(set) var isFetching = false
    private(set) var limit = pageSize

    @ObservationIgnored private var query = ""
    @ObservationIgnored private var task: Task<Void, Never>?

    var hasMore: Bool { items.count >= limit && limit < Self.maxLimit }
    var isFetchingMore: Bool { isFetching && !items.isEmpty }

    func update(query q: String) {
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != query else { return }
        query = trimmed
        limit = Self.pageSize
        items = []
        isError = false
        fetch()
    }

    func loadMore() {
        guard hasMore, !isFetching else { return }
        limit = min(limit + Self.pageSize, Self.maxLimit)
        fetch()
    }

    private func fetch() {
        task?.cancel()
        let q = query
        guard q.count >= 2 else { isLoading = false; isFetching = false; return }
        let lim = limit
        isFetching = true
        isLoading = items.isEmpty
        task = Task { [weak self] in
            var result: [SearchYTItem]?
            for attempt in 0..<2 {
                if let r: [SearchYTItem] = try? await CoreBridge.shared.invoke("yt_search", ["query": q, "limit": lim]) {
                    result = r
                    break
                }
                if attempt == 0 { try? await Task.sleep(nanoseconds: 1_000_000_000) }
                if Task.isCancelled { return }
            }
            guard let self, !Task.isCancelled, self.query == q else { return }
            self.isFetching = false
            self.isLoading = false
            guard let result else { self.isError = true; return }
            self.isError = false
            var seen = Set<String>()
            self.items = result.filter { seen.insert($0.id).inserted }.compactMap(SearchTrackFactory.youtube)
        }
    }
}
