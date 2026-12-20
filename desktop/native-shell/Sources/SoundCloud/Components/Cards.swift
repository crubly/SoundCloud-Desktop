import AppKit
import SwiftUI

// MARK: - HorizontalScroll (`components/ui/HorizontalScroll.tsx`)

/// Horizontal rail: gap 16, pb-2, hidden scrollbar, liquid-pill ‹ › arrows
/// (32×56, left/right 8, vertically centred). Left arrow only on rail hover;
/// right arrow at .9 opacity, 1 on hover. Step = max(260, 72% of width).
struct HorizontalScroll<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: () -> Content
    @State private var offset: CGFloat = 0
    @State private var contentWidth: CGFloat = 0
    @State private var viewport: CGFloat = 0
    @State private var hover = false
    @State private var scroller = HScrollDriver()

    var body: some View {
        let canLeft = offset > 8
        let canRight = offset + viewport < contentWidth - 8
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) { content() }
                .padding(.bottom, 8)
                .background(
                    GeometryReader { g in
                        let f = g.frame(in: .named("hscroll"))
                        Color.clear
                            .onAppear { offset = -f.minX; contentWidth = f.width }
                            .onChange(of: f) { _, nf in offset = -nf.minX; contentWidth = nf.width }
                    }
                )
                .background(HScrollFinder(driver: scroller))
        }
        .coordinateSpace(name: "hscroll")
        .scrollClipDisabled()
        .background(GeometryReader { g in
            Color.clear.onAppear { viewport = g.size.width }.onChange(of: g.size.width) { _, w in viewport = w }
        })
        .overlay(alignment: .leading) {
            if canLeft {
                HScrollArrow(icon: "ChevronLeft", base: 0.85) { scroller.scroll(by: -step) }
                    .opacity(hover ? 1 : 0)
                    .padding(.leading, 8)
                    .padding(.bottom, 8)
            }
        }
        .overlay(alignment: .trailing) {
            if canRight {
                HScrollArrow(icon: "ChevronRight", base: 0.9) { scroller.scroll(by: step) }
                    .opacity(hover ? 1 : 0.9)
                    .padding(.trailing, 8)
                    .padding(.bottom, 8)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }

    private var step: CGFloat { max(260, viewport * 0.72) }
}

private struct HScrollArrow: View {
    let icon: String
    let base: Double
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 18, strokeWidth: 2.2)
                .foregroundStyle(hover ? .white : Theme.white(base))
                .frame(width: 32, height: 56)
                .liquidPill(Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(icon == "ChevronLeft" ? "Scroll left" : "Scroll right")
    }
}

/// Finds the enclosing NSScrollView so the arrows can smooth-scroll it.
final class HScrollDriver {
    weak var scrollView: NSScrollView?

    func scroll(by dx: CGFloat) {
        guard let sv = scrollView, let doc = sv.documentView else { return }
        let clip = sv.contentView
        let maxX = max(0, doc.frame.width - clip.bounds.width)
        let x = min(maxX, max(0, clip.bounds.origin.x + dx))
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(NSPoint(x: x, y: clip.bounds.origin.y))
        }
        sv.reflectScrolledClipView(clip)
    }
}

private struct HScrollFinder: NSViewRepresentable {
    let driver: HScrollDriver
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { driver.scrollView = v.enclosingScrollView }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        if driver.scrollView == nil { DispatchQueue.main.async { driver.scrollView = v.enclosingScrollView } }
    }
}

/// Titled `HorizontalScroll` shelf.
struct Shelf<Content: View>: View {
    let title: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                Text(title)
                    .font(.ui(18, .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.white(0.95))
            }
            HorizontalScroll(content: content)
        }
    }
}

// MARK: - TrackCard (`components/music/TrackCard.tsx`)

struct TrackCard: View {
    let track: Track
    let queue: [Track]
    var onPlay: (() -> Void)? = nil
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var showPlayingOverlay = false
    @State private var addTarget: Track?

