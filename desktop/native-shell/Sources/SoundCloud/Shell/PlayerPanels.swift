import SwiftUI

/// `lib/equalizer.ts` presets.
enum EQ {
    static let labels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]
    static let presets: [(id: String, label: String, labelRu: String, gains: [Double])] = [
        ("flat", "Flat", "Ровный", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("bassBoost", "Bass Boost", "Бас+", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        ("bassDestroyer", "Bass Destroyer", "Сабвуфер", [12, 12, 10, 7, 3, 0, -2, -4, -4, -5]),
        ("trebleBoost", "Treble Boost", "Верха+", [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]),
        ("vocal", "Vocal", "Вокал", [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
        ("rock", "Rock", "Рок", [4, 3, 1, 0, -1, 0, 2, 3, 4, 4]),
        ("electronic", "Electronic", "Электроника", [5, 4, 2, 0, -1, 0, 1, 3, 4, 5]),
        ("classical", "Classical", "Классика", [0, 0, 0, 0, 0, 0, -2, -3, -3, -4]),
        ("loudness", "Loudness", "Громкость", [5, 4, 1, 0, -1, 0, -1, 0, 3, 4]),
        ("vShape", "V-Shape", "V-образный", [5, 3, 1, -1, -3, -3, -1, 1, 3, 5]),
        ("nightMode", "Night", "Ночной", [-3, -2, 0, 2, 3, 3, 2, 0, -2, -4]),
    ]

    static func apply() {
        let s = SettingsStore.shared
        CoreBridge.shared.send("audio_set_eq", ["enabled": s.eqEnabled, "gains": s.eqGains])
    }
}

private let emerald = Color.rgb(52, 211, 153)
private let blue = Color.rgb(96, 165, 250)

// MARK: EQ (Modal size="md", showClose={false})

struct EqButton: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        NPBButton(icon: "AudioLines", active: settings.eqEnabled, size: .sm) { EqualizerPanel.present() }
            .onReceive(NotificationCenter.default.publisher(for: .debugOverlay)) { n in
                if n.object as? String == "eq" { EqualizerPanel.present() }
            }
    }
}

/// `components/music/EqualizerPanel.tsx`
struct EqualizerPanel: View {
    static let id = "equalizer"

    @MainActor
    static func present() {
        ModalCenter.shared.present(id: id, chrome: .modal(size: .md, showClose: false)) { EqualizerPanel() }
    }

    @State private var settings = SettingsStore.shared
    @Environment(\.modalDismiss) private var dismiss

    private var isRu: Bool { Localizer.shared.language == "ru" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header — px-6 pt-5 pb-3
            HStack {
                HStack(spacing: 12) {
                    Icon("AudioLines", size: 18)
                        .foregroundStyle(Theme.white(0.6))
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.06)))
                    Text(L("eq.title")).font(.ui(17, .bold)).tracking(-0.43).foregroundStyle(Theme.white(0.9))
                }
                Spacer()
                HStack(spacing: 8) {
                    EqHeaderButton(icon: "Power", iconSize: 15, on: settings.eqEnabled) {
                        settings.eqEnabled.toggle()
                        EQ.apply()
                    }
                    EqHeaderButton(icon: "RotateCcw", iconSize: 14, on: false) {
                        settings.eqGains = Array(repeating: 0, count: 10)
                        settings.eqPreset = "flat"
                        EQ.apply()
                    }
                    EqHeaderButton(icon: "X", iconSize: 15, on: false, action: dismiss)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 12)

            // dB scale + sliders — px-6 pb-4
            HStack(alignment: .bottom, spacing: 0) {
                VStack {
                    Text("+12"); Spacer(minLength: 0); Text("0"); Spacer(minLength: 0); Text("-12")
                }
                .font(.ui(9)).monospacedDigit().foregroundStyle(Theme.white(0.2))
                .frame(height: 140)
                .padding(.trailing, 8)
                HStack(spacing: 0) {
                    ForEach(0..<10, id: \.self) { i in
                        BandSlider(gain: Binding(
                            get: { settings.eqGains.indices.contains(i) ? settings.eqGains[i] : 0 },
                            set: { v in
                                var g = settings.eqGains
                                while g.count < 10 { g.append(0) }
                                g[i] = v
                                settings.eqGains = g
                                settings.eqPreset = "custom"
                                EQ.apply()
                            }
                        ), label: EQ.labels[i])
                        if i < 9 { Spacer(minLength: 0) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .opacity(settings.eqEnabled ? 1 : 0.3)
            .allowsHitTesting(settings.eqEnabled)

            // Presets — px-6 pb-5
            VStack(alignment: .leading, spacing: 10) {
                Text(L("eq.preset")).font(.ui(11, .medium)).foregroundStyle(Theme.white(0.3))
                FlowLayout(spacing: 6) {
                    ForEach(EQ.presets, id: \.id) { p in
                        PresetChip(label: isRu ? p.labelRu : p.label, active: settings.eqPreset == p.id) {
                            settings.eqGains = p.gains
                            settings.eqPreset = p.id
                            EQ.apply()
                        }
                    }
                    if settings.eqPreset == "custom" {
                        PresetChip(label: L("eq.custom"), active: true) {}
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
            .opacity(settings.eqEnabled ? 1 : 0.3)
            .allowsHitTesting(settings.eqEnabled)
        }
        .animation(.easeOut(duration: 0.3), value: settings.eqEnabled)
    }
}

/// w-9 h-9 rounded-xl, white/4 + white/6 border; power "on" = emerald.
private struct EqHeaderButton: View {
    let icon: String
    let iconSize: CGFloat
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            Icon(icon, size: iconSize)
                .frame(width: 36, height: 36)
                .foregroundStyle(on ? emerald : hover ? Theme.white(0.5) : Theme.white(0.25))
                .background(shape.fill(on ? Color.rgb(16, 185, 129, 0.15) : Theme.white(0.04)))
                .overlay(shape.strokeBorder(on ? Color.rgb(16, 185, 129, 0.2) : Theme.white(0.06), lineWidth: 1))
                .shadow(color: on ? emerald.opacity(0.15) : .clear, radius: 6)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
    }
}

private struct PresetChip: View {
    let label: String
    let active: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            Text(label)
                .font(.ui(11, .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(active ? Theme.white(0.9) : hover ? Theme.white(0.6) : Theme.white(0.35))
                .background(shape.fill(active ? Theme.white(0.1) : hover ? Theme.white(0.06) : Theme.white(0.02)))
                .overlay(shape.strokeBorder(active ? Theme.white(0.12) : Theme.white(0.04), lineWidth: 1))
                .shadow(color: active ? .black.opacity(0.05) : .clear, radius: 1, y: 1)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
    }
}

/// `BandSlider` — 28×140 track, emerald (+) / blue (−) gradient fill + thumb.
private struct BandSlider: View {
    @Binding var gain: Double
    let label: String

    var body: some View {
        let pos = gain > 0, neg = gain < 0
        VStack(spacing: 8) {
            Text("\(gain > 0 ? "+" : "")\(String(format: "%.1f", gain))")
                .font(.ui(10, .semibold)).monospacedDigit()
                .foregroundStyle(pos ? emerald : neg ? blue : Theme.white(0.3))
                .frame(height: 16)
            GeometryReader { g in
                let h = g.size.height
                let pct = (gain + 12) / 24
                let thumbY = h * (1 - pct)
                ZStack(alignment: .top) {
                    Capsule().fill(Theme.white(0.06)).frame(width: 3, height: h)
                    Rectangle().fill(Theme.white(0.1)).frame(width: 8, height: 1).offset(y: h / 2)
                    if gain != 0 {
                        Capsule()
                            .fill(LinearGradient(
                                colors: pos ? [emerald.opacity(0.2), emerald.opacity(0.6)] : [blue.opacity(0.6), blue.opacity(0.2)],
                                startPoint: .top, endPoint: .bottom
                            ))
                            .frame(width: 3, height: abs(thumbY - h / 2))
                            .offset(y: min(thumbY, h / 2))
                    }
                    Circle()
                        .fill(pos ? emerald : neg ? blue : Theme.white(0.5))
                        .frame(width: 16, height: 16)
                        .shadow(color: pos ? emerald.opacity(0.4) : neg ? blue.opacity(0.4) : .clear, radius: 6)
                        .offset(y: thumbY - 8)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let p = 1 - min(1, max(0, v.location.y / h))
                    gain = ((p * 24 - 12) * 2).rounded() / 2
                })
            }
            .frame(width: 28, height: 140)
            Text(label).font(.ui(9, .medium)).foregroundStyle(Theme.white(0.3))
        }
    }
}

/// Simple wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

// MARK: Tuning (speed / pitch) popover

struct TuningButton: View {
    @State private var player = PlayerStore.shared
    @State private var pop = ShellPopover.shared
    @State private var frame: CGRect = .zero

    var body: some View {
        let active = abs(player.playbackRate - 1) >= 0.001 || (player.pitchControlMode == "manual" && abs(player.pitchSemitones) >= 0.001)
        NPBButton(icon: "SlidersHorizontal", active: active, size: .sm, title: L("player.soundTuning")) { open() }
            .readShellFrame($frame)
            .onReceive(NotificationCenter.default.publisher(for: .debugOverlay)) { n in
                if n.object as? String == "tuning" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { open() } }
            }
    }

    private func open() {
        pop.toggle("tuning", anchor: frame, width: 300) { TuningPanel() }
    }
}

struct TuningPanel: View {
    @State private var player = PlayerStore.shared
    @Environment(\.accent) private var accent

    static let rateMin = 0.5, rateMax = 2.0, rateStep = 0.05
    static let pitchMin = -12.0, pitchMax = 12.0, pitchStep = 0.5

    private var isManual: Bool { player.pitchControlMode == "manual" }
    /// `getEffectivePitchSemitones` (clamped + rounded to 0.5 st)
    private var effectivePitch: Double {
        let raw = isManual ? player.pitchSemitones : 12 * log2(max(0.01, player.playbackRate))
        return (min(Self.pitchMax, max(Self.pitchMin, raw)) * 2).rounded() / 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Icon("SlidersHorizontal", size: 16)
                    .foregroundStyle(Theme.white(0.55))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.white(0.04)))
                    .overlay(Circle().strokeBorder(Theme.white(0.08)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(L("player.soundTuning").uppercased())
                        .font(.ui(11, .semibold)).tracking(0.88).foregroundStyle(Theme.white(0.65))
                        .frame(height: 16.5)
                    Text("\(L("player.playbackSpeed")) · \(L("player.pitch"))")
                        .font(.ui(10)).foregroundStyle(Theme.white(0.3))
                        .frame(height: 15)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 10)

            VStack(spacing: 8) {
                // PitchModeToggle
                HStack(spacing: 4) {
                    modeButton("auto", L("player.pitchModeAutoShort"), title: L("player.pitchModeAuto"))
                    modeButton("manual", L("player.pitchModeManualShort"), title: L("player.pitchModeManual"))
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.03)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.07)))

                // PlaybackRateSlider
                let rateDefault = abs(player.playbackRate - 1) < 0.001
                card {
                    Text(L("player.playbackSpeed").uppercased())
                        .font(.ui(10, .semibold)).tracking(0.8).foregroundStyle(Theme.white(0.45))
                } value: {
                    ValueButton(text: rateLabel(player.playbackRate), highlighted: !rateDefault,
                                title: rateDefault ? L("player.playbackSpeed") : L("player.playbackSpeedReset")) {
                        if !rateDefault { player.setPlaybackRate(1) }
                    }
                } slider: {
                    LineSlider(
                        value: Binding(get: { player.playbackRate }, set: { player.setPlaybackRate($0) }),
                        range: Self.rateMin...Self.rateMax, step: Self.rateStep, tick: 1
                    )
                }

                // PitchSlider
                let canReset = isManual && abs(player.pitchSemitones) >= 0.001
                card {
                    HStack(spacing: 6) {
                        Text(L("player.pitch").uppercased())
                            .font(.ui(10, .semibold)).tracking(0.8).foregroundStyle(Theme.white(0.45))
                        Text((isManual ? L("player.pitchModeManualShort") : L("player.pitchModeAutoShort")).uppercased())
                            .font(.ui(8, .semibold)).tracking(0.64)
                            .foregroundStyle(isManual ? Theme.white(0.55) : accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(isManual ? Theme.white(0.05) : accent.opacity(0.12)))
                            .overlay(Capsule().strokeBorder(isManual ? Theme.white(0.12) : accent.opacity(0.3)))
                    }
                } value: {
                    ValueButton(text: pitchLabel, highlighted: canReset,
                                title: canReset ? L("player.pitchReset") : L("player.pitch")) {
                        if canReset { setPitch(0) }
                    }
                } slider: {
                    LineSlider(
                        value: Binding(get: { effectivePitch }, set: { v in if isManual { setPitch(v) } }),
                        range: Self.pitchMin...Self.pitchMax, step: Self.pitchStep, tick: 0
                    )
                    .disabled(!isManual)
                }
                .opacity(isManual ? 1 : 0.65)
            }
        }
        .background(alignment: .top) {
            LinearGradient(colors: [Theme.white(0.05), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 48)
                .padding(.horizontal, -12)
                .padding(.top, -12)
                .allowsHitTesting(false)
        }
    }

    private func setPitch(_ v: Double) {
        player.pitchSemitones = min(Self.pitchMax, max(Self.pitchMin, (v / Self.pitchStep).rounded() * Self.pitchStep))
        player.setPlaybackRate(player.playbackRate)
    }

    private var pitchLabel: String {
        let semi = effectivePitch
        if abs(semi) < 0.001 { return "0" }
        var s = String(format: "%.1f", semi)
        if s.hasSuffix(".0") { s.removeLast(2) }
        return semi > 0 ? "+\(s)" : s
    }

    private func rateLabel(_ r: Double) -> String {
        var s = String(format: "%.2f", r)
        if s.hasSuffix(".00") { s.removeLast(3) } else if s.hasSuffix("0") { s.removeLast() }
        return s + "x"
    }

    private func modeButton(_ mode: String, _ label: String, title: String) -> some View {
        ModeButton(label: label, on: player.pitchControlMode == mode, title: title) {
            player.pitchControlMode = mode
            player.setPlaybackRate(player.playbackRate)
        }
    }

    private func card<H: View, V: View, S: View>(
        @ViewBuilder header: () -> H, @ViewBuilder value: () -> V, @ViewBuilder slider: () -> S
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                header()
                Spacer(minLength: 0)
                value()
            }
            .padding(.bottom, 8)
            slider()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.02)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.06)))
    }
}

