import SwiftUI

/// `pages/Home.tsx` (+ `HomePlaylists`): title, Top Picks posters,
/// Recently Played, SoundCloud mixed selections.
struct HomeScreen: View {
    @State private var auth = AuthStore.shared
    @State private var likes = LikesStore.shared
    @State private var player = PlayerStore.shared
    @State private var model = HomeModel.shared
    @State private var river = HomeRiverModel.shared
    @State private var genre: String?

    var body: some View {
        let liked100 = Array(likes.tracks.prefix(100))
        let liked = Array(liked100.prefix(50))
        let sound = HomeSoundprint.make(liked100, selected: genre)
        // WaveFrame: max-w-[1320px] space-y-8 px-8 pt-5 pb-6
        VStack(alignment: .leading, spacing: 32) {
            // header.pt-1 — h1 34px bold tracking-tight leading-none
            Text(L("nav.home"))
                .font(.ui(34, .bold))
                .tracking(-0.85)
                .foregroundStyle(.white)
                .frame(height: 34) // leading-none
                .padding(.top, 4)

            HomePlaylistsSection(likedTracks: liked, model: model)

            // `#wave` — masthead + the river (pt-4 space-y-6).
            VStack(alignment: .leading, spacing: 24) {
                if let user = auth.user {
                    HomeRiverMasthead(user: user, sound: sound, selected: $genre)
                }
                HomeRiverFlow(tint: sound.tint)
            }
            .padding(.top, 16)
            .zIndex(1)

            HomeArchiveStation(likedTracks: liked, model: river)
                .task(id: liked100.count) { await river.loadDiscover(liked: liked100) }
        }
        .frame(maxWidth: 1320, alignment: .leading)
        .padding(.horizontal, 32)
        .padding(.top, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .task { await model.load() }
        .task(id: likes.version) { await model.loadDiscovery(liked: likes.tracks) }
    }
}

/// `components/home/HomePlaylists.tsx` — space-y-9 stack of shelves.
private struct HomePlaylistsSection: View {
    let likedTracks: [Track]
    let model: HomeModel
    @State private var auth = AuthStore.shared
    @State private var player = PlayerStore.shared

