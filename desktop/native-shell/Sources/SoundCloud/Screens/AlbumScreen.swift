import SwiftUI

// `pages/AlbumPage.tsx` + `components/album/*`.

// MARK: model (components/album/types.ts)

struct AlbumArtist: Decodable, Hashable {
    var id: String
    var name: String
    var role: String
    var avatarUrl: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? UUID().uuidString
        name = c.str("name") ?? ""
        role = c.str("role") ?? "primary"
        avatarUrl = c.str("avatar_url")
    }
}

struct AlbumDetail: Decodable {
    var id: String
    var title: String
    var type: String?
    var releaseYear: Int?
    var coverUrl: String?
    var primaryArtist: AlbumArtist?
    var artists: [AlbumArtist]
    var entries: [PlaylistTrackEntry]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? ""
        title = c.str("title") ?? ""
        type = c.str("type")
        releaseYear = c.int("release_year")
        coverUrl = c.str("cover_url")
        primaryArtist = c.obj("primary_artist", AlbumArtist.self)
        artists = c.obj("artists", [Lenient<AlbumArtist>].self)?.compactMap(\.value) ?? []
        entries = c.obj("tracks", [Lenient<PlaylistTrackEntry>].self)?.compactMap(\.value) ?? []
    }

    var tracks: [Track] { entries.map(\.track) }
    var playable: [Track] { entries.filter { $0.availability != "wanted" }.map(\.track) }
    var wanted: [Track] { entries.filter { $0.availability == "wanted" }.map(\.track) }
}

/// `useArtistStar` → aura accent (premium artists) or the viewer's accent.
enum AlbumAura {
    static let accents: [String: Color] = [
        "aurora": .rgb(168, 85, 247), "magma": .rgb(255, 85, 0), "cyber": .rgb(6, 182, 212),
        "void": .rgb(212, 212, 220), "sunset": .rgb(251, 113, 133), "forest": .rgb(16, 185, 129),
        "ocean": .rgb(14, 165, 233),
    ]

    struct Star: Decodable {
        var premium: Bool?
        var auraId: String?
        var customHex: String?
        enum CodingKeys: String, CodingKey { case premium, auraId = "aura_id", customHex = "custom_hex" }
    }

    static func resolve(_ s: Star?) -> Color? {
        guard let s, s.premium == true else { return nil }
        guard let id = s.auraId else { return accents["aurora"] }
        if id == "custom", let hex = s.customHex, let c = Color(hex: hex) { return c }
        return accents[id] ?? accents["aurora"]
    }
}

// MARK: AlbumScreen

struct AlbumScreen: View {
    let id: String
    @State private var album: AlbumDetail?
    @State private var failed = false
    @State private var starAura: Color?
    @State private var width: CGFloat = 1000
    @Environment(\.accent) private var accent

    var body: some View {
        Group {
            if let album {
                let aura = starAura ?? accent
                VStack(alignment: .leading, spacing: 32) {
                    AlbumHeroView(album: album)
                    AlbumCastView(artists: album.artists, aura: aura, width: width)
                    AlbumTrackListView(album: album, aura: aura, width: width)
                }
                .frame(maxWidth: 1480, alignment: .topLeading)
                .padding(.horizontal, width >= 768 ? 32 : 16)
                .padding(.top, width >= 768 ? 64 : 40)
                .padding(.bottom, 128)
                .frame(maxWidth: .infinity, alignment: .top)
            } else if failed {
                Text(L("common.error"))
                    .font(.ui(14)).foregroundStyle(Theme.white(0.4))
                    .frame(maxWidth: .infinity, minHeight: 600)
            } else {
                PlaylistSpinner(size: 28, color: Theme.white(0.3))
                    .frame(maxWidth: .infinity, minHeight: 600)
            }
        }
        .playlistWidth($width)
        .task(id: id) {
            album = nil
            failed = false
            starAura = nil
            do {
                let d = try await API.shared.data("GET", "/albums/\(API.enc(id))")
                TrackExtrasIndex.shared.ingest(d)
                let a = try JSONDecoder().decode(AlbumDetail.self, from: d)
                album = a
                if let pid = a.primaryArtist?.id {
                    let s: AlbumAura.Star? = try? await API.shared.get("/artists/\(API.enc(pid))/star")
                    starAura = AlbumAura.resolve(s)
                }
            } catch {
                failed = true
            }
        }
    }
}

// MARK: AlbumHero

/// 253px cover, 24px title, accent artist line, grey meta, Shuffle / Play.
private struct AlbumHeroView: View {
    let album: AlbumDetail
    @State private var width: CGFloat = 900
    @Environment(\.accent) private var accent