private struct ModeButton: View {
    let label: String
    let on: Bool
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label.uppercased())
                .font(.ui(10, .semibold)).tracking(0.8)
                .frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(on ? .black : hover ? Theme.white(0.75) : Theme.white(0.45))
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? .white : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(title)
    }
}

private struct ValueButton: View {
    let text: String
    let highlighted: Bool
    let title: String
    let action: () -> Void
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.ui(11, .semibold)).monospacedDigit()
                .foregroundStyle(highlighted ? accent.opacity(hover ? 0.8 : 1) : Theme.white(0.45))
                .frame(minWidth: 42, minHeight: 16.5, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(title)
    }
}

/// Radix slider (h-5, 3px→4px track, accent range, 10px thumb on hover) + the
/// tick row below it (`mt-1 h-2`, 1×6 white/15 mark). Wheel steps by `step`.
struct LineSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.01
    var tick: Double?
    @Environment(\.accent) private var accent
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    var body: some View {
        let span = range.upperBound - range.lowerBound
        VStack(spacing: 4) {
            GeometryReader { g in
                let pct = (min(range.upperBound, max(range.lowerBound, value)) - range.lowerBound) / span
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.white(0.08)).frame(height: hover ? 4 : 3)
                    Capsule().fill(accent).frame(width: g.size.width * pct, height: hover ? 4 : 3)
                    Circle().fill(accent).frame(width: 10, height: 10)
                        .shadow(color: accent.glow(), radius: 5)
                        .scaleEffect(hover && enabled ? 1 : 0.01)
                        .opacity(hover && enabled ? 1 : 0)
                        .offset(x: (g.size.width - 10) * pct)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    guard enabled else { return }
                    let raw = range.lowerBound + min(1, max(0, v.location.x / g.size.width)) * span
                    value = (raw / step).rounded() * step
                })
                .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
                .background(ScrollWheelCatcher { dy in
                    guard enabled else { return }
                    value = min(range.upperBound, max(range.lowerBound, value + (dy > 0 ? step : -step)))
                })
            }
            .frame(height: 20)
            GeometryReader { g in
                if let tick {
                    Rectangle().fill(Theme.white(0.15)).frame(width: 1, height: 6)
                        .offset(x: g.size.width * (tick - range.lowerBound) / span)
                }
            }
            .frame(height: 8)
            .allowsHitTesting(false)
        }
    }
}

