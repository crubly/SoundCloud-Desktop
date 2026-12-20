import SwiftUI

// MARK: catalog primitives (`.catalog-*` in index.css)

/// Approximate CSS viewport width (`vw`) from the content width.
private func viewportWidth(_ content: CGFloat) -> CGFloat {
    content + (SettingsStore.shared.sidebarCollapsed ? Theme.sidebarCollapsedWidth : Theme.sidebarWidth)
}

/// `.catalog-page` — max 1320, padding 24 / clamp(16px, 3vw, 34px) / 20.
struct CatalogPage<Content: View>: View {
    var spacing: CGFloat = 20
    @ViewBuilder var content: () -> Content
    @State private var width: CGFloat = 1016

    var body: some View {
        let px = min(34, max(16, viewportWidth(width) * 0.03))
        VStack(alignment: .leading, spacing: spacing) { content() }
            .frame(maxWidth: 1320, alignment: .topLeading)
            .padding(.horizontal, px)
            .padding(.top, 24)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .top)
            .background(GeometryReader { g in
                Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
            })
            .environment(\.catalogViewport, viewportWidth(width))
    }
}

private struct CatalogViewportKey: EnvironmentKey { static let defaultValue: CGFloat = 1240 }
extension EnvironmentValues {
    var catalogViewport: CGFloat {
        get { self[CatalogViewportKey.self] }
        set { self[CatalogViewportKey.self] = newValue }
    }
}

/// `.catalog-title` — clamp(24px, 4vw, 36px) / 650 / -0.035em / lh 1.16.
struct CatalogTitle: View {
    let text: String
    @Environment(\.catalogViewport) private var vw

    var body: some View {
        let size = min(36, max(24, vw * 0.04))
        Text(text)
            .font(.ui(size, .semibold))
            .tracking(-0.035 * size)
            .foregroundStyle(Color(hex: "#f3f3f3")!)
            .lineLimit(2)
            .cssLineHeight(size * 1.16, size: size)
    }
}

extension View {
    /// CSS `line-height` for single-line text: pad the font's natural line box (~1.21em).
    func cssLineHeight(_ lh: CGFloat, size: CGFloat) -> some View {
        padding(.vertical, max(0, (lh - size * 1.21) / 2))
    }
}

/// `LibrarySearch` / `.catalog-search` — 300 max, h36, #151517, 1px white/.10
/// (focus white/.38), radius 8; Search 15; × (14) clears when non-empty.
struct CatalogSearch: View {
    @Binding var text: String
    let placeholder: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Icon("Search", size: 15)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.white(0.4)))
                .textFieldStyle(.plain)
                .font(.ui(13))
                .foregroundStyle(Color(hex: "#f3f3f3")!)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Icon("X", size: 14).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help(L("catalog.clearSearch"))
            }
        }
        .foregroundStyle(Theme.white(0.64))
        .padding(.horizontal, 10)
        .frame(maxWidth: 300)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: "#151517")!))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(focused ? 0.38 : 0.10)))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }
}

/// `.catalog-panel` — #151517, 1px white/.08, radius 14; hover #1f1f22.
struct CatalogPanel<Content: View>: View {
    var hoverable = false
    var action: (() -> Void)?
    var pressable = false
    @ViewBuilder var content: () -> Content
    @State private var hover = false
    @GestureState private var pressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        content()
            .background(shape.fill(hoverable && hover ? Color(hex: "#1f1f22")! : Color(hex: "#151517")!))
            .overlay(shape.strokeBorder(Theme.white(0.08)))
            .contentShape(Rectangle())
            .scaleEffect(pressable && pressed ? 0.98 : 1)
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($pressed) { _, s, _ in s = true })
            .onTapGesture { action?() }
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

struct CatalogStatus: View {
    let text: String
    var opacity: Double = 0.65
    var body: some View {
        Text(text).font(.ui(14)).foregroundStyle(Theme.white(opacity))
    }
}

/// CSS `grid-template-columns: repeat(auto-fit, minmax(min(100%, Npx), 1fr))`, gap 12.
struct AutoFitGrid<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    let minWidth: CGFloat
    var spacing: CGFloat = 12
    @ViewBuilder var cell: (Item) -> Cell
    @State private var width: CGFloat = 900

    var body: some View {
        let fit = max(1, Int((width + spacing) / (minWidth + spacing)))
        // auto-fit collapses empty tracks → few items stretch.
        let cols = max(1, min(fit, items.count))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: cols),
                  alignment: .leading, spacing: spacing) {
            ForEach(items) { cell($0) }
        }
        .frame(maxWidth: .infinity)
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
    }
}

