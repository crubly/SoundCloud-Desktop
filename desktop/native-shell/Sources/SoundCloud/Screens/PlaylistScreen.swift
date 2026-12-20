import SwiftUI

/// `pages/PlaylistPage.tsx` — local (`local:playlist:*`) or public playlist.
struct PlaylistScreen: View {
    let urn: String

    var body: some View {
        if urn.hasPrefix("local:playlist:") {
            PlaylistLocalPage(urn: urn).id(urn)
        } else {
            PlaylistPublicPage(urn: urn).id(urn)
        }
    }
}

/// `PublicPlaylistPage`: filter pill, hero, sequence, more crates, delete dialog.
private struct PlaylistPublicPage: View {
    let urn: String

    @State private var detail: PlaylistDetail?
    @State private var serverTracks: [Track] = []
    @State private var localTracks: [Track] = []
    @State private var albumTitles: [String: String] = [:]
    @State private var loading = true
    @State private var failed = false
    @State private var hasNextPage = false
    @State private var fetchingNext = false
    @State private var filter = ""
    @FocusState private var filterFocused: Bool
    @State private var showDelete = false
    @State private var deleteBusy = false
    @State private var pendingMutation = false
    @State private var updateTask: Task<Void, Never>?
    @State private var width: CGFloat = 1000

    @State private var player = PlayerStore.shared
    @State private var settings = SettingsStore.shared
    @State private var auth = AuthStore.shared

    private var isOwner: Bool {
        guard let me = auth.user?.urn, let owner = detail?.playlist.user?.urn else { return false }
        return me == owner
    }

    private var tracks: [Track] { isOwner ? localTracks : serverTracks }

