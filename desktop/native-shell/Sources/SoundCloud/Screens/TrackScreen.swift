import AppKit
import SwiftUI

struct Comment: Decodable, Identifiable, Hashable {
    var id: String
    var body: String
    var timestamp: Int?
    var createdAt: String?
    var user: UserLite?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? c.str("urn") ?? UUID().uuidString
        body = c.str("body") ?? ""
        timestamp = c.int("timestamp")
        createdAt = c.str("created_at")
        user = c.obj("user", UserLite.self)
    }
}

/// `fc()` from lib/formatters — always one decimal: 2.0K / 1.3M.
func fc(_ n: Int?) -> String {
    guard let n, n != 0 else { return "0" }
    if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
    if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
    return "\(n)"
}

/// `ago()` from lib/formatters.
func ago(_ iso: String?) -> String { lyricsAgo(iso) }

/// `durLong(ms)` — h:mm:ss / m:ss.
func durLong(_ ms: Int) -> String {
    let total = max(0, ms / 1000)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    if h > 0 { return "\(h):" + String(format: "%02d:%02d", m, s) }
    return "\(m):" + String(format: "%02d", s)
}

extension Catalog {
    nonisolated static func scDateNonIsolated(_ s: String?) -> Date {
        guard let s else { return .distantPast }
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy/MM/dd HH:mm:ss Z"
        return df.date(from: s) ?? .distantPast
    }
}

/// `dateFormatted()` — toLocaleDateString({year:'numeric', month:'short', day:'numeric'}).
func dateFormatted(_ s: String?) -> String {
    let d = Catalog.scDateNonIsolated(s)
    guard d != .distantPast else { return "" }
    let f = DateFormatter()
    f.locale = Locale(identifier: Localizer.shared.language)
    f.setLocalizedDateFormatFromTemplate("yMMMd")
    return f.string(from: d)
}

/// Raw fields of the `/tracks/{urn}` payload the shared `Track` model drops.
struct TrackPageExtras: Decodable, Hashable {
    var duration: Int?
    var fullDuration: Int?
    var releaseYear: Int?
    var releaseDate: String?
    var favoritingsCount: Int?
    var isrc: String?
    var sharing: String?
    var userFavorite: Bool?
    var access: String?
    var albumYear: Int?
    var primaryAvatar: String?
    var primaryId: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        duration = c.int("duration")
        fullDuration = c.int("full_duration")
        releaseYear = c.int("release_year")
        releaseDate = c.str("release_date")
        favoritingsCount = c.int("favoritings_count")
        sharing = c.str("sharing")
        userFavorite = c.bool("user_favorite")
        access = c.str("access")
        if let pm = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("publisher_metadata")) {
            isrc = pm.str("isrc")
        }
        if let en = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("enrichment")),
           let al = try? en.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("album")) {
            albumYear = al.int("year")
        }
        if let en = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("enrichment")),
           let pa = try? en.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("primary_artist")) {
            primaryAvatar = pa.str("avatar_url")
            primaryId = pa.str("id")
        }
    }

    static func empty(duration: Int) -> TrackPageExtras {
        TrackPageExtras(duration: duration, fullDuration: duration)
    }

    init(duration: Int? = nil, fullDuration: Int? = nil) {
        self.duration = duration
        self.fullDuration = fullDuration
    }

    /// Playable duration (`track.duration`); the shared model keeps full_duration.
    func playable(_ t: Track) -> Int { duration ?? t.duration }
    /// `track.full_duration ?? track.duration`
    func full(_ t: Track) -> Int { fullDuration ?? duration ?? t.duration }
    func likes(_ t: Track) -> Int? { favoritingsCount ?? t.likesCount }
}

/// `pages/TrackPage.tsx` — back button, RoomHero, LinerNotes,
/// SoundWaveSimilarBlock, then RoomVoices + RoomSleeve grid.
struct TrackScreen: View {
    let urn: String
    @State private var track: Track?
    @State private var extras: TrackPageExtras?
    @State private var failed = false
    @State private var voices = TrackCommentsModel()
    @State private var related: [Track] = []
    @State private var relatedLoading = true
    @State private var favoriters: [UserLite] = []
    @State private var player = PlayerStore.shared
    @State private var likes = LikesStore.shared
    @State private var auth = AuthStore.shared
    @State private var width: CGFloat = 1000

