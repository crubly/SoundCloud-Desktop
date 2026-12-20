import AppKit
import SwiftUI

/// `pages/UserPage.tsx` — IdentityHub, inline tab strip + UserSearchBox,
/// tab content panel.
struct UserScreen: View {
    let urn: String

    @State private var user: UserLite?
    @State private var webProfiles: [WebProfile] = []
    @State private var tab: UserTab = .popular
    @State private var searchInput = ""
    @State private var debounced = ""
    @State private var width: CGFloat = 1000
    @State private var auth = AuthStore.shared

    var body: some View {
        Group {
            if let user {
                VStack(alignment: .leading, spacing: 0) {
                    UserIdentityHub(user: user, webProfiles: webProfiles,
                                    isOwnProfile: auth.user?.urn == user.urn, compact: width < 640)
                    header(user)
                        .padding(.top, 32)
                        .padding(.bottom, 20)
                    UserTabContent(urn: urn, tab: tab, query: debounced)
                        .padding(width >= 768 ? 16 : 8)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.02)))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 1))
                }
                .frame(maxWidth: 1480, alignment: .leading)
                .padding(.horizontal, width >= 768 ? 32 : 16)
                .padding(.top, width >= 768 ? 48 : 32)
                .padding(.bottom, 128)
                .frame(maxWidth: .infinity)
            } else {
                TrackSpinner(size: 28, opacity: 0.3)
                    .frame(maxWidth: .infinity, minHeight: 600)
            }
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
        .debugScroll()
        .task(id: urn) {
            user = nil; webProfiles = []; tab = .popular
            user = try? await API.shared.get("/users/\(API.enc(urn))")
            webProfiles = (try? await API.shared.get("/users/\(API.enc(urn))/web-profiles", as: [Lenient<WebProfile>].self))?.compactMap(\.value) ?? []
        }
        .onChange(of: tab) { _, _ in searchInput = ""; debounced = "" }
        .task(id: searchInput) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            debounced = searchInput.trimmingCharacters(in: .whitespaces)
        }
    }

    @ViewBuilder
    private func header(_ u: UserLite) -> some View {
        let items: [(UserTab, String, Int?)] = [
            (.popular, L("user.popular"), nil),
            (.tracks, L("user.tracks"), u.trackCount),
            (.playlists, L("user.playlists"), u.playlistCount),
            (.likes, L("user.likes"), u.likesCount),
            (.followers, L("user.followers"), u.followersCount),
            (.following, L("user.following"), u.followingsCount),
        ]
        let box = UserSearchBox(text: $searchInput,
                                scopeLabel: L("user.\(tab == .playlists ? "playlists" : "tracks")"),
                                disabled: !tab.searchable)
        if width >= 768 {
            HStack(alignment: .center, spacing: 12) {
                UserTabStrip(items: items, active: $tab)
                Spacer(minLength: 0)
                box.frame(width: 288)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) { UserTabStrip(items: items, active: $tab) }
                box
            }
        }
    }
}

enum UserTab: String, CaseIterable {
    case popular, tracks, playlists, likes, followers, following
    var searchable: Bool { self == .popular || self == .tracks || self == .playlists }
}

struct WebProfile: Decodable, Identifiable {
    var id: String
    var url: String
    var title: String
    var service: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        id = c.str("id") ?? UUID().uuidString
        url = c.str("url") ?? ""
        title = c.str("title") ?? c.str("username") ?? url
        service = c.str("service") ?? ""
    }
}

/// Inline tab strip: p-1 rounded bg-white/4 border-white/7; tabs px-3 py-1.5 12.5 medium.
struct UserTabStrip: View {
    let items: [(UserTab, String, Int?)]
    @Binding var active: UserTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.0) { id, label, count in
                UserTabButton(label: label, count: count, active: active == id) { active = id }
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.04)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07), lineWidth: 1))
    }
}

private struct UserTabButton: View {
    let label: String
    let count: Int?
    let active: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label).font(.ui(12.5, .medium))
                if let count { Text(fc(count)).font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.35)) }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .foregroundStyle(active ? .white : hover ? Theme.white(0.85) : Theme.white(0.55))
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(active ? Theme.white(0.11) : .clear))
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }
}

/// `UserSearchBox` — search icon, input, clear X, "DB" badge.
struct UserSearchBox: View {
    @Binding var text: String
    let scopeLabel: String
    let disabled: Bool
    @State private var hover = false
    @State private var clearHover = false
    @FocusState private var focused: Bool
    @Environment(\.accent) private var accent

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        HStack(spacing: 0) {
            Icon("Search", size: 16).foregroundStyle(Theme.white(disabled ? 0.15 : 0.35))
                .padding(.leading, 14).padding(.trailing, 10)
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(disabled ? L("user.search.unavailable") : L("user.search.placeholder", ["scope": scopeLabel]))
                        .font(.ui(13)).foregroundStyle(Theme.white(disabled ? 0.15 : 0.3)).lineLimit(1)
                        .allowsHitTesting(false)
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.ui(13))
                    .foregroundStyle(disabled ? Theme.white(0.3) : .white)
                    .focused($focused)
                    .disabled(disabled)
            }
            HStack(spacing: 6) {
                if !text.isEmpty && !disabled {
                    Button { text = "" } label: {
                        Icon("X", size: 12)
                            .foregroundStyle(Theme.white(clearHover ? 0.8 : 0.3))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(clearHover ? Theme.white(0.08) : .clear))
                    }
                    .buttonStyle(.plain)
                    .onHover { clearHover = $0 }
                    .help(L("user.search.clear"))
                }
                HStack(spacing: 4) {
                    Icon("Database", size: 9)
                    Text(L("search.source.dbBadge").uppercased()).font(.ui(10, .semibold)).tracking(1)
                }
                .foregroundStyle(Theme.white(0.4))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Theme.white(0.04)))
                .overlay(Capsule().strokeBorder(Theme.white(0.05), lineWidth: 1))
                .help(L("search.source.dbHint"))
            }
            .padding(.leading, 8).padding(.trailing, 8)
        }
        .frame(height: 40)
        .background(shape.fill(disabled ? Theme.white(0.015) : focused ? Theme.white(0.06) : hover ? Theme.white(0.05) : Theme.white(0.03)))
        .overlay(shape.strokeBorder(disabled ? Theme.white(0.03) : focused ? accent.opacity(0.3) : Theme.white(0.05), lineWidth: 1))
        .contentShape(shape)
        .onTapGesture { if !disabled { focused = true } }
        .onHover { h in withAnimation(.easeOut(duration: 0.3)) { hover = h } }
    }
}