// MARK: New / Radio data (lib/catalog.ts)

struct CatalogGenre: Identifiable, Hashable {
    let id: String
    let key: String
    let query: String

    static let all: [CatalogGenre] = [
        .init(id: "all-music", key: "catalog.allMusic", query: "music"),
        .init(id: "hiphoprap", key: "catalog.hipHop", query: "hip hop"),
        .init(id: "electronic", key: "catalog.electronic", query: "electronic"),
        .init(id: "house", key: "catalog.house", query: "house"),
        .init(id: "pop", key: "catalog.pop", query: "pop"),
        .init(id: "alternativerock", key: "catalog.alternative", query: "alternative rock"),
    ]
}

@MainActor
enum Catalog {
    private static var cache: [String: (Date, [Track])] = [:]

    /// GET + decode a track page, feeding `enrichment`/`_scd_meta` to the display index.
    static func trackPage(_ path: String) async throws -> [Track] {
        let data = try await API.shared.data("GET", path)
        TrackExtrasIndex.shared.ingest(data)
        return try JSONDecoder().decode(Page<Track>.self, from: data).collection
    }

    /// `fetchCatalogTracks(genre, recent)` (5-min staleTime like the query).
    static func tracks(_ g: CatalogGenre, recent: Bool = false) async throws -> [Track] {
        let key = "\(g.id)|\(recent)"
        if let hit = cache[key], Date().timeIntervalSince(hit.0) < 300 { return hit.1 }
        let q = API.enc(g.query)
        var out: [Track]?
        if recent, let fresh = try? await trackPage("/tracks?q=\(q)&limit=50&recent=1"), !fresh.isEmpty {
            out = dedupeByUrn(fresh)
        }
        if out == nil, let chart = try? await trackPage("/charts?genre=\(g.id)&limit=50"), !chart.isEmpty {
            out = dedupeByUrn(chart)
        }
        if out == nil { out = dedupeByUrn(try await trackPage("/tracks?q=\(q)&limit=50")) }
        cache[key] = (Date(), out!)
        return out!
    }

    static func dedupeByUrn(_ t: [Track]) -> [Track] {
        var seen = Set<String>()
        return t.filter { seen.insert($0.urn).inserted }
    }

    /// `useCatalogTracks(...).tracks` filter.
    static func playable(_ t: [Track]) -> [Track] {
        t.filter { $0.access != "blocked" && !DislikesStore.shared.isDisliked($0.urn) }
    }

    /// Kept for older call sites.
    static func dedupe(_ t: [Track]) -> [Track] { playable(dedupeByUrn(t)) }

    static func scDate(_ s: String?) -> Date { scDateNonIsolated(s) }

    /// `fetchRelatedTracks(urn, limit)` — 404/403/502 → empty.
    static func related(_ urn: String, limit: Int) async -> [Track] {
        (try? await trackPage("/tracks/\(API.enc(urn))/related?limit=\(limit)&page=0")) ?? []
    }

    private static var extrasLoaded = false
    /// Bridge: the shared `Track`/`LikesStore` drop `enrichment`/`_scd_meta`,
    /// so pull them once from the likes endpoint into `TrackExtrasIndex`.
    static func loadLikesExtras() async -> Bool {
        guard !extrasLoaded, AuthStore.shared.isAuthenticated else { return false }
        extrasLoaded = true
        var page = 1
        while page <= 5, let data = try? await API.shared.data("GET", "/me/likes/tracks?page=\(page)&page_size=100") {
            TrackExtrasIndex.shared.ingest(data)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (obj["has_more"] as? Bool) == true else { break }
            page += 1
        }
        return true
    }

    /// `useSavedSongs()` — likes + local playlist tracks, deduped.
    static func savedSongs() -> [Track] {
        dedupeByUrn(LikesStore.shared.tracks + LocalPlaylists.shared.playlists.flatMap(\.tracks))
    }
}

// MARK: New (`pages/New.tsx`)