    var body: some View {
        let isThis = player.currentTrack?.urn == track.urn
        let isThisPlaying = isThis && player.isPlaying
        let ad = track.artistDisplay
        let wanted = ad.availability != "indexed"
        let showOverlay = hover || showPlayingOverlay
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(1, contentMode: .fit).overlay { ZStack {
                ArtworkImage(url: track.artworkUrl, size: "t300x300") {
                    Icon("Play", size: 32).foregroundStyle(Theme.white(0.2))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .scaleEffect(hover ? 1.04 : 1)
                .animation(Theme.ease(0.5), value: hover)

                // Hover / playing overlay
                Color.black.opacity(showOverlay ? 0.35 : 0)
                Circle()
                    .fill(showPlayingOverlay ? Color.white : Theme.white(0.9))
                    .frame(width: 48, height: 48)
                    .overlay(
                        Icon(isThisPlaying ? "Pause" : "Play", size: 20, filled: true)
                            .foregroundStyle(.black)
                            .offset(x: isThisPlaying ? 0 : 1)
                    )
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 10)
                    .scaleEffect(showOverlay ? 1 : 0.75)
                    .opacity(showOverlay ? 1 : 0)

                // Duration pill — bottom right
                Text(trackDur(track.duration))
                    .font(.ui(10, .medium))
                    .foregroundStyle(Theme.white(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.65)))
                    .opacity(hover ? 1 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(8)

                // Cache / analysis badges — bottom left
                TrackStatusBadges(meta: track.scdMeta, variant: .overlay)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(8)

                // Like — top left
                LikeButton(track: track, variant: .overlay, rowHover: hover)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)

                // Top right: add to playlist + add to queue
                HStack(spacing: 6) {
                    OverlayCircleButton(icon: "ListPlus", bg: 0.65, hoverBg: 0.8, fg: 0.85) { addTarget = track }
                        .help(L("playlist.addToPlaylist"))
                    OverlayCircleButton(icon: "ListMusic", bg: 0.5, hoverBg: 0.7, fg: 0.8, blur: true) {
                        player.addNext(track)
                    }
                    .help(L("player.addToQueue"))
                }
                .opacity(hover ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(8)
            }
            }
            .background(Color(hex: "#141418")!)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.white(hover ? 0.18 : 0.09)))
            .shadow(color: .black.opacity(0.65), radius: 14, y: 10)
            .contentShape(Rectangle())
            .onTapGesture { toggle() }

            // Info
            VStack(alignment: .leading, spacing: 0) {
                if wanted {
                    Text(track.displayTitle)
                        .font(.ui(13, .medium)).tracking(-0.13)
                        .foregroundStyle(Theme.white(0.55)).lineLimit(1)
                } else {
                    HoverText(text: track.displayTitle, size: 13, weight: .medium, color: Theme.white(0.9), hoverColor: .white)
                        .onTapGesture { Router.shared.go(.track(track.urn)) }
                }
                HStack(spacing: 4) {
                    UploadKindDot(kind: ad.uploadKind)
                    if wanted {
                        Text(ad.primary).font(.ui(11)).foregroundStyle(Theme.white(0.3)).lineLimit(1)
                    } else {
                        ArtistNameLinks(items: track.artistLinkItems, size: 11, color: Theme.white(0.35), hoverColor: Theme.white(0.6))
                    }
                }
                .padding(.top, 2)
                if wanted {
                    Text(L("track.notFoundOnSc", fallback: "not found on SoundCloud"))
                        .font(.ui(10)).foregroundStyle(Theme.white(0.25))
                        .padding(.top, 4)
                } else if let plays = track.playbackCount {
                    Text("\(cardCount(plays)) plays")
                        .font(.ui(10)).monospacedDigit()
                        .foregroundStyle(Theme.white(0.2))
                        .padding(.top, 4)
                }
            }
            .padding(.top, 12)
        }
        .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
        .contextMenu { TrackContextMenu(track: track) }
        .libraryAddToPlaylist(track: $addTarget)
        .task(id: isThisPlaying) {
            // useAutoHide(isThisPlaying, 1500)
            guard isThisPlaying else { withAnimation(Theme.ease(0.3)) { showPlayingOverlay = false }; return }
            withAnimation(Theme.ease(0.3)) { showPlayingOverlay = true }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { withAnimation(Theme.ease(0.3)) { showPlayingOverlay = false } }
        }
    }

    private func toggle() {
        let isThis = player.currentTrack?.urn == track.urn
        if isThis && player.isPlaying { player.pause() }
        else if isThis { player.resume() }
        else {
            player.play(track, queue: queue.isEmpty ? [track] : queue)
            onPlay?()
        }
    }
}