    var body: some View {
        // pool = liked ∪ discovery week (dedupe by urn, liked first)
        let pool: [Track] = {
            var seen = Set<String>()
            var out: [Track] = []
            for t in likedTracks + model.week where seen.insert(t.urn).inserted { out.append(t) }
            return out
        }()
        let featured = pool.first
        let collage = Array(pool.dropFirst().prefix(4))
        let extra = Array(pool.dropFirst(4).prefix(8))
        let collageArtist = collage.first?.user?.username ?? featured?.user?.username ?? "SoundCloud"
        let fallback = model.week.isEmpty ? pool : model.week
        let recent = model.recent

        VStack(alignment: .leading, spacing: 36) {
            HomeShelf(title: L("home.topPicks")) {
                HomeStationPoster(
                    crimson: true,
                    eyebrow: L("home.madeForYou"),
                    title: L("home.userStation", ["user": auth.user?.username ?? "SoundCloud"]),
                    loading: model.loadingStation == "personal"
                ) { model.startStation("personal", seeds: likedTracks, fallback: fallback) }

                if let featured {
                    HomeTrackPoster(track: featured, eyebrow: L("sidebar.recentlyAdded"),
                                    title: "\(featured.title) - Single", explicitBadge: true,
                                    userLink: false) { player.play(featured, queue: pool) }
                }

                if !collage.isEmpty {
                    HomeCollagePoster(
                        tracks: collage,
                        eyebrow: L("home.featuringArtist", ["artist": collageArtist]),
                        title: L("home.similarArtists", ["artist": collageArtist]),
                        loading: model.loadingStation == "artist"
                    ) { model.startStation("artist", seeds: collage, fallback: collage) }
                }

                HomeStationPoster(
                    crimson: false,
                    eyebrow: L("home.madeForYou"),
                    title: L("home.discoveryStation"),
                    loading: model.loadingStation == "discovery"
                ) { model.startStation("discovery", seeds: Array(likedTracks.shuffled().prefix(5)), fallback: fallback) }

                ForEach(extra) { tr in
                    HomeTrackPoster(track: tr,
                                    eyebrow: tr.genre?.isEmpty == false ? tr.genre! : L("sidebar.recentlyAdded"),
                                    title: tr.title, explicitBadge: false,
                                    userLink: true) { player.play(tr, queue: pool) }
                }
            }

            if !recent.isEmpty {
                HomeShelf(title: L("home.recentlyPlayed")) {
                    ForEach(recent) { t in
                        TrackCard(track: t, queue: recent).frame(width: 186)
                    }
                }
            }

            ForEach(model.selections) { sel in
                HomeShelf(title: sel.title) {
                    ForEach(sel.playlists) { pl in
                        PlaylistCard(
                            title: pl.title,
                            subtitle: pl.user?.username
                                ?? pl.trackCount.map { L("playlist.tracks", ["count": $0]) }
                                ?? "SoundCloud",
                            artwork: pl.displayArtwork
                        ) { Router.shared.go(.playlist(pl.urn)) }
                        .frame(width: 186)
                    }
                }
            }

            // Genre & artist discovery shelves.
            ForEach(model.shelves.filter { !$0.tracks.isEmpty }) { shelf in
                let name = shelf.name.prefix(1).uppercased() + shelf.name.dropFirst()
                HomeShelf(title: L(shelf.isArtist ? "home.discovery.shelfArtist" : "home.discovery.shelfGenre",
                                   ["name": name])) {
                    ForEach(shelf.tracks) { t in
                        TrackCard(track: t, queue: shelf.tracks).frame(width: 186)
                    }
                }
            }
        }
    }
}

// MARK: - Top Picks posters (250×332)

/// Shared poster chrome: rounded-[14px], ring-1 white/x, 0 14px 34px black/.65,
/// hover:scale-[1.015] (300ms ease-apple).
private struct HomePosterChrome<Content: View>: View {
    var ring: Double = 0.12
    var background: Color = .clear
    let action: () -> Void
    @ViewBuilder var content: (Bool) -> Content
    @State private var hover = false

    var body: some View {
        ZStack(alignment: .topLeading) { content(hover) }
            .frame(width: 250, height: 332)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(ring), lineWidth: 1))
            .shadow(color: .black.opacity(0.65), radius: 17, y: 14)
            .scaleEffect(hover ? 1.015 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture(perform: action)
            .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
    }
}

/// `BrandMark` — top-3.5 right-3.5, Cloud 13 filled + "music" 12px bold.
private struct HomeBrandMark: View {
    var body: some View {
        HStack(spacing: 2) {
            Icon("Cloud", size: 13, filled: true)
            Text("music").font(.ui(12, .bold)).tracking(-0.3)
        }
        .foregroundStyle(Theme.white(0.95))
        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(14)
        .allowsHitTesting(false)
    }
}

/// Bottom-right 40px play / spinner bubble (`bg-black/45 backdrop-blur border-white/25`).
private struct HomePosterPlay: View {
    let visible: Bool
    let loading: Bool

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.45))
            Circle().strokeBorder(Theme.white(0.25), lineWidth: 1)
            if loading {
                ProgressView().controlSize(.small).tint(.white)
            } else {
                Icon("Play", size: 16, fillAndStroke: true).foregroundStyle(.white).offset(x: 1)
            }
        }
        .frame(width: 40, height: 40)
        .opacity(visible ? 1 : 0)
        .offset(y: visible ? 0 : 4)
        .animation(.easeInOut(duration: 0.2), value: visible)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(14)
    }
}

private struct HomeStationPoster: View {
    let crimson: Bool
    let eyebrow: String
    let title: String
    let loading: Bool
    let action: () -> Void

