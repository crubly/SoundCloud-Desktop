import SwiftUI

// `components/user/UserTabs.tsx` (TabWrapper, Popular/Tracks/Playlists/Likes/
// Search*/Connections tabs) + `ThemedTrackRow.tsx`.

/// Per-track fields the shared model drops (`sharing`, `favoritings_count`).
struct RowExtras: Decodable {
    var urn: String?
    var sharing: String?
    var favoritings: Int?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        urn = c.str("urn")
        sharing = c.str("sharing")
        favoritings = c.int("favoritings_count")
    }
}

/// `usePagedQuery` — limit/page, has_more, optional maxPages, urn dedupe.
@MainActor
@Observable
final class UserPagedModel<T: Decodable & Identifiable> where T.ID == String {
    var items: [T] = []
    var extras: [String: RowExtras] = [:]
    var isLoading = true
    var isFetchingNext = false
    @ObservationIgnored private var page = 0
    @ObservationIgnored private var hasMore = false
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var makeURL: (Int) -> String = { _ in "" }
    @ObservationIgnored private var maxPages: Int?
    @ObservationIgnored private var pagesLoaded = 0

    private struct P: Decodable {
        var collection: [Lenient<T>]?
        var page: Int?
        var hasMore: Bool?
        var nextHref: String?
        enum CodingKeys: String, CodingKey { case collection, page, hasMore = "has_more", nextHref = "next_href" }
    }
    private struct PX: Decodable { var collection: [Lenient<RowExtras>]? }

    func start(key: String, maxPages: Int? = nil, url: @escaping (Int) -> String) async {
        guard key != self.key else { return }
        self.key = key
        makeURL = url
        self.maxPages = maxPages
        items = []; extras = [:]; isLoading = true; page = 0; hasMore = false; pagesLoaded = 0
        await fetch(key, 0)
        if self.key == key { isLoading = false }
    }

    func next() {
        guard hasMore, !isFetchingNext, !isLoading else { return }
        if let m = maxPages, pagesLoaded >= m { return }
        isFetchingNext = true
        let k = key, p = page + 1
        Task {
            await fetch(k, p)
            isFetchingNext = false
        }
    }

    private func fetch(_ k: String, _ p: Int) async {
        guard let d = try? await API.shared.data("GET", makeURL(p)), key == k else { return }
        TrackExtrasIndex.shared.ingest(d)
        let r = try? JSONDecoder().decode(P.self, from: d)
        let x = try? JSONDecoder().decode(PX.self, from: d)
        for e in (x?.collection ?? []).compactMap(\.value) { if let u = e.urn { extras[u] = e } }
        let seen = Set(items.map(\.id))
        items += (r?.collection ?? []).compactMap(\.value).filter { !seen.contains($0.id) }
        page = r?.page ?? p
        hasMore = r?.hasMore ?? (r?.nextHref != nil)
        pagesLoaded += 1
    }
}

/// `useUserPopularTracks` — every page (100/page, ≤30), sorted by plays.
@MainActor
@Observable
final class UserPopularModel {
    var items: [Track] = []
    var extras: [String: RowExtras] = [:]
    var isLoading = true
    @ObservationIgnored private var key = ""

    private struct P: Decodable {
        var collection: [Lenient<Track>]?
        var hasMore: Bool?
        enum CodingKeys: String, CodingKey { case collection, hasMore = "has_more" }
    }
    private struct PX: Decodable { var collection: [Lenient<RowExtras>]? }

