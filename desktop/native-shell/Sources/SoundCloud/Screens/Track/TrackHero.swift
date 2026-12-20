import AppKit
import SwiftUI

// `components/track/RoomHero.tsx`, `TrackCover.tsx`, `TrackActionRail.tsx`,
// `actions.tsx` (EngagementChip / LikeBtn / CopyIconAction / DownloadButton /
// PlayPill), `ArtistLinks.tsx`, `music/SharingToggle.tsx`.

/// Wrapping row with leading / centered lines (`flex flex-wrap gap-x gap-y`).
struct TrackFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    var centered = false

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [[(Int, CGSize)]] {
        var rows: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > width + 0.5, !rows[rows.count - 1].isEmpty {
                rows.append([]); x = 0
            }
            rows[rows.count - 1].append((i, sz))
            x += sz.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rs = rows(width, subviews)
        var h: CGFloat = 0, maxW: CGFloat = 0
        for (ri, r) in rs.enumerated() {
            let rowH = r.map(\.1.height).max() ?? 0
            let rowW = r.map(\.1.width).reduce(0, +) + spacing * CGFloat(max(0, r.count - 1))
            maxW = max(maxW, rowW)
            h += rowH + (ri > 0 ? lineSpacing : 0)
        }
        return CGSize(width: width.isFinite ? (centered ? width : maxW) : maxW, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for r in rows(bounds.width, subviews) {
            let rowH = r.map(\.1.height).max() ?? 0
            let rowW = r.map(\.1.width).reduce(0, +) + spacing * CGFloat(max(0, r.count - 1))
            var x = centered ? bounds.minX + (bounds.width - rowW) / 2 : bounds.minX
            for (i, sz) in r {
                subviews[i].place(at: CGPoint(x: x, y: y + (rowH - sz.height) / 2), proposal: ProposedViewSize(sz))
                x += sz.width + spacing
            }
            y += rowH + lineSpacing
        }
    }
}

/// Text that brightens on hover and navigates on click (span links).
struct TrackLinkText: View {
    let text: String
    var size: CGFloat = 12
    var weight: Font.Weight = .regular
    var color: Color = Theme.white(0.55)
    var hoverColor: Color = Theme.white(0.85)
    let action: (() -> Void)?
    @State private var hover = false

    var body: some View {
        Text(text)
            .font(.ui(size, weight))
            .foregroundStyle(hover && action != nil ? hoverColor : color)
            .lineLimit(1)
            .contentShape(Rectangle())
            .onTapGesture { action?() }
            .onHover { h in
                guard action != nil else { return }
                withAnimation(.easeOut(duration: 0.15)) { hover = h }
                if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
    }
}

struct TrackRoomHero: View {
    let track: Track
    let extras: TrackPageExtras
    let isThis: Bool
    let isThisPlaying: Bool
    let isOwner: Bool
    let comments: [Comment]
    let onPlay: () -> Void
    let onSeek: (Double) -> Void
    @State private var width: CGFloat = 800

    private static let kindTone: [String: (Color, Color)] = [
        "original": (Color(hex: "#10b981")!.opacity(0.15), Color(hex: "#6ee7b7")!.opacity(0.9)),
        "demo": (Color(hex: "#0ea5e9")!.opacity(0.15), Color(hex: "#7dd3fc")!.opacity(0.9)),
        "alt": (Color(hex: "#8b5cf6")!.opacity(0.15), Color(hex: "#c4b5fd")!.opacity(0.9)),
        "reupload": (Color(hex: "#f59e0b")!.opacity(0.12), Color(hex: "#fcd34d")!.opacity(0.8)),
        "cover": (Color(hex: "#d946ef")!.opacity(0.15), Color(hex: "#f0abfc")!.opacity(0.9)),
    ]