    var body: some View {
        HomePosterChrome(action: action) { hover in
            StationPrism(crimson: crimson).frame(width: 250, height: 332)
            HomeBrandMark()
            HomePosterPlay(visible: hover || loading, loading: loading)
            // p-4 bg-gradient-to-t from-black/35 via-transparent
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow).font(.ui(11.5, .medium)).foregroundStyle(Theme.white(0.85)).lineLimit(1)
                Text(title).font(.ui(15, .bold)).tracking(-0.375).foregroundStyle(.white).lineLimit(1)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.black.opacity(0.35), .clear, .clear], startPoint: .bottom, endPoint: .top))
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct HomeTrackPoster: View {
    let track: Track
    let eyebrow: String
    let title: String
    let explicitBadge: Bool
    let userLink: Bool
    let action: () -> Void
    @State private var userHover = false

    var body: some View {
        HomePosterChrome(ring: 0.1, background: Color(hex: "#141418")!, action: action) { hover in
            ArtworkImage(url: track.artworkUrl, size: "t500x500") {
                ZStack {
                    Theme.white(0.04)
                    Icon("Music", size: 42).foregroundStyle(Theme.white(0.2))
                }
            }
            .frame(width: 250, height: 332)
            .clipped()
            .scaleEffect(hover ? 1.05 : 1)
            .animation(.easeInOut(duration: 0.5), value: hover)

            // .home-poster-caption px-4 pb-4 pt-12 (+ ::before inset -28px gradient)
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow).font(.ui(11.5, .medium)).foregroundStyle(Theme.white(0.6)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(title).font(.ui(14.5, .bold)).tracking(-0.36).foregroundStyle(.white).lineLimit(1)
                    if explicitBadge {
                        Text("E").font(.ui(9, .bold)).foregroundStyle(.black)
                            .frame(width: 14, height: 14)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.white(0.25)))
                    }
                }
                Text(track.user?.username ?? "")
                    .font(.ui(12, .medium))
                    .foregroundStyle(userLink && userHover ? .white : Theme.white(0.65))
                    .lineLimit(1)
                    .onHover { userHover = $0 }
                    .onTapGesture {
                        if userLink, let u = track.user { Router.shared.go(.user(u.urn)) } else { action() }
                    }
            }
            .padding(.horizontal, 16)
            .padding(.top, 48)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(stops: [
                    .init(color: .rgb(9, 9, 12, 0.92), location: 0),
                    .init(color: .rgb(9, 9, 12, 0.68), location: 0.52),
                    .init(color: .clear, location: 1),
                ], startPoint: .bottom, endPoint: .top)
                .padding(.top, -28)
            )
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct HomeCollagePoster: View {
    let tracks: [Track]
    let eyebrow: String
    let title: String
    let loading: Bool
    let action: () -> Void

    var body: some View {
        HomePosterChrome(action: action) { _ in
            ArtistCollage(tracks: tracks)
            HomeBrandMark()
            if loading { HomePosterPlay(visible: true, loading: true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow).font(.ui(11.5, .medium)).foregroundStyle(Theme.white(0.8)).lineLimit(1)
                Text(title).font(.ui(14.5, .bold)).tracking(-0.36).foregroundStyle(.white).lineLimit(1)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }
}

/// 3-circle artist collage on a grey gradient (Top Picks card 3).
private struct ArtistCollage: View {
    let tracks: [Track]

    var body: some View {
        let second = tracks.count > 1 ? tracks[1] : tracks[0]
        let third = tracks.count > 2 ? tracks[2] : tracks[0]
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [
                .init(color: Color(hex: "#3c3c40")!, location: 0),
                .init(color: Color(hex: "#525258")!, location: 0.6),
                .init(color: Color(hex: "#64646c")!, location: 1),
            ], startPoint: .top, endPoint: .bottom)

            // top-4 left-4 134px white/25 circle, 78px square cover (shadow-md)
            Circle().fill(Theme.white(0.25)).frame(width: 134, height: 134)
                .overlay(
                    ArtworkImage(url: tracks.first?.artworkUrl, size: "t300x300") {
                        Icon("Music", size: 28).foregroundStyle(Theme.white(0.5))
                    }
                    .frame(width: 78, height: 78).clipped()
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 4)
                )
                .shadow(color: .black.opacity(0.1), radius: 7, y: 10)
                .offset(x: 16, y: 16)

            // top-[102px] right-4 78px #22122c circle, 46px cover
            Circle().fill(Color(hex: "#22122c")!).frame(width: 78, height: 78)
                .overlay(
                    ArtworkImage(url: second.artworkUrl, size: "t300x300") {
                        Icon("Music", size: 18).foregroundStyle(Theme.white(0.5))
                    }
                    .frame(width: 46, height: 46).clipped()
                )
                .shadow(color: .black.opacity(0.1), radius: 7, y: 10)
                .offset(x: 250 - 16 - 78, y: 102)

            // bottom-2 left-[76px] 72px avatar, bg-sky-100 ring-2 white/15
            ArtworkImage(url: third.user?.avatarUrl ?? third.artworkUrl, size: "t300x300") { Color.clear }
                .frame(width: 72, height: 72)
                .background(Color(hex: "#e0f2fe")!)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.white(0.15), lineWidth: 2))
                .shadow(color: .black.opacity(0.1), radius: 7, y: 10)
                .offset(x: 76, y: 245 - 8 - 72)
        }
        .frame(width: 250, height: 332, alignment: .topLeading)
    }
}

