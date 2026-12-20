import SwiftUI

// `components/track/RoomFloor.tsx` + `music/soundwave/waveform.tsx`
// (LiveWaveform) + `WaveVoices.tsx`.

struct TrackRoomFloor: View {
    let track: Track
    let extras: TrackPageExtras
    let isCurrent: Bool
    let comments: [Comment]
    let onSeek: (Double) -> Void
    @State private var clock = PlaybackClock.shared

    var body: some View {
        let durationMs = extras.full(track)
        let playable = extras.playable(track)
        let playableFrac = durationMs > 0 ? min(1, Double(playable) / Double(durationMs)) : 1
        let previewTail = extras.access == "preview" && playableFrac < 0.995 ? 1 - playableFrac : 0
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                LiveWaveform(track: track, isCurrent: isCurrent, accent: Color(hex: "#e7e7e7")!)
                if previewTail > 0 {
                    GeometryReader { g in
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: Color.rgb(8, 8, 10, 0.55), location: 0.4),
                            .init(color: Color.rgb(8, 8, 10, 0.7), location: 1),
                        ], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * previewTail)
                        .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: Theme.radius, topTrailingRadius: Theme.radius))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .allowsHitTesting(false)
                        .help(L("track.previewOnly"))
                    }
                }
                WaveVoices(comments: comments, durationMs: durationMs, isCurrent: isCurrent, onSeek: onSeek)
            }
            .frame(height: 96)
            HStack {
                Text(isCurrent ? durLong(Int(clock.time * 1000)) : "0:00")
                Spacer()
                if previewTail > 0 { Text(L("track.previewOnly")); Spacer() }
                Text(durLong(playable))
            }
            .font(.ui(11)).monospacedDigit().foregroundStyle(Theme.white(0.6))
            .padding(.horizontal, 2)
            .padding(.top, 10)
        }
    }
}

/// Progress-bearing waveform: muted bars + accent bars clipped to progress,
/// 2px playhead while current; click seeks when current.
struct LiveWaveform: View {
    let track: Track
    let isCurrent: Bool
    var accent: Color = Color(hex: "#e7e7e7")!
    @State private var bars: [CGFloat]?
    @State private var clock = PlaybackClock.shared
    @State private var settings = SettingsStore.shared

    private var barCount: Int {
        switch settings.perfMode {
        case "light": return 64
        case "medium": return 120
        default: return 160
        }
    }

    var body: some View {
        let values = bars ?? Self.fallback(barCount)
        GeometryReader { g in
            let progress = isCurrent && clock.duration > 0 ? min(1, max(0, clock.time / clock.duration)) : 0
            ZStack(alignment: .leading) {
                barsView(values, color: Theme.white(0.22))
                barsView(values, color: accent)
                    .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * progress) }
                    .animation(.linear(duration: 0.12), value: progress)
                if bars == nil {
                    Color.clear.shimmer().allowsHitTesting(false)
                }
                if isCurrent {
                    Capsule().fill(accent).frame(width: 2)
                        .offset(x: g.size.width * progress)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { loc in
                guard isCurrent, clock.duration > 0 else { return }
                PlayerStore.shared.seek(Double(min(1, max(0, loc.x / g.size.width))) * clock.duration)
            }
        }
        .frame(height: 96)
        .task(id: "\(track.urn)-\(barCount)") { await load() }
    }

    private func barsView(_ values: [CGFloat], color: Color) -> some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(values.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(3, 96 * values[i]))
            }
        }
        .frame(height: 96)
    }

    static func fallback(_ n: Int) -> [CGFloat] {
        (0..<n).map { i in
            let x = Double(i) / Double(n)
            let v = 0.35 + 0.28 * sin(x * .pi * 2) + 0.18 * sin(x * .pi * 14 + 1.3)
            return CGFloat(max(0.22, min(0.95, v)))
        }
    }

    private func load() async {
        guard var raw = track.waveformUrl else { bars = Self.fallback(barCount); return }
        raw = raw.replacingOccurrences(of: ".png", with: ".json").replacingOccurrences(of: "http://", with: "https://")
        guard let url = URL(string: raw),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let samples = obj["samples"] as? [Double], !samples.isEmpty else {
            bars = Self.fallback(barCount)
            return
        }
        let height = (obj["height"] as? Double) ?? 140
        let count = barCount
        let bucket = Double(samples.count) / Double(count)
        bars = (0..<count).map { i in
            let s = Int(Double(i) * bucket), e = max(s + 1, Int(Double(i + 1) * bucket))
            let slice = samples[min(s, samples.count)..<min(e, samples.count)]
            let avg = slice.isEmpty ? 0.35 : slice.reduce(0, +) / Double(slice.count) / height
            return CGFloat(0.18 + min(0.82, avg * 0.95))
        }
    }
}