    var body: some View {
        let wide = width >= 450
        // p-5 sm:p-6 (sm = 640px viewport — always true in the desktop window)
        VStack(alignment: .leading, spacing: 20) {
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .center, spacing: 20))
            layout {
                TrackCoverButton(url: track.artworkUrl, isPlaying: isThisPlaying, onToggle: onPlay)
                    .frame(width: coverSize, height: coverSize)
                info(wide: wide)
                    .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
            }
            VStack(spacing: 0) {
                Rectangle().fill(Theme.white(0.07)).frame(height: 1).padding(.bottom, 16)
                TrackRoomFloor(track: track, extras: extras, isCurrent: isThis, comments: comments, onSeek: onSeek)
            }
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color(hex: "#151517")!))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.07)))
        .background(GeometryReader { g in
            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
        })
    }

    /// `w-[clamp(144px,17vw,210px)]` — vw = window width.
    private var coverSize: CGFloat {
        let vw = scViewportWidth()
        return min(210, max(144, vw * 0.17))
    }

    @ViewBuilder
    private func info(wide: Bool) -> some View {
        let ad = track.artistDisplay
        let en = track.enrichment
        let links = track.artistLinkItems
        let mainLink = Array(links.prefix(1))
        let featLinks = Array(links.dropFirst())
        let remixers = (en?.participants ?? []).filter { $0.role == "remixer" }.compactMap(\.artist)
        let producers = (en?.participants ?? []).filter { $0.role == "producer" }.compactMap(\.artist)
        let hasParticipants = !remixers.isEmpty || !producers.isEmpty
        let year = extras.releaseYear ?? extras.albumYear
        let heroAvatar = extras.primaryAvatar ?? track.user?.avatarUrl
        let heroTarget: Route? = extras.primaryAvatar != nil && extras.primaryId != nil
            ? .artist(extras.primaryId!) : (track.user.map { .user($0.urn) } ?? track.artistTarget)

        VStack(alignment: wide ? .leading : .center, spacing: 0) {
            HStack(spacing: 8) {
                TrackStatusBadges(meta: track.scdMeta)
                if let g = track.genre, !g.isEmpty {
                    Text(g).font(.ui(12, .medium)).foregroundStyle(Theme.white(0.65))
                }
                if let year {
                    Text(String(year)).font(.ui(12)).monospacedDigit().foregroundStyle(Theme.white(0.5))
                }
            }
            .frame(minHeight: 16)
            .padding(.bottom, 10)

            Text(track.displayTitle)
                .font(.ui(min(42, max(24, width * 0.04)), .semibold))
                .tracking(-0.025 * min(42, max(24, width * 0.04)))
                .lineSpacing(min(42, max(24, width * 0.04)) * 0.05)
                .foregroundStyle(Theme.white(0.95))
                .multilineTextAlignment(wide ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, min(42, max(24, width * 0.04)) * 0.03)

            VStack(alignment: wide ? .leading : .center, spacing: 0) {
                HStack(spacing: 10) {
                    if let heroAvatar {
                        TrackHeroAvatar(url: heroAvatar, target: heroTarget)
                    }
                    ArtistNameLinks(items: mainLink, size: 15, weight: .medium, color: Theme.white(0.75), hoverColor: .white)
                    if ad.isEnriched && ad.verified {
                        Text("✓").font(.ui(11)).foregroundStyle(Color(hex: "#34d399")!.opacity(0.8))
                            .help(L("track.verifiedArtist", ["confidence": String(format: "%.2f", ad.confidence ?? 0)]))
                    }
                    if ad.isEnriched && !ad.verified {
                        Text("?").font(.ui(11)).foregroundStyle(Color(hex: "#fbbf24")!.opacity(0.7))
                            .help(L("track.unverifiedArtist", ["confidence": String(format: "%.2f", ad.confidence ?? 0)]))
                    }
                    if let kind = ad.uploadKind {
                        let tone = Self.kindTone[kind] ?? (Theme.white(0.06), Theme.white(0.5))
                        Text(L("track.uploadKind.\(kind)").uppercased())
                            .font(.ui(9, .semibold)).tracking(0.45)
                            .foregroundStyle(tone.1)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tone.0))
                            .help(L("track.uploadKind.\(kind)"))
                    }
                }
                .padding(.bottom, 5) // inline-flex strut inside the mt-3 block

                if !featLinks.isEmpty || hasParticipants || ad.uploader != nil {
                    TrackFlowLayout(spacing: 6, lineSpacing: 2, centered: !wide) {
                        if !featLinks.isEmpty {
                            HStack(spacing: 0) {
                                Text(L("track.feat") + " ").font(.ui(12)).foregroundStyle(Theme.white(0.4))
                                ArtistNameLinks(items: featLinks, size: 12, color: Theme.white(0.55), hoverColor: Theme.white(0.85))
                            }
                        }
                        if !remixers.isEmpty {
                            HStack(spacing: 0) {
                                if !featLinks.isEmpty { Text("· ").font(.ui(12)).foregroundStyle(Theme.white(0.4)) }
                                participantLinks(remixers)
                                Text(" " + L("track.remix")).font(.ui(12)).foregroundStyle(Theme.white(0.4))
                            }
                        }
                        if !producers.isEmpty {
                            HStack(spacing: 0) {
                                if !featLinks.isEmpty || !remixers.isEmpty { Text("· ").font(.ui(12)).foregroundStyle(Theme.white(0.4)) }
                                Text(L("track.prod") + " ").font(.ui(12)).foregroundStyle(Theme.white(0.4))
                                participantLinks(producers)
                            }
                        }
                        if (!featLinks.isEmpty || hasParticipants), ad.uploader != nil {
                            Text("·").font(.ui(12)).foregroundStyle(Theme.white(0.4))
                        }
                        if let up = ad.uploader {
                            uploadedBy(up)
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.top, 12)

            TrackActionRail(track: track, extras: extras, isPlaying: isThisPlaying, isOwner: isOwner, centered: !wide, onPlay: onPlay)
                .padding(.top, 16)
        }
    }

    /// `ArtistLinks` — "A, B", linked when the artist has an id.
    private func participantLinks(_ artists: [EnrichmentArtist]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(artists.enumerated()), id: \.offset) { i, a in
                if i > 0 { Text(", ").font(.ui(12)).foregroundStyle(Theme.white(0.4)) }
                if let id = a.id, !id.isEmpty {
                    TrackLinkText(text: a.name, color: Theme.white(0.55), hoverColor: Theme.white(0.85)) { Router.shared.go(.artist(id)) }
                } else {
                    Text(a.name).font(.ui(12)).foregroundStyle(Theme.white(0.4))
                }
            }
        }
    }

    /// `<Trans i18nKey="track.uploadedBy">` — "uploaded by <1>{{name}}</1>".
    private func uploadedBy(_ name: String) -> some View {
        let raw = L("track.uploadedBy", ["name": name])
        let open = raw.range(of: "<1>"), close = raw.range(of: "</1>")
        let before = open.map { String(raw[..<$0.lowerBound]) } ?? raw
        let inner = (open != nil && close != nil) ? String(raw[open!.upperBound..<close!.lowerBound]) : ""
        let after = close.map { String(raw[$0.upperBound...]) } ?? ""
        return HStack(spacing: 0) {
            if !before.isEmpty { Text(before).font(.ui(12)).foregroundStyle(Theme.white(0.4)) }
            if !inner.isEmpty {
                TrackLinkText(text: inner, color: Theme.white(0.55), hoverColor: Theme.white(0.8)) {
                    if let u = track.user { Router.shared.go(.user(u.urn)) }
                }
            }
            if !after.isEmpty { Text(after).font(.ui(12)).foregroundStyle(Theme.white(0.4)) }
        }
    }
}

