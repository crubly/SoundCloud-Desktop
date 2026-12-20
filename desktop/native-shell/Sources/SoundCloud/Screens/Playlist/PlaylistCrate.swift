import SwiftUI

// Ports of the "crate" pieces from components/playlist/ that PlaylistPage.tsx
// currently does not mount (CrateStack, CrateLedger, SetRibbon,
// usePlaylistAura). Kept 1:1 so they can be dropped into the hero.

// MARK: genre helpers (components/search/utils.ts)

enum PlaylistGenre {
    static let fixed: [String: String] = [
        "lofi": "#8b9dc3", "house": "#ff7a59", "phonk": "#c026d3", "ambient": "#5eead4",
        "rnb": "#f0abfc", "trap": "#fb7185", "jazz": "#fbbf24", "techno": "#60a5fa",
        "indie": "#a3e635", "soul": "#fca5a5", "dnb": "#34d399", "hyperpop": "#e879f9",
    ]
    static let hot = ["phonk", "trap", "festival", "house", "techno", "dnb", "drum", "hardstyle",
                      "hyperpop", "rave", "edm", "dubstep", "bass", "hardcore"]
    static let cold = ["ambient", "lofi", "lo-fi", "chill", "sad", "piano", "acoustic", "soul", "jazz",
                       "classical", "sleep", "study", "downtempo", "r&b", "rnb", "slow"]

    /// Deterministic color per genre label; nil genre → accent.
    static func color(_ name: String?, accent: Color) -> Color {
        if let n = name?.lowercased(), let hex = fixed[n] { return Color(hex: hex)! }
        guard let name, !name.isEmpty else { return accent }
        var hash: Int32 = 0
        for u in name.utf16 { hash = hash &* 31 &+ Int32(u) }
        let hue = Double(abs(Int(hash)) % 360) / 360
        return hsl(hue, 0.70, 0.62)
    }

    static func energy(_ name: String?) -> Double {
        let n = name?.lowercased() ?? ""
        if hot.contains(where: { n.contains($0) }) { return 0.85 }
        if cold.contains(where: { n.contains($0) }) { return 0.2 }
        return 0.5
    }

    static func hsl(_ h: Double, _ s: Double, _ l: Double) -> Color {
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h * 6).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let (r, g, b): (Double, Double, Double)
        switch Int(h * 6) % 6 {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return Color(.sRGB, red: r + m, green: g + m, blue: b + m)
    }

    struct Share { var genre: String; var share: Double }

    static func top(_ tracks: [Track], _ n: Int, fallback: String?) -> [Share] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        var with = 0
        for t in tracks {
            guard let g = t.genre?.trimmingCharacters(in: .whitespaces), !g.isEmpty else { continue }
            if counts[g] == nil { order.append(g) }
            counts[g, default: 0] += 1
            with += 1
        }
        if counts.isEmpty, let f = fallback?.trimmingCharacters(in: .whitespaces), !f.isEmpty {
            counts[f] = 1; order = [f]; with = 1
        }
        return order.sorted { counts[$0]! > counts[$1]! }.prefix(n)
            .map { Share(genre: $0, share: with > 0 ? Double(counts[$0]!) / Double(with) : 0) }
    }
}

/// `usePlaylistAura` — dominant-genre glow; falls back to the viewer accent.
struct PlaylistAura {
    var tint: [Color]
    var energy: Double
    var accent: Color
    var accentGlow: Color

    static func from(_ tracks: [Track], fallbackGenre: String?, viewerAccent: Color) -> PlaylistAura {
        let top = PlaylistGenre.top(tracks, 3, fallback: fallbackGenre)
        guard let first = top.first else {
            return PlaylistAura(tint: [], energy: 0.5, accent: viewerAccent, accentGlow: viewerAccent.opacity(0.32))
        }
        let dom = PlaylistGenre.color(first.genre, accent: viewerAccent)
        let energies = top.prefix(4).map { PlaylistGenre.energy($0.genre) }
        return PlaylistAura(
            tint: top.map { PlaylistGenre.color($0.genre, accent: viewerAccent) },
            energy: energies.reduce(0, +) / Double(energies.count),
            accent: dom,
            accentGlow: dom.opacity(0.32)
        )
    }
}

