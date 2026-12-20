import AppKit
import SwiftUI

// `lyrics/TrackColumn.tsx` + `LyricsControls.tsx` + `TimedComments.tsx`.

// MARK: TrackColumn

struct LyricsTrackColumn: View {
    let track: Track
    var side = false
    let viewport: CGSize
    let hideTuning: Bool
    @Binding var fullArt: Bool

    var body: some View {
        if side {
            let artW = min(min(viewport.width * 0.44, viewport.height * 0.6), 620)
            ScrollView(showsIndicators: false) {
                HStack(spacing: lyricsClamp(viewport.width * 0.04, 16, 48)) {
                    artwork.frame(width: artW, height: artW)
                    VStack(alignment: .leading, spacing: 12) { info }
                        .frame(maxWidth: 360)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, minHeight: viewport.height - 48)
            }
        } else {
            GeometryReader { g in
                let w = min(g.size.width - 8, lyricsClamp(viewport.height * 0.53, 132, 460))
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: lyricsClamp(viewport.height * 0.016, 8, 18)) {
                        artwork.frame(width: w, height: w)
                        info
                    }
                    .frame(width: w)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, minHeight: g.size.height)
                }
            }
        }
    }

    private var artwork: some View {
        LyricsArtwork(track: track) { fullArt = true }
    }

    @ViewBuilder
    private var info: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(track.displayTitle)
                    .font(.ui(18, .semibold))
                    .foregroundStyle(Theme.white(0.95))
                    .lineLimit(1)
                    .frame(height: 28) // text-lg: 18px / 28px
                if track.access == "preview" {
                    Text(L("track.previewOnly").uppercased())
                        .font(.ui(9, .semibold)).tracking(0.25)
                        .foregroundStyle(Color(hex: "#fbbf24")!.opacity(0.9))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: "#f59e0b")!.opacity(0.2)))
                        .fixedSize()
                }
            }
            LyricsArtistLinks(track: track)
                .frame(height: 20) // text-sm: 14px / 20px
        }
        .modifier(LyricsContentEnter())
        .id(track.urn)

        VStack(alignment: .leading, spacing: 4) {
            ProgressSlider().frame(height: 20)
            LyricsProgressTime().frame(height: 16.5) // 11px / 16.5px
        }

        LyricsControls(track: track, hideTuning: hideTuning)
    }
}

/// `ArtistNameLinks` — "A, B, C", each linked name routes to its own artist/user.
private struct LyricsArtistLinks: View {
    let track: Track

    var body: some View {
        let items = track.artistLinkItems
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                if i > 0 { Text(", ") }
                LyricsArtistName(item: it)
            }
        }
        .font(.ui(14))
        .foregroundStyle(Theme.white(0.6))
        .lineLimit(1)
    }
}

private struct LyricsArtistName: View {
    let item: ArtistLinkItem
    @State private var hover = false
    var body: some View {
        if let target = item.target {
            Text(item.name)
                .foregroundStyle(hover ? .white : Theme.white(0.6))
                .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
                .onTapGesture {
                    NotificationCenter.default.post(name: .lyricsClose, object: nil)
                    Router.shared.go(target)
                }
        } else {
            Text(item.name)
        }
    }
}

extension Notification.Name {
    static let lyricsClose = Notification.Name("sc.lyricsClose")
}

private struct LyricsArtwork: View {
    let track: Track
    let onOpen: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            Color.black.opacity(0.2)
            if track.artworkUrl != nil {
                Button(action: onOpen) {
                    ZStack {
                        ArtworkImage(track.artworkUrl, size: "t500x500")
                            .modifier(LyricsBlurSwap())
                            .id(track.artworkUrl)
                        Color.black.opacity(0.45)
                            .overlay(Icon("Eye", size: 24).foregroundStyle(.white))
                            .opacity(hover ? 1 : 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("track.viewArtwork"))
                .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
            } else {
                Icon("MicVocal", size: 40).foregroundStyle(Theme.white(0.35))
            }
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.22), radius: 21, y: 12)
    }
}

/// `artworkBlurSwap` 500ms: opacity 0, blur 12, scale 1.04 → none.
struct LyricsBlurSwap: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .blur(radius: on ? 0 : 12)
            .scaleEffect(on ? 1 : 1.04)
            .onAppear { withAnimation(Theme.ease(0.5)) { on = true } }
    }
}

