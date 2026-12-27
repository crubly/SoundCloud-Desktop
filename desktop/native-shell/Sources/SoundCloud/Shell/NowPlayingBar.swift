import SwiftUI

/// `components/layout/NowPlayingBar.tsx` + `.npb*` CSS — floating liquid
/// capsule: transport | track (art, title·artist, times, reactions, progress)
/// | lyrics · queue · connect · tuning · eq · volume.
struct NowPlayingBar: View {
    @Binding var queueOpen: Bool
    @Binding var lyricsOpen: Bool
    /// Window width — `@media (max-width: 1040px)` hides the volume slider.
    var windowWidth: CGFloat = 1240
    @State private var player = PlayerStore.shared
    @State private var settings = SettingsStore.shared
    @State private var clock = PlaybackClock.shared
    @State private var risen = false
    @Environment(\.accent) private var accent

    var body: some View {
        GeometryReader { geo in
            // `.npb` is the container: padding 11 16 15, container-type inline-size
            let avail = geo.size.width - 32
            let narrow = avail <= 720
            let dockWidth = narrow ? avail : min(880, avail - 36)
            let bar = settings.barElements
            let rightVisible = bar.tuning || bar.eq || bar.lyrics || bar.queue || bar.volume
            let loading = clock.loadProgress != nil

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                dock(bar: bar, rightVisible: rightVisible, narrow: narrow, loading: loading)
                    .frame(width: max(0, dockWidth))
                    .padding(.horizontal, 16)
                    .padding(.top, 11)
                    .padding(.bottom, 15)
            }
            .frame(maxWidth: .infinity)
            .opacity(risen ? 1 : 0)
            .offset(y: risen ? 0 : 20)
        }
        .onAppear { withAnimation(Theme.ease(0.7)) { risen = true } }
    }

    @ViewBuilder
    private func dock(bar: BarElements, rightVisible: Bool, narrow: Bool, loading: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: narrow ? 18 : 999, style: .continuous)
        content(bar: bar, rightVisible: rightVisible, narrow: narrow)
            .padding(.horizontal, narrow ? 12 : 22)
            .padding(.top, 8)
            .padding(.bottom, narrow ? 5 : 8)
            .background {
                // .npb-glass — rgb(23 23 25 / .84) + blur(22) + 1px white/.14
                GlassSurface(shape: shape, tint: .rgb(23, 23, 25, 0.84), border: Theme.white(0.14))
            }
            .overlay {
                if let p = clock.loadProgress {
                    DockLoadingRing(progress: p, radius: narrow ? 18 : nil)
                }
            }
            .shadow(color: .black.opacity(loading ? 0.78 : 0.88), radius: loading ? 30 : 26, y: loading ? 30 : 24)
            .shadow(color: .black.opacity(loading ? 0 : 0.65), radius: 10, y: 8)
            .shadow(color: loading ? accent.glow(0.2) : .clear, radius: 45)
    }

    @ViewBuilder
    private func content(bar: BarElements, rightVisible: Bool, narrow: Bool) -> some View {
        let transport = HStack(spacing: 2) {
            NPBButton(icon: "Shuffle", active: player.shuffle, size: .sm) { player.toggleShuffle() }
            NPBButton(icon: "SkipBack", active: false, size: .regular, iconSize: 20, fill: true) { player.handlePrev() }
            PlayPauseButton()
            NPBButton(icon: "SkipForward", active: false, size: .regular, iconSize: 20, fill: true) { player.next() }
            NPBButton(icon: player.repeatMode == .one ? "Repeat1" : "Repeat", active: player.repeatMode != .off, size: .sm) {
                player.toggleRepeat()
            }
            ABLoopButton()
        }
        .fixedSize()
        let right = HStack(spacing: 2) {
            if bar.lyrics {
                NPBButton(icon: "MessageSquareQuote", active: lyricsOpen, size: .sm) { lyricsOpen.toggle() }
            }
            if bar.queue {
                NPBButton(icon: "ListMusic", active: queueOpen, size: .sm) { queueOpen.toggle() }
            }
            ConnectButton()
            if bar.tuning { TuningButton() }
            if bar.eq { EqButton() }
            if bar.volume {
                VolumeButton(size: .sm)
                if !narrow && windowWidth > 1040 {
                    VolumeSlider().frame(width: 68).padding(.leading, 2)
                }
            }
        }
        .fixedSize()

        if narrow {
            // flex-wrap: the track takes a full first line (order -1), controls below
            VStack(spacing: 2) {
                if player.currentTrack != nil {
                    PillTrack(showCluster: bar.cluster, showTimeline: bar.timeline, lyricsOpen: $lyricsOpen, narrow: true)
                        .padding(.bottom, 3)
                }
                HStack(spacing: 8) {
                    if bar.playback { transport }
                    if player.currentTrack != nil || !(bar.playback && rightVisible) { Spacer(minLength: 0) }
                    if rightVisible { right }
                }
                .frame(maxWidth: .infinity, alignment: player.currentTrack == nil ? .center : .leading)
            }
        } else {
            HStack(spacing: 16) {
                if bar.playback { transport }
                PillTrack(showCluster: bar.cluster, showTimeline: bar.timeline, lyricsOpen: $lyricsOpen, narrow: false)
                if rightVisible { right }
            }
            .frame(minHeight: 46)
        }
    }
}

