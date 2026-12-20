import SwiftUI

/// Route → screen (`App.tsx` routes).
struct PageHost: View {
    let route: Route

    var body: some View {
        ScrollView(.vertical) {
            content
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.top, 56)    // pt-14 under the floating titlebar
                .padding(.bottom, 124) // clears the floating dock
        }
        .scrollIndicators(.automatic)
    }

    @ViewBuilder
    private var content: some View {
        switch route {
        case .home: HomeScreen()
        case .libraryLikes: SongsScreen(favorites: true)
        case .librarySongs: SongsScreen(favorites: false)
        case .libraryArtists: BrowseArtistsScreen()
        case .libraryAlbums: BrowseAlbumsScreen()
        case .libraryPlaylists: AllPlaylistsScreen()
        case .new: NewScreen()
        case .radio: RadioScreen()
        case .playlist(let urn): PlaylistScreen(urn: urn)
        case .track(let urn): TrackScreen(urn: urn)
        case .user(let urn): UserScreen(urn: urn)
        case .artist(let id): ArtistScreen(id: id)
        case .album(let id): AlbumScreen(id: id)
        case .offline: OfflineScreen()
        case .search: SearchScreen()
        case .settings: SettingsScreen()
        default: PlaceholderScreen(route: route)
        }
    }
}

struct PlaceholderScreen: View {
    let route: Route
    var body: some View {
        VStack(spacing: 10) {
            Icon("LayoutGrid", size: 28).foregroundStyle(Theme.white(0.25))
            Text(String(describing: route)).font(.ui(13, .medium)).foregroundStyle(Theme.white(0.4))
        }
        .frame(maxWidth: .infinity, minHeight: 400)
    }
}

// MARK: Shared bits

struct TrackContextMenu: View {
    let track: Track
    @State private var likes = LikesStore.shared

    var body: some View {
        Button(L("track.play")) { PlayerStore.shared.play(track) }
        Button(L("player.playNext", fallback: "Play next")) { PlayerStore.shared.addNext(track) }
        Divider()
        Button(likes.isLiked(track.urn) ? L("track.unlike", fallback: "Unlike") : L("track.like", fallback: "Like")) {
            likes.toggle(track)
        }
        Menu(L("playlist.addToPlaylist", fallback: "Add to playlist")) {
            ForEach(LocalPlaylists.shared.playlists) { p in
                Button(p.title) { LocalPlaylists.shared.add(track, to: p.urn) }
            }
        }
        Divider()
        if let u = track.user {
            Button(L("track.goToArtist", fallback: "Go to artist")) { Router.shared.go(.user(u.urn)) }
        }
        Button(L("track.open", fallback: "Open track")) { Router.shared.go(.track(track.urn)) }
        if let link = track.permalinkUrl {
            Button(L("common.copyLink", fallback: "Copy link")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
                Toasts.shared.show(L("common.copied", fallback: "Copied"))
            }
        }
    }
}

