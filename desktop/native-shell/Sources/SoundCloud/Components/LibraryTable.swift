import SwiftUI

// Ports of `components/library/TracksTable.tsx`, `LibraryTrackRow.tsx`,
// `components/music/LikeButton.tsx`, `ArtistNameLinks.tsx`,
// `TrackStatusBadges.tsx`, `UploadKindDot.tsx`.

/// `.library-track-columns` (container queries on the table width):
/// `24px | minmax(0,2fr) | minmax(84px,1.1fr) | minmax(84px,1fr) | 88px`, gap 12, px 8.
/// ≤620: album hidden (`… 2fr | minmax(84,1fr) | 88`); ≤460: artist hidden (`… 1fr | 72`).
struct TrackColumns {
    let like: CGFloat = 24
    var song: CGFloat
    var artist: CGFloat?
    var album: CGFloat?
    var time: CGFloat = 88

    init(width: CGFloat, showLike: Bool = true) {
        let gap: CGFloat = 12
        let inner = max(0, width - 16 - (showLike ? like + gap : 0))
        if width <= 460 {
            time = 72
            song = max(0, inner - time - gap)
            artist = nil; album = nil
        } else if width <= 620 {
            let free = max(0, inner - time - gap * 2)
            let a = max(84, free / 3)
            artist = a; album = nil
            song = max(0, free - a)
        } else {
            let free = max(0, inner - time - gap * 3)
            let unit = free / 4.1
            let a = max(84, unit * 1.1), al = max(84, unit)
            artist = a; album = al
            song = max(0, free - a - al)
        }
    }
}

/// `TracksTable` — header + rows (row height 58).
struct TracksTable: View {
    let tracks: [Track]
    var onPlay: (() -> Void)? = nil
    var showLike = true
    @State private var width: CGFloat = 900
    @State private var addTarget: Track?

    var body: some View {
        let cols = TrackColumns(width: width, showLike: showLike)
        VStack(spacing: 0) {
            // `.liquid-table-header gap-3 !px-2`
            HStack(spacing: 12) {
                if showLike { Color.clear.frame(width: cols.like, height: 1) }
                Text(L("table.song")).frame(width: cols.song, alignment: .leading)
                if let a = cols.artist { headerCol(L("table.artist"), a) }
                if let a = cols.album { headerCol(L("table.album"), a) }
                Text(L("table.time")).frame(width: cols.time, alignment: .trailing)
            }
            .font(.ui(12, .semibold))
            .tracking(-0.06)
            .foregroundStyle(Theme.white(0.46))
            .lineLimit(1)
            .frame(height: 18)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.white(0.07)).frame(height: 1) }

            LazyVStack(spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.element.urn) { i, t in
                    TrackRow(track: t, index: i, queue: tracks, cols: cols, showLike: showLike, onPlay: onPlay,
                             onAddToPlaylist: { addTarget = t })
                }
            }
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
        .libraryAddToPlaylist(track: $addTarget)
    }

    /// `.liquid-table-header-col` — 1px white/.09 left border, 14 tall, pl-12.
    private func headerCol(_ s: String, _ w: CGFloat) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.white(0.09)).frame(width: 1, height: 14)
            Text(s).padding(.leading, 12)
            Spacer(minLength: 0)
        }
        .frame(width: w, alignment: .leading)
    }
}

/// `LibraryTrackRow` (`.liquid-table-row`).
struct TrackRow: View {
    let track: Track
    let index: Int
    let queue: [Track]
    var cols: TrackColumns = TrackColumns(width: 900)
    var showLike = true
    var onPlay: (() -> Void)? = nil
    var onAddToPlaylist: (() -> Void)? = nil
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var localAdd: Track?
    @Environment(\.accent) private var accent