private struct TrackHeroAvatar: View {
    let url: String
    let target: Route?
    @State private var hover = false

    var body: some View {
        ArtworkImage(url, size: "small")
            .frame(width: 28, height: 28)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Theme.white(hover && target != nil ? 0.22 : 0.1), lineWidth: 1))
            .contentShape(Circle())
            .onTapGesture { if let target { Router.shared.go(target) } }
            .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }
}

/// `TrackCover` — square cover; hover dims it and shows a 48px play/pause disc.
struct TrackCoverButton: View {
    let url: String?
    let isPlaying: Bool
    let onToggle: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        Button(action: onToggle) {
            ZStack {
                Theme.white(0.05)
                if url != nil {
                    ArtworkImage(url: url, size: "t500x500") { Theme.white(0.05) }
                } else {
                    Icon("Music", size: 36).foregroundStyle(Theme.white(0.45))
                }
                ZStack {
                    Color.black.opacity(0.45)
                    Circle().fill(Color(hex: "#f3f3f3")!).frame(width: 48, height: 48)
                        .overlay(Icon(isPlaying ? "Pause" : "Play", size: 22, filled: true).foregroundStyle(.black))
                }
                .opacity(hover ? 1 : 0)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.white(0.1), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(isPlaying ? L("track.pause") : L("track.play"))
    }
}

/// `TrackActionRail` — PlayPill · LikeBtn · Lyrics · [AddToPlaylist, Copy, Download, Sharing].
struct TrackActionRail: View {
    let track: Track
    let extras: TrackPageExtras
    let isPlaying: Bool
    let isOwner: Bool
    var centered = false
    let onPlay: () -> Void

    var body: some View {
        TrackFlowLayout(spacing: 8, lineSpacing: 8, centered: centered) {
            TrackPlayPill(isPlaying: isPlaying, action: onPlay)
            TrackLikeButton(track: track, count: extras.likes(track))
            TrackOutlineButton(icon: "MicVocal", label: L("track.lyrics")) {
                if PlayerStore.shared.currentTrack?.urn != track.urn { onPlay() }
                NotificationCenter.default.post(name: .openLyrics, object: nil)
            }
            HStack(spacing: 2) {
                TrackIconAction(icon: "ListPlus", base: 0.65, hoverBg: 0.08, title: L("playlist.addToPlaylist")) {
                    AddToPlaylistDialog.present(tracks: [track])
                }
                if let url = track.permalinkUrl { TrackCopyLinkButton(url: url) }
                TrackIconAction(icon: "Download", base: 0.6, hoverBg: 0.07, title: L("track.download")) {
                    DownloadTrackDialog.present(track: track)
                }
                if isOwner { SharingToggle(kind: .track, urn: track.urn, sharing: extras.sharing) }
            }
        }
    }
}

/// `PlayPill` — h-10 rounded-lg bg-[#f3f3f3] px-4 text-sm semibold #111.
struct TrackPlayPill: View {
    let isPlaying: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(isPlaying ? "Pause" : "Play", size: 16, filled: true)
                Text(isPlaying ? L("track.pause") : L("track.play")).font(.ui(14, .semibold))
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            .foregroundStyle(Color(hex: "#111111")!)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? .white : Color(hex: "#f3f3f3")!))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
    }
}