/// `lyricsContentEnter` 420ms: opacity 0, blur 10, y +8 → none.
struct LyricsContentEnter: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .blur(radius: on ? 0 : 10)
            .offset(y: on ? 0 : 8)
            .onAppear { withAnimation(Theme.ease(0.42)) { on = true } }
    }
}

private struct LyricsProgressTime: View {
    @State private var clock = PlaybackClock.shared
    var body: some View {
        HStack(spacing: 6) {
            Text(formatTime(floor(clock.time))).foregroundStyle(Theme.white(0.5))
            Text("/").foregroundStyle(Theme.white(0.2))
            Text(formatTime(clock.duration)).foregroundStyle(Theme.white(0.3))
        }
        .font(.ui(11, .medium)).monospacedDigit()
    }
}

// MARK: Artwork modal

struct LyricsArtworkModal: View {
    let track: Track
    let onClose: () -> Void
    @State private var monitor: Any?

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width - 96, g.size.height - 96)
            ZStack {
                Color.black.opacity(0.95).contentShape(Rectangle()).onTapGesture(perform: onClose)
                ArtworkImage(track.artworkUrl, size: "t500x500")
                    .frame(width: max(0, side), height: max(0, side))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.1)))
                    .modifier(LyricsZoomIn())
                VStack(spacing: 2) {
                    Text(track.displayTitle).font(.ui(18, .bold)).foregroundStyle(Theme.white(0.95)).lineLimit(1)
                    Text(track.artistDisplay.primary).font(.ui(14)).foregroundStyle(Theme.white(0.5)).lineLimit(1)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: "#151517")!))
                .frame(maxWidth: 560)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 32)
                .allowsHitTesting(false)
                VStack {
                    HStack {
                        Spacer()
                        LyricsModalClose(action: onClose)
                    }
                    Spacer()
                }
                .padding(24)
            }
        }
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                if e.keyCode == 53 { MainActor.assumeIsolated { onClose() }; return nil }
                return e
            }
        }
        .onDisappear { if let m = monitor { NSEvent.removeMonitor(m) } }
    }
}

private struct LyricsModalClose: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Icon("X", size: 20).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 14).fill(hover ? Theme.white(0.2) : Color(hex: "#232327")!))
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { hover = $0 }
        .help(L("common.close"))
    }
}

private struct LyricsZoomIn: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .blur(radius: on ? 0 : 12)
            .scaleEffect(on ? 1 : 0.95)
            .onAppear { withAnimation(Theme.ease(0.4)) { on = true } }
    }
}

// MARK: Controls

struct LyricsControls: View {
    let track: Track
    let hideTuning: Bool
    @State private var player = PlayerStore.shared
    @State private var likes = LikesStore.shared
    @State private var dislikes = DislikesStore.shared
    @State private var ui = LyricsUIState.shared
    @State private var buttonFrame: CGRect = .zero
    @State private var popFrame: CGRect = .zero
    @State private var monitor: Any?