// MARK: Buttons

enum NPBSize { case sm, regular }

/// `btnClass(active, size)` — 30px (sm) / 36px circle, hover lift, active ring.
struct NPBButton: View {
    let icon: String
    var active: Bool
    var size: NPBSize
    var iconSize: CGFloat = 16
    var fill = false
    var title: String?
    let action: () -> Void
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        let d: CGFloat = size == .sm ? 30 : 36
        Button(action: action) {
            Icon(icon, size: iconSize, fillAndStroke: fill)
                .frame(width: d, height: d)
                .foregroundStyle(active ? accent : hover ? .white : Theme.white(0.55))
                .background(Circle().fill(active ? Theme.white(0.15) : hover ? Theme.white(0.08) : .clear))
                .overlay(Circle().strokeBorder(active ? Theme.white(0.18) : .clear, lineWidth: 1))
                .offset(y: hover ? -1 : 0)
                .contentShape(Circle())
        }
        .buttonStyle(PressScale(scale: 0.9))
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .help(title ?? "")
    }
}

/// `.npb-play` — 38px, white/.94, hover white/.11 bg + scale 1.06, active .92.
struct PlayPauseButton: View {
    @State private var player = PlayerStore.shared
    @State private var hover = false

    var body: some View {
        Button { player.togglePlay() } label: {
            Icon(player.isPlaying ? "Pause" : "Play", size: 20, filled: true)
                .offset(x: player.isPlaying ? 0 : 1)
                .frame(width: 38, height: 38)
                .foregroundStyle(hover ? .white : Theme.white(0.94))
                .background(Circle().fill(hover ? Theme.white(0.11) : .clear))
                .scaleEffect(hover ? 1.06 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(PressScale(scale: 0.92))
        .padding(.horizontal, 2)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .help(player.isPlaying ? L("track.pause") : L("track.play"))
    }
}

struct ABLoopButton: View {
    @State private var player = PlayerStore.shared
    @Environment(\.accent) private var accent
    @State private var hover = false
    @State private var pulse = false

    var body: some View {
        let active = player.abLoop != nil
        let awaitingB = player.abLoop != nil && player.abLoop?.b == nil
        let title = player.abLoop == nil ? L("player.abLoopSetA") : player.abLoop?.b == nil ? L("player.abLoopSetB") : L("player.abLoopClear")
        Button { player.cycleAbPoint(PlaybackClock.shared.time) } label: {
            Icon("RepeatAB", size: 16)
                .frame(width: 30, height: 30)
                .foregroundStyle(active ? accent : hover ? .white : Theme.white(0.55))
                .background(Circle().fill(active ? accent.opacity(0.15) : hover ? Theme.white(0.08) : .clear))
                .shadow(color: active ? accent.glow() : .clear, radius: 5)
                .offset(y: hover && !active ? -1 : 0)
                .overlay(alignment: .topTrailing) {
                    if awaitingB {
                        Circle().fill(accent).frame(width: 6, height: 6)
                            .shadow(color: accent.glow(), radius: 3)
                            .opacity(pulse ? 0.5 : 1)
                            .padding(2)
                            .onAppear {
                                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true }
                            }
                            .onDisappear { pulse = false }
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressScale(scale: 0.9))
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .help(title)
    }
}

/// `ControlVolumeBtn` — 40px (default) / 36px (sm); text-accent when muted.
struct VolumeButton: View {
    var size: NPBSize = .regular
    @State private var player = PlayerStore.shared
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        let v = player.volume
        let d: CGFloat = size == .sm ? 36 : 40
        Button { player.toggleMute() } label: {
            Icon(v == 0 ? "VolumeX" : v < 50 ? "Volume1" : "Volume2", size: 16)
                .frame(width: d, height: d)
                .foregroundStyle(v == 0 ? accent : hover ? Theme.white(0.7) : Theme.white(0.4))
                .background(Circle().fill(hover ? Theme.white(0.04) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.ease(0.15)) { hover = h } }
    }
}

// MARK: Track pill

struct PillTrack: View {
    let showCluster: Bool
    let showTimeline: Bool
    @Binding var lyricsOpen: Bool
    var narrow = false
    @State private var player = PlayerStore.shared
    @State private var router = Router.shared

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 12) {
                PillArt(track: track) { lyricsOpen = true }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            HoverText(text: track.title, size: 13, weight: .semibold, color: Theme.white(0.95), hoverColor: .white)
                                .onTapGesture { router.go(.track(track.urn)) }
                            if let user = track.user {
                                // `.npb-sub shrink-0 max-w-[160px]` — natural width up to 160
                                HoverText(text: user.username, size: 11, weight: .medium, color: Theme.white(0.5), hoverColor: Theme.white(0.72))
                                    .frame(width: Self.subWidth(user.username), alignment: .leading)
                                    .onTapGesture { router.go(.user(user.urn)) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 4) {
                            if showTimeline { LaneTimes() }
                            if showCluster { ReactCluster(track: track) }
                        }
                        .fixedSize()
                    }
                    if showTimeline {
                        ProgressSlider().padding(.vertical, -4)
                    }
                }
            }
            .padding(.horizontal, narrow ? 0 : 8)
            .frame(maxWidth: .infinity)
        } else {
            // .npb-idle
            Icon("Cloud", size: 22, filled: true)
                .foregroundStyle(Theme.white(0.3))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
    }
}