    var body: some View {
        let sm = width >= 640
        let kind = (album.type ?? "album").lowercased()
        let kindLabel = L("artist.kind.\(kind)", fallback: kind)
        let total = album.tracks.reduce(0) { $0 + $1.duration }
        let meta = [kindLabel, album.releaseYear.map(String.init), total > 0 ? playlistDur(total) : nil]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " • ")
        var artists: [AlbumArtist] = album.primaryArtist.map { [$0] } ?? []
        artists += album.artists.filter { $0.role != "primary" }

        let layout = sm
            ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 32))
            : AnyLayout(VStackLayout(alignment: .center, spacing: 32))
        return layout {
            ZStack {
                Theme.white(0.06)
                if album.coverUrl != nil { ArtworkImage(url: album.coverUrl, size: "t500x500") { Theme.white(0.06) } }
            }
            .frame(width: 253, height: 253)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.6), radius: 22, y: 18)

            VStack(alignment: sm ? .leading : .center, spacing: 4) {
                VStack(alignment: sm ? .leading : .center, spacing: 0) {
                    Text(album.title)
                        .font(.ui(24, .bold)).tracking(-0.025 * 24)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(sm ? .leading : .center)
                        .textSelection(.enabled)
                    FlowLayout(spacing: 0) {
                        ForEach(Array(artists.enumerated()), id: \.element.id) { i, a in
                            HStack(spacing: 0) {
                                if i > 0 { Text(", ").foregroundStyle(accent) }
                                PlaylistUnderlineLink(text: a.name, color: accent) {
                                    Router.shared.go(.artist(a.id))
                                }
                            }
                        }
                    }
                    .font(.ui(24, .semibold))
                    Text(meta)
                        .font(.ui(12, .semibold)).monospacedDigit()
                        .foregroundStyle(Theme.white(0.45))
                        .padding(.top, 6)
                }
                .padding(.top, sm ? 64 : 0)
                if sm { Spacer(minLength: 0) }
                AlbumPlayButtons(tracks: album.playable)
                    .padding(.top, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: sm ? .infinity : nil, alignment: sm ? .leading : .center)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 32)
        .padding(.top, 56)
        .frame(maxWidth: .infinity, alignment: sm ? .leading : .center)
        .playlistWidth($width)
    }
}

/// `AlbumPlayButton` — circular Shuffle + pill Play, Liquid Glass.
private struct AlbumPlayButtons: View {
    let tracks: [Track]
    @State private var player = PlayerStore.shared

    var body: some View {
        let urns = Set(tracks.map(\.urn))
        let fromAlbum = player.currentTrack.map { urns.contains($0.urn) } ?? false
        let playing = fromAlbum && player.isPlaying
        let empty = tracks.isEmpty
        HStack(spacing: 14) {
            PlaylistLiquidButton(width: 40, disabled: empty, action: {
                let list = tracks.shuffled()
                if let f = list.first { player.play(f, queue: list) }
            }) {
                Icon("Shuffle", size: 16, strokeWidth: 2.2)
            }
            .help(L("playlist.shuffle"))

            PlaylistLiquidButton(horizontalPadding: 36, disabled: empty, action: {
                guard let first = tracks.first else { return }
                if playing { player.pause() }
                else if fromAlbum { player.resume() }
                else { player.play(first, queue: tracks) }
            }) {
                Icon(playing ? "Pause" : "Play", size: 16, filled: true)
                Text(playing ? L("track.pause") : L("track.play"))
            }
        }
    }
}

// MARK: glass panel used by AlbumCast / AlbumTrackList

private struct AlbumPanel: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        let blur = SettingsStore.shared.perfMode != "light"
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    if blur {
                        VisualEffect().clipShape(shape).opacity(0.35)
                        shape.fill(LinearGradient(colors: [Theme.white(0.035), Theme.white(0.015)], startPoint: .top, endPoint: .bottom))
                    } else {
                        shape.fill(Color.rgb(18, 18, 22, 0.85))
                    }
                }
                .shadow(color: .black.opacity(0.30), radius: 40, y: 30)
            }
            .overlay(shape.strokeBorder(Theme.white(0.06), lineWidth: 1))
            .overlay(alignment: .top) {
                Rectangle().fill(Theme.white(0.05)).frame(height: 1).padding(.horizontal, Theme.radius).padding(.top, 1)
            }
    }
}

// MARK: AlbumCast

private struct AlbumCastView: View {
    let artists: [AlbumArtist]
    let aura: Color
    let width: CGFloat