    func load(_ urn: String) async {
        guard urn != key else { return }
        key = urn
        items = []; extras = [:]; isLoading = true
        var all: [Track] = []
        var seen = Set<String>()
        var page = 1
        while true {
            guard let d = try? await API.shared.data("GET", "/users/\(API.enc(urn))/tracks?limit=100&page=\(page)"),
                  key == urn else { break }
            TrackExtrasIndex.shared.ingest(d)
            let r = try? JSONDecoder().decode(P.self, from: d)
            for e in ((try? JSONDecoder().decode(PX.self, from: d))?.collection ?? []).compactMap(\.value) {
                if let u = e.urn { extras[u] = e }
            }
            var added = 0
            for t in (r?.collection ?? []).compactMap(\.value) where seen.insert(t.urn).inserted {
                all.append(t); added += 1
            }
            if r?.hasMore != true || added == 0 || page >= 30 { break }
            page += 1
        }
        guard key == urn else { return }
        items = all.sorted { ($0.playbackCount ?? 0) > ($1.playbackCount ?? 0) }
        isLoading = false
    }
}

struct UserTabContent: View {
    let urn: String
    let tab: UserTab
    let query: String

    var body: some View {
        let searching = !query.isEmpty && tab.searchable
        Group {
            if searching && (tab == .tracks || tab == .popular) {
                UserTrackListTab(key: "search-t|\(urn)|\(query)", maxPages: 10, emptyText: L("user.search.empty")) { p in
                    "/search/db/tracks?limit=20&page=\(p)&q=\(API.enc(query))&user_urn=\(API.enc(urn))"
                }
            } else if searching && tab == .playlists {
                UserPlaylistsGridTab(key: "search-p|\(urn)|\(query)", maxPages: 10, emptyText: L("user.search.empty")) { p in
                    "/search/db/playlists?limit=20&page=\(p)&q=\(API.enc(query))&user_urn=\(API.enc(urn))"
                }
            } else {
                switch tab {
                case .popular: UserPopularTab(urn: urn)
                case .tracks:
                    UserTrackListTab(key: "tracks|\(urn)") { p in "/users/\(API.enc(urn))/tracks?limit=30&page=\(p)" }
                case .playlists:
                    UserPlaylistsGridTab(key: "playlists|\(urn)") { p in "/users/\(API.enc(urn))/playlists?limit=30&page=\(p)" }
                case .likes:
                    UserTrackListTab(key: "likes|\(urn)") { p in "/users/\(API.enc(urn))/likes/tracks?limit=30&page=\(p)" }
                case .followers:
                    UserConnectionsTab(key: "followers|\(urn)", emptyText: L("user.noFollowers")) { p in
                        "/users/\(API.enc(urn))/followers?limit=30&page=\(p)"
                    }
                case .following:
                    UserConnectionsTab(key: "followings|\(urn)", emptyText: L("user.noFollowings")) { p in
                        "/users/\(API.enc(urn))/followings?limit=30&page=\(p)"
                    }
                }
            }
        }
        .id("\(tab.rawValue)|\(searching ? query : "")")
    }
}

/// `TabWrapper` — min-h 420, spinner / empty tile / fade-in content.
struct UserTabWrapper<Content: View>: View {
    let isLoading: Bool
    let isEmpty: Bool
    var emptyText: String?
    @ViewBuilder var content: () -> Content
    @State private var shown = false

    var body: some View {
        VStack(spacing: 0) {
            if isLoading {
                TrackSpinner(size: 28, opacity: 0.2).frame(maxWidth: .infinity).padding(.vertical, 96)
            } else if isEmpty {
                VStack(spacing: 16) {
                    Icon("Music", size: 24).foregroundStyle(Theme.white(0.15))
                        .frame(width: 64, height: 64)
                        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.03)))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 0.5))
                    Text(emptyText ?? L("common.empty")).font(.ui(14)).foregroundStyle(Theme.white(0.3))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 96)
            } else {
                content()
                    .opacity(shown ? 1 : 0)
                    .onAppear { withAnimation(.easeOut(duration: 0.5)) { shown = true } }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 420, alignment: .top)
    }
}

/// Infinite-scroll sentinel (h-16) with spinner.
struct UserSentinel: View {
    let fetching: Bool
    let onVisible: () -> Void
    var body: some View {
        HStack { if fetching { TrackSpinner(size: 20, opacity: 0.2) } }
            .frame(maxWidth: .infinity).frame(height: 64)
            .onAppear(perform: onVisible)
    }
}

