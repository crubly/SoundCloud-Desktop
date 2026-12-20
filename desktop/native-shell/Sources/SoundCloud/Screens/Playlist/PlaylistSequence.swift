import SwiftUI
import UniformTypeIdentifiers

/// `components/playlist/SequenceList.tsx` — Apple Music Tahoe track table,
/// lazily rendered, with drag-to-reorder + remove for owners.
struct PlaylistSequenceList: View {
    let tracks: [Track]
    var albumTitles: [String: String] = [:]
    let isOwner: Bool
    /// Live reorder while dragging (`from` urn onto `to` urn).
    var onMove: ((String, String) -> Void)?
    /// Drop finished — persist the order.
    var onCommit: (() -> Void)?
    var onRemove: ((String) -> Void)?
    var onPlay: (() -> Void)?
    var hasNextPage = false
    var isFetchingNextPage = false

    @State private var width: CGFloat = 900
    @State private var dragging: String?

    var body: some View {
        if tracks.isEmpty {
            VStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.white(0.03))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.06)))
                    .frame(width: 64, height: 64)
                    .overlay(Icon("ListMusic", size: 24).foregroundStyle(Theme.white(0.15)))
                Text(L("playlist.emptyCrate")).font(.ui(14)).foregroundStyle(Theme.white(0.3))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 80)
        } else {
            let cols = TrackColumns(width: width)
            VStack(spacing: 0) {
                header(cols).padding(.bottom, 4)
                LazyVStack(spacing: 0) {
                    ForEach(Array(tracks.enumerated()), id: \.element.urn) { i, t in
                        PlaylistSequenceRow(
                            track: t,
                            index: i,
                            queue: tracks,
                            albumTitle: albumTitles[t.urn],
                            cols: cols,
                            isOwner: isOwner,
                            onRemove: onRemove,
                            onPlay: onPlay,
                            dragging: $dragging
                        )
                        .opacity(dragging == t.urn ? 0 : 1)
                        .onDrop(of: [UTType.text], delegate: PlaylistRowDrop(
                            target: t.urn, dragging: $dragging, onMove: onMove, onCommit: onCommit
                        ))
                    }
                }
                if hasNextPage {
                    HStack {
                        if isFetchingNextPage { PlaylistSpinner(size: 20) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 20)
                    .padding(.vertical, 16)
                }
            }
            .playlistWidth($width)
        }
    }

    /// `.liquid-table-header library-track-columns gap-3 !px-2`
    private func header(_ cols: TrackColumns) -> some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: cols.like, height: 1)
            Text(L("table.song")).frame(width: cols.song, alignment: .leading)
            if let a = cols.artist { headerCol(L("table.artist"), a) }
            if let a = cols.album { headerCol(L("table.album"), a) }
            headerCol(L("table.time"), nil)
        }
        .font(.ui(12, .semibold))
        .tracking(-0.005 * 12)
        .foregroundStyle(Theme.white(0.46))
        .lineLimit(1)
        .frame(height: 18)
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.white(0.07)).frame(height: 1) }
    }

    private func headerCol(_ s: String, _ w: CGFloat?) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.white(0.09)).frame(width: 1, height: 14)
            Text(s).padding(.leading, 12)
            Spacer(minLength: 0)
        }
        .frame(width: w, alignment: .leading)
        .frame(maxWidth: w == nil ? .infinity : nil, alignment: .leading)
    }
}