@MainActor
@Observable
final class HomeModel {
    static let shared = HomeModel()

    struct Selection: Identifiable {
        let id: String
        let title: String
        let playlists: [Playlist]
    }

    /// `lib/home-discovery.ts` shelf (top-3 genres + top-3 artists from likes).
    struct Shelf: Identifiable {
        let id: String
        let isArtist: Bool
        let name: String
        var tracks: [Track]
    }

    var selections: [Selection] = []
    var recent: [Track] = []
    var shelves: [Shelf] = []
    /// `week` — deduped shelves, max 28.
    var week: [Track] = []
    var loadingStation: String?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var discoveryKey = ""

    func load() async {
        recent = PersistFile("sc-listening-history.json").decode("tracks", as: [Lenient<Track>].self)?
            .compactMap(\.value).map { $0 } ?? []
        guard !loaded else { return }
        loaded = true
        struct Raw: Decodable {
            struct Sel: Decodable {
                var urn: String?
                var title: String?
                var items: Page<Playlist>?
            }
            var collection: [Lenient<Sel>]?
        }
        if let raw: Raw = try? await API.shared.get("/mixed-selections") {
            selections = (raw.collection ?? []).compactMap(\.value).compactMap { s in
                guard let items = s.items?.collection, !items.isEmpty else { return nil }
                return Selection(id: s.urn ?? UUID().uuidString, title: s.title ?? "", playlists: items)
            }
        }
    }