    var body: some View {
        Group {
            if let t = track, let ex = extras {
                content(t, ex)
            } else if failed {
                errorState
            } else {
                VStack(alignment: .leading, spacing: 0) { TrackHeroSkeleton() }
                    .modifier(TrackPagePadding(width: width))
            }
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
        .debugScroll()
        .task(id: urn) { await load() }
    }

    @ViewBuilder
    private func content(_ t: Track, _ ex: TrackPageExtras) -> some View {
        let isThis = player.currentTrack?.urn == t.urn
        let isOwner = auth.user?.urn != nil && t.user?.urn == auth.user?.urn
        VStack(alignment: .leading, spacing: 28) {
            HStack {
                TrackBackButton()
                Spacer()
            }
            TrackRoomHero(
                track: t, extras: ex, isThis: isThis, isThisPlaying: isThis && player.isPlaying,
                isOwner: isOwner, comments: voices.comments,
                onPlay: { togglePlay(t) }, onSeek: { seekTo(t, $0) })
            TrackLinerNotes(track: t, extras: ex)
            TrackSimilarBlock(trackUrn: t.urn)
            let voicesView = TrackRoomVoices(
                trackUrn: t.urn, commentCount: t.commentCount, model: voices,
                isCurrent: isThis, onSeek: { seekTo(t, $0) })
            let sleeve = TrackRoomSleeve(
                track: t, total: ex.likes(t) ?? favoriters.count, favoriters: favoriters,
                related: related, relatedLoading: relatedLoading)
            if scViewportWidth() >= 1024 && width > 0 {
                HStack(alignment: .top, spacing: 32) {
                    voicesView.frame(maxWidth: .infinity, alignment: .topLeading)
                    sleeve.frame(width: 340)
                }
            } else {
                VStack(alignment: .leading, spacing: 24) { voicesView; sleeve }
            }
        }
        .modifier(TrackPagePadding(width: width))
    }

    private var errorState: some View {
        VStack(spacing: 16) {
            Icon("Loader2", size: 22).foregroundStyle(Theme.white(0.45))
            Text(L("track.loadError")).font(.ui(14)).foregroundStyle(Theme.white(0.4))
            HStack(spacing: 8) {
                TrackPillButton(icon: "ChevronLeft", label: L("search.back"), danger: false) { Router.shared.back() }
                if likes.isLiked(urn) {
                    TrackPillButton(icon: "Star", label: L("track.unlike", fallback: "Remove from Favorites"), danger: true) {
                        if let t = likes.tracks.first(where: { $0.urn == urn }) { likes.set(t, liked: false) }
                        Task { _ = try? await API.shared.send("DELETE", "/likes/tracks/\(API.enc(urn))") }
                        Router.shared.back()
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, minHeight: 500)
    }

    private func load() async {
        track = nil; extras = nil; failed = false
        related = []; relatedLoading = true; favoriters = []
        if urn.hasPrefix(SearchTrackFactory.ytPrefix) {
            let ytId = String(urn.dropFirst(SearchTrackFactory.ytPrefix.count))
            let cached = player.currentTrack?.urn == urn
                ? player.currentTrack
                : (player.queue.first(where: { $0.urn == urn }) ?? likes.tracks.first(where: { $0.urn == urn }))
            if let cached {
                track = cached
                extras = TrackPageExtras.empty(duration: cached.duration)
                relatedLoading = false
                return
            }
            do {
                let meta: SearchYTItem = try await CoreBridge.shared.invoke(
                    "yt_resolve",
                    ["url": "https://www.youtube.com/watch?v=\(ytId)"]
                )
                if let built = SearchTrackFactory.youtube(meta) {
                    track = built
                    extras = TrackPageExtras.empty(duration: built.duration)
                    relatedLoading = false
                    return
                }
            } catch {}
            failed = true
            relatedLoading = false
            return
        }
        let e = API.enc(urn)
        do {
            let data = try await API.shared.data("GET", "/tracks/\(e)")
            TrackExtrasIndex.shared.ingest(data)
            let t = try JSONDecoder().decode(Track.self, from: data)
            let ex = try JSONDecoder().decode(TrackPageExtras.self, from: data)
            if ex.userFavorite == true, !likes.isLiked(t.urn) { likes.set(t, liked: true) }
            track = t; extras = ex
        } catch {
            failed = true
            return
        }
        Task { await voices.load(urn) }
        async let r: Data? = try? API.shared.data("GET", "/tracks/\(e)/related?limit=10")
        async let f: Page<UserLite>? = try? API.shared.get("/tracks/\(e)/favoriters?limit=12&page=0")
        let (rr, ff) = await (r, f)
        if let rr {
            TrackExtrasIndex.shared.ingest(rr)
            related = (try? JSONDecoder().decode(Page<Track>.self, from: rr))?.collection
                ?? (try? JSONDecoder().decode([Lenient<Track>].self, from: rr))?.compactMap(\.value) ?? []
        }
        relatedLoading = false
        favoriters = ff?.collection ?? []
    }

    private func togglePlay(_ t: Track) {
        if player.currentTrack?.urn == t.urn { player.togglePlay() } else { player.play(t, queue: [t]) }
    }

    private func seekTo(_ t: Track, _ secs: Double) {
        if player.currentTrack?.urn == t.urn { player.seek(secs) } else { player.play(t, queue: [t]) }
    }
}

/// CSS `vw` — the main window's width (Tailwind breakpoints are viewport-based).
@MainActor
func scViewportWidth() -> CGFloat {
    NSApp.windows.first { $0.contentView != nil && $0.frame.width > 600 && !($0 is NSPanel) }?.frame.width ?? 1240
}

/// `max-w-[1320px] mx-auto px-4 md:px-8 pt-5 pb-10`
struct TrackPagePadding: ViewModifier {
    let width: CGFloat
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: 1320, alignment: .leading)
            .padding(.horizontal, width >= 768 ? 32 : 16)
            .padding(.top, 20)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity)
    }
}

/// `w-9 h-9 rounded-lg text-white/60 hover:text-white hover:bg-white/[0.08]` + ChevronLeft 18.
struct TrackBackButton: View {
    @State private var hover = false
    var body: some View {
        Button { Router.shared.back() } label: {
            Icon("ChevronLeft", size: 18)
                .foregroundStyle(hover ? .white : Theme.white(0.6))
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.white(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(L("search.back"))
    }
}

/// Error-state pill buttons (h-9 rounded-full, 0.5px border).
private struct TrackPillButton: View {
    let icon: String
    let label: String
    let danger: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Icon(icon, size: danger ? 13 : 14, filled: danger)
                Text(label).font(.ui(12, danger ? .medium : .regular))
            }
            .padding(.leading, danger ? 16 : 10).padding(.trailing, 16)
            .frame(height: 36)
            .foregroundStyle(danger ? Color(hex: hover ? "#fecaca" : "#fca5a5")! : (hover ? .white : Theme.white(0.7)))
            .background(Capsule().fill(danger ? Color.rgb(239, 68, 68, 0.12) : Theme.white(0.05)))
            .overlay(Capsule().strokeBorder(danger ? Color.rgb(239, 68, 68, 0.28) : Theme.white(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// `HeroSkeleton`
private struct TrackHeroSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            HStack(alignment: .top, spacing: 32) {
                RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.white(0.04)).frame(width: 220, height: 220).shimmer()
                VStack(alignment: .leading, spacing: 16) {
                    Capsule().fill(Theme.white(0.04)).frame(width: 160, height: 16).shimmer()
                    RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.white(0.04)).frame(height: 48).frame(maxWidth: 520).shimmer()
                    Capsule().fill(Theme.white(0.04)).frame(width: 192, height: 20).shimmer()
                    Capsule().fill(Theme.white(0.04)).frame(width: 256, height: 44).shimmer().padding(.top, 24)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.white(0.04)).frame(height: 96).shimmer()
        }
        .padding(32)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color(hex: "#151517")!))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07)))
    }
}