    var body: some View {
        let isThis = player.currentTrack?.urn == track.urn
        let isThisPlaying = isThis && player.isPlaying
        HStack(spacing: 12) {
            if showLike {
                LikeButton(track: track, rowHover: hover)
                    .frame(width: cols.like)
            }

            // Song: 42×42 rounded-8 artwork + title + status badge
            HStack(spacing: 14) {
                ZStack {
                    ArtworkImage(url: track.artworkUrl, size: "t200x200") {
                        ZStack {
                            Theme.white(0.05)
                            Icon("Music", size: 15).foregroundStyle(Theme.white(0.25))
                        }
                    }
                    Color.black.opacity(0.45)
                        .overlay(
                            Icon(isThisPlaying ? "Pause" : "Play", size: 14, filled: true)
                                .foregroundStyle(.white)
                                .offset(x: isThisPlaying ? 0 : 1)
                        )
                        .opacity(isThisPlaying || hover ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: hover)
                }
                .frame(width: 42, height: 42)
                .background(Theme.white(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(0.1)))
                .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                .contentShape(Rectangle())
                .onTapGesture { toggle() }

                HStack(spacing: 8) {
                    HoverText(text: track.displayTitle, size: 13.5, weight: isThis ? .semibold : .medium,
                              color: isThis ? accent : Theme.white(0.92), hoverColor: isThis ? accent : .white)
                        .onTapGesture { Router.shared.go(.track(track.urn)) }
                    TrackStatusBadges(meta: track.scdMeta)
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 8)
            .frame(width: cols.song, alignment: .leading)

            if let w = cols.artist {
                ArtistNameLinks(items: track.artistLinkItems, size: 13, color: Theme.white(0.6),
                                hoverColor: .white, underline: true)
                    .padding(.leading, 12)
                    .frame(width: w, alignment: .leading)
            }
            if let w = cols.album {
                Text(track.albumTitle ?? "—")
                    .font(.ui(13)).tracking(-0.13)
                    .foregroundStyle(Theme.white(0.55))
                    .lineLimit(1).truncationMode(.tail)
                    .padding(.leading, 12)
                    .frame(width: w, alignment: .leading)
            }

            // Time + ••• — fixed 88 track; content may overflow to the left (CSS grid).
            Color.clear
                .frame(width: cols.time, height: 24)
                .overlay(alignment: .trailing) {
                    HStack(spacing: 6) {
                        RowIconButton(icon: "ListPlus", dim: 0.4) { player.addNext(track) }
                            .help(L("player.addToQueue"))
                            .opacity(hover ? 1 : 0)
                        Text(trackDur(track.duration))
                            .font(.ui(13)).monospacedDigit()
                            .foregroundStyle(Theme.white(0.5))
                            .fixedSize()
                        RowIconButton(icon: "MoreHorizontal", iconSize: 15, dim: 0.45) {
                            if let onAddToPlaylist { onAddToPlaylist() } else { localAdd = track }
                        }
                        .help(L("playlist.addToPlaylist"))
                    }
                    .fixedSize()
                }
        }
        .padding(.horizontal, 8)
        .frame(height: 58)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isThis ? Theme.white(0.08) : hover ? Theme.white(0.055) : .clear)
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.white(0.06)).frame(height: 1)
                .padding(.leading, showLike ? 86 : 50).padding(.trailing, 8)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { toggle() }
        .onHover { h in withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.15)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
        .libraryAddToPlaylist(track: $localAdd)
    }

    /// `useTrackPlay.togglePlay`
    private func toggle() {
        let isThis = player.currentTrack?.urn == track.urn
        if isThis && player.isPlaying { player.pause() }
        else if isThis { player.resume() }
        else {
            player.play(track, queue: queue.isEmpty ? [track] : queue)
            onPlay?()
        }
    }
}

/// `w-6 h-6 rounded-md` icon button: white/dim → white + white/.08 on hover.
struct RowIconButton: View {
    let icon: String
    var iconSize: CGFloat = 14
    var dim: Double = 0.45
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: iconSize)
                .frame(width: 24, height: 24)
                .foregroundStyle(hover ? .white : Theme.white(dim))
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.white(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

/// `LikeButton` — inline (rows) and overlay (cards) variants.
struct LikeButton: View {
    enum Variant { case inline, overlay }
    let track: Track
    var variant: Variant = .inline
    /// `group-hover` of the parent row/card.
    var rowHover = false
    @State private var likes = LikesStore.shared
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let liked = likes.isLiked(track.urn)
        Button { likes.set(track, liked: !liked) } label: {
            switch variant {
            case .inline:
                Icon("Star", size: 12, fillAndStroke: liked)
                    .foregroundStyle(liked ? accent : (hover ? Theme.white(0.65) : Theme.white(0.25)))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            case .overlay:
                Icon("Star", size: 13, fillAndStroke: liked)
                    .foregroundStyle(liked ? accent : (hover ? .white : Theme.white(0.8)))
                    .frame(width: 28, height: 28)
                    .background(
                        ZStack {
                            VisualEffect().clipShape(Circle())
                            Circle().fill(Color.black.opacity(liked ? 0.6 : hover ? 0.7 : 0.5))
                        }
                    )
                    .contentShape(Circle())
            }
        }
        .buttonStyle(.plain)
        .opacity(liked || rowHover ? 1 : 0)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.2), value: rowHover)
        .animation(.easeOut(duration: 0.2), value: hover)
    }
}