    private static let buckets = ["primary", "featured", "remixer", "producer"]
    private static let labelKey = ["primary": "album.primaryArtist", "featured": "album.featured",
                                   "remixer": "album.remixer", "producer": "album.producer"]

    private var groups: [(role: String, items: [AlbumArtist])] {
        var map: [String: [AlbumArtist]] = [:]
        var order: [String] = []
        for a in artists {
            if map[a.role] == nil { order.append(a.role) }
            map[a.role, default: []].append(a)
        }
        var out: [(String, [AlbumArtist])] = []
        for k in Self.buckets { if let items = map[k], !items.isEmpty { out.append((k, items)) } }
        for k in order where !Self.buckets.contains(k) { if let items = map[k], !items.isEmpty { out.append((k, items)) } }
        return out
    }

    private var columns: Int {
        switch width {
        case 1280...: return 6
        case 1024...: return 5
        case 768...: return 4
        case 640...: return 3
        default: return 2
        }
    }

    var body: some View {
        if !artists.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(aura.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(aura.opacity(0.25)))
                        .frame(width: 32, height: 32)
                        .overlay(Icon("Users", size: 14).foregroundStyle(Theme.white(0.7)))
                    HStack(spacing: 8) {
                        Text(L("album.cast").uppercased()).foregroundStyle(Theme.white(0.6))
                        Text("\(artists.count)").foregroundStyle(Theme.white(0.25))
                    }
                    .font(.ui(11, .bold))
                    .tracking(0.22 * 11)
                }
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(groups, id: \.role) { g in
                        let label = Self.labelKey[g.role].map { L($0) } ?? g.role
                        VStack(alignment: .leading, spacing: 12) {
                            Text("\(label.uppercased()) · \(g.items.count)")
                                .font(.ui(9, .bold)).tracking(0.28 * 9)
                                .foregroundStyle(Theme.white(0.3))
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns),
                                      alignment: .leading, spacing: 12) {
                                ForEach(g.items, id: \.id) { a in
                                    AlbumCastCard(artist: a, roleLabel: label, aura: aura)
                                }
                            }
                        }
                    }
                }
            }
            .modifier(AlbumPanel(padding: width >= 768 ? 28 : 20))
        }
    }
}

private struct AlbumCastCard: View {
    let artist: AlbumArtist
    let roleLabel: String
    let aura: Color
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            ArtworkImage(url: artist.avatarUrl, size: "t200x200") {
                ZStack { Theme.white(0.06); Icon("User", size: 18).foregroundStyle(Theme.white(0.3)) }
            }
            .frame(width: 48, height: 48)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Theme.white(hover ? 0.3 : 0.1), lineWidth: 2))
            .shadow(color: aura.opacity(0.18), radius: 9, y: 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(artist.name)
                    .font(.ui(12, .semibold))
                    .foregroundStyle(hover ? .white : Theme.white(0.9))
                    .lineLimit(1)
                Text(roleLabel.uppercased())
                    .font(.ui(9, .bold)).tracking(0.18 * 9)
                    .foregroundStyle(Theme.white(0.3))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.white(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.06)))
        .scaleEffect(hover ? 1.04 : 1)
        .contentShape(Rectangle())
        .onTapGesture { Router.shared.go(.artist(artist.id)) }
        .onHover { h in withAnimation(.easeInOut(duration: 0.5)) { hover = h } }
    }
}

// MARK: AlbumTrackList

private struct AlbumTrackListView: View {
    let album: AlbumDetail
    let aura: Color
    let width: CGFloat

    var body: some View {
        let available = album.playable
        let wanted = album.entries.filter { $0.availability == "wanted" }.map(\.track)
        let total = available.reduce(0) { $0 + $1.duration }

        if album.entries.isEmpty {
            VStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.white(0.03))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.06)))
                    .frame(width: 64, height: 64)
                    .overlay(Icon("Music", size: 24).foregroundStyle(Theme.white(0.15)))
                Text(L("album.noTracks")).font(.ui(14)).foregroundStyle(Theme.white(0.3))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 96)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        Icon("ListMusic", size: 12)
                        Text(L("album.tracks").uppercased())
                        Text("\(available.count)").foregroundStyle(Theme.white(0.25)).padding(.leading, -4)
                    }
                    .font(.ui(11, .bold)).tracking(0.22 * 11)
                    .foregroundStyle(Theme.white(0.55))
                    Spacer()
                    Text(playlistDur(total))
                        .font(.ui(11, .bold)).tracking(0.18 * 11).monospacedDigit()
                        .foregroundStyle(Theme.white(0.3))
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 16)

                if !available.isEmpty {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(available.enumerated()), id: \.element.urn) { i, t in
                            AlbumTrackRowView(track: t, position: i + 1, queue: available)
                        }
                    }
                }

                if !wanted.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Text(L("album.comingSoon").uppercased())
                                .font(.ui(10, .bold)).tracking(0.22 * 10)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(Capsule().fill(aura.opacity(0.16)))
                                .overlay(Capsule().strokeBorder(aura.opacity(0.3)))
                            Text(fc(wanted.count)).font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.3))
                            Rectangle().fill(Theme.white(0.05)).frame(height: 1)
                        }
                        .padding(.horizontal, 12)
                        LazyVStack(spacing: 4) {
                            ForEach(Array(wanted.enumerated()), id: \.element.urn) { i, t in
                                AlbumWantedRow(track: t, position: available.count + i + 1)
                            }
                        }
                    }
                    .padding(.top, 24)
                }
            }
            .modifier(AlbumPanel(padding: width >= 768 ? 20 : 12))
        }
    }
}