// MARK: CrateStack

/// Fanned stack of the playlist's real track artworks; click = play.
struct PlaylistCrateStack: View {
    let playlist: Playlist
    let tracks: [Track]
    let isPlaying: Bool
    let trackCount: Int
    let onPlay: () -> Void

    @State private var hover = false
    @State private var dealt = false
    @State private var width: CGFloat = 800

    private struct Fan { let rot: Double; let x: CGFloat; let y: CGFloat; let s: CGFloat }
    private static let fan: [Fan] = [
        .init(rot: 0, x: 0, y: 0, s: 1),
        .init(rot: 6, x: 17, y: 7, s: 0.965),
        .init(rot: -7, x: -17, y: 9, s: 0.95),
        .init(rot: 11, x: 31, y: 15, s: 0.93),
        .init(rot: -12, x: -31, y: 17, s: 0.91),
    ]

    private var covers: [String] {
        let perf = SettingsStore.shared.perfMode
        let max = perf == "light" ? 1 : perf == "medium" ? 3 : 5
        var seen = Set<String>(), out: [String] = []
        for u in [playlist.artworkUrl] + tracks.prefix(64).map(\.artworkUrl) {
            guard out.count < max else { break }
            if let u, seen.insert(u).inserted { out.append(u) }
        }
        return out
    }

    var body: some View {
        let side: CGFloat = 200
        let list = covers
        let idle = SettingsStore.shared.perfMode != "light"
        ZStack {
            if list.isEmpty {
                RoundedRectangle(cornerRadius: 27.2, style: .continuous)
                    .fill(Theme.white(0.04))
                    .overlay(sleeveHighlight)
                    .shadow(color: .black.opacity(0.5), radius: 25, y: 24)
                    .overlay(Icon("ListMusic", size: 56).foregroundStyle(Theme.white(0.15)))
            }
            ForEach(Array(list.enumerated().reversed()), id: \.element) { i, url in
                let f = Self.fan[min(i, Self.fan.count - 1)]
                let front = i == 0
                ZStack {
                    ArtworkImage(url: url, size: "t200x200") { Theme.white(0.04) }
                        .scaleEffect(front && hover ? 1.05 : 1)
                        .animation(.easeOut(duration: 0.7), value: hover)
                    if front {
                        Color.black.opacity(isPlaying ? 0.25 : (hover ? 0.30 : 0))
                        Circle().fill(.white).frame(width: 56, height: 56)
                            .overlay(Icon(isPlaying ? "Pause" : "Play", size: 22, filled: true)
                                .foregroundStyle(.black).offset(x: isPlaying ? 0 : 2))
                            .shadow(color: .black.opacity(0.25), radius: 25, y: 25)
                            .scaleEffect(isPlaying || hover ? 1 : 0.75)
                            .opacity(isPlaying || hover ? 1 : 0)
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 27.2, style: .continuous))
                .overlay(sleeveHighlight)
                .shadow(color: .black.opacity(0.5), radius: 25, y: 24)
                .scaleEffect(f.s)
                .offset(x: f.x, y: f.y)
                .rotationEffect(.degrees(f.rot))
                .opacity(!idle || dealt ? 1 : 0)
                .offset(y: !idle || dealt ? 0 : 26)
                .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.62)
                    .delay(Double(list.count - 1 - i) * 0.07), value: dealt)
            }
        }
        .frame(width: side, height: side)
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 4) {
                Icon("ListMusic", size: 10)
                Text("\(trackCount)").font(.ui(10, .bold)).monospacedDigit()
            }
            .foregroundStyle(Theme.white(0.85))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Color.rgb(10, 10, 12, 0.75)))
            .overlay(Capsule().strokeBorder(Theme.white(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 8)
            .offset(x: 4, y: 8)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
        .onAppear { dealt = true }
    }

    private var sleeveHighlight: some View {
        RoundedRectangle(cornerRadius: 27.2, style: .continuous)
            .strokeBorder(Theme.white(0.1), lineWidth: 0.5)
            .overlay(alignment: .top) {
                Rectangle().fill(Theme.white(0.14)).frame(height: 1).padding(.horizontal, 14)
            }
    }
}