/// `ArtistNameLinks` — "A, B, C", each linked name navigates to its own page.
struct ArtistNameLinks: View {
    let items: [ArtistLinkItem]
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var color: Color = Theme.white(0.6)
    var hoverColor: Color = Theme.white(0.85)
    var underline = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                if i > 0 { Text(", ").foregroundStyle(color) }
                ArtistNameLink(item: it, color: color, hoverColor: hoverColor, underline: underline)
                    .layoutPriority(Double(items.count - i))
            }
        }
        .font(.ui(size, weight))
        .tracking(-0.01 * size)
        .lineLimit(1)
        .truncationMode(.tail)
    }
}

private struct ArtistNameLink: View {
    let item: ArtistLinkItem
    let color: Color
    let hoverColor: Color
    let underline: Bool
    @State private var hover = false

    var body: some View {
        if let target = item.target {
            Text(item.name)
                .underline(underline && hover)
                .foregroundStyle(hover ? hoverColor : color)
                .truncationMode(.tail)
                .contentShape(Rectangle())
                .onTapGesture { Router.shared.go(target) }
                .onHover { h in
                    withAnimation(.easeOut(duration: 0.15)) { hover = h }
                    if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
        } else {
            Text(item.name).foregroundStyle(color).truncationMode(.tail)
        }
    }
}

/// `UploadKindDot` — 6px dot coloured by `enrichment.upload_kind`.
struct UploadKindDot: View {
    let kind: String?

    var body: some View {
        if let kind, let c = Self.colors[kind] {
            Circle().fill(c).frame(width: 6, height: 6)
                .help(L("track.uploadKind.\(kind)", fallback: kind))
        }
    }

    static let colors: [String: Color] = [
        "original": Color(hex: "#34d399")!, // emerald-400
        "demo": Color(hex: "#38bdf8")!, // sky-400
        "reupload": Color(hex: "#fbbf24")!, // amber-400
        "cover": Color(hex: "#e879f9")!, // fuchsia-400
    ]
}

/// `TrackStatusBadges` — 18×18 letter chip for cache/analysis state.
struct TrackStatusBadges: View {
    enum Variant { case inline, overlay }
    let meta: TrackScdMeta?
    var variant: Variant = .inline
    var showIndex = true

    private enum Tier: String { case analyzed, cached, pending, tooLong, failed }

    private func tier(_ m: TrackScdMeta) -> Tier? {
        let s = m.storageState, i = m.indexState
        if s == "too_long" || i == "too_long" { return .tooLong }
        if s == "failed" || s == "missing" || i == "failed" { return .failed }
        if s == "ok" { return showIndex && i == "indexed" ? .analyzed : .cached }
        return showIndex ? .pending : nil
    }

    /// (letter, bg, fg, ring) per tier and variant.
    private func tone(_ t: Tier) -> (String, Color, Color, Color) {
        let ov = variant == .overlay
        switch t {
        case .analyzed:
            return ov ? ("A", Color(hex: "#34d399")!.opacity(0.9), .black, Color.black.opacity(0.05))
                : ("A", Color(hex: "#10b981")!.opacity(0.15), Color(hex: "#6ee7b7")!, Color(hex: "#34d399")!.opacity(0.25))
        case .cached:
            return ov ? ("C", Color(hex: "#fbbf24")!.opacity(0.9), .black, Color.black.opacity(0.05))
                : ("C", Color(hex: "#f59e0b")!.opacity(0.15), Color(hex: "#fcd34d")!, Color(hex: "#fbbf24")!.opacity(0.25))
        case .pending:
            return ov ? ("·", Theme.white(0.75), Color.black.opacity(0.6), Color.black.opacity(0.05))
                : ("·", Theme.white(0.06), Theme.white(0.4), Theme.white(0.1))
        case .tooLong:
            return ov ? ("F", Color.black.opacity(0.85), Theme.white(0.8), Theme.white(0.15))
                : ("F", Color.black.opacity(0.6), Theme.white(0.7), Theme.white(0.15))
        case .failed:
            return ov ? ("!", Color(hex: "#fb7185")!.opacity(0.9), .black, Color.black.opacity(0.05))
                : ("!", Color(hex: "#f43f5e")!.opacity(0.15), Color(hex: "#fda4af")!, Color(hex: "#fb7185")!.opacity(0.25))
        }
    }

    var body: some View {
        if let meta, let t = tier(meta) {
            let (letter, bg, fg, ring) = tone(t)
            let hq = (t == .analyzed || t == .cached) && meta.storageQuality == "hq"
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            Text(letter)
                .font(.ui(10, .bold))
                .foregroundStyle(fg)
                .frame(width: 18, height: 18)
                .background(shape.fill(bg))
                .overlay(shape.strokeBorder(ring, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if hq {
                        Circle().fill(fg).frame(width: 5, height: 5)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.2), lineWidth: 1))
                            .offset(x: 1, y: -1)
                    }
                }
                .help(L("track.status.\(t.rawValue)\(hq ? "Hq" : "")"))
        }
    }
}