/// `fc()` — 1.2K / 3.4M (always one decimal, like the web).
func cardCount(_ n: Int) -> String {
    if n <= 0 { return "0" }
    if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
    if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
    return "\(n)"
}

/// 32×32 round black overlay button used on artwork.
struct OverlayCircleButton: View {
    let icon: String
    var bg: Double = 0.65
    var hoverBg: Double = 0.8
    var fg: Double = 0.85
    var blur = false
    var filled = false
    var tint: Color?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 14, fillAndStroke: filled)
                .frame(width: 32, height: 32)
                .foregroundStyle(tint ?? (hover ? .white : Theme.white(fg)))
                .background(
                    ZStack {
                        if blur { VisualEffect().clipShape(Circle()) }
                        Circle().fill(Color.black.opacity(hover ? hoverBg : bg))
                    }
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }
}

// MARK: - PlaylistCard (`components/music/PlaylistCard.tsx`)

struct PlaylistCard: View {
    private let urn: String?
    private let title: String
    private let subtitle: String
    private let artwork: String?
    private let tracks: [Track]
    private let trackCount: Int?
    private let isPrivate: Bool
    private let showPlayback: Bool
    private let playlistType: String?
    private let likesCount: Int?
    private let action: () -> Void
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var hoverPlay = false
    @State private var showPlayingOverlay = false
    @State private var fetchedCover: String?

    /// Full port: `<PlaylistCard playlist={…} showPlayback?>`.
    init(playlist: Playlist, showPlayback: Bool = false, sharing: String? = nil) {
        urn = playlist.urn
        title = playlist.title
        subtitle = playlist.user?.username.isEmpty == false ? playlist.user!.username : "Unknown"
        artwork = playlist.displayArtwork
        tracks = playlist.tracks ?? []
        trackCount = playlist.trackCount
        isPrivate = sharing == "private"
        self.showPlayback = showPlayback
        playlistType = playlist.setType
        likesCount = playlist.likesCount
        let u = playlist.urn
        action = { Router.shared.go(.playlist(u)) }
    }

    /// Legacy call sites (title / subtitle / artwork + action).
    init(title: String, subtitle: String, artwork: String?, action: @escaping () -> Void) {
        urn = nil
        self.title = title
        self.subtitle = subtitle
        self.artwork = artwork
        tracks = []
        trackCount = nil
        isPrivate = false
        showPlayback = false
        playlistType = nil
        likesCount = nil
        self.action = action
    }

