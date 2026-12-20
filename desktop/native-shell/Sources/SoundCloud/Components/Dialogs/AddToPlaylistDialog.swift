import SwiftUI

/// `components/music/AddToPlaylistDialog.tsx` — local playlists, then the
/// user's remote ones (not already local), then "New playlist" → inline form.
enum AddToPlaylistDialog {
    static let id = "add-to-playlist"

    @MainActor
    static func present(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        ModalCenter.shared.present(id: id, chrome: .modal(size: .sm, showClose: true)) {
            AddToPlaylistBody(tracks: tracks)
        }
    }

    @MainActor
    static func close() { ModalCenter.shared.dismiss(id, force: true) }
}

private struct RemotePlaylistLite: Decodable {
    struct T: Decodable { let urn: String? }
    let urn: String?
    let title: String?
    let tracks: [T]?
}

private struct RemotePage: Decodable { let collection: [RemotePlaylistLite] }

private struct AddToPlaylistBody: View {
    let tracks: [Track]
    @State private var local = LocalPlaylists.shared
    @State private var auth = AuthStore.shared
    @State private var remote: [RemotePlaylistLite] = []
    @State private var creating = false

    var body: some View {
        let localUrns = Set(local.playlists.map(\.urn))
        let remoteRows = remote.filter { ($0.urn ?? "").isEmpty == false && !localUrns.contains($0.urn ?? "") }
        // ModalContent's `space-y-4` only spaces its own wrapper children,
        // so title / list / action sit flush inside `div.relative`.
        VStack(alignment: .leading, spacing: 0) {
            ModalTitle(text: L("playlist.addToPlaylist"))

            ScrollView(.vertical) {
                VStack(spacing: 4) {
                    ForEach(local.playlists) { p in
                        let existing = Set(p.tracks.map(\.urn))
                        let added = tracks.allSatisfy { existing.contains($0.urn) }
                        PlaylistPickRow(title: p.title, iconAccent: false, added: added) {
                            for t in tracks { LocalPlaylists.shared.add(t, to: p.urn) }
                            Toasts.shared.success(L("playlist.addedToPlaylist"))
                            AddToPlaylistDialog.close()
                        }
                    }
                    ForEach(remoteRows, id: \.urn) { p in
                        let existing = Set((p.tracks ?? []).compactMap(\.urn))
                        let added = !(p.tracks ?? []).isEmpty && tracks.allSatisfy { existing.contains($0.urn) }
                        PlaylistPickRow(title: p.title ?? "", iconAccent: true, added: added) {
                            Task { await addRemote(p.urn ?? "") }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxHeight: (NSApp.keyWindow?.frame.height ?? 820) * 0.44)
            .fixedSize(horizontal: false, vertical: true)

            if creating {
                CreatePlaylistForm(tracks: tracks) { _ in
                    Toasts.shared.success(L("playlist.created"))
                    AddToPlaylistDialog.close()
                }
            } else {
                Button { creating = true } label: {
                    HStack(spacing: 7) {
                        Icon("Plus", size: 16)
                        Text(L("playlist.newPlaylist"))
                    }
                }
                .buttonStyle(CatalogButtonStyle(primary: false))
            }
        }
        .padding(20)
        .task {
            guard auth.isAuthenticated,
                  let page: RemotePage = try? await API.shared.get("/me/playlists?page=1&page_size=50") else { return }
            remote = page.collection
        }
    }

    private func addRemote(_ urn: String) async {
        do {
            try await API.shared.send(
                "PUT", "/me/playlists/\(API.enc(urn))/tracks",
                body: ["trackIds": tracks.map(\.numericId)]
            )
            await SidebarPlaylists.shared.refresh()
            Toasts.shared.success(L("playlist.addedToPlaylist"))
            AddToPlaylistDialog.close()
        } catch {
            Toasts.shared.error(String(describing: error))
        }
    }
}

/// `flex min-h-11 w-full items-center gap-3 rounded-lg px-3 text-sm text-white/85 hover:bg-white/[0.07] disabled:opacity-55`
private struct PlaylistPickRow: View {
    let title: String
    let iconAccent: Bool
    let added: Bool
    let action: () -> Void
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Icon("ListMusic", size: 17)
                    .foregroundStyle(iconAccent ? accent : Theme.white(0.55))
                Text(title)
                    .font(.ui(14))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if added {
                    Icon("Check", size: 16).help(L("playlist.alreadyAdded"))
                }
            }
            .foregroundStyle(Theme.white(0.85))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(hover && !added ? Theme.white(0.07) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(added)
        .opacity(added ? 0.55 : 1)
        .onHover { hover = $0 }
    }
}
