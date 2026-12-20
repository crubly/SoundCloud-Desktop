import SwiftUI

/// `components/playlist/PlaylistHero.tsx` — 228 cover card + title / curator /
/// meta / description + PlaylistActions row.
struct PlaylistHeroView: View {
    let detail: PlaylistDetail
    let tracks: [Track]
    let isOwner: Bool
    let isPlaying: Bool
    let isPinned: Bool
    let trackCount: Int
    let onPlayAll: () -> Void
    let onShuffle: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var width: CGFloat = 900
    @State private var coverHover = false
    @Environment(\.accent) private var accent

    private var playlist: Playlist { detail.playlist }

    var body: some View {
        let sm = width >= 640
        let side: CGFloat = sm ? 228 : 216
        let layout = sm
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 32))
        layout {
            cover(side)
            info(sm: sm)
                .frame(maxWidth: .infinity, maxHeight: sm ? .infinity : nil, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .playlistWidth($width)
    }

    private func cover(_ side: CGFloat) -> some View {
        let url = playlist.artworkUrl ?? tracks.first(where: { $0.artworkUrl != nil })?.artworkUrl
        return ZStack {
            Color(hex: "#141418")!
            if url != nil {
                ArtworkImage(url: url, size: "t500x500") { Color(hex: "#141418")! }
            } else {
                Icon("Music", size: 56).foregroundStyle(Theme.white(0.2))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.85), radius: 30, y: 24)
        .scaleEffect(coverHover ? 1.015 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlayAll)
        .onHover { h in withAnimation(Theme.ease(0.3)) { coverHover = h } }
    }

    @ViewBuilder
    private func info(sm: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 6) {
                Text(playlist.title)
                    .font(.ui(sm ? 32 : 28, .bold))
                    .tracking(-0.025 * (sm ? 32 : 28))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                    .frame(height: (sm ? 32 : 28) * 1.25)

                metaRow

                if let d = playlist.description?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
                    Text(d)
                        .font(.ui(12.5))
                        .foregroundStyle(Theme.white(0.45))
                        .lineLimit(2)
                        .lineSpacing(12.5 * 0.5 - 3)
                        .padding(.vertical, 2)
                        .frame(maxWidth: 576, alignment: .leading)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
            PlaylistActionsRow(
                detail: detail,
                isOwner: isOwner,
                isPlaying: isPlaying,
                isPinned: isPinned,
                onPlayAll: onPlayAll,
                onShuffle: onShuffle,
                onTogglePin: onTogglePin,
                onDelete: onDelete
            )
            .padding(.top, 20)
        }
        .padding(.vertical, 8)
    }

    private var metaRow: some View {
        HStack(spacing: 8) {
            if let u = playlist.user, !u.username.isEmpty {
                PlaylistUnderlineLink(text: u.username, color: accent) {
                    Router.shared.go(.user(u.urn))
                }
            }
            Text("·")
            Text("\(trackCount) \(L("library.tracks").lowercased())").monospacedDigit()
            if let d = playlist.duration, d > 0 {
                Text("·")
                Text(playlistDurLong(d)).monospacedDigit()
            }
        }
        .font(.ui(13.5, .medium))
        .foregroundStyle(Theme.white(0.55))
        .lineLimit(1)
        .frame(height: 20.25)
    }
}

/// `hover:underline` text button.
struct PlaylistUnderlineLink: View {
    let text: String
    let color: Color
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Text(text)
            .underline(hover, color: color)
            .foregroundStyle(color)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { hover = $0 }
    }
}

// MARK: PlaylistActions.tsx