    var body: some View {
        let urns = Set(tracks.map(\.urn))
        let fromThis = showPlayback && player.currentTrack.map { urns.contains($0.urn) } == true
        let playingFromThis = fromThis && player.isPlaying
        let overlay = hover || showPlayingOverlay
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                ArtworkImage(url: artwork ?? fetchedCover, size: "t300x300") {
                    ZStack {
                        Theme.white(0.04)
                        Icon("ListMusic", size: 32).foregroundStyle(Theme.white(0.15))
                    }
                }
                .scaleEffect(hover ? 1.05 : 1)
                .animation(Theme.ease(0.7), value: hover)

                if showPlayback {
                    ZStack {
                        if overlay { VisualEffect(material: .hudWindow).opacity(0.35) }
                        Color.black.opacity(overlay ? 0.4 : 0)
                        Circle()
                            .fill(showPlayingOverlay ? Color.white : Theme.white(0.9))
                            .frame(width: 56, height: 56)
                            .overlay(
                                Icon(playingFromThis ? "Pause" : "Play", size: 22, filled: true)
                                    .foregroundStyle(.black)
                                    .offset(x: playingFromThis ? 0 : 2)
                            )
                            .shadow(color: .black.opacity(0.25), radius: 25, y: 25)
                            .scaleEffect(overlay ? (hoverPlay ? 1.1 : 1) : 0.75)
                            .opacity(overlay ? 1 : 0)
                            .onHover { hoverPlay = $0 }
                            .onTapGesture { handlePlay(fromThis: fromThis, playing: playingFromThis) }
                    }
                } else {
                    Color.black.opacity(hover ? 0.2 : 0)
                }

                if isPrivate {
                    Icon("Lock", size: 11)
                        .foregroundStyle(Color(hex: "#fcd34d")!.opacity(0.9))
                        .frame(width: 24, height: 24)
                        .background(ZStack { VisualEffect().clipShape(Circle()); Circle().fill(Color.black.opacity(0.6)) })
                        .shadow(color: .black.opacity(0.1), radius: 6, y: 4)
                        .help(L("sharing.private"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(10)
                }

                if let c = trackCount {
                    HStack(spacing: 6) {
                        Icon("ListMusic", size: 11)
                        Text("\(c)").font(.ui(11, .medium))
                    }
                    .foregroundStyle(Theme.white(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(ZStack { VisualEffect().clipShape(Capsule()); Capsule().fill(Color.black.opacity(0.6)) })
                    .opacity(showPlayback ? (hover ? 1 : 0) : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(10)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .background(Theme.white(0.02))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.white(hover ? 0.15 : 0.06)))
            .shadow(color: .black.opacity(hover ? 0.5 : 0.25), radius: hover ? 25 : 8, y: hover ? 20 : 6)

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.ui(14, .semibold)).tracking(-0.14)
                    .foregroundStyle(hover ? .white : Theme.white(0.9))
                    .lineLimit(1)
                if showPlayback {
                    HStack(spacing: 8) {
                        Text((playlistType?.isEmpty == false ? playlistType! : "Playlist").uppercased())
                            .font(.ui(10, .bold)).tracking(0.5)
                            .foregroundStyle(Theme.white(0.3))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.white(0.05)))
                        if let l = likesCount, l > 0 {
                            HStack(spacing: 4) {
                                Icon("Heart", size: 10).foregroundStyle(Theme.white(0.2))
                                Text(cardCount(l)).font(.ui(11)).monospacedDigit()
                            }
                            .foregroundStyle(Theme.white(0.3))
                        }
                    }
                    .padding(.top, 4)
                } else {
                    Text(subtitle)
                        .font(.ui(12)).foregroundStyle(Theme.white(0.4))
                        .lineLimit(1)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 4)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { h in withAnimation(Theme.ease(0.5)) { hover = h } }
        .task(id: urn) {
            // PlaylistCover: first-track artwork when the list payload has none.
            guard artwork == nil, let urn, !urn.hasPrefix("local:") else { return }
            if let p: Page<Track> = try? await API.shared.get("/playlists/\(API.enc(urn))/tracks?limit=1") {
                fetchedCover = p.collection.first?.artworkUrl
            }
        }
        .task(id: playingFromThis) {
            guard playingFromThis else { withAnimation(Theme.ease(0.3)) { showPlayingOverlay = false }; return }
            withAnimation(Theme.ease(0.3)) { showPlayingOverlay = true }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { withAnimation(Theme.ease(0.3)) { showPlayingOverlay = false } }
        }
    }

    private func handlePlay(fromThis: Bool, playing: Bool) {
        if playing { player.pause(); return }
        if fromThis { player.resume(); return }
        if let f = tracks.first { player.play(f, queue: tracks) } else { action() }
    }
}

// MARK: - Home posters (HomeScreen)

/// Tall 250×332 "Top Picks" poster with bottom caption gradient.
struct PosterCard<Background: View>: View {
    let eyebrow: String
    let title: String
    var subtitle: String?
    var brand = false
    var loading = false
    var showPlay = false
    let action: () -> Void
    @ViewBuilder var background: () -> Background
    @State private var hover = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            background()
                .frame(width: 250, height: 332)
                .clipped()

