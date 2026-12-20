import SwiftUI

// Integrations category: DiscordCard; Touch Bar category: TouchBarCard;
// plus NetworkCard (exists in React but is not mounted by the registry).

// MARK: Discord

/// `cards/DiscordCard.tsx`
struct SettingsDiscordCard: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        SettingsCard(title: L("settings.discordRpc"), desc: L("settings.discordRpcDesc"), icon: "MessageCircle") {
            SettingsToggle(checked: settings.discordRpcEnabled) {
                settings.discordRpcEnabled.toggle()
                if !settings.discordRpcEnabled {
                    // lib/discord.ts: clearPresence() then discord_disconnect.
                    Task {
                        _ = try? await CoreBridge.shared.invokeRaw("discord_clear_activity")
                        _ = try? await CoreBridge.shared.invokeRaw("discord_disconnect")
                    }
                }
                // TODO: presence refresh on settings change lives in the native Discord RPC driver.
            }
        } content: {
            if settings.discordRpcEnabled {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        SettingsText(L("settings.discordRpcMode"), 12.5, .medium, color: Theme.white(0.5))
                        SettingsSegmented(
                            value: settings.discordRpcMode,
                            options: [
                                (id: "track", label: L("settings.discordRpcModeTrack")),
                                (id: "artist", label: L("settings.discordRpcModeArtist")),
                                (id: "activity", label: L("settings.discordRpcModeActivity")),
                            ]
                        ) { settings.discordRpcMode = $0 }
                    }
                    SettingsRow(title: L("settings.discordRpcButton"), desc: L("settings.discordRpcButtonDesc")) {
                        SettingsToggle(checked: settings.discordRpcShowButton) { settings.discordRpcShowButton.toggle() }
                    }
                    if settings.discordRpcShowButton {
                        VStack(alignment: .leading, spacing: 16) {
                            labeledField(
                                L("settings.discordRpcButtonText"),
                                text: Binding(get: { settings.discordRpcButtonText },
                                              set: { settings.discordRpcButtonText = String($0.prefix(32)) }),
                                placeholder: L("settings.discordRpcButtonTextPlaceholder")
                            )
                            labeledField(
                                L("settings.discordRpcYouTubeButtonText"),
                                text: Binding(get: { settings.discordRpcYouTubeButtonText },
                                              set: { settings.discordRpcYouTubeButtonText = String($0.prefix(32)) }),
                                placeholder: L("settings.discordRpcYouTubeButtonTextPlaceholder")
                            )
                            SettingsText(L("settings.discordRpcButtonTextDesc"), 11.5, color: Theme.white(0.35))
                        }
                    }
                    SettingsRow(title: L("settings.discordRpcHidePaused"), desc: L("settings.discordRpcHidePausedDesc"), last: true) {
                        SettingsToggle(checked: settings.discordRpcHidePaused) { settings.discordRpcHidePaused.toggle() }
                    }
                }
            }
        }
    }

    private func labeledField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsText(label, 12.5, .medium, color: Theme.white(0.5))
            SettingsTextField(text: text, placeholder: placeholder)
        }
    }
}

/// `<input>` — `rounded-xl border-white/10 bg-black/20 px-3 py-2.5 text-[13px]`, accent focus border.
private struct SettingsTextField: View {
    @Binding var text: String
    let placeholder: String
    @FocusState private var focused: Bool
    @Environment(\.accent) private var accent

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.white(0.25)))
            .textFieldStyle(.plain)
            .font(.ui(13))
            .foregroundStyle(.white)
            .focused($focused)
            .frame(minHeight: 13 * 1.5)
            .padding(.horizontal, 13) // px-3 + 1px border
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.2)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(focused ? accent : Theme.white(0.10), lineWidth: 1))
            .animation(.easeOut(duration: 0.15), value: focused)
    }
}

// MARK: Touch Bar

/// `cards/TouchBarCard.tsx`
struct SettingsTouchBarCard: View {
    @State private var settings = SettingsStore.shared
    @State private var dragging: String?
    @State private var dragOffset: CGFloat = 0

    /// Row (border + py-1.5 + 26pt toggle) + gap-1.5.
    private let rowPitch: CGFloat = 40 + 6

    private static let labelKeys: [String: String] = [
        "cover": "settings.touchBarElementCover",
        "info": "settings.touchBarElementInfo",
        "lyrics": "settings.touchBarElementLyrics",
        "prev": "settings.touchBarElementPrev",
        "play": "settings.touchBarElementPlay",
        "next": "settings.touchBarElementNext",
    ]

