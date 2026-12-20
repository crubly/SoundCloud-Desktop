import SwiftUI

// `river/EstuaryDeck.tsx` + `soundwave/track-header.tsx`, `waveform.tsx`,
// `hide-liked-toggle.tsx`, `hide-listened-toggle.tsx`, `language-filter.tsx`.

struct HomeEstuaryDeck: View {
    let track: Track?
    let queue: [Track]
    let isCurrent: Bool
    @Bindable var model: HomeRiverModel
    let spinning: Bool
    let onRefresh: () -> Void
    let onPlayWave: () -> Void
    let canPlay: Bool

    @State private var player = PlayerStore.shared

    var body: some View {
        let accent = HomeAccent.current
        let b = HomePerf.blur(24)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 16) {
            // LIVE header
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    HomePulseDot(size: 8)
                    Text(L("soundwave.river.live").uppercased())
                        .font(.ui(11, .bold))
                        .tracking(0.22 * 11)
                        .foregroundStyle(Theme.white(0.9))
                    HStack(spacing: 8) {
                        if player.isPlaying && HomePerf.idleAnim {
                            HomeEqBars(width: 3, height: 10, spacing: 2.5, radius: 2, duration: 0.9, delays: [-0.3, -0.7, -0.1])
                        }
                        Text(L("soundwave.river.adapts"))
                            .font(.ui(11.5))
                            .foregroundStyle(Theme.white(0.45))
                    }
                }
                Spacer(minLength: 12)
                Text(L("soundwave.river.queueInf"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.white(0.35))
                    .lineLimit(1)
            }

            if let track {
                HomeWaveTrackHeader(track: track, queue: queue, isCurrent: isCurrent)
            } else {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.white(0.04))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.white(0.06)))
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("soundwave.idleTitle")).font(.ui(15, .semibold)).foregroundStyle(Theme.white(0.9))
                        Text(L("soundwave.idleSub")).font(.ui(12)).foregroundStyle(Theme.white(0.45)).lineLimit(1)
                    }
                }
            }

            HomeLiveWaveform(track: track, isCurrent: isCurrent, reflect: HomePerf.mode == "beauty")

            // Wave console
            VStack(spacing: 0) {
                Rectangle().fill(Theme.white(0.06)).frame(height: 1)
                HStack(spacing: 12) {
                    HomePlayWaveButton(canPlay: canPlay, action: onPlayWave)
                    Rectangle().fill(Theme.white(0.07)).frame(width: 1, height: 24)
                    HomeSwitchPill(icon: "Clock", label: L("soundwave.hideListenedLabel"),
                                   hint: L(model.hideListened ? "soundwave.hideListenedOn" : "soundwave.hideListenedOff"),
                                   value: $model.hideListened)
                    HomeSwitchPill(icon: "Heart", label: L("soundwave.hideLikedLabel"),
                                   hint: L(model.hideLiked ? "soundwave.hideLikedOn" : "soundwave.hideLikedOff"),
                                   value: $model.hideLiked)
                    HomeLanguageFilter(selected: $model.languages)
                        .zIndex(1)
                    HomeRefreshButton(spinning: spinning, action: onRefresh)
                    Spacer(minLength: 0)
                }
                .padding(.top, 16)
            }
        }
        .padding(24)
        .background {
            ZStack {
                // box-shadow 0 24px 60px black/.45 (page behind is black, so the
                // opaque base is invisible; the deck is not clipped so the
                // language popover can overflow it).
                shape.fill(Color.black).shadow(color: .black.opacity(0.45), radius: 30, y: 24)
                if b > 0 {
                    // backdrop-blur over the black page is black: gradient only.
                    shape.fill(LinearGradient(stops: [
                        .init(color: Theme.white(0.07), location: 0),
                        .init(color: Theme.white(0.025), location: 0.55),
                    ], startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1)))
                } else {
                    shape.fill(Color.rgb(18, 18, 22))
                }
                // radial-gradient(ellipse 60% 90% at 12% 0%, accent-glow, transparent 60%) @ .55
                GeometryReader { g in
                    EllipticalGradient(colors: [accent.glow, .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.6)
                        .frame(width: g.size.width * 1.2, height: g.size.height * 1.8)
                        .position(x: g.size.width * 0.12, y: 0)
                }
                .opacity(0.55)
                .clipShape(shape)
            }
        }
        .overlay(shape.strokeBorder(Theme.white(0.1), lineWidth: 1))
        .overlay(alignment: .top) { Rectangle().fill(Theme.white(0.08)).frame(height: 1).padding(.horizontal, 12) }

    }
}

// MARK: Track header

struct HomeWaveTrackHeader: View {
    let track: Track
    let queue: [Track]
    let isCurrent: Bool
    @State private var player = PlayerStore.shared
    @State private var hover = false
    @State private var showOverlay = false
    @State private var titleHover = false