    private var moreOpen: Bool { ui.moreOpen }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                LyricsIconButton(icon: "SkipBack", iconSize: 18, fill: true) { player.handlePrev() }
                    .help(L("player.previous"))
                LyricsIconButton(icon: player.isPlaying ? "Pause" : "Play", iconSize: 23, size: 40, fill: true, base: 1) { player.togglePlay() }
                    .help(player.isPlaying ? L("track.pause") : L("track.play"))
                LyricsIconButton(icon: "SkipForward", iconSize: 18, fill: true) { player.next() }
                    .help(L("player.next"))
            }
            Spacer(minLength: 0)
            LyricsIconButton(icon: "MoreHorizontal", iconSize: 19) { setMore(!moreOpen) }
                .help(L("track.showMore"))
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { buttonFrame = g.frame(in: .global) }
                        .onChange(of: g.frame(in: .global)) { _, f in buttonFrame = f }
                })
                // Radix Popover side="top" align="end" sideOffset={8}.
                .overlay(alignment: .bottomTrailing) {
                    if moreOpen {
                        more
                            .background(GeometryReader { g in
                                Color.clear
                                    .onAppear { popFrame = g.frame(in: .global) }
                                    .onChange(of: g.frame(in: .global)) { _, f in popFrame = f }
                            })
                            .fixedSize()
                            .offset(y: -(32 + 8))
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
                    }
                }
        }
        .frame(maxWidth: .infinity)
        .zIndex(moreOpen ? 5 : 0)
        .onAppear { if moreOpen { installMonitor() } }
        .onDisappear { removeMonitor() }
    }

    private func setMore(_ open: Bool) {
        withAnimation(Theme.ease(open ? 0.2 : 0.15)) { ui.moreOpen = open }
        if open { installMonitor() } else { removeMonitor() }
    }

    /// Dismiss on outside pointer-down / Escape (Radix DismissableLayer).
    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { e in
            MainActor.assumeIsolated {
                if e.type == .keyDown {
                    if e.keyCode == 53, ui.moreOpen { setMore(false); return nil }
                    return e
                }
                guard let h = e.window?.contentView?.bounds.height else { return e }
                let p = CGPoint(x: e.locationInWindow.x, y: h - e.locationInWindow.y)
                if !popFrame.contains(p) && !buttonFrame.contains(p) { setMore(false) }
                return e
            }
        }
    }

    private func removeMonitor() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }

    private var more: some View {
        let liked = likes.isLiked(track.urn)
        let disliked = dislikes.isDisliked(track.urn)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                LyricsIconButton(icon: "Shuffle", iconSize: 16, pressed: player.shuffle) { player.toggleShuffle() }
                    .help(L("player.shuffle"))
                Spacer(minLength: 0)
                LyricsIconButton(icon: player.repeatMode == .one ? "Repeat1" : "Repeat", iconSize: 16, pressed: player.repeatMode != .off) { player.toggleRepeat() }
                    .help(L("player.repeat"))
                Spacer(minLength: 0)
                LyricsIconButton(icon: "ListPlus", iconSize: 17) {
                    AddToPlaylistDialog.present(tracks: [track])
                }
                .help(L("playlist.addToPlaylist"))
                Spacer(minLength: 0)
                LyricsIconButton(icon: "Heart", iconSize: 17, pressed: liked, fill: liked) { likes.toggle(track) }
                    .help(L("track.likes"))
                if !liked {
                    Spacer(minLength: 0)
                    LyricsIconButton(icon: "ThumbsDown", iconSize: 17, pressed: disliked, fill: disliked) { dislikes.toggle(track) }
                        .help(disliked ? L("track.removeDislike") : L("track.dislike"))
                }
                Spacer(minLength: 0)
                LyricsIconButton(icon: "ExternalLink", iconSize: 17) {
                    setMore(false)
                    NotificationCenter.default.post(name: .lyricsClose, object: nil)
                    Router.shared.go(.track(track.urn))
                }
                .help(L("track.openTrackPage"))
            }
            if !hideTuning {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        VolumeButton().scaleEffect(0.9)
                        VolumeSlider()
                        Text("\(Int(player.volume))%")
                            .font(.ui(10)).monospacedDigit()
                            .foregroundStyle(player.volume > 100 ? Color.rgb(251, 191, 36, 0.7) : Theme.white(0.3))
                            .frame(width: 34, alignment: .trailing)
                    }
                    LyricsRateSlider()
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)
                .overlay(alignment: .top) { Rectangle().fill(Theme.white(0.1)).frame(height: 1) }
                .padding(.top, 8)
            }
        }
        .padding(9) // p-2 + 1px border
        .frame(width: 240)
        // `liquid-pill rounded-xl p-2 shadow-xl`
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            ZStack {
                if SettingsStore.shared.perfMode == "light" {
                    Color.rgb(20, 20, 24, 0.92)
                } else {
                    VisualEffect(material: .hudWindow, blending: .withinWindow)
                    Color.rgb(28, 28, 30, 0.84)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.white(0.10), lineWidth: 1))
            .shadow(color: .black.opacity(0.1), radius: 12, y: 20)
            .shadow(color: .black.opacity(0.1), radius: 5, y: 8)
        }
        .environment(\.accent, Color(hex: "#e7e7e7")!)
        .environment(\.colorScheme, .dark)
    }
}

private struct LyricsRateSlider: View {
    @State private var player = PlayerStore.shared
    @State private var hover = false