extension PillTrack {
    static func subWidth(_ s: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let w = (s as NSString).size(withAttributes: [.font: font, .kern: -0.11]).width
        return min(160, ceil(w) + 1)
    }
}

struct HoverText: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    let color: Color
    let hoverColor: Color
    @State private var hover = false

    var body: some View {
        Text(text)
            .font(.ui(size, weight))
            .tracking(-0.01 * size)
            .foregroundStyle(hover ? hoverColor : color)
            .lineLimit(1)
            .truncationMode(.tail)
            .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
    }
}

/// `.npb-art` with vinyl ring + eq bars while playing, % veil while loading.
struct PillArt: View {
    let track: Track
    var onTap: (() -> Void)?
    @State private var player = PlayerStore.shared
    @State private var clock = PlaybackClock.shared
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ZStack {
            ArtworkImage(url: track.artworkUrl, size: "t200x200") {
                LinearGradient(colors: [accent, Color(hex: "#3a2bd0")!], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(width: 40, height: 40)

            if player.isPlaying {
                TimelineView(.animation) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    ZStack(alignment: .bottomLeading) {
                        VinylRing(angle: .degrees((t / 7).truncatingRemainder(dividingBy: 1) * 360))
                            .opacity(0.5)
                        EqBars(time: t).padding(6)
                    }
                }
                .transition(.opacity)
            }
            if let p = clock.loadProgress {
                ZStack {
                    LinearGradient(colors: [.rgb(8, 8, 10, 0.34), .rgb(8, 8, 10, 0.62)], startPoint: .top, endPoint: .bottom)
                    Text("\(max(1, min(100, Int((max(0, min(1, p)) * 100).rounded()))))%")
                        .font(.ui(11, .heavy)).monospacedDigit()
                        .tracking(0.22)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
                }
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.white(hover ? 0.2 : 0.14), lineWidth: 1))
        .shadow(color: .black.opacity(hover ? 0.8 : 0.78), radius: hover ? 9 : 5, y: hover ? 10 : 6)
        .shadow(color: hover ? accent.glow() : .clear, radius: 15)
        .scaleEffect(hover ? 1.05 : 1)
        .rotationEffect(.degrees(hover ? -1.5 : 0))
        .contentShape(shape)
        .onTapGesture { onTap?() }
        .onHover { h in withAnimation(Theme.ease(0.25)) { hover = h } }
        .animation(Theme.ease(0.3), value: player.isPlaying)
    }
}