    var body: some View {
        let playing = HomeTrackPlay.isPlaying(track)
        let accent = HomeAccent.current
        HStack(spacing: 12) {
            Button { HomeTrackPlay.toggle(track, queue: queue) } label: {
                ZStack {
                    ArtworkImage(track.artworkUrl, size: "t200x200")
                        .scaleEffect(hover ? 1.05 : 1)
                        .animation(Theme.ease(0.5), value: hover)
                    Color.black.opacity(hover || showOverlay ? 0.35 : 0)
                    Circle().fill(.white).frame(width: 36, height: 36)
                        .overlay(Icon(playing ? "Pause" : "Play", size: 14, filled: true).foregroundStyle(.black).offset(x: playing ? 0 : 1))
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 4)
                        .scaleEffect(hover || showOverlay ? 1 : 0.01)
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.white(0.12)))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.ui(14, .medium))
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? accent.color : titleHover ? .white : Theme.white(0.9))
                    .shadow(color: isCurrent ? Color.rgb(255, 85, 0, 0.4) : .clear, radius: 4)
                    .onHover { titleHover = $0 }
                    .onTapGesture { Router.shared.go(.track(track.urn)) }
                Text(track.artistName)
                    .font(.ui(12))
                    .lineLimit(1)
                    .foregroundStyle(Theme.white(0.4))
                    .onTapGesture { if let u = track.user { Router.shared.go(.user(u.urn)) } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCurrent {
                HomeCurrentTime()
            } else {
                Text(homeDur(track.duration)).font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.35))
            }
        }
        .task(id: playing) {
            // useAutoHide(isThisPlaying, 1500)
            withAnimation(.easeOut(duration: 0.2)) { showOverlay = playing }
            guard playing else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation(.easeOut(duration: 0.2)) { showOverlay = false }
        }
    }
}

private struct HomeCurrentTime: View {
    @State private var clock = PlaybackClock.shared
    var body: some View {
        HStack(spacing: 0) {
            Text(homeMMSS(clock.time)).foregroundStyle(HomeAccent.current.color)
            Text("/").foregroundStyle(Theme.white(0.25)).padding(.horizontal, 4)
            Text(homeMMSS(clock.duration)).foregroundStyle(Theme.white(0.5))
        }
        .font(.ui(11, .medium)).monospacedDigit()
    }
}

func homeMMSS(_ sec: Double) -> String {
    let s = sec.isFinite && sec > 0 ? sec : 0
    return "\(Int(s) / 60):\(String(format: "%02d", Int(s) % 60))"
}

// MARK: LiveWaveform

@MainActor
final class HomeWaveformCache {
    static let shared = HomeWaveformCache()
    private var cache: [String: (values: [Double], height: Double)] = [:]

    func samples(_ raw: String) async -> (values: [Double], height: Double)? {
        if let c = cache[raw] { return c }
        var u = raw.replacingOccurrences(of: #"\.png(\?.*)?$"#, with: ".json$1", options: .regularExpression)
        if u.hasPrefix("http://") { u = "https://" + u.dropFirst(7) }
        guard let url = URL(string: u),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let samples = obj["samples"] as? [NSNumber], !samples.isEmpty else { return nil }
        let r = (samples.map(\.doubleValue), (obj["height"] as? NSNumber)?.doubleValue ?? 140)
        cache[raw] = r
        return r
    }
}

struct HomeLiveWaveform: View {
    let track: Track?
    let isCurrent: Bool
    var reflect = false
    @State private var bars: [Double] = []
    @State private var loading = false
    @State private var clock = PlaybackClock.shared

    private var count: Int {
        switch HomePerf.mode { case "light": return 64; case "medium": return 120; default: return 160 }
    }

    static func fallback(_ n: Int) -> [Double] {
        (0..<n).map { i in
            let x = Double(i) / Double(n)
            let base = 0.35 + 0.28 * sin(x * .pi * 2)
            let detail = 0.18 * sin(x * .pi * 14 + 1.3)
            return max(0.22, min(0.95, base + detail))
        }
    }

    static func downsample(_ s: [Double], _ height: Double, _ n: Int) -> [Double] {
        guard !s.isEmpty else { return Array(repeating: 0.35, count: n) }
        let bucket = Double(s.count) / Double(n)
        return (0..<n).map { i in
            let start = Int(floor(Double(i) * bucket))
            let end = max(start + 1, Int(floor(Double(i + 1) * bucket)))
            var sum = 0.0, k = 0
            var j = start
            while j < end && j < s.count { sum += s[j]; k += 1; j += 1 }
            let avg = k > 0 ? sum / Double(k) / height : 0.35
            return 0.18 + min(0.82, avg * 0.95)
        }
    }