private struct AlbumWantedRow: View {
    let track: Track
    let position: Int

    var body: some View {
        HStack(spacing: 16) {
            Text("\(position)")
                .font(.ui(13, .semibold)).monospacedDigit()
                .foregroundStyle(Theme.white(0.25))
                .frame(width: 40, height: 40)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.white(0.03))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(0.06)))
                .frame(width: 40, height: 40)
                .overlay(Icon("Music", size: 14).foregroundStyle(Theme.white(0.2)))
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).font(.ui(13, .medium)).foregroundStyle(Theme.white(0.55)).lineLimit(1)
                Text(track.artistName).font(.ui(11)).foregroundStyle(Theme.white(0.25)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(track.duration > 0 ? playlistDur(track.duration) : "—")
                .font(.ui(11)).monospacedDigit()
                .foregroundStyle(Theme.white(track.duration > 0 ? 0.25 : 0.15))
                .frame(width: 48, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.white(0.015)))
        .opacity(0.5)
    }
}

/// `AlbumTrackRow` — star, position/play disc, 42px cover, title/artist,
/// hover add-to-playlist, duration; `.liquid-table-row`.
private struct AlbumTrackRowView: View {
    let track: Track
    let position: Int
    let queue: [Track]
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let isThis = player.currentTrack?.urn == track.urn
        let isThisPlaying = isThis && player.isPlaying
        HStack(spacing: 14) {
            PlaylistLikeStar(track: track, rowHover: hover)

            ZStack {
                if isThisPlaying {
                    Circle().fill(accent).frame(width: 28, height: 28)
                        .overlay(Icon("Pause", size: 14, filled: true).foregroundStyle(.white))
                } else {
                    Text("\(position)")
                        .font(.ui(12.5, .medium)).monospacedDigit()
                        .foregroundStyle(Theme.white(0.35))
                        .opacity(hover ? 0 : 1)
                    Circle().fill(Theme.white(0.15)).frame(width: 28, height: 28)
                        .overlay(Icon("Play", size: 14, filled: true).foregroundStyle(.white).offset(x: 1))
                        .opacity(hover ? 1 : 0)
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .onTapGesture(perform: togglePlay)

            ZStack {
                Theme.white(0.04)
                ArtworkImage(url: track.artworkUrl, size: "t200x200") {
                    Icon("Music", size: 14).foregroundStyle(Theme.white(0.2))
                }
            }
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(0.1)))
            .contentShape(Rectangle())
            .onTapGesture(perform: togglePlay)

            TrackTitleArtist(track: track, size: .md, highlight: isThis)

            TrackStatusBadges(meta: track.scdMeta)

            Button { AddToPlaylistDialog.present(tracks: [track]) } label: {
                PlaylistRowIcon(icon: "ListPlus", iconSize: 14, box: 28, radius: 8, color: Theme.white(0.35))
            }
            .buttonStyle(.plain)
            .opacity(hover ? 1 : 0)

            Text(playlistDur(track.duration))
                .font(.ui(12.5)).monospacedDigit()
                .foregroundStyle(Theme.white(0.45))
                .frame(width: 48, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isThis ? Theme.white(0.08) : hover ? Theme.white(0.055) : .clear)
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.white(0.06)).frame(height: 1)
                .padding(.leading, 112).padding(.trailing, 12)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: togglePlay)
        .onHover { h in withAnimation(Theme.ease(0.15)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
    }

    private func togglePlay() {
        if player.currentTrack?.urn == track.urn { player.togglePlay() } else { player.play(track, queue: queue) }
    }
}