/// conic-gradient sweep masked to the outer ring (radial mask 56%→58%).
struct VinylRing: View {
    let angle: Angle
    var body: some View {
        GeometryReader { g in
            let r = hypot(g.size.width, g.size.height) / 2
            AngularGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: 0.74),
                    .init(color: Theme.white(0.55), location: 0.84),
                    .init(color: .clear, location: 0.92),
                    .init(color: .clear, location: 1),
                ],
                center: .center,
                angle: angle - .degrees(90)
            )
            .mask(
                RadialGradient(
                    stops: [.init(color: .clear, location: 0.56), .init(color: .black, location: 0.58)],
                    center: .center, startRadius: 0, endRadius: r
                )
            )
        }
    }
}

/// `.npb-eq` — 4 bars, scaleY .32↔1, 900ms ease-in-out, staggered.
struct EqBars: View {
    let time: Double
    @Environment(\.accent) private var accent
    private let delays: [Double] = [-0.2, -0.56, -0.08, -0.38]

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<4, id: \.self) { i in
                let phase = ((time - delays[i]) / 0.9).truncatingRemainder(dividingBy: 1)
                let s = 0.32 + 0.68 * (0.5 - 0.5 * cos(phase * 2 * .pi))
                RoundedRectangle(cornerRadius: 1)
                    .fill(.white)
                    .frame(width: 2, height: 11)
                    .scaleEffect(x: 1, y: s, anchor: .bottom)
                    .shadow(color: accent.glow(), radius: 3)
            }
        }
        .frame(height: 11)
    }
}

/// `.npb-loadring` — accent outline tracing the capsule (rx 31, 1px inset).
struct DockLoadingRing: View {
    let progress: Double
    /// nil = capsule
    let radius: CGFloat?
    @Environment(\.accent) private var accent

    var body: some View {
        GeometryReader { g in
            let r = radius.map { $0 - 1 } ?? min(31, (g.size.height - 2) / 2)
            let shape = RoundedRectangle(cornerRadius: r, style: .circular)
            let pct = Double(max(1, min(100, Int((max(0, min(1, progress)) * 100).rounded())))) / 100
            ZStack {
                shape.stroke(Theme.white(0.07), lineWidth: 2)
                shape.trim(from: 0, to: pct)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .shadow(color: accent.glow(), radius: 2.5)
                    .animation(Theme.ease(0.3), value: pct)
            }
            .padding(1)
        }
        .allowsHitTesting(false)
    }
}

// MARK: Progress / time

/// `.npb-times` — current (bold, white/.9) + total (white/.42), no gap.
struct LaneTimes: View {
    @State private var clock = PlaybackClock.shared
    var body: some View {
        HStack(spacing: 0) {
            Text(formatTime(floor(clock.time))).font(.ui(9.5, .bold)).foregroundStyle(Theme.white(0.9))
            Text(formatTime(clock.duration)).font(.ui(9.5, .semibold)).foregroundStyle(Theme.white(0.42))
        }
        .monospacedDigit()
        .tracking(0.19)
        .padding(.horizontal, 1)
        .padding(.bottom, 1)
    }
}

func formatTime(_ secs: Double) -> String {
    guard secs.isFinite, secs > 0 else { return "0:00" }
    let s = Int(secs)
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

/// Radix slider look: 3px track (5px on hover), accent range, 12px thumb on
/// hover, plus the draggable A-B loop markers (`AbLoopOverlay`).
struct ProgressSlider: View {
    @State private var clock = PlaybackClock.shared
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var dragValue: Double?
    @Environment(\.accent) private var accent

    var body: some View {
        GeometryReader { g in
            let d = max(clock.duration, 0.001)
            let value = dragValue ?? clock.time
            let pct = min(1, max(0, value / d))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.white(0.08)).frame(height: hover ? 5 : 3)
                Capsule().fill(accent).frame(width: g.size.width * pct, height: hover ? 5 : 3)
                Circle().fill(accent)
                    .frame(width: 12, height: 12)
                    .shadow(color: accent.glow(), radius: 5)
                    .scaleEffect(hover ? 1 : 0.01)
                    .opacity(hover ? 1 : 0)
                    .offset(x: g.size.width * pct - 6)
            }
            .frame(height: 20)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in dragValue = min(1, max(0, v.location.x / g.size.width)) * d }
                    .onEnded { v in
                        let t = min(1, max(0, v.location.x / g.size.width)) * d
                        player.seek(t)
                        dragValue = nil
                    }
            )
            .overlay(alignment: .leading) {
                if let loop = player.abLoop, clock.duration > 0 {
                    ABOverlay(loop: loop, duration: d, width: g.size.width)
                }
            }
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        }
        .frame(height: 20)
    }
}