private struct PlaylistRowDrop: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let onMove: ((String, String) -> Void)?
    let onCommit: (() -> Void)?

    func dropEntered(info: DropInfo) {
        guard let from = dragging, from != target else { return }
        withAnimation(Theme.ease(0.25)) { onMove?(from, target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        let had = dragging != nil
        dragging = nil
        if had { onCommit?() }
        return had
    }
}

/// `SequenceRow` / `SortableSequenceRow` — grid row with star gutter, 42px
/// rounded-14 cover, title, artist, album, hover actions, time, •••.
struct PlaylistSequenceRow: View {
    let track: Track
    let index: Int
    let queue: [Track]
    let albumTitle: String?
    let cols: TrackColumns
    let isOwner: Bool
    let onRemove: ((String) -> Void)?
    let onPlay: (() -> Void)?
    @Binding var dragging: String?

    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var gripHover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let isThis = player.currentTrack?.urn == track.urn
        let isThisPlaying = isThis && player.isPlaying
        HStack(spacing: 12) {
            // 1. Star gutter (+ grip for owner on hover)
            ZStack(alignment: .trailing) {
                PlaylistLikeStar(track: track, rowHover: hover)
                if isOwner && hover {
                    Icon("GripVertical", size: 13)
                        .foregroundStyle(Theme.white(gripHover ? 0.7 : 0.3))
                        .frame(width: 16, height: 24)
                        .contentShape(Rectangle())
                        .onHover { gripHover = $0 }
                        .onDrag {
                            dragging = track.urn
                            return NSItemProvider(object: track.urn as NSString)
                        }
                        .offset(x: -26)
                }
            }
            .frame(width: cols.like)

            // 2. Song column
            HStack(spacing: 14) {
                ZStack {
                    Theme.white(0.05)
                    ArtworkImage(url: track.artworkUrl, size: "t200x200") {
                        Icon("Music", size: 15).foregroundStyle(Theme.white(0.25))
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
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.1)))
                .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                .contentShape(Rectangle())
                .onTapGesture(perform: togglePlay)

                HStack(spacing: 8) {
                    HoverText(
                        text: track.displayTitle, size: 13.5, weight: isThis ? .semibold : .medium,
                        color: isThis ? accent : Theme.white(0.92), hoverColor: isThis ? accent : .white
                    )
                    .onTapGesture { Router.shared.go(.track(track.urn)) }
                    TrackStatusBadges(meta: track.scdMeta)
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 8)
            .frame(width: cols.song, alignment: .leading)

            // 3. Artist
            if let w = cols.artist {
                ArtistNameLinks(items: track.artistLinkItems, size: 13, color: Theme.white(0.6), hoverColor: .white, underline: true)
                    .padding(.leading, 12)
                    .frame(width: w, alignment: .leading)
            }

            // 4. Album
            if let w = cols.album {
                Text(albumTitle ?? "—")
                    .font(.ui(13)).foregroundStyle(Theme.white(0.55))
                    .lineLimit(1)
                    .padding(.leading, 12)
                    .frame(width: w, alignment: .leading)
            }

            // 5. Time + actions
            HStack(spacing: 6) {
                Button {
                    player.addNext(track)
                } label: {
                    PlaylistRowIcon(icon: "ListPlus", iconSize: 14, color: Theme.white(0.4))
                }
                .buttonStyle(.plain)
                .help(L("player.addToQueue"))
                .opacity(hover ? 1 : 0)

                if let onRemove {
                    Button { onRemove(track.urn) } label: {
                        PlaylistRowIcon(icon: "Trash2", iconSize: 13, color: Theme.white(0.35),
                                        hoverColor: .rgb(248, 113, 113), hoverBg: Color.rgb(248, 113, 113, 0.10))
                    }
                    .buttonStyle(.plain)
                    .help(L("playlist.removeTrack"))
                    .opacity(hover ? 1 : 0)
                }

                Text(playlistDur(track.duration))
                    .font(.ui(13)).monospacedDigit()
                    .foregroundStyle(Theme.white(0.5))
                    .fixedSize()

                PlaylistAddMenu(track: track) {
                    PlaylistRowIcon(icon: "MoreHorizontal", iconSize: 15, color: Theme.white(0.45))
                }
                .help(L("playlist.addToPlaylist"))
            }
            .padding(.leading, 12)
            .fixedSize()
            .frame(width: cols.time, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isThis ? Theme.white(0.08) : hover ? Theme.white(0.055) : .clear)
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.white(0.06)).frame(height: 1)
                .padding(.leading, 86).padding(.trailing, 8)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: togglePlay)
        .onHover { h in withAnimation(Theme.ease(0.15)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
    }

    private func togglePlay() {
        if player.currentTrack?.urn == track.urn {
            player.togglePlay()
        } else {
            player.play(track, queue: queue)
            onPlay?()
        }
    }
}

/// `ArtistNameLinks` — white/60, hover white + underline.
struct PlaylistArtistLink: View {
    let track: Track
    var size: CGFloat = 13
    var color: Color = Theme.white(0.6)
    var hoverColor: Color = .white
    var underline = true
    @State private var hover = false

    var body: some View {
        Text(track.artistName)
            .font(.ui(size))
            .foregroundStyle(hover ? hoverColor : color)
            .underline(underline && hover)
            .lineLimit(1)
            .truncationMode(.tail)
            .contentShape(Rectangle())
            .onTapGesture { if let u = track.user { Router.shared.go(.user(u.urn)) } }
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}
