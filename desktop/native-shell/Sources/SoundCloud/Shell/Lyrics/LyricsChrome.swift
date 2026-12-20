import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

// `lyrics/LyricsBackdrop.tsx`, `LyricsHeader.tsx`, `LyricsVisualizer.tsx`.

// MARK: Backdrop

/// Two drifting, heavily blurred copies of the artwork (A: 26s, B: 36s screen
/// @.42, both `alternate ease-in-out`, paused while not playing). The blur is
/// baked once with CoreImage so per-frame work is just two layer transforms.
struct LyricsBackdrop: View {
    let artworkUrl: String?
    @State private var player = PlayerStore.shared
    @State private var baked: NSImage?
    @State private var bakedKey = ""
    @State private var clock = LyricsDriftClock()
    @State private var stageOpacity = 0.0

    private var mode: String { SettingsStore.shared.perfMode }

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color(hex: "#101015")!
                if let baked {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying)) { ctx in
                        let t = clock.tick(ctx.date, playing: player.isPlaying)
                        ZStack {
                            layer(baked, size: g.size, t: t, a: true)
                            if mode != "light" {
                                layer(baked, size: g.size, t: t, a: false)
                                    .opacity(0.42)
                                    .blendMode(.screen)
                            }
                        }
                    }
                    .opacity(stageOpacity)
                }
                // ::after — 112deg + bottom fades
                let (s, e) = homeCSSGradientPoints(112, aspect: g.size.width / max(1, g.size.height))
                LinearGradient(colors: [.rgb(9, 9, 14, 0.4), .rgb(9, 9, 14, 0.66)], startPoint: s, endPoint: e)
                LinearGradient(stops: [
                    .init(color: .rgb(9, 9, 14, 0.3), location: 0),
                    .init(color: .clear, location: 0.55),
                ], startPoint: .bottom, endPoint: .top)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
            .task(id: "\(artworkUrl ?? "")|\(Int(g.size.width / 200))|\(mode)") { await bake(width: g.size.width) }
        }
        .allowsHitTesting(false)
    }

    private func layer(_ img: NSImage, size: CGSize, t: Double, a: Bool) -> some View {
        // lyricsBackdropDriftA/B keyframes, alternate ease-in-out.
        let p = homeAlternate(t, duration: a ? 26 : 36)
        let tx = a ? (-4 + 8 * p) : (5 - 10 * p)
        let ty = a ? (-3 + 6 * p) : (-4 + 8 * p)
        let sc = a ? (1.34 + 0.12 * p) : (1.42 + 0.10 * p)
        let rot = a ? (-2 + 5 * p) : (5 - 9 * p)
        let w = size.width * 1.2, h = size.height * 1.2
        return Image(nsImage: img)
            .resizable()
            .interpolation(.medium)
            .aspectRatio(contentMode: .fill)
            .frame(width: w, height: h)
            .clipped()
            .scaleEffect(sc)
            .rotationEffect(.degrees(rot))
            .offset(x: w * tx / 100, y: h * ty / 100)
            .frame(width: size.width, height: size.height)
    }

    private func bake(width: CGFloat) async {
        let key = "\(artworkUrl ?? "")|\(mode)"
        guard let url = API.shared.art(artworkUrl, "t200x200") else {
            baked = nil
            return
        }
        guard let src = await ImageLoader.shared.load(url),
              let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        // blur(min(8vw, glass-blur-strong*1.65)) saturate(1.4); light: 44px / 1.25.
        let strong: CGFloat = mode == "medium" ? 26 : 60
        let cssBlur: CGFloat = mode == "light" ? 44 : min(width * 0.08, strong * 1.65)
        let sat: CGFloat = mode == "light" ? 1.25 : 1.4
        let displayW = max(1, width * 1.2)
        let radius = cssBlur * CGFloat(cg.width) / displayW
        let img = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            let ci = CIImage(cgImage: cg).clampedToExtent()
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = ci
            blur.radius = Float(radius)
            let color = CIFilter.colorControls()
            color.inputImage = blur.outputImage
            color.saturation = Float(sat)
            guard let out = color.outputImage?.cropped(to: CGRect(x: 0, y: 0, width: cg.width, height: cg.height)),
                  let res = CIContext().createCGImage(out, from: out.extent) else { return nil }
            return NSImage(cgImage: res, size: NSSize(width: cg.width, height: cg.height))
        }.value
        guard let img else { return }
        let changed = key != bakedKey
        baked = img
        bakedKey = key
        if changed {
            stageOpacity = 0
            withAnimation(Theme.ease(0.9)) { stageOpacity = 1 }
        }
    }
}

/// Accumulates animation time only while playing (`animation-play-state: paused`).
final class LyricsDriftClock {
    private var elapsed: Double = 0
    private var last: Date?

    func tick(_ now: Date, playing: Bool) -> Double {
        if let last, playing { elapsed += min(0.1, max(0, now.timeIntervalSince(last))) }
        last = now
        return elapsed
    }
}

// MARK: Header

