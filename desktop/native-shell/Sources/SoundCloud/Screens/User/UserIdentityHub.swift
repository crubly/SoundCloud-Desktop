import AppKit
import SwiftUI

// `components/user/IdentityHub.tsx`, `FollowBtn.tsx`, `UserChips.tsx`
// (VerifiedBadge, getWebIcon), `ui/CopyLinkButton.tsx`.

/// Lucide paths not in the shared icon set.
enum UserExtraIcons {
    static let paths: [String: [String]] = [
        "Instagram": [
            "M7 2h10a5 5 0 0 1 5 5v10a5 5 0 0 1-5 5H7a5 5 0 0 1-5-5V7a5 5 0 0 1 5-5z",
            "M16 11.37A4 4 0 1 1 12.63 8 4 4 0 0 1 16 11.37z",
            "M17.5 6.5h.01",
        ],
        "Twitter": [
            "M22 4s-.7 2.1-2 3.4c1.6 10-9.4 17.3-18 11.6 2.2.1 4.4-.6 6-2C3 15.5.5 9.6 3 5c2.2 2.6 5.6 4.1 9 4-.9-4.2 4-6.6 7-3.8 1.1 0 3-1.2 3-1.2z",
        ],
        "Youtube": [
            "M2.5 17a24.12 24.12 0 0 1 0-10 2 2 0 0 1 1.4-1.4 49.56 49.56 0 0 1 16.2 0A2 2 0 0 1 21.5 7a24.12 24.12 0 0 1 0 10 2 2 0 0 1-1.4 1.4 49.55 49.55 0 0 1-16.2 0A2 2 0 0 1 2.5 17",
            "m10 15 5-3-5-3z",
        ],
    ]
}

/// Icon that falls back to `UserExtraIcons` for brand glyphs.
struct UserIcon: View {
    let name: String
    var size: CGFloat = 14
    var strokeWidth: CGFloat = 2
    var body: some View {
        if let p = UserExtraIcons.paths[name] {
            SVGShape(paths: p)
                .stroke(style: StrokeStyle(lineWidth: strokeWidth * size / 24, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
        } else {
            Icon(name, size: size, strokeWidth: strokeWidth)
        }
    }

    /// `getWebIcon(service)`
    static func web(_ service: String) -> String {
        switch service.lowercased() {
        case "instagram": return "Instagram"
        case "twitter": return "Twitter"
        case "youtube": return "Youtube"
        case "personal": return "Globe"
        default: return "LinkIcon"
        }
    }
}

struct UserIdentityHub: View {
    let user: UserLite
    let webProfiles: [WebProfile]
    let isOwnProfile: Bool
    let compact: Bool

    var body: some View {
        let layout = compact
            ? AnyLayout(VStackLayout(alignment: .center, spacing: 28))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 28))
        layout {
            ZStack {
                Theme.white(0.06)
                if user.avatarUrl != nil {
                    ArtworkImage(url: user.avatarUrl, size: "t500x500") { Theme.white(0.06) }
                } else {
                    Icon("User", size: 48).foregroundStyle(Theme.white(0.25))
                }
            }
            .frame(width: compact ? 152 : 168, height: compact ? 152 : 168)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Theme.white(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.65), radius: 25, y: 20)

            VStack(alignment: compact ? .center : .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(user.username)
                        .font(.ui(compact ? 28 : 34, .bold))
                        .tracking(-0.025 * (compact ? 28 : 34))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(height: (compact ? 28 : 34) * 1.25)
                    if user.verified == true { UserVerifiedBadge() }
                }
                let meta = metaParts
                if !meta.isEmpty {
                    TrackFlowLayout(spacing: 8, lineSpacing: 4, centered: compact) {
                        ForEach(Array(meta.enumerated()), id: \.offset) { idx, part in
                            HStack(spacing: 8) {
                                if idx > 0 { Text("·").foregroundStyle(Theme.white(0.25)) }
                                Text(part)
                            }
                            .font(.ui(13, .medium)).monospacedDigit()
                            .foregroundStyle(Theme.white(0.55))
                            .frame(height: 19.5)
                        }
                    }
                }
                if let d = user.description, !d.isEmpty {
                    Text(d).font(.ui(13)).foregroundStyle(Theme.white(0.45))
                        .lineSpacing(13 * 0.625 - 3)
                        .lineLimit(2)
                        .multilineTextAlignment(compact ? .center : .leading)
                        .frame(maxWidth: 576, alignment: compact ? .center : .leading)
                        .textSelection(.enabled)
                }
                TrackFlowLayout(spacing: 8, lineSpacing: 8, centered: compact) {
                    if !isOwnProfile { UserFollowButton(userUrn: user.urn) }
                    if let link = user.permalinkUrl {
                        CopyLinkButton(url: link)
                            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.04)))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 1))
                    }
                    ForEach(webProfiles) { UserWebLink(link: $0) }
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
        }
        .padding(.bottom, 8)
    }

    private var metaParts: [String] {
        var p: [String] = []
        if let n = user.followersCount { p.append("\(fc(n)) \(L("user.followers").lowercased())") }
        if let n = user.followingsCount { p.append("\(fc(n)) \(L("user.following").lowercased())") }
        if let n = user.trackCount { p.append("\(fc(n)) \(L("user.tracks").lowercased())") }
        if let n = user.likesCount { p.append("\(fc(n)) \(L("user.likes").lowercased())") }
        let place = [user.city, user.countryCode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        if !place.isEmpty { p.append(place) }
        return p
    }
}

