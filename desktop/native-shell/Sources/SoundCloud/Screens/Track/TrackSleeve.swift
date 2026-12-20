import SwiftUI

// `components/track/RoomSleeve.tsx` + `RelatedRow.tsx` + `music/TrackTitleArtist.tsx`.

struct TrackRoomSleeve: View {
    let track: Track
    let total: Int
    let favoriters: [UserLite]
    let related: [Track]
    let relatedLoading: Bool

    var body: some View {
        let shown = Array(favoriters.prefix(8))
        let extra = max(0, total - shown.count)
        VStack(alignment: .leading, spacing: 20) {
            if let u = track.user { SleeveUploader(user: u) }
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("track.whoVibes")).font(.ui(14, .semibold)).foregroundStyle(Theme.white(0.85))
                    HStack(spacing: 0) {
                        HStack(spacing: -12) {
                            ForEach(shown) { SleeveFavoriter(user: $0) }
                        }
                        if extra > 0 {
                            Text("+\(fc(extra))").font(.ui(12, .semibold)).monospacedDigit()
                                .foregroundStyle(Theme.white(0.65)).padding(.leading, 14)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color(hex: "#151517")!))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07)))
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(L("track.related")).font(.ui(14, .semibold)).foregroundStyle(Theme.white(0.85)).padding(.horizontal, 4)
                if relatedLoading {
                    TrackSpinner(size: 16, opacity: 0.15).frame(maxWidth: .infinity).padding(.vertical, 24)
                } else if related.isEmpty {
                    Text(L("track.relatedEmpty")).font(.ui(12)).foregroundStyle(Theme.white(0.25)).padding(.horizontal, 4)
                } else {
                    VStack(spacing: 4) {
                        ForEach(related) { RelatedRow(track: $0, queue: related) }
                    }
                }
            }
        }
    }
}

private struct SleeveUploader: View {
    let user: UserLite
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        Button { Router.shared.go(.user(user.urn)) } label: {
            HStack(spacing: 12) {
                ArtworkImage(user.avatarUrl, size: "t200x200")
                    .frame(width: 44, height: 44).clipShape(Circle())
                    .overlay(Circle().strokeBorder(Theme.white(0.1), lineWidth: 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text(user.username).font(.ui(15, .bold)).foregroundStyle(Theme.white(0.9)).lineLimit(1)
                    if user.followersCount != nil || user.trackCount != nil {
                        let parts = [user.followersCount.map { "\(fc($0)) \(L("user.followers"))" },
                                     user.trackCount.map { "\(fc($0)) \(L("user.tracks"))" }].compactMap { $0 }
                        Text(parts.joined(separator: " · ")).font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.35))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(shape.fill(Color(hex: hover ? "#1c1c1f" : "#151517")!))
            .overlay(shape.strokeBorder(Theme.white(0.07), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressScale(scale: 0.99))
        .onHover { hover = $0 }
    }
}

private struct SleeveFavoriter: View {
    let user: UserLite
    @State private var hover = false
    var body: some View {
        ArtworkImage(user.avatarUrl, size: "small")
            .frame(width: 36, height: 36).clipShape(Circle())
            .overlay(Circle().strokeBorder(hover ? Theme.white(0.3) : Color.black.opacity(0.4), lineWidth: 2))
            .scaleEffect(hover ? 1.1 : 1)
            .zIndex(hover ? 10 : 0)
            .contentShape(Circle())
            .onTapGesture { Router.shared.go(.user(user.urn)) }
            .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
            .help(user.username)
    }
}

/// `RelatedRow` — 44px cover w/ play disc, TrackTitleArtist sm, badges, dur + plays.
struct RelatedRow: View {
    let track: Track
    let queue: [Track]
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let isThis = player.currentTrack?.urn == track.urn
        let playing = isThis && player.isPlaying
        HStack(spacing: 12) {
            Button { isThis ? player.togglePlay() : player.play(track, queue: queue) } label: {
                ZStack {
                    if track.artworkUrl != nil {
                        ArtworkImage(track.artworkUrl, size: "t200x200")
                    } else {
                        ZStack { Theme.white(0.03); Icon("Music", size: 14).foregroundStyle(Theme.white(0.2)) }
                    }
                    ZStack {
                        Color.black.opacity(0.35)
                        Circle().fill(.white).frame(width: 28, height: 28)
                            .overlay(Icon(playing ? "Pause" : "Play", size: 11, filled: true).foregroundStyle(.black))
                            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                    }
                    .opacity(playing || hover ? 1 : 0)
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07), lineWidth: 1))
            }
            .buttonStyle(.plain)

            TrackTitleArtist(track: track, size: .sm)

            TrackStatusBadges(meta: track.scdMeta)

            VStack(alignment: .trailing, spacing: 2) {
                Text(trackDur(track.duration)).font(.ui(10)).monospacedDigit().foregroundStyle(Theme.white(0.3))
                if let pc = track.playbackCount {
                    HStack(spacing: 2) {
                        Icon("Headphones", size: 8)
                        Text(fc(pc)).font(.ui(9)).monospacedDigit()
                    }
                    .foregroundStyle(Theme.white(0.15))
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(isThis ? accent.opacity(0.05) : hover ? Theme.white(0.04) : .clear))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(isThis ? accent.opacity(0.2) : .clear, lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
    }
}

/// `TrackTitleArtist` — display title (→ track page) + kind dot + artist links.
struct TrackTitleArtist: View {
    enum Size { case sm, md, lg }
    let track: Track
    var size: Size = .md
    var highlight = false
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let ad = track.artistDisplay
        let wanted = ad.availability != "indexed"
        let titleSize: CGFloat = size == .sm ? 13 : size == .md ? 14 : 16
        let artistSize: CGFloat = size == .sm ? 11 : size == .md ? 12 : 13
        VStack(alignment: .leading, spacing: 2) {
            Text(track.displayTitle)
                .font(.ui(titleSize, .medium))
                .foregroundStyle(highlight ? accent : wanted ? Theme.white(0.55) : (hover ? .white : Theme.white(0.9)))
                .lineLimit(1)
                .frame(height: titleSize * 1.5)
                .contentShape(Rectangle())
                .onTapGesture { if !wanted { Router.shared.go(.track(track.urn)) } }
                .onHover { h in if !wanted { hover = h } }
            HStack(spacing: 4) {
                UploadKindDot(kind: ad.uploadKind)
                if wanted {
                    Text(ad.primary).font(.ui(artistSize)).foregroundStyle(Theme.white(0.3)).lineLimit(1)
                    Text("· " + L("track.notFoundOnSc")).font(.ui(10)).foregroundStyle(Theme.white(0.25)).lineLimit(1)
                        .padding(.leading, 4)
                } else {
                    ArtistNameLinks(items: track.artistLinkItems, size: artistSize, color: Theme.white(0.4), hoverColor: Theme.white(0.75))
                }
            }
            .frame(height: artistSize * 1.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
