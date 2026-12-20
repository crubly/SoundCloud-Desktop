import SwiftUI

/// `components/playlist/MoreCrates.tsx` — the curator's other playlists.
struct PlaylistMoreCrates: View {
    let curatorUrn: String
    let curatorName: String
    let excludeUrn: String
    @State private var others: [PlaylistDetail] = []

    var body: some View {
        Group {
            if !others.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("playlist.moreCrates", ["name": curatorName]))
                        .font(.ui(14, .bold))
                        .foregroundStyle(Theme.white(0.7))
                        .padding(.horizontal, 4)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 16) {
                            ForEach(others, id: \.playlist.urn) { p in
                                PlaylistCrateCard(detail: p).frame(width: 176)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 14)
                    }
                    .padding(.horizontal, -4)
                    .padding(.vertical, -14)
                    .scrollClipDisabled()
                }
            }
        }
        .task(id: curatorUrn) {
            guard !curatorUrn.isEmpty,
                  let page: Page<PlaylistDetail> = try? await API.shared.get(
                      "/users/\(API.enc(curatorUrn))/playlists?page=1&page_size=30")
            else { return }
            var seen = Set<String>()
            others = Array(page.collection
                .filter { $0.playlist.urn != excludeUrn && seen.insert($0.playlist.urn).inserted }
                .prefix(12))
        }
    }
}

/// `components/music/PlaylistCard.tsx` with `showPlayback`.
struct PlaylistCrateCard: View {
    let detail: PlaylistDetail
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var playHover = false
    @State private var playPressed = false

    private var playlist: Playlist { detail.playlist }

    var body: some View {
        let urns = Set((playlist.tracks ?? []).map(\.urn))
        let fromThis = player.currentTrack.map { urns.contains($0.urn) } ?? false
        let isPlayingFromThis = fromThis && player.isPlaying
        let showOverlay = isPlayingFromThis
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Theme.white(0.02)
                ArtworkImage(url: playlist.displayArtwork, size: "t500x500") {
                    ZStack {
                        Theme.white(0.02)
                        Icon("ListMusic", size: 32).foregroundStyle(Theme.white(0.2))
                    }
                }
                .scaleEffect(hover ? 1.05 : 1)
                .animation(Theme.ease(0.7), value: hover)

                // Hover / playing overlay
                ZStack {
                    if hover || showOverlay {
                        VisualEffect(material: .hudWindow).opacity(0.35)
                    }
                    Color.black.opacity(hover || showOverlay ? 0.4 : 0)
                    Circle()
                        .fill(showOverlay ? Color.white : Theme.white(0.9))
                        .frame(width: 56, height: 56)
                        .overlay(
                            Icon(isPlayingFromThis ? "Pause" : "Play", size: 22, filled: true)
                                .foregroundStyle(.black)
                                .offset(x: isPlayingFromThis ? 0 : 2)
                        )
                        .shadow(color: .black.opacity(0.25), radius: 25, y: 25)
                        .scaleEffect(playPressed ? 0.95 : (playHover ? 1.1 : (hover || showOverlay ? 1 : 0.75)))
                        .onHover { h in withAnimation(Theme.ease(0.3)) { playHover = h } }
                        .onTapGesture { handlePlay(fromThis: fromThis, playing: isPlayingFromThis) }
                }
                .opacity(hover || showOverlay ? 1 : 0)

                // Private badge
                if detail.sharing == "private" {
                    Circle().fill(Color.black.opacity(0.6))
                        .frame(width: 24, height: 24)
                        .overlay(Icon("Lock", size: 11).foregroundStyle(Color.rgb(252, 211, 77, 0.9)))
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 4)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .help(L("sharing.private"))
                }

                // Track count
                if let n = playlist.trackCount {
                    HStack(spacing: 6) {
                        Icon("ListMusic", size: 11)
                        Text("\(n)").font(.ui(11, .medium)).monospacedDigit()
                    }
                    .foregroundStyle(Theme.white(0.9))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 4)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .opacity(hover ? 1 : 0)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.white(hover ? 0.15 : 0.06)))
            .shadow(color: .black.opacity(hover ? 0.5 : 0.25), radius: hover ? 25 : 8, y: hover ? 25 : 6)

            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.title)
                    .font(.ui(14, .semibold))
                    .foregroundStyle(hover ? .white : Theme.white(0.9))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text((detail.playlistType?.isEmpty == false ? detail.playlistType! : "Playlist").uppercased())
                        .font(.ui(10, .bold))
                        .tracking(0.05 * 10)
                        .foregroundStyle(Theme.white(0.3))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.white(0.05)))
                    if let likes = playlist.likesCount, likes > 0 {
                        HStack(spacing: 4) {
                            Icon("Heart", size: 10).foregroundStyle(Theme.white(0.2))
                            Text(fc(likes)).font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.3))
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .contentShape(Rectangle())
        .onTapGesture { Router.shared.go(.playlist(playlist.urn)) }
        .onHover { h in withAnimation(Theme.ease(0.5)) { hover = h } }
    }

    private func handlePlay(fromThis: Bool, playing: Bool) {
        if playing { player.pause(); return }
        if fromThis { player.resume(); return }
        if let tracks = playlist.tracks, let first = tracks.first, !first.title.isEmpty {
            player.play(first, queue: tracks)
        } else {
            Router.shared.go(.playlist(playlist.urn))
        }
    }
}
