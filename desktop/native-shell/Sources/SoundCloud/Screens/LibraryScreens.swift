import SwiftUI

// `pages/LibraryCollection.tsx` + `components/library/BrowseCollections.tsx`
// + `components/library/PlaylistsTab.tsx`.

// MARK: Songs / Favourite songs

struct SongsScreen: View {
    let favorites: Bool
    @State private var likes = LikesStore.shared
    @State private var local = LocalPlaylists.shared
    @State private var filter = ""
    @State private var extras = 0

    var body: some View {
        let songs: [Track] = {
            _ = likes.version
            _ = local.playlists.count
            _ = extras
            return favorites ? likes.tracks : Catalog.savedSongs()
        }()
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        let tracks = q.isEmpty ? songs : songs.filter {
            $0.title.lowercased().contains(q) || ($0.user?.username ?? "").lowercased().contains(q)
        }
        CatalogPage {
            HStack(alignment: .center, spacing: 12) {
                CatalogTitle(text: L(favorites ? "sidebar.favouriteSongs" : "sidebar.songs"))
                Spacer(minLength: 12)
                CatalogSearch(text: $filter, placeholder: L("library.searchSongs"))
            }
            HStack(spacing: 8) {
                CatalogButton(icon: "Play", label: L("track.play"), primary: true) { play(tracks, shuffle: false) }
                    .disabled(tracks.isEmpty)
                CatalogButton(icon: "Shuffle", label: L("playlist.shuffle")) { play(tracks, shuffle: true) }
                    .disabled(tracks.isEmpty)
            }
            if tracks.isEmpty {
                Text(L(!q.isEmpty ? "library.noMatches" : favorites ? "library.noLikedTracks" : "library.noSongs"))
                    .font(.ui(14)).foregroundStyle(Theme.white(0.6))
            } else {
                TracksTable(tracks: tracks, showLike: true)
                    .id(extras)
            }
        }
        .task { if await Catalog.loadLikesExtras() { extras += 1 } }
    }

    private func play(_ tracks: [Track], shuffle: Bool) {
        let queue = shuffle ? tracks.shuffled() : tracks
        guard let f = queue.first else { return }
        PlayerStore.shared.play(f, queue: queue)
    }
}

// MARK: Artists / Albums (BrowseCollections.tsx)

struct CollectionEntry: Identifiable {
    let id: String
    let name: String
    let artwork: String?
    let route: Route
    var description: String?
}

/// `CollectionGrid` — auto-fit minmax(190px, 1fr), gap 12; `.catalog-panel`
/// min-h-20, px-3 py-2, gap 3; 48px cover (round for artists, rounded-md albums).
struct CollectionGrid: View {
    let entries: [CollectionEntry]
    let round: Bool
    var minWidth: CGFloat = 190