extension Notification.Name {
    static let openLyrics = Notification.Name("sc.openLyrics")
}

/// Skeleton shimmer (`.skeleton-shimmer`).
struct Shimmer: ViewModifier {
    @State private var phase: CGFloat = -1
    func body(content: Content) -> some View {
        content.overlay(
            GeometryReader { g in
                LinearGradient(colors: [.clear, Theme.white(0.05), .clear], startPoint: .leading, endPoint: .trailing)
                    .offset(x: phase * g.size.width)
            }
            .onAppear { withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { phase = 1 } }
        )
        .clipped()
    }
}

extension View {
    func shimmer() -> some View { modifier(Shimmer()) }

    /// Dev aid for snapshot verification: `SC_DEBUG_SCROLL=700` shifts the page up.
    @ViewBuilder
    func debugScroll() -> some View {
        if let s = ProcessInfo.processInfo.environment["SC_DEBUG_SCROLL"].flatMap(Double.init) {
            self.offset(y: -s)
        } else {
            self
        }
    }
}

/// `useTrackComments` (limit 20, infinite) + `usePostComment`.
@MainActor
@Observable
final class TrackCommentsModel {
    var comments: [Comment] = []
    var loading = true
    var fetchingMore = false
    var posting = false
    @ObservationIgnored private var urn = ""
    @ObservationIgnored private var page = 0
    @ObservationIgnored private var hasMore = false

    private struct P: Decodable {
        var collection: [Lenient<Comment>]?
        var page: Int?
        var hasMore: Bool?
        var nextHref: String?
        enum CodingKeys: String, CodingKey { case collection, page, hasMore = "has_more", nextHref = "next_href" }
    }

    func load(_ urn: String) async {
        self.urn = urn
        comments = []; loading = true; page = 1; hasMore = false
        await fetch(urn, page: 1)
        if self.urn == urn { loading = false }
    }

    func more() {
        guard hasMore, !fetchingMore, !loading else { return }
        fetchingMore = true
        let u = urn, p = page + 1
        Task {
            await fetch(u, page: p)
            fetchingMore = false
        }
    }

    private func fetch(_ urn: String, page p: Int) async {
        guard let r: P = try? await API.shared.get("/tracks/\(API.enc(urn))/comments?limit=20&page=\(p)"),
              self.urn == urn else { return }
        let items = (r.collection ?? []).compactMap(\.value)
        let seen = Set(comments.map(\.id))
        comments += items.filter { !seen.contains($0.id) }
        page = r.page ?? p
        hasMore = r.hasMore ?? (r.nextHref != nil)
    }

    func post(_ body: String, timestamp: Int?) {
        let u = urn
        posting = true
        Task {
            defer { posting = false }
            let payload: [String: Any] = ["comment": ["body": body, "timestamp": timestamp ?? 0]]
            guard (try? await API.shared.send("POST", "/tracks/\(API.enc(u))/comments", body: payload)) != nil,
                  self.urn == u else { return }
            await load(u)
        }
    }
}