struct PlaylistActionsRow: View {
    let detail: PlaylistDetail
    let isOwner: Bool
    let isPlaying: Bool
    let isPinned: Bool
    let onPlayAll: () -> Void
    let onShuffle: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        FlowLayout(spacing: 14) {
            // 1. Circular shuffle
            PlaylistLiquidButton(width: 40, action: onShuffle) {
                Icon("Shuffle", size: 16, strokeWidth: 2.2)
            }
            .help(L("playlist.shuffle"))

            // 2. Pill play / pause
            PlaylistLiquidButton(horizontalPadding: 36, action: onPlayAll) {
                Icon(isPlaying ? "Pause" : "Play", size: 16, filled: true)
                Text(isPlaying ? L("track.pause") : L("track.play"))
            }

            // 3. Pin to sidebar
            PlaylistLiquidButton(width: 40, ring: isPinned ? accent.opacity(0.4) : nil, action: onTogglePin) {
                Icon(isPinned ? "Check" : "ListPlus", size: 16)
            }
            .help(isPinned ? L("sidebar.unpinPlaylist") : L("sidebar.pinPlaylist"))

            PlaylistLikeAction(playlistUrn: detail.playlist.urn, count: detail.playlist.likesCount)

            if let link = detail.permalinkUrl, !link.isEmpty {
                PlaylistCopyAction(url: link)
            }

            if isOwner {
                HStack(spacing: 8) {
                    PlaylistLiquidButton(
                        width: 40,
                        foreground: Theme.white(0.6),
                        hoverForeground: .rgb(248, 113, 113),
                        action: onDelete
                    ) {
                        Icon("Trash2", size: 15)
                    }
                    .help(L("playlist.delete"))
                }
            }
        }
    }
}

/// `PlaylistLikeBtn` — Star + compact count, optimistic.
private struct PlaylistLikeAction: View {
    let playlistUrn: String
    let count: Int?
    @State private var liked = false
    @State private var localCount = 0
    @Environment(\.accent) private var accent

    struct Status: Decodable { var liked: Bool? }

    var body: some View {
        PlaylistLiquidButton(
            horizontalPadding: 14,
            foreground: liked ? accent : Theme.white(0.7),
            hoverForeground: liked ? accent : .white,
            action: toggle
        ) {
            Icon("Star", size: 14, fillAndStroke: liked)
            if localCount > 0 {
                Text(fc(localCount)).font(.ui(12.5, .semibold)).monospacedDigit()
            }
        }
        .help(L("track.likes"))
        .onAppear { localCount = count ?? 0 }
        .onChange(of: count) { _, c in localCount = c ?? 0 }
        .task(id: playlistUrn) {
            if let s: Status = try? await API.shared.get("/likes/playlists/\(API.enc(playlistUrn))") {
                liked = s.liked ?? false
            }
        }
    }

    private func toggle() {
        let next = !liked
        liked = next
        localCount += next ? 1 : -1
        Task {
            do {
                // The core mutates on PUT/DELETE (`scapi.rs` likes/playlists).
                try await API.shared.send(next ? "PUT" : "DELETE", "/likes/playlists/\(API.enc(playlistUrn))")
            } catch {
                liked = !next
                localCount += next ? -1 : 1
            }
        }
    }
}

/// `CopyIconAction` — link → check (emerald) for 1.6s.
private struct PlaylistCopyAction: View {
    let url: String
    @State private var copied = false

    var body: some View {
        PlaylistLiquidButton(
            width: 40,
            foreground: copied ? .rgb(52, 211, 153) : Theme.white(0.7),
            hoverForeground: copied ? .rgb(52, 211, 153) : .white,
            action: {
                PlaylistClipboard.copy(url)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
            }
        ) {
            Icon(copied ? "Check" : "Link", size: 15)
        }
        .help(copied ? L("auth.copied") : L("auth.copyLink"))
    }
}

// MARK: HeroSkeleton

struct PlaylistHeroSkeleton: View {
    @State private var width: CGFloat = 900

    var body: some View {
        let sm = width >= 640
        let layout = sm
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 32))
        layout {
            PlaylistSkeleton(radius: 18).frame(width: 228, height: 228)
            VStack(alignment: .leading, spacing: 16) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 12) {
                    PlaylistSkeleton(radius: 12).frame(width: max(0, (width - 260) * 2 / 3), height: 36)
                    PlaylistSkeleton(radius: 8).frame(width: 160, height: 16)
                }
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    PlaylistSkeleton(radius: 20).frame(width: 40, height: 40)
                    PlaylistSkeleton(radius: 20).frame(width: 112, height: 40)
                    PlaylistSkeleton(radius: 20).frame(width: 40, height: 40)
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: sm ? .infinity : nil, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .playlistWidth($width)
    }
}