    var body: some View {
        AutoFitGrid(items: entries, minWidth: minWidth) { e in
            CatalogPanel(hoverable: true, action: { Router.shared.go(e.route) }) {
                HStack(spacing: 12) {
                    ArtworkImage(url: e.artwork, size: "t200x200") {
                        Icon(round ? "MicVocal" : "Disc3", size: 18).foregroundStyle(Theme.white(0.6))
                    }
                    .frame(width: 48, height: 48)
                    .background(Theme.white(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: round ? 24 : 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.ui(14, .semibold)).foregroundStyle(Theme.white(0.9)).lineLimit(1).cssLineHeight(20, size: 14)
                        if let d = e.description, !d.isEmpty {
                            Text(d).font(.ui(12)).foregroundStyle(Theme.white(0.6)).lineLimit(1).cssLineHeight(16, size: 12)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 80)
            }
        }
    }
}

/// Paged `/users` or `/playlists` search (`usePagedQuery`, limit 20, page from 0).
@MainActor
@Observable
final class LibraryPagedSearch<T: Decodable & Identifiable> {
    private(set) var items: [T] = []
    private(set) var isLoading = false
    private(set) var isError = false
    private(set) var hasNextPage = false
    @ObservationIgnored private var page = 0
    @ObservationIgnored private var fetching = false
    @ObservationIgnored private var url: ((Int) -> String)?

    func reset(_ url: ((Int) -> String)?) async {
        self.url = url
        items = []; page = 0; hasNextPage = false; isError = false
        guard url != nil else { isLoading = false; return }
        isLoading = true
        await fetch()
        isLoading = false
    }

    func fetchNext() {
        guard hasNextPage, !fetching else { return }
        Task { await fetch() }
    }

    private func fetch() async {
        guard let url, !fetching else { return }
        fetching = true
        defer { fetching = false }
        let path = url(page)
        do {
            let p: Page<T> = try await API.shared.get(path)
            guard path == self.url?(page) else { return }
            var seen = Set(items.map { "\($0.id)" })
            items += p.collection.filter { seen.insert("\($0.id)").inserted }
            hasNextPage = p.hasMore
            page += 1
        } catch {
            isError = true
            hasNextPage = false
        }
    }
}

struct BrowseArtistsScreen: View {
    @State private var likes = LikesStore.shared
    @State private var local = LocalPlaylists.shared
    @State private var filter = ""
    @State private var search = LibraryPagedSearch<UserLite>()
    @State private var chart: [Track] = []
    @State private var chartState = "idle"

    var body: some View {
        let q = filter.trimmingCharacters(in: .whitespaces)
        let songs: [Track] = { _ = likes.version; _ = local.playlists.count; return Catalog.savedSongs() }()
        let users: [UserLite] = !q.isEmpty ? search.items : (songs.isEmpty ? Catalog.playable(chart) : songs).compactMap(\.user)
        var seen = Set<String>()
        let entries = users.filter { !$0.urn.isEmpty && !$0.username.isEmpty && seen.insert($0.urn).inserted }
            .map { CollectionEntry(id: $0.urn, name: $0.username, artwork: $0.avatarUrl, route: .user($0.urn)) }
        let loading = !q.isEmpty ? search.isLoading : songs.isEmpty && (chartState == "loading" || chartState == "idle")
        let error = !q.isEmpty ? search.isError : songs.isEmpty && chartState == "error"
        CatalogPage {
            HStack(spacing: 12) {
                CatalogTitle(text: L("sidebar.artists"))
                Spacer(minLength: 12)
                CatalogSearch(text: $filter, placeholder: L("library.searchArtists"))
            }
            CollectionGrid(entries: entries, round: true)
            if entries.isEmpty {
                CatalogStatus(text: L(loading ? "catalog.loading" : error ? "catalog.loadError" : "library.noMatches"))
            }
            if !q.isEmpty && search.hasNextPage {
                Color.clear.frame(height: 32).onAppear { search.fetchNext() }
            }
        }
        .task(id: q) {
            if q.isEmpty {
                await search.reset(nil)
                if songs.isEmpty, chart.isEmpty {
                    chartState = "loading"
                    do { chart = try await Catalog.tracks(CatalogGenre.all[0]); chartState = "ok" } catch { chartState = "error" }
                }
                return
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            await search.reset { "/users?limit=20&page=\($0)&q=\(API.enc(q))" }
        }
    }
}

struct BrowseAlbumsScreen: View {
    @State private var likes = LikesStore.shared
    @State private var local = LocalPlaylists.shared
    @State private var filter = ""
    @State private var search = LibraryPagedSearch<Playlist>()
    @State private var extras = 0

    var body: some View {
        let q = filter.trimmingCharacters(in: .whitespaces)
        let songs: [Track] = { _ = likes.version; _ = local.playlists.count; _ = extras; return Catalog.savedSongs() }()
        let saved: [CollectionEntry] = {
            var map: [String: CollectionEntry] = [:]
            var order: [String] = []
            for s in songs {
                guard let a = s.enrichment?.album, let id = a.id, !id.isEmpty, let title = a.title, !title.isEmpty else { continue }
                if map[id] == nil { order.append(id) }
                map[id] = CollectionEntry(id: id, name: title, artwork: a.coverUrl ?? s.artworkUrl, route: .album(id),
                                          description: a.primaryArtist?.name ?? s.user?.username)
            }
            return order.compactMap { map[$0] }
        }()
        let entries: [CollectionEntry] = q.isEmpty && !saved.isEmpty ? saved : search.items.map {
            CollectionEntry(id: $0.urn, name: $0.title, artwork: $0.artworkUrl, route: .playlist($0.urn), description: $0.user?.username)
        }
        let term = !q.isEmpty ? q : (saved.isEmpty ? "indie" : "")
        CatalogPage {
            HStack(spacing: 12) {
                CatalogTitle(text: L("sidebar.albums"))
                Spacer(minLength: 12)
                CatalogSearch(text: $filter, placeholder: L("library.searchAlbums"))
            }
            CollectionGrid(entries: entries, round: false)
            if entries.isEmpty {
                CatalogStatus(text: L(search.isLoading ? "catalog.loading" : search.isError ? "catalog.loadError" : "library.noMatches"))
            }
            if search.hasNextPage {
                Color.clear.frame(height: 32).onAppear { search.fetchNext() }
            }
        }
        .task { if await Catalog.loadLikesExtras() { extras += 1 } }
        .task(id: term) {
            if !q.isEmpty { try? await Task.sleep(nanoseconds: 200_000_000) }
            guard !Task.isCancelled else { return }
            await search.reset(term.isEmpty ? nil : { "/playlists?limit=20&page=\($0)&q=\(API.enc(term))&kind=album" })
        }
    }
}

// MARK: All playlists (PlaylistsTab.tsx)

struct AllPlaylistsScreen: View {
    private struct Item: Identifiable {
        let urn: String
        let title: String
        let art: String?
        let count: Int?
        var id: String { urn }
    }

    @State private var local = LocalPlaylists.shared
    @State private var settings = SettingsStore.shared
    @State private var remote: [Playlist] = []
    @State private var liked: [Playlist] = []
    @State private var filter = ""
    @State private var creating = false

    var body: some View {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        var seen = Set<String>()
        var merged: [Item] = []
        func push(_ i: Item) {
            guard !i.urn.isEmpty, !seen.contains(i.urn) else { return }
            seen.insert(i.urn)
            if q.isEmpty || i.title.lowercased().contains(q) { merged.append(i) }
        }
        for p in remote { push(Item(urn: p.urn, title: p.title, art: p.displayArtwork, count: p.trackCount ?? p.tracks?.count)) }
        for p in liked { push(Item(urn: p.urn, title: p.title, art: p.displayArtwork, count: p.trackCount ?? p.tracks?.count)) }
        for p in local.playlists {
            push(Item(urn: p.urn, title: p.title, art: p.tracks.first { $0.artworkUrl != nil }?.artworkUrl, count: p.tracks.count))
        }
        for p in settings.pinnedPlaylists { push(Item(urn: p.urn, title: p.title, art: p.artworkUrl, count: nil)) }
        let shown = merged
        return CatalogPage {
            HStack(spacing: 12) {
                CatalogTitle(text: L("sidebar.allPlaylists"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                CatalogSearch(text: $filter, placeholder: L("library.filter"))
                CatalogButton(icon: "Plus", label: L("playlist.newPlaylist"), primary: true) { creating = true }
            }
            AutoFitGrid(items: shown, minWidth: 210) { p in
                CatalogPanel(hoverable: true, action: { Router.shared.go(.playlist(p.urn)) }) {
                    HStack(spacing: 12) {
                        ArtworkImage(url: p.art, size: "t200x200") {
                            Icon("ListMusic", size: 20).foregroundStyle(Theme.white(0.55))
                        }
                        .frame(width: 48, height: 48)
                        .background(Theme.white(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(p.title).font(.ui(14, .semibold)).foregroundStyle(Theme.white(0.9)).lineLimit(1).cssLineHeight(20, size: 14)
                            if let c = p.count {
                                Text(L("playlist.tracks", ["count": c])).font(.ui(12)).monospacedDigit().foregroundStyle(Theme.white(0.6)).cssLineHeight(16, size: 12)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                }
            }
            if shown.isEmpty {
                Text(L(q.isEmpty ? "library.noPlaylists" : "library.noMatches"))
                    .font(.ui(14)).foregroundStyle(Theme.white(0.6))
            }
        }
        .libraryCreatePlaylist($creating)
        .task {
            guard AuthStore.shared.isAuthenticated else { return }
            async let r: Page<Playlist>? = try? API.shared.get("/me/playlists?page=1&page_size=100")
            async let l: Page<Playlist>? = try? API.shared.get("/me/likes/playlists?page=1&page_size=100")
            if let p = await r { remote = p.collection }
            if let p = await l { liked = p.collection }
        }
    }
}