private struct UserPopularTab: View {
    let urn: String
    @State private var model = UserPopularModel()
    var body: some View {
        UserTabWrapper(isLoading: model.isLoading, isEmpty: model.items.isEmpty) {
            LazyVStack(spacing: 4) {
                ForEach(Array(model.items.enumerated()), id: \.element.urn) { i, t in
                    ThemedTrackRow(track: t, index: i, queue: model.items, extras: model.extras[t.urn])
                }
            }
        }
        .task(id: urn) { await model.load(urn) }
    }
}

struct UserTrackListTab: View {
    let key: String
    var maxPages: Int?
    var emptyText: String?
    let url: (Int) -> String
    @State private var model = UserPagedModel<Track>()

    var body: some View {
        UserTabWrapper(isLoading: model.isLoading, isEmpty: model.items.isEmpty, emptyText: emptyText) {
            LazyVStack(spacing: 4) {
                ForEach(Array(model.items.enumerated()), id: \.element.urn) { i, t in
                    ThemedTrackRow(track: t, index: i, queue: model.items, extras: model.extras[t.urn])
                }
            }
            UserSentinel(fetching: model.isFetchingNext) { model.next() }
        }
        .task(id: key) { await model.start(key: key, maxPages: maxPages, url: url) }
    }
}

struct UserPlaylistsGridTab: View {
    let key: String
    var maxPages: Int?
    var emptyText: String?
    let url: (Int) -> String
    @State private var model = UserPagedModel<Playlist>()

    var body: some View {
        UserTabWrapper(isLoading: model.isLoading, isEmpty: model.items.isEmpty, emptyText: emptyText) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 28, alignment: .top)], spacing: 28) {
                ForEach(model.items) { p in
                    PlaylistCard(playlist: p, showPlayback: true, sharing: model.extras[p.urn]?.sharing)
                }
            }
            UserSentinel(fetching: model.isFetchingNext) { model.next() }
        }
        .task(id: key) { await model.start(key: key, maxPages: maxPages, url: url) }
    }
}

private struct UserConnectionsTab: View {
    let key: String
    let emptyText: String
    let url: (Int) -> String
    @State private var model = UserPagedModel<UserLite>()

    var body: some View {
        UserTabWrapper(isLoading: model.isLoading, isEmpty: model.items.isEmpty, emptyText: emptyText) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 20, alignment: .top)], spacing: 20) {
                ForEach(model.items) { UserConnectionCard(user: $0).frame(height: 220) }
            }
            UserSentinel(fetching: model.isFetchingNext) { model.next() }
        }
        .task(id: key) { await model.start(key: key, url: url) }
    }
}

/// Follower card — p-6 rounded-3xl glass, 80px avatar ring-2, name + FOLLOWERS.
struct UserConnectionCard: View {
    let user: UserLite
    @State private var hover = false
    @State private var settings = SettingsStore.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        let blur = settings.perfMode != "light"
        Button { Router.shared.go(.user(user.urn)) } label: {
            VStack(spacing: 12) {
                UserAvatar(url: user.avatarUrl, size: 80)
                    .overlay(Circle().strokeBorder(Theme.white(hover ? 0.3 : 0.1), lineWidth: 2))
                VStack(spacing: 4) {
                    Text(user.username).font(.ui(13, .semibold)).foregroundStyle(hover ? .white : Theme.white(0.9)).lineLimit(1)
                    if let f = user.followersCount {
                        Text("\(fc(f)) \(L("user.followers"))".uppercased())
                            .font(.ui(10, .semibold)).tracking(1).monospacedDigit()
                            .foregroundStyle(Theme.white(0.3)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    if blur { VisualEffect().clipShape(shape) }
                    shape.fill(blur ? Theme.white(0.03) : Color.rgb(24, 24, 28, 0.85))
                }
            }
            .overlay(shape.strokeBorder(Theme.white(0.06), lineWidth: 0.5))
            .contentShape(shape)
            .scaleEffect(hover ? 1.02 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.5)) { hover = h } }
    }
}

