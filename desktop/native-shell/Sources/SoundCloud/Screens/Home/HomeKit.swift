import AppKit
import SwiftUI

// Shared helpers for the Home "river" port: perf profile (`lib/perf.ts`),
// colour math (`lib/aura.ts`, `lib/genre-aura.ts`, `search/utils.ts`),
// accent derivations (`lib/apply-theme.ts`), CSS easing + loop clocks.

// MARK: Perf profile

/// `usePerfMode()` — beauty / medium / light.
enum HomePerf {
    static var mode: String { SettingsStore.shared.perfMode }
    static var idleAnim: Bool { mode != "light" }
    static var glow: Bool { mode == "beauty" }
    static var bloom: Bool { mode != "light" }
    static func blur(_ px: CGFloat) -> CGFloat {
        switch mode {
        case "light": return 0
        case "medium": return (px * 0.5).rounded()
        default: return px
        }
    }
}

// MARK: Colour

struct HomeRGB: Equatable, Hashable {
    var r: Double, g: Double, b: Double

    func color(_ a: Double = 1) -> Color { .rgb(r, g, b, a) }
    var luminance: Double { 0.299 * r + 0.587 * g + 0.114 * b }

    static func hex(_ s: String) -> HomeRGB? {
        var h = s.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = Int(h, radix: 16) else { return nil }
        return HomeRGB(r: Double((v >> 16) & 0xFF), g: Double((v >> 8) & 0xFF), b: Double(v & 0xFF))
    }