    var body: some View {
        let accent = HomeAccent.current
        let bars = self.bars.isEmpty ? Self.fallback(count) : self.bars
        let pct = isCurrent && clock.duration > 0 ? min(1, max(0, clock.time / clock.duration)) : 0
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Canvas { ctx, size in
                    Self.draw(&ctx, size: size, bars: bars, pct: pct, accent: accent)
                }
                if loading {
                    HomeTicker { t in
                        let p = (t / 1.8).truncatingRemainder(dividingBy: 1)
                        LinearGradient(colors: [.clear, Theme.white(0.05), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 2)
                            .offset(x: g.size.width * (1 - 2 * homeEaseInOut(p)) - g.size.width)
                    }
                    .clipped()
                    .allowsHitTesting(false)
                }
                if isCurrent {
                    Capsule().fill(accent.color)
                        .frame(width: 2)
                        .shadow(color: accent.glow, radius: 4)
                        .shadow(color: accent.glow, radius: 8)
                        .offset(x: g.size.width * pct)
                        .animation(.linear(duration: 0.12), value: pct)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { loc in
                guard isCurrent, clock.duration > 0 else { return }
                PlayerStore.shared.seek(min(1, max(0, loc.x / g.size.width)) * clock.duration)
            }
            .overlay(alignment: .top) {
                if reflect {
                    // -webkit-box-reflect: below 2px linear-gradient(transparent 62%, white .13)
                    Canvas { ctx, size in
                        Self.draw(&ctx, size: size, bars: bars, pct: pct, accent: accent)
                    }
                    .scaleEffect(x: 1, y: -1)
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .clear, location: 0.62),
                        .init(color: Color.white.opacity(0.13), location: 1),
                    ], startPoint: .bottom, endPoint: .top))
                    .offset(y: g.size.height + 2)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 96)
        .task(id: "\(track?.waveformUrl ?? "")|\(count)") {
            guard let raw = track?.waveformUrl, !raw.isEmpty else { self.bars = []; return }
            loading = true
            let s = await HomeWaveformCache.shared.samples(raw)
            loading = false
            self.bars = s.map { Self.downsample($0.values, $0.height, count) } ?? []
        }
    }

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, bars: [Double], pct: Double, accent: HomeAccent) {
        let n = bars.count
        guard n > 0 else { return }
        let gap: CGFloat = 2
        let w = (size.width - gap * CGFloat(n - 1)) / CGFloat(n)
        var path = Path()
        for (i, v) in bars.enumerated() {
            let h = max(3, size.height * CGFloat(v))
            let r = CGRect(x: CGFloat(i) * (w + gap), y: (size.height - h) / 2, width: w, height: h)
            path.addRoundedRect(in: r, cornerSize: CGSize(width: min(1.5, w / 2), height: 1.5))
        }
        ctx.fill(path, with: .color(Theme.white(0.22)))
        guard pct > 0 else { return }
        var accentCtx = ctx
        accentCtx.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * pct, height: size.height)))
        accentCtx.addFilter(.shadow(color: accent.glow, radius: 3))
        accentCtx.fill(path, with: .color(accent.color))
    }
}

// MARK: Controls

private struct HomePlayWaveButton: View {
    let canPlay: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let accent = HomeAccent.current
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            HStack(spacing: 10) {
                Icon("Play", size: 14, filled: true).offset(x: 1)
                Text(L("soundwave.river.playWave")).font(.ui(13.5, .semibold))
            }
            .foregroundStyle(accent.contrast)
            .padding(.horizontal, 20)
            .frame(height: 40)
            .background(shape.fill(accent.color))
            .overlay(alignment: .top) { Rectangle().fill(Theme.white(0.25)).frame(height: 1).padding(.horizontal, 8) }
            .clipShape(shape)
            .shadow(color: accent.glow, radius: 12, y: 6)
            .offset(y: hover && canPlay ? -2 : 0)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!canPlay)
        .opacity(canPlay ? 1 : 0.4)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

private struct HomeSwitchPill: View {
    let icon: String
    let label: String
    let hint: String
    @Binding var value: Bool

