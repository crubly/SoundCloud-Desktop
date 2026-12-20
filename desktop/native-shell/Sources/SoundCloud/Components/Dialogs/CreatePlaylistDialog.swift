import SwiftUI

/// `components/music/CreatePlaylistDialog.tsx` — `ModalContent size="sm" className="space-y-4 p-5"`.
enum CreatePlaylistDialog {
    /// Opens the dialog; default `onCreated` navigates to the new playlist
    /// (what Sidebar's `+` and the catalog "New playlist" buttons do).
    @MainActor
    static func present(tracks: [Track] = [], onCreated: ((String) -> Void)? = nil) {
        let id = "create-playlist"
        ModalCenter.shared.present(id: id, chrome: .modal(size: .sm, showClose: true)) {
            VStack(alignment: .leading, spacing: 0) {
                ModalTitle(text: L("playlist.newPlaylist"))
                CreatePlaylistForm(tracks: tracks) { urn in
                    ModalCenter.shared.dismiss(id, force: true)
                    if let onCreated { onCreated(urn) } else { Router.shared.go(.playlist(urn)) }
                }
            }
            .padding(20)
        }
    }

    /// `createLocalPlaylist(name, tracks)` from `stores/playlists.ts`.
    @MainActor
    static func createLocal(_ name: String, tracks: [Track]) -> String? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let p = LocalPlaylists.shared.create(title)
        for t in tracks { LocalPlaylists.shared.add(t, to: p.urn) }
        Task { await SidebarPlaylists.shared.refresh() }
        return p.urn
    }
}

/// `CreatePlaylistForm` — label + input, primary submit on the right.
struct CreatePlaylistForm: View {
    var tracks: [Track] = []
    let onCreated: (String) -> Void
    @State private var title = ""
    @State private var pending = false

    private var canSubmit: Bool { !pending && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("playlist.playlistName"))
                    .font(.ui(12, .medium))
                    .foregroundStyle(Theme.white(0.65))
                    .frame(height: 18)
                TextField("", text: $title)
                    .textFieldStyle(.plain)
                    .font(.ui(14))
                    .foregroundStyle(Theme.white(0.95))
                    .disabled(pending)
                    .onChange(of: title) { _, v in if v.count > 120 { title = String(v.prefix(120)) } }
                    .onSubmit(submit)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.1), lineWidth: 1))
            }
            HStack {
                Spacer(minLength: 0)
                Button(action: submit) {
                    Text(pending ? L("playlist.creating") : L("playlist.create"))
                }
                .buttonStyle(CatalogButtonStyle(primary: true))
                .disabled(!canSubmit)
            }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        pending = true
        defer { pending = false }
        if let urn = CreatePlaylistDialog.createLocal(title, tracks: tracks) { onCreated(urn) }
    }
}
