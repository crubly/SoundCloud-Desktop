import SwiftUI

/// `components/playlist/LocalPlaylistPage.tsx` — on-device playlist.
struct PlaylistLocalPage: View {
    let urn: String
    @State private var store = LocalPlaylists.shared
    @State private var picking = false
    @State private var deleting = false
    /// Live order while a drag is in flight (nil = use the store).
    @State private var dragOrder: [Track]?

    var body: some View {
        if let playlist = store.playlist(urn) {
            page(playlist)
        } else {
            CatalogPage {
                VStack(alignment: .leading, spacing: 16) {
                    Text(L("playlist.noPlaylists")).font(.ui(14)).foregroundStyle(Theme.white(0.65))
                    CatalogButton(icon: nil, label: L("sidebar.allPlaylists")) {
                        Router.shared.go(.libraryPlaylists)
                    }
                    .fixedSize()
                }
            }
        }
    }

    private func page(_ playlist: LocalPlaylist) -> some View {
        let tracks = dragOrder ?? playlist.tracks
        let cover = playlist.tracks.first(where: { $0.artworkUrl != nil })?.artworkUrl
        return CatalogPage {
            VStack(alignment: .leading, spacing: 20) {
                CatalogPanel {
                    HStack(alignment: .center, spacing: 20) {
                        ZStack {
                            Theme.white(0.05)
                            if cover != nil {
                                ArtworkImage(url: cover, size: "t500x500") { Theme.white(0.05) }
                            } else {
                                Icon("ListMusic", size: 32).foregroundStyle(Theme.white(0.45))
                            }
                        }
                        .frame(width: 128, height: 128)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                CatalogTitle(text: playlist.title)
                                Text(L("playlist.tracks", ["count": playlist.tracks.count]))
                                    .font(.ui(14)).monospacedDigit()
                                    .foregroundStyle(Theme.white(0.6))
                            }
                            FlowLayout(spacing: 8) {
                                CatalogButton(icon: "Play", label: L("track.play"), primary: true) { play(playlist.tracks) }
                                    .disabled(playlist.tracks.isEmpty)
                                    .opacity(playlist.tracks.isEmpty ? 0.5 : 1)
                                CatalogButton(icon: "Shuffle", label: L("playlist.shuffle")) { play(playlist.tracks, shuffle: true) }
                                    .disabled(playlist.tracks.isEmpty)
                                    .opacity(playlist.tracks.isEmpty ? 0.5 : 1)
                                CatalogButton(icon: "Plus", label: L("playlist.addTracks")) {
                                    withAnimation(Theme.ease(0.25)) { picking.toggle() }
                                }
                                PlaylistCatalogIconButton(icon: "Trash2") { deleting = true }
                                    .help(L("playlist.delete"))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if picking {
                    PlaylistTrackPicker(urn: urn, tracks: playlist.tracks)
                        .transition(.opacity)
                }

                PlaylistSequenceList(
                    tracks: tracks,
                    isOwner: true,
                    onMove: { from, to in move(from, to, base: tracks) },
                    onCommit: { commit() },
                    onRemove: { store.remove($0, from: urn) }
                )
            }
        }
        .playlistModal($deleting) {
            PlaylistConfirmDialog(
                title: L("playlist.delete"),
                message: L("playlist.deleteConfirm", ["title": playlist.title]),
                confirmLabel: L("playlist.delete"),
                cancelLabel: L("common.back"),
                onCancel: { deleting = false },
                onConfirm: {
                    deleting = false
                    store.delete(urn)
                    Task { await SidebarPlaylists.shared.refresh() }
                    Router.shared.go(.libraryPlaylists)
                }
            )
        }
    }

    private func play(_ tracks: [Track], shuffle: Bool = false) {
        let queue = shuffle ? tracks.shuffled() : tracks
        guard let first = queue.first else { return }
        PlayerStore.shared.play(first, queue: queue)
    }

    private func move(_ from: String, _ to: String, base: [Track]) {
        var next = base
        guard let a = next.firstIndex(where: { $0.urn == from }),
              let b = next.firstIndex(where: { $0.urn == to }) else { return }
        let moved = next.remove(at: a)
        next.insert(moved, at: b)
        dragOrder = next
    }

    /// LocalPlaylists has no reorder API: rewrite the list by removing every
    /// track and re-adding in the new order.
    private func commit() {
        guard let order = dragOrder else { return }
        for t in order { store.remove(t.urn, from: urn) }
        for t in order { store.add(t, to: urn) }
        dragOrder = nil
    }
}

/// `.catalog-action` with only an icon.
struct PlaylistCatalogIconButton: View {
    let icon: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 15)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .foregroundStyle(Color(hex: "#f3f3f3")!)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(hover ? 0.10 : 0.045)))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.10)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
    }
}

/// `PlaylistTrackPicker` — search SC (debounced 240ms) or pick from likes.
private struct PlaylistTrackPicker: View {
    let urn: String
    let tracks: [Track]
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var loading = false
    @State private var likes = LikesStore.shared

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let choices = Array((q.isEmpty ? likes.tracks : results).prefix(20))
        let existing = Set(tracks.map(\.urn))
        CatalogPanel {
            VStack(alignment: .leading, spacing: 12) {
                CatalogSearch(text: $query, placeholder: L("library.searchSongs"))
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(choices, id: \.urn) { t in
                            PlaylistPickerRow(track: t, added: existing.contains(t.urn)) {
                                LocalPlaylists.shared.add(t, to: urn)
                            }
                        }
                        if choices.isEmpty {
                            Text(q.isEmpty ? L("library.noLikedTracks") : (loading ? L("catalog.loading") : L("library.noMatches")))
                                .font(.ui(14)).foregroundStyle(Theme.white(0.6))
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: (NSScreen.main?.visibleFrame.height ?? 800) * 0.45)
                .fixedSize(horizontal: false, vertical: choices.count < 8)
            }
            .padding(16)
        }
        .task(id: q) {
            guard !q.isEmpty else { results = []; return }
            loading = true
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled else { return }
            let page: Page<Track>? = try? await API.shared.get("/tracks?q=\(API.enc(q))&page=1&page_size=20")
            guard !Task.isCancelled else { return }
            results = page?.collection ?? []
            loading = false
        }
    }
}

private struct PlaylistPickerRow: View {
    let track: Track
    let added: Bool
    let onAdd: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HoverText(text: track.title, size: 13, weight: .medium, color: Theme.white(0.9), hoverColor: .white)
                    .onTapGesture { Router.shared.go(.track(track.urn)) }
                PlaylistArtistLink(track: track, size: 11, color: Theme.white(0.4), hoverColor: Theme.white(0.75), underline: false)
            }
            Spacer(minLength: 8)
            CatalogButton(icon: nil, label: added ? L("playlist.alreadyAdded") : L("playlist.addTrack"), action: onAdd)
                .disabled(added)
                .opacity(added ? 0.5 : 1)
                .fixedSize()
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.white(0.05) : .clear))
        .onHover { hover = $0 }
    }
}