// MARK: Connect (LAN devices) popover — layout/ConnectPopover.tsx

struct ConnectButton: View {
    @State private var lan = ShellLanSync.shared
    @State private var pop = ShellPopover.shared
    @State private var frame: CGRect = .zero

    private var isRu: Bool { Localizer.shared.language.hasPrefix("ru") }

    var body: some View {
        let active = lan.activePeerId != nil || lan.peers.contains { $0.isPlaying }
        NPBButton(icon: "Cast", active: active, size: .sm, iconSize: 15,
                  title: isRu ? "Устройства в сети" : "Connect to a device") { open() }
            .readShellFrame($frame)
            .onAppear { lan.start() }
            .onReceive(NotificationCenter.default.publisher(for: .debugOverlay)) { n in
                if n.object as? String == "connect" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { open() } }
            }
    }

    private func open() {
        if !pop.isOpen("connect") { Task { await lan.refresh() } }
        pop.toggle("connect", anchor: frame, width: 310) { ConnectPanel() }
    }
}

private struct ConnectPanel: View {
    @State private var lan = ShellLanSync.shared
    @State private var player = PlayerStore.shared
    @Environment(\.accent) private var accent

    private var isRu: Bool { Localizer.shared.language.hasPrefix("ru") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Icon("Cast", size: 14)
                    .foregroundStyle(accent)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.white(0.04)))
                    .overlay(Circle().strokeBorder(Theme.white(0.08)))
                VStack(alignment: .leading, spacing: 0) {
                    Text((isRu ? "Устройства рядом" : "Devices in LAN").uppercased())
                        .font(.ui(11, .semibold)).tracking(0.88).foregroundStyle(Theme.white(0.75))
                        .frame(height: 16.5)
                    Text(isRu ? "Один аккаунт · локальная сеть" : "Same account · local network")
                        .font(.ui(10)).foregroundStyle(Theme.white(0.35))
                        .frame(height: 15)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 10)

            VStack(spacing: 6) {
                // This device
                HStack(spacing: 10) {
                    Icon("Laptop", size: 15).foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(isRu ? "Это устройство" : "This device")
                            .font(.ui(12.5, .semibold)).foregroundStyle(.white).lineLimit(1)
                            .frame(height: 18.75)
                        Text(player.currentTrack?.title ?? (isRu ? "Ничего не играет" : "Idle"))
                            .font(.ui(11)).foregroundStyle(Theme.white(0.45)).lineLimit(1)
                            .frame(height: 16.5)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.white(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.white(0.08)))

                if lan.peers.isEmpty {
                    Text(isRu ? "Другие устройства с вашим аккаунтом не найдены" : "No other devices with your account found")
                        .font(.ui(11.5))
                        .foregroundStyle(Theme.white(0.4))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .lineSpacing(5)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 12)
                } else {
                    ForEach(lan.peers) { peer in PeerRow(peer: peer) }
                }
            }
        }
    }
}

