import SwiftUI

// `components/music/AddToPlaylistDialog.tsx`, `CreatePlaylistDialog.tsx`
// rendered in the `components/ui/Modal.tsx` card (size sm = 420).

/// `ModalContent size="sm"` card: #18181b, 1px white/.10, radius 12, p-5,
/// space-y-4, close × at top-right 16.
struct LibraryModalCard<Content: View>: View {
    let title: String
    let onClose: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var hoverClose = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.ui(16, .bold))
                .tracking(-0.4)
                .foregroundStyle(Theme.white(0.92))
            content()
        }
        .padding(20)
        .frame(width: 420, alignment: .leading)
        .background(shape.fill(Color(hex: "#18181b")!))
        .overlay(shape.strokeBorder(Theme.white(0.10)))
        .clipShape(shape)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Icon("X", size: 16)
                    .foregroundStyle(hoverClose ? Theme.white(0.9) : Theme.white(0.4))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(hoverClose ? Theme.white(0.08) : .clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L("common.close"))
            .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hoverClose = h } }
            .padding(16)
        }
        .shadow(color: .black.opacity(0.55), radius: 25, y: 25)
        .onExitCommand(perform: onClose)
    }
}

/// `CreatePlaylistForm`
struct LibraryCreatePlaylistForm: View {
    var tracks: [Track] = []
    let onCreated: (String) -> Void
    @State private var title = ""
    @FocusState private var focused: Bool

    var body: some View {
        let canSubmit = !title.trimmingCharacters(in: .whitespaces).isEmpty
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("playlist.playlistName"))
                    .font(.ui(12, .medium))
                    .foregroundStyle(Theme.white(0.65))
                TextField("", text: $title)
                    .textFieldStyle(.plain)
                    .font(.ui(14))
                    .foregroundStyle(Theme.white(0.95))
                    .focused($focused)
                    .onSubmit(submit)
                    .onChange(of: title) { _, v in if v.count > 120 { title = String(v.prefix(120)) } }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.25)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.white(0.10)))
            }
            HStack {
                Spacer()
                CatalogButton(icon: nil, label: L("playlist.create"), primary: true, action: submit)
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.45)
            }
        }
        .onAppear { focused = true }
    }

    private func submit() {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let p = LocalPlaylists.shared.create(t)
        for track in tracks { LocalPlaylists.shared.add(track, to: p.urn) }
        Task { await SidebarPlaylists.shared.refresh() }
        onCreated(p.urn)
    }
}

/// `CreatePlaylistDialog` content.
struct LibraryCreatePlaylistDialog: View {
    let onClose: () -> Void
    let onCreated: (String) -> Void

    var body: some View {
        LibraryModalCard(title: L("playlist.newPlaylist"), onClose: onClose) {
            LibraryCreatePlaylistForm { urn in
                onClose()
                onCreated(urn)
            }
        }
    }
}

/// `AddToPlaylistDialog` content.
struct LibraryAddToPlaylistDialog: View {
    let tracks: [Track]
    let onClose: () -> Void
    @State private var local = LocalPlaylists.shared
    @State private var remote: [Playlist] = []
    @State private var creating = false
    @Environment(\.accent) private var accent

    var body: some View {
        let localUrns = Set(local.playlists.map(\.urn))
        let remoteShown = remote.filter { !$0.urn.isEmpty && !localUrns.contains($0.urn) }
        LibraryModalCard(title: L("playlist.addToPlaylist"), onClose: onClose) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(local.playlists) { p in
                        let existing = Set(p.tracks.map(\.urn))
                        let added = tracks.allSatisfy { existing.contains($0.urn) }
                        PlaylistPickRow(title: p.title, iconColor: Theme.white(0.55), added: added) {
                            for t in tracks { LocalPlaylists.shared.add(t, to: p.urn) }
                            Toasts.shared.show(L("playlist.addedToPlaylist"))
                            onClose()
                        }
                    }
                    ForEach(remoteShown) { p in
                        let existing = Set((p.tracks ?? []).map(\.urn))
                        let added = !(p.tracks ?? []).isEmpty && tracks.allSatisfy { existing.contains($0.urn) }
                        PlaylistPickRow(title: p.title, iconColor: accent, added: added) {
                            Task {
                                do {
                                    _ = try await API.shared.data("PUT", "/me/playlists/\(API.enc(p.urn))/tracks",
                                                                  body: ["trackIds": tracks.map(\.numericId)])
                                    Toasts.shared.show(L("playlist.addedToPlaylist"))
                                    onClose()
                                } catch {
                                    Toasts.shared.show(String(describing: error), error: true)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 360)
            .fixedSize(horizontal: false, vertical: true)

            if creating {
                LibraryCreatePlaylistForm(tracks: tracks) { _ in
                    Toasts.shared.show(L("playlist.created"))
                    onClose()
                }
            } else {
                CatalogButton(icon: "Plus", label: L("playlist.newPlaylist")) { creating = true }
            }
        }
        .task {
            guard AuthStore.shared.isAuthenticated else { return }
            if let p: Page<Playlist> = try? await API.shared.get("/me/playlists?page=1&page_size=50") {
                remote = p.collection
            }
        }
    }
}

private struct PlaylistPickRow: View {
    let title: String
    let iconColor: Color
    let added: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Icon("ListMusic", size: 17).foregroundStyle(iconColor)
                Text(title).font(.ui(14)).foregroundStyle(Theme.white(0.85)).lineLimit(1)
                Spacer(minLength: 0)
                if added { Icon("Check", size: 16).foregroundStyle(Theme.white(0.85)) }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover && !added ? Theme.white(0.07) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(added)
        .opacity(added ? 0.55 : 1)
        .onHover { hover = $0 }
    }
}

/// Black/60 scrim + centred card (`.modal-overlay` / `.modal-content`).
private struct LibraryModalSheet<Item: Identifiable, Card: View>: ViewModifier {
    @Binding var item: Item?
    @ViewBuilder var card: (Item) -> Card

    func body(content: Content) -> some View {
        content.sheet(item: $item) { it in
            card(it)
                .padding(1)
                .presentationBackground(.clear)
        }
    }
}

extension View {
    /// Presents `AddToPlaylistDialog` for the bound track.
    func libraryAddToPlaylist(track: Binding<Track?>) -> some View {
        modifier(LibraryModalSheet(item: track) { t in
            LibraryAddToPlaylistDialog(tracks: [t]) { track.wrappedValue = nil }
        })
    }

    /// Presents `CreatePlaylistDialog`; navigates to the new playlist.
    func libraryCreatePlaylist(_ isPresented: Binding<Bool>) -> some View {
        sheet(isPresented: isPresented) {
            LibraryCreatePlaylistDialog(onClose: { isPresented.wrappedValue = false }) { urn in
                Router.shared.go(.playlist(urn))
            }
            .padding(1)
            .presentationBackground(.clear)
        }
    }
}