    var body: some View {
        let rate = player.playbackRate
        let isDefault = abs(rate - 1) < 0.001
        let accent = Color(hex: "#e7e7e7")!
        VStack(spacing: 8) {
            HStack {
                Text(L("player.playbackSpeed").uppercased())
                    .font(.ui(10, .semibold)).tracking(0.8)
                    .foregroundStyle(Theme.white(0.45))
                Spacer()
                Button { if !isDefault { player.setPlaybackRate(1) } } label: {
                    Text(String(format: "%.2fx", rate))
                        .font(.ui(11, .semibold)).monospacedDigit()
                        .foregroundStyle(isDefault ? Theme.white(0.45) : accent)
                }
                .buttonStyle(.plain)
            }
            GeometryReader { g in
                let pct = (rate - 0.5) / 1.5
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.white(0.08)).frame(height: hover ? 4 : 3)
                    Capsule().fill(accent).frame(width: g.size.width * pct, height: hover ? 4 : 3)
                    Circle().fill(accent).frame(width: 10, height: 10)
                        .scaleEffect(hover ? 1 : 0.01).opacity(hover ? 1 : 0)
                        .offset(x: g.size.width * pct - 5)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let raw = 0.5 + min(1, max(0, v.location.x / g.size.width)) * 1.5
                    player.setPlaybackRate((raw / 0.05).rounded() * 0.05)
                })
                .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
            }
            .frame(height: 20)
            GeometryReader { g in
                Rectangle().fill(Theme.white(0.15)).frame(width: 1, height: 6).offset(x: g.size.width / 3)
            }
            .frame(height: 8)
            .padding(.top, -4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.02)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.06)))
    }
}

// MARK: TimedComments

struct LyricsTimedComments: View {
    let trackUrn: String
    @State private var model = LyricsCommentsModel()
    @State private var clock = PlaybackClock.shared

    private func index(_ timeMs: Double) -> Int {
        let c = model.comments
        var lo = 0, hi = c.count - 1, best = -1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if Double(c[mid].timestamp ?? 0) <= timeMs { best = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return best
    }

    var body: some View {
        Group {
            if model.loading && model.comments.isEmpty {
                VStack(spacing: 12) {
                    LyricsSpinner(size: 24).foregroundStyle(Theme.white(0.55))
                    Text(L("track.comments")).font(.ui(14)).foregroundStyle(Theme.white(0.65))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.comments.isEmpty {
                VStack(spacing: 12) {
                    Icon("MessageCircle", size: 20).foregroundStyle(Theme.white(0.55))
                    Text(L("track.noComments")).font(.ui(14, .medium)).foregroundStyle(Theme.white(0.65))
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let active = index(max(0, clock.time) * 1000)
                let focus = active >= 0 ? active : 0
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(model.comments.enumerated()), id: \.element.id) { i, c in
                                LyricsCommentCard(comment: c, active: i == active)
                                    .id(c.id)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 20)
                    }
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                        .init(color: .black, location: 0.88), .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom))
                    .onChange(of: focus) { _, f in
                        guard f < model.comments.count else { return }
                        withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(model.comments[f].id, anchor: .center) }
                    }
                    .onAppear {
                        if focus < model.comments.count { proxy.scrollTo(model.comments[focus].id, anchor: .center) }
                    }
                }
            }
        }
        .task(id: trackUrn) { await model.load(trackUrn) }
    }
}

private struct LyricsCommentCard: View {
    let comment: LyricsComment
    let active: Bool
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button { PlayerStore.shared.seek(Double(comment.timestamp ?? 0) / 1000) } label: {
            HStack(alignment: .top, spacing: 12) {
                ArtworkImage(comment.avatarUrl, size: "small")
                    .frame(width: 36, height: 36)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Theme.white(0.08)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(comment.username).font(.ui(12, .medium)).foregroundStyle(Theme.white(0.78)).lineLimit(1)
                        Text(lyricsDurLong(comment.timestamp ?? 0))
                            .font(.ui(10)).monospacedDigit()
                            .foregroundStyle(active ? .white : Theme.white(0.6))
                        Spacer(minLength: 0)
                        Text(lyricsAgo(comment.createdAt)).font(.ui(10)).foregroundStyle(Theme.white(0.55))
                    }
                    .frame(minHeight: 18)
                    Text(comment.body)
                        .font(.ui(13)).lineSpacing(13 * 1.625 - 15.5) // leading-relaxed
                        .padding(.vertical, (13 * 1.625 - 15.5) / 2)
                        .foregroundStyle(Theme.white(0.75))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(13) // px-3 py-3 + 1px border
            .background(shape.fill(active ? Color(hex: "#232327")! : hover ? Theme.white(0.06) : .clear))
            .overlay(shape.strokeBorder(active ? Theme.white(0.15) : Theme.white(0.07)))
            .contentShape(shape)
        }
        .buttonStyle(PressScale(scale: 0.985))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}