/// `ui/Avatar` — default silhouette for missing/default avatars.
struct UserAvatar: View {
    let url: String?
    let size: CGFloat
    var body: some View {
        Group {
            if let url, !url.contains("default_avatar") {
                ArtworkImage(url, size: "t200x200")
            } else {
                ZStack {
                    Theme.white(0.08)
                    Image(systemName: "person.fill").font(.system(size: size * 0.4)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// `ThemedTrackRow` — like · index/play · 42px cover · title/artist · badges ·
/// plays/likes · add-to-playlist · duration; hairline from x=112.
struct ThemedTrackRow: View {
    let track: Track
    let index: Int
    let queue: [Track]
    var extras: RowExtras?
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var addHover = false
    @State private var width: CGFloat = 900
    @Environment(\.accent) private var accent

    var body: some View {
        let isThis = player.currentTrack?.urn == track.urn
        let playing = isThis && player.isPlaying
        let wide = width >= 600
        HStack(spacing: 14) {
            LikeButton(track: track, rowHover: hover)
                .opacity(LikesStore.shared.isLiked(track.urn) || hover ? 1 : 0)

            ZStack {
                if playing {
                    Circle().fill(accent).frame(width: 28, height: 28)
                        .overlay(Icon("Pause", size: 14, filled: true).foregroundStyle(.white))
                } else {
                    Text("\(index + 1)").font(.ui(12, .medium)).monospacedDigit().foregroundStyle(Theme.white(0.3))
                        .opacity(hover ? 0 : 1)
                    Circle().fill(Theme.white(0.15)).frame(width: 28, height: 28)
                        .overlay(Icon("Play", size: 14, filled: true).foregroundStyle(.white))
                        .opacity(hover ? 1 : 0)
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)

            ZStack(alignment: .topLeading) {
                if track.artworkUrl != nil {
                    ArtworkImage(track.artworkUrl, size: "t200x200")
                } else {
                    ZStack { Theme.white(0.04); Icon("Music", size: 16).foregroundStyle(Theme.white(0.2)) }
                }
                if extras?.sharing == "private" {
                    Icon("Lock", size: 9).foregroundStyle(Color(hex: "#fcd34d")!.opacity(0.9))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                        .padding(2)
                        .help(L("sharing.private"))
                }
            }
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(0.1), lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)

            TrackTitleArtist(track: track, size: .md, highlight: isThis)

            if wide {
                TrackStatusBadges(meta: track.scdMeta)
                HStack(spacing: 20) {
                    if let pc = track.playbackCount {
                        HStack(spacing: 6) { Icon("Headphones", size: 11); Text(fc(pc)) }
                            .frame(width: 64, alignment: .leading)
                    }
                    if let lc = extras?.favoritings ?? track.likesCount {
                        HStack(spacing: 6) { Icon("Heart", size: 11); Text(fc(lc)) }
                            .frame(width: 56, alignment: .leading)
                    }
                }
                .font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.35))
                .padding(.trailing, 8)
            }

            Button { AddToPlaylistDialog.present(tracks: [track]) } label: {
                Icon("ListPlus", size: 14)
                    .foregroundStyle(addHover ? .white : Theme.white(0.35))
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(addHover ? Theme.white(0.08) : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hover ? 1 : 0)
            .onHover { addHover = $0 }

            Text(trackDur(track.duration)).font(.ui(12.5)).monospacedDigit().foregroundStyle(Theme.white(0.45))
                .frame(width: 48, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(height: 68)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(isThis ? Theme.white(0.08) : hover ? Theme.white(0.055) : .clear))
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 112, height: 1)
                Rectangle().fill(Theme.white(0.06)).frame(height: 1)
                Color.clear.frame(width: 12, height: 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: toggle)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
    }

    private func toggle() {
        if player.currentTrack?.urn == track.urn { player.togglePlay() } else { player.play(track, queue: queue) }
    }
}