struct LyricsHeader: View {
    @Bindable var ui: LyricsUIState
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Spacer()
            HStack(spacing: 0) {
                tab("lyrics", L("track.lyrics"))
                tab("comments", L("track.comments"))
            }
            HStack(spacing: 4) {
                LyricsIconButton(icon: ui.rightPanelOpen ? "PanelLeftClose" : "PanelLeftOpen", iconSize: 17, size: 36, radius: 14) {
                    withAnimation(Theme.ease(0.42)) { ui.rightPanelOpen.toggle() }
                }
                .help(ui.rightPanelOpen ? L("track.hidePanel") : L("track.showPanel"))
                LyricsIconButton(icon: "X", iconSize: 18, size: 36, radius: 14, action: onClose)
                    .help(L("common.close"))
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 48)
    }

    private func tab(_ id: String, _ label: String) -> some View {
        LyricsTabButton(label: label, active: ui.rightPanelOpen && ui.tab == id) {
            ui.tab = id
            withAnimation(Theme.ease(0.42)) { ui.rightPanelOpen = true }
        }
    }
}

private struct LyricsTabButton: View {
    let label: String
    let active: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ui(12, .semibold))
                // `underline underline-offset-[6px]`: 1px line 6px under the baseline.
                .overlay(alignment: .bottom) {
                    if active {
                        Rectangle().fill(.white).frame(height: 1)
                            .offset(y: 6 - NSFont.systemFont(ofSize: 12).descender * -1 + 0.5)
                    }
                }
                .foregroundStyle(active || hover ? .white : Theme.white(0.65))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

// MARK: Visualizer

/// FFT bins from `audio:fft` (64 log-spaced, ~30Hz) with attack/release
/// smoothing; the TimelineView only runs while there's energy on screen.
@MainActor
@Observable
final class LyricsFFT {
    static let bins = 64
    @ObservationIgnored var target = [Float](repeating: 0, count: bins)
    @ObservationIgnored var display = [Float](repeating: 0, count: bins)
    @ObservationIgnored private var lastEvent = Date.distantPast
    @ObservationIgnored private var lastStep: Date?
    @ObservationIgnored private var sub: CoreBridge.Subscription?
    var running = false

    func start() {
        guard sub == nil else { return }
        sub = CoreBridge.shared.on("audio:fft") { [weak self] data in
            guard let bins = try? JSONDecoder().decode([Float].self, from: data), !bins.isEmpty else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                for i in 0..<min(Self.bins, bins.count) { self.target[i] = bins[i] }
                self.lastEvent = Date()
                if !self.running { self.lastStep = nil; self.running = true }
            }
        }
    }

    func stop() {
        sub?.cancel()
        sub = nil
        running = false
    }

    /// One smoothing step; parks the loop when idle (no energy, no recent event).
    func step(_ now: Date) {
        let dt = Float(min(0.05, lastStep.map { now.timeIntervalSince($0) } ?? 0.016))
        lastStep = now
        let attack = 1 - exp(-dt * 18)
        let release = 1 - exp(-dt * 5)
        var any = false
        for i in 0..<Self.bins {
            let t = target[i], d = display[i]
            let n = d + (t - d) * (t > d ? attack : release)
            display[i] = n
            if n > 1e-3 || t > 1e-3 { any = true }
        }
        if !any { DispatchQueue.main.async { self.running = false } }
    }
}

struct LyricsVisualizer: View {
    @State private var fft = LyricsFFT()

    var body: some View {
        GeometryReader { g in
            let h = min(g.size.height * 0.36, 240)
            TimelineView(.animation(paused: !fft.running)) { ctx in
                Canvas { gc, size in
                    fft.step(ctx.date)
                    Self.draw(&gc, size: size, display: fft.display)
                }
            }
            .frame(width: g.size.width, height: h)
            .mask(LinearGradient(stops: [
                .init(color: .black, location: 0), .init(color: .black, location: 0.6),
                .init(color: .clear, location: 1),
            ], startPoint: .bottom, endPoint: .top))
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .allowsHitTesting(false)
        .onAppear {
            fft.start()
            CoreBridge.shared.send("audio_set_visualizer", ["enabled": true])
        }
        .onDisappear {
            fft.stop()
            CoreBridge.shared.send("audio_set_visualizer", ["enabled": false])
        }
    }

    static func draw(_ gc: inout GraphicsContext, size: CGSize, display: [Float]) {
        let n = display.count
        guard n > 2 else { return }
        // 1-2-1 horizontal smoothing.
        var s = [CGFloat](repeating: 0, count: n)
        s[0] = CGFloat(display[0] * 3 + display[1]) * 0.25
        s[n - 1] = CGFloat(display[n - 1] * 3 + display[n - 2]) * 0.25
        for i in 1..<(n - 1) { s[i] = CGFloat(display[i - 1]) * 0.25 + CGFloat(display[i]) * 0.5 + CGFloat(display[i + 1]) * 0.25 }
        let peak = CGFloat(display.max() ?? 0)
        let baseY = size.height - 6
        let maxAmp = size.height * 0.78
        let xs = (0..<n).map { CGFloat($0) / CGFloat(n - 1) * size.width }
        var p = Path()
        p.move(to: CGPoint(x: xs[0], y: baseY - s[0] * maxAmp))
        for i in 0..<(n - 1) {
            let a = CGPoint(x: xs[i], y: baseY - s[i] * maxAmp)
            let b = CGPoint(x: xs[i + 1], y: baseY - s[i + 1] * maxAmp)
            p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
        }
        p.addLine(to: CGPoint(x: xs[n - 1], y: baseY - s[n - 1] * maxAmp))
        gc.stroke(p, with: .color(.white.opacity(0.16 * min(1, peak * 2))), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }
}