/// Band + draggable A/B handles + time tip (nudgeAbBound on release).
private struct ABOverlay: View {
    let loop: ABLoop
    let duration: Double
    let width: CGFloat
    @Environment(\.accent) private var accent
    @State private var dragA: Double?
    @State private var dragB: Double?

    private static let minGap = 0.2

    var body: some View {
        let a = dragA ?? loop.a
        let b = dragB ?? loop.b
        let ax = CGFloat(min(1, max(0, a / duration))) * width
        let bx = b.map { CGFloat(min(1, max(0, $0 / duration))) * width }
        ZStack(alignment: .leading) {
            if let bx {
                Capsule().fill(accent.opacity(0.25))
                    .frame(width: max(0, bx - ax), height: hover ? 5 : 3)
                    .offset(x: ax)
                    .allowsHitTesting(false)
            }
            handle(x: ax, which: "a")
            if let bx { handle(x: bx, which: "b") }
            if let t = dragA ?? dragB {
                let tx = CGFloat(t / duration) * width
                Text(formatTime(t))
                    .font(.ui(10, .medium)).monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.8)))
                    .fixedSize()
                    .alignmentGuide(.leading) { d in d.width / 2 - tx }
                    .offset(y: -24)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: 20, alignment: .leading)
    }

    private var hover: Bool { false }

    private func handle(x: CGFloat, which: String) -> some View {
        Capsule().fill(accent)
            .frame(width: 3, height: 14)
            .shadow(color: accent.glow(), radius: 4)
            .frame(width: 14, height: 20)
            .contentShape(Rectangle())
            .offset(x: x - 7)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        let raw = Double((x + v.translation.width) / width) * duration
                        if which == "a" {
                            let hi = (loop.b ?? duration) - Self.minGap
                            dragA = min(max(0, raw), hi)
                        } else {
                            dragB = min(max(loop.a + Self.minGap, raw), duration)
                        }
                    }
                    .onEnded { _ in commit(which) }
            )
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
    }

    private func commit(_ which: String) {
        let p = PlayerStore.shared
        if which == "a", let v = dragA { p.abLoop?.a = v }
        if which == "b", let v = dragB { p.abLoop?.b = v }
        dragA = nil
        dragB = nil
        CoreBridge.shared.send("audio_set_ab_loop", [
            "a": p.abLoop?.a as Any? ?? NSNull(),
            "b": p.abLoop?.b as Any? ?? NSNull(),
        ])
    }
}

/// `VolumeSlider` — 0…200, amber over 100%, 100% tick, wheel ±1.
struct VolumeSlider: View {
    @State private var player = PlayerStore.shared
    @State private var hover = false

    var body: some View {
        GeometryReader { g in
            let pct = player.volume / 200
            let over = player.volume > 100
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.white(0.08)).frame(height: hover ? 4 : 3)
                Capsule().fill(over ? Color.rgb(251, 191, 36, 0.8) : Theme.white(0.6))
                    .frame(width: g.size.width * pct, height: hover ? 4 : 3)
                Circle().fill(over ? Color.rgb(251, 191, 36) : .white)
                    .frame(width: 10, height: 10)
                    .scaleEffect(hover ? 1 : 0.01)
                    .opacity(hover ? 1 : 0)
                    .offset(x: (g.size.width - 10) * pct)
                Rectangle().fill(Theme.white(0.2)).frame(width: 1, height: 3).offset(x: g.size.width / 2)
                    .allowsHitTesting(false)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                player.setVolume(min(1, max(0, v.location.x / g.size.width)) * 200)
            })
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
            .background(ScrollWheelCatcher { dy in player.setVolume(player.volume + (dy > 0 ? 1 : -1)) })
        }
        .frame(height: 20)
    }
}

/// Mouse-wheel adjust (volume / rate sliders).
struct ScrollWheelCatcher: NSViewRepresentable {
    let onScroll: (CGFloat) -> Void
    final class V: NSView {
        var onScroll: ((CGFloat) -> Void)?
        override func scrollWheel(with event: NSEvent) {
            let dy = event.scrollingDeltaY
            if dy != 0 { onScroll?(dy) }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.onScroll = onScroll; return v }
    func updateNSView(_ v: V, context: Context) { v.onScroll = onScroll }
}

// MARK: Reactions

/// `ReactCluster` — like (32px), dislike (36px, hidden when liked), HQ/CDN badges.
struct ReactCluster: View {
    let track: Track
    @State private var likes = LikesStore.shared
    @State private var player = PlayerStore.shared
    @State private var dislikes = DislikesStore.shared
    @Environment(\.accent) private var accent