/// `VerifiedBadge` — 24px blue-500 disc, ring white/20, glow, Check 13 / stroke 3.5.
struct UserVerifiedBadge: View {
    var body: some View {
        Icon("Check", size: 13, strokeWidth: 3.5).foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Circle().fill(Color(hex: "#3b82f6")!))
            .overlay(Circle().strokeBorder(Theme.white(0.2), lineWidth: 2))
            .shadow(color: Color.rgb(59, 130, 246, 0.55), radius: 8)
            .help(L("user.verifiedArtist"))
    }
}

private struct UserWebLink: View {
    let link: WebProfile
    @State private var hover = false
    var body: some View {
        Button { if let u = URL(string: link.url) { NSWorkspace.shared.open(u) } } label: {
            HStack(spacing: 6) {
                UserIcon(name: UserIcon.web(link.service), size: 14).foregroundStyle(Theme.white(0.45))
                Text(link.title).font(.ui(11.5, .medium)).lineLimit(1).frame(maxWidth: 140, alignment: .leading).fixedSize()
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(hover ? .white : Theme.white(0.6))
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.white(0.07) : Theme.white(0.03)))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// `CopyLinkButton` (md) — px-4 py-2.5 12px, emerald when copied (2s).
struct CopyLinkButton: View {
    let url: String
    var small = false
    @State private var copied = false
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(TrackCopyLinkButton.clean(url), forType: .string)
            withAnimation(Theme.ease(0.3)) { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation(Theme.ease(0.3)) { copied = false } }
        } label: {
            HStack(spacing: 6) {
                Icon(copied ? "Check" : "LinkIcon", size: small ? 13 : 15)
                Text(copied ? L("auth.copied") : L("auth.copyLink")).font(.ui(small ? 11 : 12, .medium))
            }
            .padding(.horizontal, small ? 12 : 16).padding(.vertical, small ? 6 : 10)
            .foregroundStyle(copied ? Color(hex: "#34d399")! : hover ? Theme.white(0.8) : Theme.white(0.5))
            .background(shape.fill(copied ? Color(hex: "#10b981")!.opacity(0.1) : hover ? Theme.white(0.08) : Theme.white(0.04)))
            .overlay(shape.strokeBorder(copied ? Color(hex: "#10b981")!.opacity(0.2) : hover ? Theme.white(0.1) : Theme.white(0.06), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
    }
}

/// `FollowBtn` — h-11 px-7 pill; white gradient (Follow) / glass (Following).
struct UserFollowButton: View {
    let userUrn: String
    @State private var following = false
    @State private var queryLoading = true
    @State private var loading = false
    @State private var hover = false
    @State private var sweep: CGFloat = -1.2
    @Environment(\.accent) private var accent

    var body: some View {
        let busy = loading || queryLoading
        Button(action: toggle) {
            ZStack {
                Group {
                    if busy {
                        TrackSpinner(size: 14, opacity: following ? 0.8 : 1)
                            .foregroundStyle(following ? Theme.white(0.8) : .black)
                    } else {
                        Text(following ? L("user.following") : L("user.follow"))
                            .font(.ui(13, .semibold)).tracking(0.325)
                    }
                }
            }
            .padding(.horizontal, 28)
            .frame(height: 44)
            .foregroundStyle(following ? (hover ? .white : Theme.white(0.8)) : .black)
            .background(
                Capsule().fill(following
                    ? AnyShapeStyle(Theme.white(0.06))
                    : AnyShapeStyle(LinearGradient(colors: [.white, Color(hex: "#e5e7eb")!], startPoint: .top, endPoint: .bottom)))
            )
            .overlay {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, Theme.white(0.25), .clear], startPoint: .leading, endPoint: .trailing)
                        .offset(x: sweep * g.size.width * 1.05)
                }
                .allowsHitTesting(false)
            }
            .overlay(Capsule().strokeBorder(following ? Theme.white(0.12) : Theme.white(0.4), lineWidth: 0.5))
            .clipShape(Capsule())
            .shadow(color: following ? .clear : accent.opacity(0.28), radius: 16, y: 12)
            .scaleEffect(!following && hover ? 1.03 : 1)
            .fixedSize()
        }
        .buttonStyle(PressScale(scale: following ? 1 : 0.97))
        .disabled(busy)
        .opacity(busy ? 0.6 : 1)
        .onHover { h in
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)) { hover = h }
            if h {
                sweep = -1.2
                withAnimation(.easeInOut(duration: 0.7)) { sweep = 1.2 }
            } else {
                withAnimation(.easeInOut(duration: 0.7)) { sweep = -1.2 }
            }
        }
        .task(id: "\(userUrn)|\(AuthStore.shared.user?.urn ?? "")") {
            queryLoading = true
            defer { queryLoading = false }
            guard let me = AuthStore.shared.user else { return }
            if let d = try? await API.shared.data("GET", "/users/\(API.enc(me.urn))/followings/\(API.enc(userUrn))") {
                // React reads this as `api<boolean>` and the core answers
                // `{"following":…}` — any non-false JSON value is truthy there.
                let obj = try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed)
                if let b = obj as? Bool { following = b } else { following = obj != nil && !(obj is NSNull) }
            }
        }
    }

    private func toggle() {
        loading = true
        let next = !following
        following = next
        Task {
            defer { loading = false }
            do {
                try await API.shared.send(next ? "PUT" : "DELETE", "/me/followings/\(API.enc(userUrn))")
            } catch {
                following = !next
            }
        }
    }
}