            // .home-poster-caption::before gradient
            LinearGradient(stops: [
                .init(color: .rgb(9, 9, 12, 0.92), location: 0),
                .init(color: .rgb(9, 9, 12, 0.68), location: 0.52),
                .init(color: .clear, location: 1),
            ], startPoint: .bottom, endPoint: .top)
            .frame(height: subtitle == nil ? 100 : 130)
            .opacity(brand ? 0.4 : 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow).font(.ui(11.5, .medium)).foregroundStyle(Theme.white(brand ? 0.85 : 0.6)).lineLimit(1)
                Text(title).font(.ui(brand ? 15 : 14.5, .bold)).tracking(-0.3).foregroundStyle(.white).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.ui(12, .medium)).foregroundStyle(Theme.white(0.65)).lineLimit(1)
                }
            }
            .padding(16)

            if brand {
                HStack(spacing: 2) {
                    Icon("Cloud", size: 13, filled: true)
                    Text("music").font(.ui(12, .bold)).tracking(-0.3)
                }
                .foregroundStyle(Theme.white(0.95))
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(14)
            }

            if showPlay || loading {
                ZStack {
                    Circle().fill(Color.black.opacity(0.45))
                    Circle().strokeBorder(Theme.white(0.25))
                    if loading {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Icon("Play", size: 16, fillAndStroke: true).foregroundStyle(.white).offset(x: 1)
                    }
                }
                .frame(width: 40, height: 40)
                .opacity(hover || loading ? 1 : 0)
                .offset(y: hover || loading ? 0 : 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(14)
            }
        }
        .frame(width: 250, height: 332)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.12)))
        .shadow(color: .black.opacity(0.65), radius: 17, y: 14)
        .scaleEffect(hover ? 1.015 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { h in withAnimation(Theme.ease(0.3)) { hover = h } }
    }
}

/// `StationPrismSvg` — layered play-chevron prism.
struct StationPrism: View {
    let crimson: Bool

    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 250, sy = size.height / 336
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * sx, y: y * sy) }
            func tri(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Path {
                var path = Path(); path.move(to: a); path.addLine(to: b); path.addLine(to: c); path.closeSubpath(); return path
            }
            let c = crimson
            let bg = Gradient(stops: [
                .init(color: Color(hex: c ? "#ff4b6e" : "#4f46e5")!, location: 0),
                .init(color: Color(hex: c ? "#fa233b" : "#2563eb")!, location: 0.55),
                .init(color: Color(hex: c ? "#e0112b" : "#1d4ed8")!, location: 1),
            ])
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(bg, startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            let grad = { (a: String, b: String) in
                GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [Color(hex: a)!, Color(hex: b)!]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height / 2))
            }
            var l1 = ctx; l1.opacity = 0.92
            l1.fill(tri(p(0, 0), p(248, 154), p(0, 308)), with: grad(c ? "#ff5e3a" : "#6366f1", c ? "#ff2a68" : "#3b82f6"))
            var l2 = ctx; l2.opacity = 0.95
            l2.fill(tri(p(0, 24), p(166, 154), p(0, 284)), with: grad(c ? "#ff7b00" : "#818cf8", c ? "#ff3b30" : "#60a5fa"))
            ctx.fill(tri(p(0, 58), p(96, 154), p(0, 250)), with: grad(c ? "#ff9500" : "#a5b4fc", c ? "#ff5500" : "#38bdf8"))
        }
    }
}

// MARK: - `.catalog-action` / `.catalog-primary`

/// min-h 36, px 12 / py 5, gap 7, radius 14, 13/550; primary #f3f3f3 → white,
/// action white/.045 + 1px white/.10 → white/.10; active scale .98.
struct CatalogButton: View {
    let icon: String?
    let label: String
    var primary = false
    var iconSize: CGFloat? = nil
    var spinning = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon {
                    let size = iconSize ?? (icon == "Play" ? 14 : icon == "Plus" ? 16 : 15)
                    Icon(icon, size: size, filled: icon == "Play")
                        .rotationEffect(.degrees(spinning ? 360 : 0))
                        .animation(spinning ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: spinning)
                }
                Text(label).font(.ui(13, .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .frame(minHeight: 36)
            .foregroundStyle(primary ? Color(hex: "#111113")! : Color(hex: "#f3f3f3")!)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(primary ? (hover && enabled ? Color.white : Color(hex: "#f3f3f3")!)
                                  : Theme.white(hover && enabled ? 0.10 : 0.045))
            )
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.10)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .opacity(enabled ? 1 : 0.45)
        .onHover { hover = $0 }
    }
}