    var body: some View {
        SettingsCard(title: L("settings.touchBar"), desc: L("settings.touchBarDesc"), icon: "Laptop") {
            VStack(alignment: .leading, spacing: 20) {
                SettingsRow(title: L("settings.touchBarEnabled"), first: true) {
                    SettingsToggle(checked: settings.touchBar) {
                        settings.touchBar.toggle()
                        push()
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    sectionLabel(L("settings.touchBarMode")).padding(.bottom, 8)
                    SettingsSegmented(
                        value: settings.touchBarMode,
                        options: [
                            (id: "active", label: L("settings.touchBarModeActive")),
                            (id: "always", label: L("settings.touchBarModeAlways")),
                            (id: "overall", label: L("settings.touchBarModeOverall")),
                        ]
                    ) {
                        settings.touchBarMode = $0
                        push()
                    }
                    if settings.touchBarMode == "overall" {
                        SettingsText(L("settings.touchBarOverallNote"), 11.5, color: Theme.white(0.3), lineHeight: 1.375)
                            .padding(.top, 8)
                    }
                }

                SettingsDivider()

                VStack(alignment: .leading, spacing: 0) {
                    sectionLabel(L("settings.touchBarElements")).padding(.bottom, 4)
                    SettingsText(L("settings.touchBarElementsDesc"), 11.5, color: Theme.white(0.35), lineHeight: 1.375)
                        .padding(.bottom, 12)
                    elementList
                }

                SettingsDivider()

                SettingsRow(title: L("settings.touchBarLyricsAlways"), desc: L("settings.touchBarLyricsAlwaysDesc"), last: true) {
                    SettingsToggle(checked: settings.touchBarLyricsAlways, disabled: !settings.touchBar) {
                        settings.touchBarLyricsAlways.toggle()
                        push()
                    }
                }
            }
        }
    }

    private func sectionLabel(_ s: String) -> some View {
        Text(s.uppercased())
            .font(.ui(12, .bold))
            .tracking(0.16 * 12)
            .foregroundStyle(Theme.white(0.3))
            .frame(minHeight: 18)
    }

    // MARK: sortable list (dnd-kit vertical strategy)

    private var elementList: some View {
        let elements = settings.touchBarElements
        let from = dragging.flatMap { id in elements.firstIndex { $0.id == id } }
        let target = from.map { f in max(0, min(elements.count - 1, f + Int((dragOffset / rowPitch).rounded()))) }

        return VStack(spacing: 6) {
            ForEach(Array(elements.enumerated()), id: \.element.id) { i, e in
                let isDragging = e.id == dragging
                elementRow(e, isDragging: isDragging)
                    .offset(y: isDragging ? dragOffset : shift(i, from: from, to: target))
                    .zIndex(isDragging ? 1 : 0)
                    .animation(isDragging ? nil : Theme.ease(0.25), value: target)
            }
        }
    }

    private func shift(_ i: Int, from: Int?, to: Int?) -> CGFloat {
        guard let from, let to, from != to else { return 0 }
        if from < to, i > from, i <= to { return -rowPitch }
        if from > to, i >= to, i < from { return rowPitch }
        return 0
    }

    private func elementRow(_ e: TouchBarElementState, isDragging: Bool) -> some View {
        HStack(spacing: 12) {
            Icon("GripVertical", size: 14)
                .foregroundStyle(Theme.white(0.25))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
                }
                .gesture(
                    DragGesture(minimumDistance: 5, coordinateSpace: .global)
                        .onChanged { v in
                            if dragging == nil { dragging = e.id }
                            dragOffset = v.translation.height
                        }
                        .onEnded { _ in endDrag() }
                )
            SettingsText(L(Self.labelKeys[e.id] ?? e.id), 13, .medium, color: Theme.white(0.75))
                .frame(maxWidth: .infinity, alignment: .leading)
            SettingsToggle(checked: e.enabled, disabled: !settings.touchBar) {
                settings.touchBarElements = settings.touchBarElements.map {
                    $0.id == e.id ? TouchBarElementState(id: $0.id, enabled: !$0.enabled) : $0
                }
                push()
            }
        }
        .padding(.horizontal, 11) // px-2.5 py-1.5 + 1px border
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(isDragging ? Theme.white(0.08) : Theme.white(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.05), lineWidth: 1))
        .overlay {
            if isDragging {
                RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Theme.white(0.10), lineWidth: 1).padding(-0.5)
            }
        }
        .opacity(isDragging ? 0.7 : 1)
    }

    private func endDrag() {
        defer {
            dragging = nil
            dragOffset = 0
        }
        var next = settings.touchBarElements
        guard let id = dragging, let from = next.firstIndex(where: { $0.id == id }) else { return }
        let to = max(0, min(next.count - 1, from + Int((dragOffset / rowPitch).rounded())))
        guard to != from else { return }
        let moved = next.remove(at: from)
        next.insert(moved, at: to)
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { settings.touchBarElements = next }
        push()
    }

    /// `pushTouchBar()` from lib/audio.ts.
    private func push() {
        let s = settings
        CoreBridge.shared.send("touchbar_set_enabled", ["enabled": s.touchBar])
        CoreBridge.shared.send("touchbar_set_config", ["config": [
            "mode": s.touchBarMode,
            "elements": s.touchBarElements.filter(\.enabled).map(\.id),
            "lyricsAlways": s.touchBarLyricsAlways,
        ] as [String: Any]])
    }
}