    /// `hslToRgb` from genre-aura.ts.
    static func hsl(_ h: Double, _ s: Double, _ l: Double) -> HomeRGB {
        let hh = ((h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)) / 360
        if s == 0 { let v = (l * 255).rounded(); return HomeRGB(r: v, g: v, b: v) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func ch(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        return HomeRGB(r: (ch(hh + 1 / 3) * 255).rounded(), g: (ch(hh) * 255).rounded(), b: (ch(hh - 1 / 3) * 255).rounded())
    }

    func lighten(_ amt: Double) -> HomeRGB {
        HomeRGB(r: min(255, (r + (255 - r) * amt).rounded()), g: min(255, (g + (255 - g) * amt).rounded()), b: min(255, (b + (255 - b) * amt).rounded()))
    }

    func darken(_ amt: Double) -> HomeRGB {
        HomeRGB(r: (r * (1 - amt)).rounded(), g: (g * (1 - amt)).rounded(), b: (b * (1 - amt)).rounded())
    }
}

/// `--color-accent*` vars written by `applyAccentVars`.
struct HomeAccent {
    let rgb: HomeRGB
    var color: Color { rgb.color() }
    /// `--color-accent-hover`: +26 per channel.
    var hover: Color { HomeRGB(r: min(255, rgb.r + 26), g: min(255, rgb.g + 26), b: min(255, rgb.b + 26)).color() }
    /// `--color-accent-glow`: alpha 0.2.
    var glow: Color { rgb.color(0.2) }
    var contrast: Color { rgb.luminance > 160 ? .black : .white }

    static var current: HomeAccent {
        HomeAccent(rgb: HomeRGB.hex(SettingsStore.shared.accentHex) ?? HomeRGB(r: 255, g: 85, b: 0))
    }
}

/// `lib/aura.ts` Aura.
struct HomeAura: Equatable {
    var orbs: [HomeRGB]
    var accent: HomeRGB
    /// `nameGradient` stops (110deg).
    var nameStops: [Gradient.Stop]

    static let aurora = HomeAura(
        orbs: [.hex("#7c3aed")!, .hex("#06b6d4")!, .hex("#ec4899")!],
        accent: HomeRGB(r: 168, g: 85, b: 247),
        nameStops: HomeAura.stops(.hex("#c4b5fd")!, .hex("#f0abfc")!)
    )

    static func stops(_ a: HomeRGB, _ b: HomeRGB) -> [Gradient.Stop] {
        [
            .init(color: .white, location: 0), .init(color: .white, location: 0.28),
            .init(color: a.color(), location: 0.45), .init(color: b.color(), location: 0.58),
            .init(color: .white, location: 0.75), .init(color: .white, location: 1),
        ]
    }

    static func fromHex(_ hex: String) -> HomeAura? {
        guard let rgb = HomeRGB.hex(hex) else { return nil }
        return from(rgb)
    }

    static func from(_ rgb: HomeRGB) -> HomeAura {
        let c2 = rgb.lighten(0.25)
        let c3 = rgb.darken(0.35)
        let lighter = rgb.lighten(0.5)
        return HomeAura(orbs: [rgb, c2, c3], accent: rgb, nameStops: stops(lighter, c2))
    }

    func rgba(_ a: Double) -> Color { accent.color(a) }
}

/// CSS `linear-gradient(<deg>)` endpoints for a box (unit space, exact for squares,
/// close enough for text boxes).
func homeCSSGradientPoints(_ deg: Double, aspect: CGFloat = 1) -> (UnitPoint, UnitPoint) {
    let a = deg * .pi / 180
    let dx = sin(a), dy = -cos(a)
    // Gradient line length for a W×H box: |W sin| + |H cos|; normalise into unit space.
    let w = Double(max(aspect, 0.0001)), h = 1.0
    let len = abs(w * dx) + abs(h * dy)
    let hx = dx * len / 2 / w, hy = dy * len / 2 / h
    return (UnitPoint(x: 0.5 - hx, y: 0.5 - hy), UnitPoint(x: 0.5 + hx, y: 0.5 + hy))
}

// MARK: Genres (`components/search/utils.ts`)

enum HomeGenres {
    static let curated: [String: String] = [
        "lofi": "#8b9dc3", "house": "#ff7a59", "phonk": "#c026d3", "ambient": "#5eead4",
        "rnb": "#f0abfc", "trap": "#fb7185", "jazz": "#fbbf24", "techno": "#60a5fa",
        "indie": "#a3e635", "soul": "#fca5a5", "dnb": "#34d399", "hyperpop": "#e879f9",
    ]

    /// `genreColor()` — curated hex or a stable hashed `hsl(h, 70%, 62%)`.
    static func color(_ name: String?) -> HomeRGB {
        guard let name, !name.isEmpty else { return HomeAccent.current.rgb }
        if let hex = curated[name.lowercased()], let c = HomeRGB.hex(hex) { return c }
        var hash: Int32 = 0
        for u in name.utf16 { hash = hash &* 31 &+ Int32(u) }
        let hue = Double(abs(Int64(hash)) % 360)
        return HomeRGB.hsl(hue, 0.7, 0.62)
    }

    struct Share: Identifiable, Equatable {
        var id: String { genre }
        let genre: String
        let share: Double
        let color: HomeRGB
    }

    /// `topGenres()` — frequency-ranked genres with their share (stable ties).
    static func top(_ tracks: [Track], _ n: Int) -> [Share] {
        var counts: [String: (Int, Int)] = [:] // genre → (count, firstIndex)
        var withGenre = 0
        for (i, t) in tracks.enumerated() {
            guard let g = t.genre?.trimmingCharacters(in: .whitespacesAndNewlines), !g.isEmpty else { continue }
            counts[g, default: (0, i)].0 += 1
            withGenre += 1
        }
        return counts.sorted { a, b in a.value.0 != b.value.0 ? a.value.0 > b.value.0 : a.value.1 < b.value.1 }
            .prefix(n)
            .map { Share(genre: $0.key, share: withGenre > 0 ? Double($0.value.0) / Double(withGenre) : 0, color: color($0.key)) }
    }
}

/// `useSoundprint()` — the liked-genre spectrum + page aura.
struct HomeSoundprint {
    var spectrum: [HomeGenres.Share]
    var tint: [HomeRGB]
    var aura: HomeAura
    var accentGlow: Color
    var hasData: Bool { !spectrum.isEmpty }

    static func make(_ tracks: [Track], selected: String?, n: Int = 7) -> HomeSoundprint {
        let spectrum = HomeGenres.top(tracks, n)
        let viewer = HomeAura.fromHex(SettingsStore.shared.accentHex) ?? .aurora
        let aura = selected.map { HomeAura.from(HomeGenres.color($0)) } ?? viewer
        return HomeSoundprint(spectrum: spectrum, tint: aura.orbs, aura: aura, accentGlow: aura.rgba(0.32))
    }
}

// MARK: Easing + loop clocks

/// CSS `cubic-bezier()` evaluated at progress `x`.
func homeBezier(_ x: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
    if x <= 0 { return 0 }
    if x >= 1 { return 1 }
    func bx(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t }
    func by(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t }
    var lo = 0.0, hi = 1.0, t = x
    for _ in 0..<18 {
        let v = bx(t)
        if abs(v - x) < 1e-4 { break }
        if v < x { lo = t } else { hi = t }
        t = (lo + hi) / 2
    }
    return by(t)
}

/// CSS `ease-in-out`.
func homeEaseInOut(_ x: Double) -> Double { homeBezier(x, 0.42, 0, 0.58, 1) }

/// Phase of an `infinite alternate` animation (0→1→0…) at time `t`, with a CSS
/// `animation-delay` (negative = start mid-cycle), eased ease-in-out.
func homeAlternate(_ t: Double, duration: Double, delay: Double = 0) -> Double {
    let local = t - delay
    if local < 0 { return 0 }
    let cycles = local / duration
    let i = floor(cycles)
    var p = cycles - i
    if Int(i) % 2 == 1 { p = 1 - p }
    return homeEaseInOut(p)
}

/// Phase of a `0%,100% {a} 50% {b}` keyframe loop (0→1→0 per period).
func homePingPong(_ t: Double, period: Double, delay: Double = 0) -> Double {
    let local = t - delay
    if local < 0 { return 0 }
    var p = (local / period).truncatingRemainder(dividingBy: 1)
    p = p < 0.5 ? p * 2 : (1 - p) * 2
    return homeEaseInOut(p)
}

/// Cheap shared ticking clock for small keyframe loops (30fps, paused when idle).
struct HomeTicker<Content: View>: View {
    var active: Bool = true
    var fps: Double = 30
    @ViewBuilder var content: (Double) -> Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !active)) { ctx in
            content(ctx.date.timeIntervalSinceReferenceDate)
        }
    }
}