    var body: some View {
        let accent = HomeAccent.current
        Button { withAnimation(.easeOut(duration: 0.2)) { value.toggle() } } label: {
            HStack(spacing: 6) {
                Icon(icon, size: 12, fillAndStroke: icon == "Heart" && value)
                Text(label).font(.ui(11, .medium))
                ZStack(alignment: .leading) {
                    Capsule().fill(value ? accent.color : Theme.white(0.18))
                    Circle().fill(.white).frame(width: 10, height: 10).offset(x: value ? 10 : 1)
                }
                .frame(width: 22, height: 12)
                .padding(.leading, 4)
            }
            .foregroundStyle(value ? accent.color : Theme.white(0.7))
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(value ? accent.glow : Theme.white(0.06)))
            .overlay(Capsule().strokeBorder(value ? accent.glow : Theme.white(0.08), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(hint)
    }
}

private struct HomeRefreshButton: View {
    let spinning: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HomeTicker(active: spinning, fps: 60) { t in
                Icon("RefreshCw", size: 13)
                    .rotationEffect(.degrees(spinning ? (t.truncatingRemainder(dividingBy: 1)) * 360 : 0))
            }
            .frame(width: 32, height: 32)
            .foregroundStyle(Theme.white(hover ? 0.95 : 0.7))
            .background(Circle().fill(Theme.white(hover ? 0.1 : 0.06)))
            .overlay(Circle().strokeBorder(Theme.white(hover ? 0.14 : 0.08), lineWidth: 1))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(spinning)
        .opacity(spinning ? 0.4 : 1)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(L("soundwave.refresh"))
    }
}

struct HomeLanguageFilter: View {
    @Binding var selected: [String]
    @State private var open = false
    @State private var hover = false
    @State private var panelHover = false
    @State private var monitor: Any?

    static let languages: [(String, String)] = [
        ("en", "English"), ("ru", "Русский"), ("es", "Español"), ("de", "Deutsch"),
        ("fr", "Français"), ("it", "Italiano"), ("pt", "Português"), ("ja", "日本語"),
        ("ko", "한국어"), ("tr", "Türkçe"), ("pl", "Polski"), ("uk", "Українська"),
    ]

    var body: some View {
        Button { setOpen(!open) } label: {
            HStack(spacing: 6) {
                Icon("Globe", size: 12)
                Text(selected.isEmpty ? L("soundwave.allLanguages") : "\(selected.count) \(L("soundwave.langShort"))")
                    .font(.ui(11, .medium)).monospacedDigit()
            }
            .foregroundStyle(Theme.white(hover ? 0.95 : 0.7))
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(Theme.white(hover ? 0.1 : 0.06)))
            .overlay(Capsule().strokeBorder(Theme.white(hover ? 0.14 : 0.08), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
        .help(L("soundwave.languages"))
        // Radix Popover: sideOffset 8, align end, no arrow.
        .overlay(alignment: .topTrailing) {
            if open {
                panel
                    .offset(y: 32 + 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .zIndex(open ? 100 : 0)
        .onDisappear { setOpen(false) }
    }

    private var panel: some View {
        let accent = HomeAccent.current
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L("soundwave.languages").uppercased())
                    .font(.ui(11, .semibold)).tracking(0.55)
                    .foregroundStyle(Theme.white(0.6))
                    .frame(height: 16.5) // line-height 1.5
                Spacer()
                if !selected.isEmpty {
                    HomeLangClear { selected = [] }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(Self.languages, id: \.0) { code, name in
                        HomeLanguageRow(code: code, name: name, active: selected.contains(code), accent: accent) {
                            if let i = selected.firstIndex(of: code) { selected.remove(at: i) } else { selected.append(code) }
                        }
                    }
                }
            }
            .frame(maxHeight: 260)
        }
        .padding(8)
        .frame(width: 240)
        .background {
            ZStack {
                if HomePerf.blur(30) > 0 { VisualEffect(material: .hudWindow).clipShape(shape) }
                shape.fill(Color.rgb(18, 18, 22, 0.88))
            }
        }
        .overlay(shape.strokeBorder(Theme.white(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 20)
        .onHover { panelHover = $0 }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func setOpen(_ v: Bool) {
        withAnimation(Theme.ease(0.18)) { open = v }
        if v {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { e in
                if e.type == .keyDown, e.keyCode != 53 { return e }
                if e.type != .keyDown, panelHover || hover { return e }
                DispatchQueue.main.async { if open { setOpen(false) } }
                return e
            }
        } else {
            if let m = monitor { NSEvent.removeMonitor(m) }
            monitor = nil
            panelHover = false
        }
    }
}

private struct HomeLangClear: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Icon("X", size: 10)
                Text(L("soundwave.clear")).font(.ui(10))
            }
            .foregroundStyle(Theme.white(hover ? 0.8 : 0.4))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct HomeLanguageRow: View {
    let code: String
    let name: String
    let active: Bool
    let accent: HomeAccent
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(code.uppercased()).font(.ui(10, .semibold)).monospacedDigit().foregroundStyle(Theme.white(0.4))
                Text(name).font(.ui(12)).foregroundStyle(active ? .white : Theme.white(hover ? 0.9 : 0.65))
                    .frame(height: 18) // line-height 1.5
                Spacer()
                if active { Icon("Check", size: 12).foregroundStyle(accent.color) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(active ? accent.glow : hover ? Theme.white(0.05) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