struct NewScreen: View {
    @State private var genre = CatalogGenre.all[0]
    @State private var raw: [Track] = []
    @State private var state = "loading"
    @State private var dislikes = DislikesStore.shared

    var body: some View {
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        let tracks = Catalog.playable(raw)
            .map { ($0, Catalog.scDate($0.createdAt)) }
            .filter { $0.1 >= cutoff }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
        CatalogPage {
            VStack(alignment: .leading, spacing: 8) {
                CatalogTitle(text: L("sidebar.new"))
                Text(L("catalog.newDescription")).font(.ui(14)).foregroundStyle(Theme.white(0.6)).cssLineHeight(20, size: 14)
            }
            FlowLayout(spacing: 8) {
                ForEach(CatalogGenre.all) { g in
                    CatalogButton(icon: nil, label: L(g.key), primary: g == genre) { genre = g }
                }
            }
            if !tracks.isEmpty {
                TracksTable(tracks: tracks)
            } else {
                CatalogPanel {
                    HStack(spacing: 12) {
                        Text(L(state == "loading" ? "catalog.loading" : state == "error" ? "catalog.loadError" : "catalog.empty"))
                            .font(.ui(14)).foregroundStyle(Theme.white(0.65))
                        if state == "error" {
                            CatalogButton(icon: nil, label: L("errors.retry")) { Task { await load() } }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                }
            }
        }
        .task(id: genre) { await load() }
    }

    private func load() async {
        state = "loading"
        raw = []
        do {
            raw = try await Catalog.tracks(genre, recent: true)
            state = "ok"
        } catch {
            state = "error"
        }
    }
}

// MARK: Radio (`pages/Radio.tsx`)

struct RadioScreen: View {
    @State private var player = PlayerStore.shared
    @State private var loading: String?
    @State private var error = false
    @Environment(\.accent) private var accent

    var body: some View {
        let seed = player.currentTrack ?? HomeModel.shared.recent.first
        CatalogPage(spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                CatalogTitle(text: L("sidebar.radio"))
                Text(L("catalog.radioDescription")).font(.ui(14)).foregroundStyle(Theme.white(0.6)).cssLineHeight(20, size: 14)
            }
            CatalogPanel {
                HStack(spacing: 16) {
                    Icon("Sparkles", size: 25).foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(L("home.discoveryStation")).font(.ui(16, .semibold)).foregroundStyle(Theme.white(0.95)).cssLineHeight(24, size: 16)
                        Text(L("home.madeForYou")).font(.ui(14)).foregroundStyle(Theme.white(0.55)).lineLimit(1).cssLineHeight(20, size: 14)
                    }
                    Spacer(minLength: 0)
                    CatalogButton(icon: loading == "my-wave" ? "Loader2" : "Play",
                                  label: L(loading == "my-wave" ? "catalog.loading" : "track.play"),
                                  primary: true, iconSize: 14, spinning: loading == "my-wave") {
                        start("my-wave") { await buildMyWave() }
                    }
                    .disabled(loading != nil)
                }
                .padding(16)
            }
            if let seed {
                CatalogPanel {
                    HStack(spacing: 16) {
                        Icon("Radio", size: 25).foregroundStyle(Theme.white(0.7))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(L("catalog.trackRadio")).font(.ui(16, .semibold)).foregroundStyle(Theme.white(0.9)).cssLineHeight(24, size: 16)
                            Text(seed.title).font(.ui(14)).foregroundStyle(Theme.white(0.6)).lineLimit(1).cssLineHeight(20, size: 14)
                        }
                        Spacer(minLength: 0)
                        CatalogButton(icon: "Play", label: L(loading == "track" ? "catalog.loading" : "track.play"), primary: true) {
                            start("track") {
                                await Catalog.related(seed.urn, limit: 30).filter { $0.urn != seed.urn }
                            }
                        }
                        .disabled(loading != nil)
                    }
                    .padding(16)
                }
            }
            AutoFitGrid(items: CatalogGenre.all, minWidth: 210) { g in
                CatalogPanel(hoverable: loading == nil, action: {
                    guard loading == nil else { return }
                    start(g.id) { (try? await Catalog.tracks(g)) ?? [] }
                }, pressable: loading == nil) {
                    HStack(spacing: 12) {
                        Icon("Radio", size: 20).foregroundStyle(Theme.white(0.6))
                        Text(L(loading == g.id ? "catalog.loading" : g.key))
                            .font(.ui(14, .semibold)).foregroundStyle(Theme.white(0.9))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Icon("Play", size: 15, fillAndStroke: true).foregroundStyle(Theme.white(0.75))
                    }
                    .padding(16)
                    .frame(minHeight: 80)
                }
            }
            if error {
                Text(L("catalog.stationUnavailable")).font(.ui(14)).foregroundStyle(Theme.white(0.7))
            }
        }
    }

    private func start(_ id: String, _ load: @escaping () async -> [Track]) {
        guard loading == nil else { return }
        loading = id
        error = false
        Task {
            defer { loading = nil }
            let tracks = Catalog.playable(await load())
            guard let f = tracks.first else { error = true; return }
            PlayerStore.shared.play(f, queue: tracks)
        }
    }

    // `buildMyWaveTracks({ pureDiscovery: false })` (lib/my-wave.ts)
    private func buildMyWave() async -> [Track] {
        let limit = 35
        let liked = LikesStore.shared.tracks
        let likedUrns = LikesStore.shared.likedUrns
        let pool = (player.currentTrack.map { [$0] } ?? []) + Array(HomeModel.shared.recent.prefix(12)) + liked
        let seeds = pickDiverseSeeds(pool, max: 5)
        guard !seeds.isEmpty else { return [] }
        let seedUrns = Set(seeds.map(\.urn))
        let results = await withTaskGroup(of: [Track].self) { group in
            for s in seeds { group.addTask { await Catalog.related(s.urn, limit: 20) } }
            var all: [[Track]] = []
            for await r in group { all.append(r) }
            return all
        }
        var scored: [String: (Track, Double)] = [:]
        var order: [String] = []
        for list in results {
            for t in list where t.access != "blocked" && !DislikesStore.shared.isDisliked(t.urn) && !seedUrns.contains(t.urn) {
                if let e = scored[t.urn] { scored[t.urn] = (e.0, e.1 + 1) }
                else { scored[t.urn] = (t, 1 + Double.random(in: 0..<0.45)); order.append(t.urn) }
            }
        }
        let ranked = order.compactMap { scored[$0] }.sorted { $0.1 > $1.1 }.map(\.0)
        let fresh = interleaveByArtist(ranked.filter { !likedUrns.contains($0.urn) })
        let familiar = interleaveByArtist(ranked.filter { likedUrns.contains($0.urn) })
        var mixed: [Track] = []
        var fi = 0, li = 0
        while mixed.count < limit && (fi < fresh.count || li < familiar.count) {
            var k = 0
            while k < 5 && fi < fresh.count && mixed.count < limit { mixed.append(fresh[fi]); fi += 1; k += 1 }
            if li < familiar.count && mixed.count < limit { mixed.append(familiar[li]); li += 1 }
            else if fi >= fresh.count && li < familiar.count { mixed.append(familiar[li]); li += 1 }
        }
        return mixed
    }

    private func artistKey(_ t: Track) -> String { (t.user?.urn ?? t.user?.username ?? "").lowercased() }

    private func pickDiverseSeeds(_ candidates: [Track], max: Int) -> [Track] {
        let pool = candidates.filter { !$0.urn.isEmpty }.shuffled()
        var picked: [Track] = []
        var urns = Set<String>(), artists = Set<String>()
        for t in pool where picked.count < max && !urns.contains(t.urn) {
            let a = artistKey(t)
            if !a.isEmpty && artists.contains(a) { continue }
            urns.insert(t.urn)
            if !a.isEmpty { artists.insert(a) }
            picked.append(t)
        }
        for t in pool where picked.count < max && !urns.contains(t.urn) {
            urns.insert(t.urn); picked.append(t)
        }
        return picked
    }

    private func interleaveByArtist(_ tracks: [Track]) -> [Track] {
        var remaining = tracks
        var out: [Track] = []
        var last = ""
        while !remaining.isEmpty {
            var idx = remaining.firstIndex { let a = artistKey($0); return a.isEmpty || a != last } ?? 0
            if idx < 0 { idx = 0 }
            let next = remaining.remove(at: idx)
            out.append(next)
            last = artistKey(next)
        }
        return out
    }
}