// MARK: Small shared views

/// `riv-pulse` dot (opacity 1 → .35 → 1 over 1.6s while playing).
struct HomePulseDot: View {
    var size: CGFloat
    @State private var player = PlayerStore.shared

    var body: some View {
        let accent = HomeAccent.current
        let animate = player.isPlaying && HomePerf.idleAnim
        HomeTicker(active: animate) { t in
            Circle()
                .fill(accent.color)
                .frame(width: size, height: size)
                .shadow(color: HomePerf.glow ? accent.color : .clear, radius: 4)
                .opacity(animate ? 1 - 0.65 * homePingPong(t, period: 1.6) : 1)
        }
        .frame(width: size, height: size)
    }
}

/// `riv-eq` bars (scaleY .35 → 1 alternate, bottom origin).
struct HomeEqBars: View {
    var width: CGFloat
    var height: CGFloat
    var spacing: CGFloat
    var radius: CGFloat
    var duration: Double
    var delays: [Double]

    var body: some View {
        let accent = HomeAccent.current.color
        HomeTicker { t in
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(delays.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: radius)
                        .fill(accent)
                        .frame(width: width, height: height)
                        .scaleEffect(x: 1, y: 0.35 + 0.65 * homeAlternate(t, duration: duration, delay: delays[i]), anchor: .bottom)
                }
            }
        }
        .frame(height: height)
    }
}

