import SwiftUI

/// `components/layout/Sidebar.tsx` + `.liquid-sidebar` / `.sidebar-link` CSS.
struct Sidebar: View {
    let collapsed: Bool
    var compact = false

    @State private var router = Router.shared
    @State private var auth = AuthStore.shared
    @State private var settings = SettingsStore.shared
    @State private var playlists = SidebarPlaylists.shared
    @State private var updater = ShellUpdater.shared
    @State private var local = LocalPlaylists.shared

    var body: some View {
        VStack(spacing: 0) {
            // .sidebar-top — h-13, justify-end, px-3; collapsed → centered + mt-22 (mac)
            HStack {
                if !collapsed { Spacer(minLength: 0) }
                if !compact {
                    SidebarTool(
                        icon: collapsed ? "PanelLeftOpen" : "PanelLeftClose",
                        size: 17,
                        title: collapsed ? L("nav.expand") : L("nav.collapse")
                    ) { settings.sidebarCollapsed.toggle() }
                }
            }
            .frame(height: 52)
            .padding(.horizontal, collapsed ? 0 : 12)
            .frame(maxWidth: .infinity)
            .padding(.top, collapsed && !compact ? 22 : 0)
            .background(WindowDragArea())

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 2) {
                        if let info = updater.updateInfo, info.available {
                            SidebarUpdateLink(
                                version: info.latestVersion,
                                collapsed: collapsed,
                                disabled: updater.updating
                            ) { Task { await updater.startUpdate() } }
                        }
                        link(.home, "Home", L("nav.home"))
                        link(.new, "LayoutGrid", L("sidebar.new"))
                        link(.radio, "Radio", L("sidebar.radio"))
                        link(.search, "Search", L("nav.search"))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        if !collapsed {
                            Text(L("nav.library"))
                                .font(.ui(12, .medium))
                                .foregroundStyle(Theme.white(0.5))
                                .padding(.horizontal, 10)
                                .padding(.bottom, 4)
                        }
                        link(.libraryArtists, "MicVocal", L("sidebar.artists"))
                        link(.libraryAlbums, "Disc3", L("sidebar.albums"))
                        link(.librarySongs, "Music", L("sidebar.songs"))
                        link(.offline, "Download", L("nav.offline"))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if !collapsed {
                                Text(L("sidebar.playlists"))
                                    .font(.ui(12, .medium))
                                    .foregroundStyle(Theme.white(0.5))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            SidebarTool(icon: "Plus", size: 17, title: L("playlist.newPlaylist")) {
                                CreatePlaylistDialog.present()
                            }
                        }
                        .frame(minHeight: 28)
                        .padding(.leading, collapsed ? 0 : 10)
                        .frame(maxWidth: .infinity)

                        link(.libraryPlaylists, "ListMusic", L("sidebar.allPlaylists"))
                        link(.libraryLikes, "Star", L("sidebar.favouriteSongs"))
                        ForEach(playlists.items, id: \.urn) { p in
                            SidebarLink(
                                label: p.title,
                                active: router.current == .playlist(p.urn),
                                collapsed: collapsed,
                                icon: {
                                    if p.artworkUrl != nil {
                                        ArtworkImage(p.artworkUrl, size: "small")
                                            .frame(width: 20, height: 20)
                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    } else {
                                        Icon("ListMusic", size: 17)
                                    }
                                }
                            ) { router.go(.playlist(p.urn)) }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }

            // .sidebar-footer — border-t white/.07, px-3 py-2.5
            Rectangle().fill(Theme.white(0.07)).frame(height: 1)
            let footer = Group {
                if let user = auth.user {
                    SidebarTool(title: user.username) {
                        router.go(.user(user.urn))
                    } label: {
                        if user.avatarUrl != nil {
                            ArtworkImage(user.avatarUrl, size: "small")
                                .frame(width: 24, height: 24)
                                .clipShape(Circle())
                        } else {
                            Icon("Users", size: 16)
                        }
                    }
                } else {
                    SidebarTool(icon: "Users", size: 16, title: L("auth.signInSoundCloud")) { auth.login() }
                }
                Spacer(minLength: 0)
                SidebarTool(icon: "Globe", size: 16, title: settings.language.uppercased()) {
                    settings.cycleLanguage()
                }
                Spacer(minLength: 0)
                SidebarTool(icon: "Settings", size: 16, title: L("nav.settings"), active: router.current == .settings) {
                    router.go(.settings)
                }
            }
            Group {
                if collapsed {
                    VStack(spacing: 4) { footer }
                        .frame(maxWidth: .infinity)
                } else {
                    HStack(spacing: 4) {
                        footer
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxHeight: .infinity)
        .background {
            // .liquid-sidebar: rgb(20 20 22 / .84) + blur(20) over native vibrancy
            ZStack {
                VisualEffect(material: .sidebar, blending: .behindWindow)
                Color.rgb(20, 20, 22, 0.84)
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.white(0.09)).frame(width: 1)
        }
        .task(id: auth.user?.urn) { await playlists.refresh() }
        .onChange(of: local.playlists.map(\.urn)) { _, _ in Task { await playlists.refresh() } }
        .onChange(of: settings.pinnedPlaylists) { _, _ in Task { await playlists.refresh() } }
    }

    private func link(_ route: Route, _ icon: String, _ label: String) -> some View {
        SidebarLink(label: label, active: router.current == route, collapsed: collapsed, icon: {
            Icon(icon, size: 17)
        }) { router.go(route) }
    }
}

struct SidebarLink<IconView: View>: View {
    let label: String
    let active: Bool
    let collapsed: Bool
    @ViewBuilder var icon: () -> IconView
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                icon().frame(width: 22)
                if !collapsed {
                    Text(label)
                        .font(.ui(13, active ? .semibold : .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, collapsed ? 0 : 9)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: collapsed ? .center : .leading)
            .foregroundStyle(active ? Color(hex: "#f3f3f3")! : hover ? .white : Theme.white(0.65))
            .background(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(active ? Theme.white(0.12) : hover ? Theme.white(0.06) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .help(label)
    }
}

/// "Update vX" — `mb-0.5 gap-2.5 rounded-lg px-2.5 py-2 text-[13px] font-medium
/// text-blue-400 hover:bg-white/[0.04] hover:text-blue-300 disabled:opacity-50`.
struct SidebarUpdateLink: View {
    let version: String
    let collapsed: Bool
    let disabled: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let label = "\(L("common.update", fallback: "Update")) v\(version)"
        Button(action: action) {
            HStack(spacing: 10) {
                Icon("Download", size: 17).foregroundStyle(Color.rgb(96, 165, 250))
                if !collapsed {
                    Text(label)
                        .font(.ui(13, .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(hover && !disabled ? Color.rgb(147, 197, 253) : Color.rgb(96, 165, 250))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hover && !disabled ? Theme.white(0.04) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .padding(.bottom, 2)
        .onHover { hover = $0 }
        .help(label)
    }
}

/// `.sidebar-tool` — 32×32 rounded icon button.
struct SidebarTool<Label: View>: View {
    var title: String
    var active = false
    let action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(width: 32, height: 32)
                .foregroundStyle(active ? Color(hex: "#f3f3f3")! : hover ? .white : Theme.white(0.65))
                .background(
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .fill(active ? Theme.white(0.12) : hover ? Theme.white(0.06) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .help(title)
    }
}

extension SidebarTool where Label == Icon {
    init(icon: String, size: CGFloat, title: String, active: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.active = active
        self.action = action
        self.label = { Icon(icon, size: size) }
    }
}

/// Remote `/me/playlists` + local playlists + pinned, de-duplicated by urn.
@MainActor
@Observable
final class SidebarPlaylists {
    static let shared = SidebarPlaylists()
    struct Item: Hashable { var urn: String; var title: String; var artworkUrl: String? }
    private(set) var items: [Item] = []
    private(set) var remote: [Playlist] = []

    func refresh() async {
        if AuthStore.shared.user != nil,
           let page: Page<Playlist> = try? await API.shared.get("/me/playlists?page=1&page_size=100") {
            remote = page.collection
        }
        var seen = Set<String>()
        var out: [Item] = []
        for p in remote where seen.insert(p.urn).inserted {
            out.append(Item(urn: p.urn, title: p.title, artworkUrl: p.displayArtwork))
        }
        for p in LocalPlaylists.shared.playlists where seen.insert(p.urn).inserted {
            out.append(Item(urn: p.urn, title: p.title, artworkUrl: p.tracks.first { $0.artworkUrl != nil }?.artworkUrl))
        }
        for p in SettingsStore.shared.pinnedPlaylists where seen.insert(p.urn).inserted {
            out.append(Item(urn: p.urn, title: p.title, artworkUrl: p.artworkUrl))
        }
        items = out
    }
}