    var body: some View {
        let liked = likes.isLiked(track.urn)
        let disliked = dislikes.isDisliked(track.urn)
        HStack(spacing: 2) {
            ReactButton(icon: "Star", iconSize: 15, size: 32, filled: liked, hoverBg: 0.06,
                        color: liked ? accent : Theme.white(0.35), hoverColor: liked ? accent : Theme.white(0.75)) {
                let next = !liked
                likes.set(track, liked: next)
                if next && disliked { dislikes.toggle(track) }
            }
            .help(L("track.likes"))
            if !liked {
                ReactButton(icon: "ThumbsDown", iconSize: 16, size: 36, filled: disliked, hoverBg: 0.04,
                            color: disliked ? Color.rgb(251, 113, 133) : Theme.white(0.3),
                            hoverColor: disliked ? Color.rgb(251, 113, 133) : Theme.white(0.6)) {
                    dislikes.toggle(track)
                }
                .help(disliked ? L("track.removeDislike") : L("track.dislike"))
            }
            PlaybackQualityBadge()
        }
    }
}

private struct ReactButton: View {
    let icon: String
    let iconSize: CGFloat
    let size: CGFloat
    let filled: Bool
    let hoverBg: Double
    let color: Color
    let hoverColor: Color
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: iconSize, fillAndStroke: filled)
                .frame(width: size, height: size)
                .foregroundStyle(hover ? hoverColor : color)
                .background(Circle().fill(hover ? Theme.white(hoverBg) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
    }
}

/// `PlaybackQualityBadge` — only "HQ" (+ "CDN" when served from storage).
struct PlaybackQualityBadge: View {
    @State private var player = PlayerStore.shared

    var body: some View {
        if player.playbackQuality == "hq" {
            HStack(spacing: 6) {
                Text(L("player.qualityHQ"))
                    .font(.ui(9, .semibold))
                    .tracking(9 * 0.14)
                    .foregroundStyle(Theme.white(0.92))
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.white(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.white(0.14), lineWidth: 1))
                if player.playbackSource == "storage" {
                    let mint = Color(hex: "#b7ffd8")!
                    HStack(spacing: 6) {
                        Circle().fill(mint).frame(width: 6, height: 6)
                            .shadow(color: Color.rgb(183, 255, 216, 0.55), radius: 4)
                        Text(L("player.qualityCDN"))
                            .font(.ui(8, .medium))
                            .tracking(8 * 0.12)
                            .foregroundStyle(Color(hex: "#dff7e9")!.opacity(0.82))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 14).fill(mint.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(mint.opacity(0.16), lineWidth: 1))
                }
            }
            .fixedSize()
        }
    }
}

struct HoverCircle: ButtonStyle {
    var opacity: Double = 0.06
    func makeBody(configuration: Configuration) -> some View {
        HoverCircleBody(configuration: configuration, opacity: opacity)
    }
    private struct HoverCircleBody: View {
        let configuration: Configuration
        let opacity: Double
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(Circle().fill(hover ? Theme.white(opacity) : .clear))
                .brightness(hover ? 0.25 : 0)
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        }
    }
}

extension PlayerStore {
    /// `purgeDislikedFromQueue` — drops the track; if it was playing, always advances to next (or autopilot).
    func purgeDisliked(_ urn: String) {
        let wasCurrent = currentTrack?.urn == urn
        let idx = queue.firstIndex(where: { $0.urn == urn })
        let seedTrack = currentTrack ?? idx.map { queue[$0] }
        originalQueue = originalQueue?.filter { $0.urn != urn }

        if let idx {
            queue.remove(at: idx)
            if !wasCurrent {
                if idx < queueIndex { queueIndex -= 1 }
                persist()
                return
            }
            if idx < queue.count {
                queueIndex = idx
                isPlaying = true
                setCurrent(queue[idx])
                return
            }
            queueIndex = max(-1, queue.count - 1)
            persist()
        } else if !wasCurrent {
            return
        }

        if let seed = seedTrack {
            continueWithRelated(from: seed)
        } else {
            isPlaying = false
            syncPlayState()
        }
    }
}