// MARK: CrateLedger

/// Fact chips: tracks, duration, distinct artists, genres spanned.
struct PlaylistCrateLedger: View {
    let playlist: Playlist
    let tracks: [Track]
    let accentGlow: Color

    var body: some View {
        let artists = Set(tracks.compactMap { $0.user?.urn }).count
        let genres = Set(tracks.compactMap { $0.genre?.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }).count
        let count = (playlist.trackCount ?? 0) > 0 ? playlist.trackCount! : tracks.count
        FlowLayout(spacing: 10) {
            fact("ListMusic", L("playlist.tracks", ["count": count]))
            if let d = playlist.duration, d > 0 { fact("Clock", playlistDurLong(d)) }
            if artists > 1 { fact("Users", L("playlist.distinctArtists", ["count": artists])) }
            if genres > 1 { fact("Hash", L("playlist.spansGenres", ["count": genres])) }
            if let y = playlist.releaseYear, y > 1900 { fact("Calendar", String(y)) }
        }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Icon(icon, size: 13).foregroundStyle(Theme.white(0.4))
            Text(text).monospacedDigit()
        }
        .font(.ui(12, .semibold))
        .foregroundStyle(Theme.white(0.7))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.white(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.07), lineWidth: 0.5))
        .shadow(color: accentGlow, radius: 11, y: 8)
    }
}

// MARK: SetRibbon

/// One slice per track (height = genre energy, color = genre) + a playhead
/// gliding across the whole set. Click a slice to jump there.
struct PlaylistSetRibbon: View {
    let tracks: [Track]
    let onJump: (Int) -> Void
    @State private var player = PlayerStore.shared
    @State private var clock = PlaybackClock.shared
    @Environment(\.accent) private var accent

    var body: some View {
        let n = tracks.count
        let current = player.currentTrack.flatMap { c in tracks.firstIndex { $0.urn == c.urn } } ?? -1
        if n > 0 {
            GeometryReader { g in
                ZStack(alignment: .bottomLeading) {
                    HStack(alignment: .bottom, spacing: 1.5) {
                        ForEach(Array(tracks.enumerated()), id: \.element.urn) { i, t in
                            PlaylistRibbonSlice(
                                height: max(0.12, PlaylistGenre.energy(t.genre)),
                                color: PlaylistGenre.color(t.genre, accent: accent),
                                active: i == current
                            )
                            .help(t.title)
                            .onTapGesture { onJump(i) }
                        }
                    }
                    if current >= 0 {
                        let d = clock.duration
                        let frac = d > 0 ? min(1, max(0, clock.time / d)) : 0
                        Capsule().fill(accent)
                            .frame(width: 2, height: g.size.height)
                            .shadow(color: accent.glow(), radius: 4)
                            .shadow(color: accent.glow(), radius: 8)
                            .offset(x: (Double(current) + frac) / Double(n) * g.size.width)
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(height: 64)
        }
    }
}

private struct PlaylistRibbonSlice: View {
    let height: Double
    let color: Color
    let active: Bool
    @State private var hover = false

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
                    .fill(color)
                    .frame(height: g.size.height * height)
                    .opacity(active || hover ? 1 : 0.5)
                    .shadow(color: active ? color : .clear, radius: 5)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }
}