    private static func ranked(_ liked: [Track], _ pick: (Track) -> String?) -> [String] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for t in liked {
            let v = (pick(t) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !v.isEmpty else { continue }
            if counts[v] == nil { order.append(v) }
            counts[v, default: 0] += 1
        }
        let idx = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return order.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : idx[$0]! < idx[$1]! }
            .prefix(3).map { $0 }
    }

    /// `useHomeDiscovery` — live `/tracks?q=` per seed, minus liked/disliked.
    func loadDiscovery(liked: [Track]) async {
        guard !liked.isEmpty else { shelves = []; week = []; return }
        let seeds: [(key: String, artist: Bool, name: String)] =
            Self.ranked(liked, { $0.genre }).map { ("genre:\($0)", false, $0) }
            + Self.ranked(liked, { $0.user?.username }).map { ("artist:\($0)", true, $0) }
        let key = seeds.map(\.key).joined(separator: "|")
        guard key != discoveryKey else { return }
        discoveryKey = key
        let likedUrns = Set(liked.map(\.urn))
        let disliked = DislikesStore.shared.urns
        let results = await withTaskGroup(of: (Int, [Track]).self) { group in
            for (i, seed) in seeds.enumerated() {
                group.addTask {
                    let q = seed.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? seed.name
                    let p: Page<Track>? = try? await API.shared.get("/tracks?limit=20&page=0&q=\(q)")
                    return (i, p?.collection ?? [])
                }
            }
            var out = [[Track]](repeating: [], count: seeds.count)
            for await (i, r) in group { out[i] = r }
            return out
        }
        shelves = seeds.enumerated().map { i, seed in
            var seen = Set<String>()
            let tracks = results[i].filter { seen.insert($0.urn).inserted && !likedUrns.contains($0.urn) && !disliked.contains($0.urn) }
            return Shelf(id: seed.key, isArtist: seed.artist, name: seed.name, tracks: Array(tracks.prefix(16)))
        }
        var seen = Set<String>()
        week = Array(shelves.flatMap(\.tracks).filter { seen.insert($0.urn).inserted }.prefix(28))
    }

    /// `startMyWave` — related tracks of up to 5 diverse seeds, fresh first
    /// (personal mixes ~1 familiar per 5 fresh), fallback = shuffled pool.
    func startStation(_ kind: String, seeds: [Track], fallback: [Track]) {
        guard loadingStation == nil else { return }
        loadingStation = kind
        let pure = kind != "personal"
        Task {
            defer { loadingStation = nil }
            let likedUrns = LikesStore.shared.likedUrns
            let disliked = DislikesStore.shared.urns
            var seedPool = seeds
            if let c = PlayerStore.shared.currentTrack { seedPool.append(c) }
            seedPool += recent.prefix(12)
            seedPool += LikesStore.shared.tracks
            seedPool.shuffle()
            var picked: [Track] = []
            var seenU = Set<String>(), seenA = Set<String>()
            for t in seedPool where picked.count < 5 && !seenU.contains(t.urn) {
                let a = (t.user?.urn ?? t.user?.username ?? "").lowercased()
                if !a.isEmpty && seenA.contains(a) { continue }
                seenU.insert(t.urn); if !a.isEmpty { seenA.insert(a) }
                picked.append(t)
            }
            for t in seedPool where picked.count < 5 && seenU.insert(t.urn).inserted { picked.append(t) }

            let seedUrns = Set(picked.map(\.urn))
            var scored: [String: (track: Track, score: Double)] = [:]
            for seed in picked {
                guard let page: Page<Track> = try? await API.shared.get("/tracks/\(API.enc(seed.urn))/related?limit=20") else { continue }
                for t in page.collection where t.access != "blocked" && !disliked.contains(t.urn) && !seedUrns.contains(t.urn) {
                    if scored[t.urn] != nil { scored[t.urn]!.score += 1 } else { scored[t.urn] = (t, 1 + Double.random(in: 0..<0.45)) }
                }
            }
            let ranked = scored.values.sorted { $0.score > $1.score }.map(\.track)
            let fresh = Self.interleave(ranked.filter { !likedUrns.contains($0.urn) })
            let familiar = Self.interleave(ranked.filter { likedUrns.contains($0.urn) })
            var out: [Track]
            if pure {
                out = Array((fresh.isEmpty ? familiar : fresh).prefix(35))
            } else {
                out = []
                var fi = 0, li = 0
                while out.count < 35 && (fi < fresh.count || li < familiar.count) {
                    for _ in 0..<5 where fi < fresh.count && out.count < 35 { out.append(fresh[fi]); fi += 1 }
                    if li < familiar.count && out.count < 35 { out.append(familiar[li]); li += 1 }
                }
            }
            if out.isEmpty {
                out = fallback.filter { $0.access != "blocked" && !disliked.contains($0.urn) }.shuffled()
            }
            guard let first = out.first else { return }
            PlayerStore.shared.play(first, queue: out)
        }
    }

    private static func interleave(_ tracks: [Track]) -> [Track] {
        var remaining = tracks
        var out: [Track] = []
        var last = ""
        while !remaining.isEmpty {
            let idx = remaining.firstIndex {
                let a = ($0.user?.urn ?? $0.user?.username ?? "").lowercased()
                return a.isEmpty || a != last
            } ?? 0
            let next = remaining.remove(at: idx)
            out.append(next)
            last = (next.user?.urn ?? next.user?.username ?? "").lowercased()
        }
        return out
    }
}