/// `HorizontalScroll` with a custom gap.
struct HomeHScroll<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(macOS 15, *) {
            HomeHScrollArrows(spacing: spacing, content: content)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: spacing) { content() }
                    .padding(.vertical, 14)
                    .padding(.horizontal, 2)
            }
            .padding(.vertical, -14)
            .padding(.bottom, 8) // pb-2
        }
    }
}

/// `HorizontalScroll` scroll buttons: `.liquid-pill` 32×56 capsules at
/// left-2 / right-2, vertically centred; left only on hover, right at 90%.
@available(macOS 15, *)
private struct HomeHScrollArrows<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder var content: () -> Content
    @State private var pos = ScrollPosition(edge: .leading)
    @State private var metrics: [CGFloat] = [0, 0, 0]
    @State private var hover = false

    var body: some View {
        let x = metrics[0], w = metrics[1], cw = metrics[2]
        let canLeft = x > 8
        let canRight = x + w < cw - 8
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) { content() }
                .padding(.vertical, 14)
                .padding(.horizontal, 2)
        }
        .scrollPosition($pos)
        .onScrollGeometryChange(for: [CGFloat].self) { g in
            [g.contentOffset.x, g.containerSize.width, g.contentSize.width]
        } action: { _, v in metrics = v }
        .padding(.vertical, -14)
        .padding(.bottom, 8) // pb-2
        .overlay(alignment: .leading) {
            if canLeft {
                arrow("ChevronLeft", dim: 0.85) { step(-1) }
                    .opacity(hover ? 1 : 0)
                    .padding(.leading, 8)
            }
        }
        .overlay(alignment: .trailing) {
            if canRight {
                arrow("ChevronRight", dim: 0.9) { step(1) }
                    .opacity(hover ? 1 : 0.9)
                    .padding(.trailing, 8)
            }
        }
        .onHover { h in withAnimation(.easeInOut(duration: 0.2)) { hover = h } }
    }

    private func step(_ dir: CGFloat) {
        let x = metrics[0], w = metrics[1], cw = metrics[2]
        let target = min(max(0, x + dir * max(260, w * 0.72)), max(0, cw - w))
        withAnimation(.easeInOut(duration: 0.35)) { pos.scrollTo(x: target) }
    }

    private func arrow(_ icon: String, dim: Double, action: @escaping () -> Void) -> some View {
        HomeHScrollButton(icon: icon, dim: dim, action: action)
    }
}

private struct HomeHScrollButton: View {
    let icon: String
    let dim: Double
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 18, strokeWidth: 2.2)
                .foregroundStyle(hover ? .white : Theme.white(dim))
                .frame(width: 32, height: 56)
                .liquidPill(Capsule(), hovered: hover)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Section heading used above every Home shelf: 18px bold, white/95, mb-3.5.
struct HomeShelf<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.ui(18, .bold))
                .tracking(-0.45)
                .foregroundStyle(Theme.white(0.95))
                .lineLimit(1)
                .frame(height: 27) // line-height 1.5
            HomeHScroll(content: content)
        }
    }
}

/// `ui/Skeleton` block.
struct HomeSkeleton: View {
    var radius: CGFloat = 8
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.white(0.05))
    }
}

/// `dur(ms)` — m:ss.
func homeDur(_ ms: Int) -> String {
    let s = ms / 1000
    return "\(s / 60):\(String(format: "%02d", s % 60))"
}

/// `useTrackPlay` — this track is current & playing, toggle helper.
@MainActor
enum HomeTrackPlay {
    static func isPlaying(_ t: Track) -> Bool {
        let p = PlayerStore.shared
        return p.currentTrack?.urn == t.urn && p.isPlaying
    }

    static func toggle(_ t: Track, queue: [Track]) {
        let p = PlayerStore.shared
        if p.currentTrack?.urn == t.urn { p.togglePlay() } else { p.play(t, queue: queue.isEmpty ? [t] : queue) }
    }
}