/// `EngagementChip` + `LikeBtn` — local count moves only on toggle.
struct TrackLikeButton: View {
    let track: Track
    let count: Int?
    @State private var likes = LikesStore.shared
    @State private var delta = 0
    @State private var hover = false

    var body: some View {
        let liked = likes.isLiked(track.urn)
        Button {
            delta += liked ? -1 : 1
            likes.toggle(track)
        } label: {
            HStack(spacing: 6) {
                Icon("Heart", size: 15, fillAndStroke: liked)
                Text(fc((count ?? 0) + delta)).font(.ui(12.5, .semibold)).monospacedDigit()
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .foregroundStyle(liked ? .white : hover ? Theme.white(0.9) : Theme.white(0.65))
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(liked ? Theme.white(0.1) : Theme.white(hover ? 0.07 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(liked ? Theme.white(0.16) : Theme.white(hover ? 0.12 : 0.07), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.96))
        .onHover { hover = $0 }
        .help(L("track.likes"))
        .onChange(of: count) { _, _ in delta = 0 }
    }
}

/// Lyrics button — h-10 rounded-lg border-white/10 px-3 text-sm medium white/85.
struct TrackOutlineButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(icon, size: 16)
                Text(label).font(.ui(14, .medium))
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .foregroundStyle(Theme.white(0.85))
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.white(0.08) : .clear))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.1), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
    }
}

/// size-10 rounded-lg icon button (text-white/60 → /95, hover bg white/7).
struct TrackIconAction: View {
    let icon: String
    var base: Double = 0.6
    var hoverBg: Double = 0.07
    var title: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 16)
                .frame(width: 40, height: 40)
                .foregroundStyle(hover ? Theme.white(0.95) : Theme.white(base))
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.white(hoverBg) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { hover = $0 }
        .help(title)
    }
}

/// `CopyIconAction` — strips utm_* and flashes a check for 1.6s.
struct TrackCopyLinkButton: View {
    let url: String
    @State private var copied = false
    @State private var hover = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Self.clean(url), forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
        } label: {
            Icon(copied ? "Check" : "LinkIcon", size: 16)
                .frame(width: 40, height: 40)
                .foregroundStyle(copied ? Color(hex: "#34d399")! : hover ? Theme.white(0.95) : Theme.white(0.6))
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(copied ? Color(hex: "#10b981")!.opacity(0.12) : hover ? Theme.white(0.07) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { hover = $0 }
        .help(copied ? L("auth.copied") : L("auth.copyLink"))
    }

    static func clean(_ url: String) -> String {
        guard var c = URLComponents(string: url) else { return url }
        c.queryItems = c.queryItems?.filter { !["utm_medium", "utm_campaign", "utm_source"].contains($0.name) }
        if c.queryItems?.isEmpty == true { c.queryItems = nil }
        return c.string ?? url
    }
}

/// `SharingToggle` — owner-only public ⇄ private icon button.
struct SharingToggle: View {
    enum Kind { case track, playlist }
    let kind: Kind
    let urn: String
    let sharing: String?
    @State private var current: String?
    @State private var pending = false
    @State private var hover = false

    var body: some View {
        let isPrivate = (current ?? sharing) == "private"
        let label = isPrivate ? L("sharing.makePublic") : L("sharing.makePrivate")
        Button {
            let next = isPrivate ? "public" : "private"
            pending = true
            Task {
                let path = kind == .track ? "/tracks/\(API.enc(urn))/sharing" : "/playlists/\(API.enc(urn))/sharing"
                if (try? await API.shared.send("PUT", path, body: ["sharing": next])) != nil { current = next }
                pending = false
            }
        } label: {
            Group {
                if pending {
                    Icon("Loader2", size: 15).rotationEffect(.degrees(pending ? 360 : 0))
                } else {
                    Icon(isPrivate ? "Lock" : "Globe", size: 15)
                }
            }
            .frame(width: 40, height: 40)
            .foregroundStyle(isPrivate
                ? Color(hex: hover ? "#fde68a" : "#fcd34d")!.opacity(hover ? 1 : 0.9)
                : (hover ? Theme.white(0.9) : Theme.white(0.55)))
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(hover ? (isPrivate ? Color(hex: "#f59e0b")!.opacity(0.1) : Theme.white(0.07)) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(pending)
        .opacity(pending ? 0.5 : 1)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .help(label)
    }
}