// MARK: Network (not mounted in registry.tsx — kept for parity)

/// `cards/NetworkCard.tsx` — bypass-whitelist toggle under a "coming soon" curtain.
struct SettingsNetworkCard: View {
    @State private var settings = SettingsStore.shared
    @State private var auth = AuthStore.shared

    var body: some View {
        SettingsCard(title: L("settings.bypassTitle"), icon: "Power") {
            ZStack {
                SettingsRow(title: L("settings.bypassWhitelist"), desc: L("settings.bypassWhitelistDesc"), first: true, last: true) {
                    if auth.premium {
                        SettingsToggle(checked: settings.bypassWhitelist) { settings.bypassWhitelist.toggle() }
                    } else {
                        SettingsPremiumBadge()
                        SettingsLockedToggle()
                    }
                }
                .padding(.horizontal, 8)
                SettingsComingSoonOverlay()
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, -8)
        }
    }
}

private struct SettingsComingSoonOverlay: View {
    private static let particles: [(left: CGFloat, top: CGFloat, size: CGFloat, dur: Double, delay: Double)] = [
        (8, 22, 3, 3.4, 0), (22, 64, 2, 4.1, 0.6), (41, 36, 3, 3.7, 1.1),
        (58, 70, 2, 4.4, 0.3), (74, 28, 3, 3.2, 1.5), (88, 58, 2, 4.0, 0.9),
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let perf = SettingsPerfProfile.current
        GeometryReader { g in
            TimelineView(.animation(paused: !perf.idleAnim)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(Array(Self.particles.enumerated()), id: \.offset) { i, p in
                        // star-float: translateY 0→-6, opacity .3→.9, alternate
                        let phase = perf.idleAnim ? settingsPingPong(t - p.delay, period: p.dur) : 0
                        Circle()
                            .fill(Color(hue: Double(260 + (i * 11) % 50) / 360, saturation: 0.8,
                                        brightness: Double(68 + (i * 7) % 22) / 100))
                            .frame(width: p.size, height: p.size)
                            .opacity(0.55 * (0.3 + 0.6 * phase))
                            .position(x: g.size.width * p.left / 100, y: g.size.height * p.top / 100 - 6 * phase)
                    }
                    // sw-shine sweep
                    let shine = perf.idleAnim ? (t.truncatingRemainder(dividingBy: 3.6)) / 3.6 : 0
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.35),
                        .init(color: Theme.white(0.10), location: 0.5),
                        .init(color: .clear, location: 0.65),
                    ], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 2 / 3)
                        .rotationEffect(.degrees(20))
                        // element at left:-33%, width 66%; translateX sweeps -120% → +220% of its width
                        .position(x: g.size.width * (2.0 / 3) * (-1.2 + 3.4 * shine),
                                  y: g.size.height / 2)
                }
            }
            HStack(spacing: 8) {
                Icon("Sparkles", size: 12)
                    .foregroundStyle(SettingsColors.amber300)
                    .shadow(color: Color.rgb(252, 211, 77, 0.6), radius: 3)
                Text(L("settings.bypassWhitelistSoon").uppercased())
                    .font(.ui(11, .bold))
                    .tracking(0.12 * 11)
                    .foregroundStyle(Theme.white(0.95))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Capsule().fill(LinearGradient(
                colors: [.rgb(168, 85, 247, 0.42), .rgb(139, 92, 246, 0.32), .rgb(99, 102, 241, 0.36)],
                startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(Capsule().strokeBorder(Color.rgb(168, 85, 247, 0.55), lineWidth: 0.5))
            .shadow(color: .rgb(139, 92, 246, 0.32), radius: 11, y: 6)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .background(
            ZStack {
                if perf.mode != "light" { VisualEffect().clipShape(shape) }
                shape.fill(LinearGradient(
                    colors: [.rgb(30, 15, 50, 0.62), .rgb(20, 10, 40, 0.58), .rgb(15, 8, 30, 0.62)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.rgb(168, 85, 247, 0.35), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 25, y: 18)
        .shadow(color: .rgb(139, 92, 246, 0.18), radius: 16)
    }
}

/// 0→1→0 ease-in-out ping-pong (`animation-direction: alternate`).
func settingsPingPong(_ t: Double, period: Double) -> Double {
    guard t > 0, period > 0 else { return 0 }
    let cycle = t.truncatingRemainder(dividingBy: period * 2) / period
    let x = cycle <= 1 ? cycle : 2 - cycle
    return x * x * (3 - 2 * x)
}