    private var filteredTracks: [Track] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.lowercased().contains(q)
                || ($0.user?.username.lowercased().contains(q) ?? false)
                || ($0.genre?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        let px: CGFloat = width >= 768 ? 32 : 16
        Group {
            if loading || detail == nil {
                VStack(alignment: .leading, spacing: 0) {
                    if failed && !loading {
                        Text(L("common.error")).font(.ui(14)).foregroundStyle(Theme.white(0.4))
                            .frame(maxWidth: .infinity, minHeight: 300)
                    } else {
                        PlaylistHeroSkeleton()
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 40)
            } else if let detail {
                content(detail)
                    .padding(.top, 16)
                    .padding(.bottom, 40)
            }
        }
        .frame(maxWidth: 1320, alignment: .topLeading)
        .padding(.horizontal, px)
        .frame(maxWidth: .infinity, alignment: .top)
        .playlistWidth($width)
        .task(id: urn) { await load() }
        .onDisappear { updateTask?.cancel() }
    }

    @ViewBuilder
    private func content(_ detail: PlaylistDetail) -> some View {
        let urnSet = Set(tracks.map(\.urn))
        let fromThis = player.currentTrack.map { urnSet.contains($0.urn) } ?? false
        let isPlayingFromThis = fromThis && player.isPlaying
        let isPinned = settings.pinnedPlaylists.contains { $0.urn == detail.playlist.urn }
        let trackCount = (detail.playlist.trackCount ?? 0) > 0 ? detail.playlist.trackCount! : tracks.count

        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Spacer()
                filterPill
            }

            PlaylistHeroView(
                detail: detail,
                tracks: tracks,
                isOwner: isOwner,
                isPlaying: isPlayingFromThis,
                isPinned: isPinned,
                trackCount: trackCount,
                onPlayAll: { playAll(fromThis: fromThis, playing: isPlayingFromThis) },
                onShuffle: shuffle,
                onTogglePin: { togglePin(detail, isPinned: isPinned) },
                onDelete: { showDelete = true }
            )

            let filtering = !filter.trimmingCharacters(in: .whitespaces).isEmpty
            PlaylistSequenceList(
                tracks: filteredTracks,
                albumTitles: albumTitles,
                isOwner: isOwner && !filtering,
                onMove: { from, to in move(from, to) },
                onCommit: { debouncedUpdate(successMsg: L("playlist.reordered")) },
                onRemove: isOwner && !filtering ? { removeTrack($0) } : nil,
                onPlay: {},
                hasNextPage: hasNextPage,
                isFetchingNextPage: fetchingNext
            )

            if let u = detail.playlist.user {
                PlaylistMoreCrates(
                    curatorUrn: u.urn,
                    curatorName: u.username.isEmpty ? "SoundCloud" : u.username,
                    excludeUrn: detail.playlist.urn
                )
            }
        }
        .playlistModal($showDelete) {
            PlaylistConfirmDialog(
                title: L("playlist.delete"),
                message: L("playlist.deleteConfirm", ["title": detail.playlist.title]),
                confirmLabel: L("playlist.delete"),
                busy: deleteBusy,
                onCancel: { showDelete = false },
                onConfirm: { delete(detail) }
            )
        }
    }

    /// Top-right "Find in Playlist" liquid pill; widens 220 → 270 on focus.
    private var filterPill: some View {
        HStack(spacing: 8) {
            Icon("Search", size: 13).foregroundStyle(Theme.white(0.45))
            TextField("", text: $filter, prompt: Text(L("playlist.findInPlaylist")).foregroundStyle(Theme.white(0.4)))
                .textFieldStyle(.plain)
                .font(.ui(12.5))
                .foregroundStyle(Theme.white(0.9))
                .focused($filterFocused)
            if !filter.isEmpty {
                PlaylistClearButton { filter = "" }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(width: filterFocused ? 270 : 220, height: 32)
        .liquidPill(Capsule())
        .animation(.easeInOut(duration: 0.2), value: filterFocused)
    }

    // MARK: data

    private func load() async {
        loading = true
        failed = false
        guard let d: PlaylistDetail = try? await API.shared.get("/playlists/\(API.enc(urn))") else {
            failed = true
            loading = false
            return
        }
        // First tracks page (usePlaylistTracks, limit 200, autoFetchAll).
        let size = 200
        var all: [PlaylistTrackEntry] = []
        var page = 1
        var more = false
        if let pg: Page<PlaylistTrackEntry> = try? await API.shared.get(
            "/playlists/\(API.enc(urn))/tracks?page=1&page_size=\(size)") {
            all = pg.collection
            more = pg.hasMore && !pg.collection.isEmpty
        }
        if all.isEmpty { all = d.entries.filter { !$0.track.title.isEmpty } }
        detail = d
        apply(all)
        hasNextPage = more
        loading = false

        while more, !Task.isCancelled {
            fetchingNext = true
            page += 1
            guard let pg: Page<PlaylistTrackEntry> = try? await API.shared.get(
                "/playlists/\(API.enc(urn))/tracks?page=\(page)&page_size=\(size)") else { break }
            all += pg.collection
            apply(all)
            more = pg.hasMore && !pg.collection.isEmpty
        }
        fetchingNext = false
        hasNextPage = false
    }

    private func apply(_ entries: [PlaylistTrackEntry]) {
        var seen = Set<String>()
        let list = entries.filter { seen.insert($0.track.urn).inserted }
        serverTracks = list.map(\.track)
        var titles: [String: String] = [:]
        for e in list { if let a = e.albumTitle { titles[e.track.urn] = a } }
        albumTitles = titles
        if !pendingMutation { localTracks = serverTracks }
    }

    // MARK: actions

    private func playAll(fromThis: Bool, playing: Bool) {
        guard let first = tracks.first else { return }
        if playing { player.pause() }
        else if fromThis { player.resume() }
        else { player.play(first, queue: tracks) }
    }

    private func shuffle() {
        guard let pick = tracks.randomElement() else { return }
        if !player.shuffle { player.shuffle = true }
        player.play(pick, queue: tracks)
    }

    private func togglePin(_ d: PlaylistDetail, isPinned: Bool) {
        if isPinned {
            settings.pinnedPlaylists.removeAll { $0.urn == d.playlist.urn }
            Toasts.shared.show(L("sidebar.unpinned"))
        } else {
            let art = d.playlist.artworkUrl ?? tracks.first(where: { $0.artworkUrl != nil })?.artworkUrl
            settings.pinnedPlaylists.append(PinnedPlaylist(urn: d.playlist.urn, title: d.playlist.title, artworkUrl: art))
            Toasts.shared.show(L("sidebar.pinned"))
        }
        Task { await SidebarPlaylists.shared.refresh() }
    }

    private func move(_ from: String, _ to: String) {
        guard let a = localTracks.firstIndex(where: { $0.urn == from }),
              let b = localTracks.firstIndex(where: { $0.urn == to }) else { return }
        pendingMutation = true
        let moved = localTracks.remove(at: a)
        localTracks.insert(moved, at: b)
    }

    private func removeTrack(_ trackUrn: String) {
        localTracks.removeAll { $0.urn == trackUrn }
        debouncedUpdate(successMsg: L("playlist.trackRemoved"))
    }

    /// 600ms debounce → `POST /playlists/{urn}/tracks {order}`; revert on error.
    private func debouncedUpdate(successMsg: String?) {
        pendingMutation = true
        updateTask?.cancel()
        let order = localTracks.map(\.urn)
        updateTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            do {
                try await API.shared.send("POST", "/playlists/\(API.enc(urn))/tracks", body: ["order": order])
                pendingMutation = false
                if let successMsg { Toasts.shared.show(successMsg) }
            } catch {
                pendingMutation = false
                localTracks = serverTracks
            }
        }
    }

    private func delete(_ d: PlaylistDetail) {
        deleteBusy = true
        Task {
            do {
                try await API.shared.send("DELETE", "/playlists/\(API.enc(d.playlist.urn))")
                deleteBusy = false
                showDelete = false
                Toasts.shared.show(L("playlist.deleted"))
                Task { await SidebarPlaylists.shared.refresh() }
                Router.shared.back()
            } catch {
                deleteBusy = false
            }
        }
    }
}

/// 16×16 round X (filter clear).
private struct PlaylistClearButton: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon("X", size: 12)
                .foregroundStyle(hover ? .white : Theme.white(0.4))
                .frame(width: 16, height: 16)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