/// Comment dots on the wave (46 slots); hover peeks, click seeks; while the
/// track plays a dot blooms as the playhead sweeps past it.
struct WaveVoices: View {
    let comments: [Comment]
    let durationMs: Int
    let isCurrent: Bool
    let onSeek: (Double) -> Void
    @State private var clock = PlaybackClock.shared
    @State private var bloomed: [String: Date] = [:]
    @State private var prev: Double = 0

    struct Dot: Identifiable {
        var id: String { comment.id }
        let pct: Double
        let comment: Comment
        var count: Int
    }

    private var dots: [Dot] {
        guard durationMs > 0 else { return [] }
        var slots: [Int: Dot] = [:]
        for c in comments {
            guard let ts = c.timestamp, !c.body.isEmpty else { continue }
            let pct = min(1, max(0, Double(ts) / Double(durationMs)))
            let slot = min(45, Int((pct * 46).rounded()))
            if slots[slot] != nil { slots[slot]!.count += 1 } else { slots[slot] = Dot(pct: pct, comment: c, count: 1) }
        }
        return slots.values.sorted { $0.pct < $1.pct }
    }

    var body: some View {
        let ds = dots
        if !ds.isEmpty {
            GeometryReader { g in
                ZStack(alignment: .bottomLeading) {
                    Color.clear.allowsHitTesting(false)
                    ForEach(ds) { d in
                        WaveDot(dot: d, bloom: bloomed[d.id] != nil) {
                            onSeek(Double(d.comment.timestamp ?? 0) / 1000)
                        }
                        .position(x: g.size.width * d.pct, y: g.size.height - 3.5)
                    }
                }
            }
            .onChange(of: clock.time) { _, t in tick(t, ds) }
        }
    }

    private func tick(_ t: Double, _ ds: [Dot]) {
        guard isCurrent, clock.duration > 0 else { return }
        let cur = min(1, max(0, t / clock.duration))
        let delta = cur - prev
        if delta > 0 && delta < 0.03 {
            for d in ds where d.pct > prev && d.pct <= cur {
                let id = d.id
                withAnimation(Theme.ease(0.36)) { bloomed[id] = Date() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.6) {
                    if let at = bloomed[id], Date().timeIntervalSince(at) >= 4.5 {
                        withAnimation(Theme.ease(0.32)) { _ = bloomed.removeValue(forKey: id) }
                    }
                }
            }
        }
        prev = cur
    }
}

private struct WaveDot: View {
    let dot: WaveVoices.Dot
    let bloom: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let shown = hover || bloom
        Circle().fill(Color(hex: "#e7e7e7")!)
            .frame(width: 7, height: 7)
            .scaleEffect(bloom ? 1.9 : hover ? 1.5 : 1)
            .animation(.easeOut(duration: 0.2), value: hover)
            .frame(width: 14, height: 14)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { h in withAnimation(Theme.ease(0.32)) { hover = h } }
            .help(L("track.seekTo", ["time": durLong(dot.comment.timestamp ?? 0)]))
            .overlay(alignment: .bottom) {
                pill
                    .fixedSize()
                    .opacity(shown ? 1 : 0)
                    .scaleEffect(shown ? 1 : 0.92, anchor: .bottom)
                    .offset(y: shown ? -14 : -6)
                    .allowsHitTesting(false)
            }
            .zIndex(shown ? 10 : 0)
    }

    private var pill: some View {
        HStack(spacing: 8) {
            ArtworkImage(dot.comment.user?.avatarUrl, size: "small")
                .frame(width: 24, height: 24).clipShape(Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(dot.comment.body).font(.ui(12)).foregroundStyle(Theme.white(0.85)).lineLimit(1)
                if dot.count > 1 {
                    Text(L("track.voicesHere", ["count": dot.count])).font(.ui(10)).monospacedDigit()
                        .foregroundStyle(Color(hex: "#e7e7e7")!.opacity(0.9))
                }
            }
            .frame(maxWidth: 240 - 24 - 8 - 24, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color.rgb(22, 22, 28, 0.92)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 16)
    }
}