private struct PeerRow: View {
    let peer: ShellLanSync.Peer
    @State private var lan = ShellLanSync.shared
    @State private var player = PlayerStore.shared
    @Environment(\.accent) private var accent

    private var isRu: Bool { Localizer.shared.language.hasPrefix("ru") }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Icon("Laptop", size: 15).foregroundStyle(peer.isPlaying ? accent : Theme.white(0.55))
                VStack(alignment: .leading, spacing: 0) {
                    Text(peer.deviceName).font(.ui(12.5, .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(subtitle).font(.ui(11)).foregroundStyle(Theme.white(0.45)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    PeerIcon(icon: "SkipBack", dim: 0.6, hoverBg: 0.08, title: "Prev") { act("prev") }
                    PeerIcon(icon: peer.isPlaying ? "Pause" : "Play", dim: 0.8, hoverBg: 0.1,
                             title: peer.isPlaying ? "Pause" : "Play") { act("toggle") }
                    PeerIcon(icon: "SkipForward", dim: 0.6, hoverBg: 0.08, title: "Next") { act("next") }
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if peer.trackUrn != nil {
                        PeerTextButton(label: isRu ? "Слушать тут" : "Play here", primary: false) {
                            Task {
                                do {
                                    try await lan.pull(from: peer)
                                    Toasts.shared.success(isRu ? "Подключено к \(peer.deviceName)" : "Joined playback from \(peer.deviceName)")
                                } catch { Toasts.shared.error(String(describing: error)) }
                            }
                        }
                    }
                    if player.currentTrack != nil {
                        PeerTextButton(label: isRu ? "Туда" : "Transfer", primary: true) {
                            Task {
                                do {
                                    try await lan.transfer(to: peer)
                                    Toasts.shared.success(isRu ? "Воспроизведение перенесено на \(peer.deviceName)" : "Transferred playback to \(peer.deviceName)")
                                } catch { Toasts.shared.error(String(describing: error)) }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.white(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.white(0.07)))
    }

    private var subtitle: String {
        if let t = peer.trackTitle {
            return (peer.trackArtist.map { "\($0) — " } ?? "") + t
        }
        return isRu ? "В сети" : "Online"
    }

    private func act(_ action: String) {
        Task {
            do {
                try await lan.send(peer, ["action": action])
                try? await Task.sleep(nanoseconds: 250_000_000)
                await lan.refresh()
            } catch { Toasts.shared.error(String(describing: error)) }
        }
    }
}

private struct PeerIcon: View {
    let icon: String
    let dim: Double
    let hoverBg: Double
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 13)
                .padding(6)
                .foregroundStyle(hover ? .white : Theme.white(dim))
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hover ? Theme.white(hoverBg) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(title)
    }
}

private struct PeerTextButton: View {
    let label: String
    let primary: Bool
    let action: () -> Void
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ui(11, primary ? .semibold : .medium))
                .foregroundStyle(primary ? accent.contrastText : Theme.white(0.8))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(primary ? accent : Theme.white(hover ? 0.12 : 0.06)))
                .opacity(primary && hover ? 0.9 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
