import AppKit
import SwiftUI

// Appearance category: ThemeCard, PerformanceCard, BarCard.

// MARK: Theme

private struct SettingsThemePresetDef {
    let id: String
    let accent: String
    let bg: String
    let name: String
    /// [accent, bg, card]
    let preview: [String]
}

/// `THEME_PRESETS` in `stores/settings.ts` (names are data, not i18n keys).
private let settingsThemePresets: [SettingsThemePresetDef] = [
    .init(id: "soundcloud", accent: "#ff5500", bg: "#000000", name: "SoundCloud", preview: ["#ff5500", "#000000", "#121214"]),
    .init(id: "dark", accent: "#ffffff", bg: "#000000", name: "Тьма", preview: ["#ffffff", "#000000", "#111111"]),
    .init(id: "neon", accent: "#bf5af2", bg: "#000000", name: "Неон", preview: ["#bf5af2", "#000000", "#14101c"]),
    .init(id: "forest", accent: "#22c55e", bg: "#000000", name: "Лес", preview: ["#22c55e", "#000000", "#0c1610"]),
    .init(id: "crimson", accent: "#fa2d48", bg: "#000000", name: "Apple Liquid", preview: ["#fa2d48", "#000000", "#141416"]),
]

private let settingsAccentSwatches = [
    "#ff5500", "#ff3366", "#7c3aed", "#3b82f6", "#06b6d4",
    "#10b981", "#eab308", "#ef4444", "#f97316", "#8b5cf6",
]

/// `<input type="color">` → NSColorPanel feeding `setAccentColor`.
@MainActor
final class SettingsColorPanel: NSObject {
    static let shared = SettingsColorPanel()

    func open(current: String) {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        if let c = Color(hex: current) { panel.color = NSColor(c) }
        panel.orderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        guard let c = sender.color.usingColorSpace(.sRGB) else { return }
        let hex = String(format: "#%02x%02x%02x",
                         Int((c.redComponent * 255).rounded()),
                         Int((c.greenComponent * 255).rounded()),
                         Int((c.blueComponent * 255).rounded()))
        SettingsStore.shared.setCustomAccent(hex)
    }
}

/// Theme / perf preview tile chrome: `rounded-2xl border`, active ring, hover scale 1.03.
private struct SettingsTile<Content: View>: View {
    let active: Bool
    var dashed = false
    var activeBg: Color = .clear
    var fillHeight = false
    let action: () -> Void
    @ViewBuilder var content: (Bool) -> Content
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            // CSS: the 1px border sits outside the content box; a stretched grid
            // button vertically centres its content (perf tiles of unequal text).
            content(hover)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .frame(maxHeight: fillHeight ? .infinity : nil)
                .padding(1)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(active ? activeBg : .clear))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(borderColor, style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 3] : []))
                )
                .overlay {
                    // ring-1 ring-white/20 (outside the border)
                    if active && !dashed {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(Theme.white(0.20), lineWidth: 1)
                            .padding(-0.5)
                    }
                }
                .scaleEffect(hover ? 1.03 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScale(scale: 0.97))
        .onHover { h in withAnimation(.easeInOut(duration: 0.2)) { hover = h } }
    }

    private var borderColor: Color {
        if active { return Theme.white(0.30) }
        if dashed { return Theme.white(hover ? 0.20 : 0.10) }
        return Theme.white(hover ? 0.15 : 0.06)
    }
}

/// `cards/ThemeCard.tsx`
struct SettingsThemeCard: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        SettingsCard(title: L("settings.appearance"), icon: "Sparkles") {
            SettingsHover(duration: 0.15) { hover in
                Button { settings.resetTheme() } label: {
                    SettingsText(L("settings.resetDefaults"), 12, color: Theme.white(hover ? 0.6 : 0.3))
                }
                .buttonStyle(.plain)
                .padding(.top, 5) // inline button on the action div's 24px line
            }
        } content: {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    settingsInlineLabel(L("settings.themePreset"))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        ForEach(settingsThemePresets, id: \.id) { def in
                            presetTile(def)
                        }
                        customTile
                    }
                }

                if settings.themePreset == "custom" {
                    VStack(alignment: .leading, spacing: 12) {
                        settingsInlineLabel(L("settings.accentColor"))
                        FlowLayout(spacing: 8) {
                            ForEach(settingsAccentSwatches, id: \.self) { hex in
                                swatch(hex)
                            }
                            SettingsHover { hover in
                                Button { SettingsColorPanel.shared.open(current: settings.accentHex) } label: {
                                    Text("+")
                                        .font(.ui(11, .bold))
                                        .foregroundStyle(Theme.white(hover ? 0.6 : 0.3))
                                        .frame(width: 32, height: 32)
                                        .overlay(Circle().strokeBorder(Theme.white(hover ? 0.4 : 0.2),
                                                                       style: StrokeStyle(lineWidth: 2, dash: [4, 3])))
                                        .scaleEffect(hover ? 1.1 : 1)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                // The `sr-only` colour <input> is the last `space-y-6` child: its
                // 24px top margin still extends the card.
                Color.clear.frame(height: 0)
            }
        }
    }

    /// Inline `<label>` inside a block: 13px glyphs on the inherited 16px/24px strut.
    private func settingsInlineLabel(_ text: String) -> some View {
        Text(text)
            .font(.ui(13, .medium))
            .foregroundStyle(Theme.white(0.5))
            .padding(.top, 6)
            .padding(.bottom, 3 - 12) // grid lands 24pt under the label's line top
    }

    private func presetTile(_ def: SettingsThemePresetDef) -> some View {
        let active = settings.themePreset == def.id
        return SettingsTile(active: active, action: {
            settings.applyThemePreset(def.id, accent: def.accent, bg: def.bg)
        }) { _ in
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Color(hex: def.preview[1])!
                    Circle().fill(Color(hex: def.preview[0])!)
                        .frame(width: 20, height: 20)
                        .offset(x: 12, y: 12)
                    VStack {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(hex: def.preview[2])!)
                            .frame(height: 24)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                    }
                }
                .frame(height: 64)
                .clipped()
                Text(def.name)
                    .font(.ui(12, .medium))
                    .foregroundStyle(Theme.white(active ? 0.9 : 0.5))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .offset(y: 1)
                    .background(Theme.white(0.03))
            }
        }
    }

    private var customTile: some View {
        let active = settings.themePreset == "custom"
        return SettingsTile(active: active, dashed: true, activeBg: Theme.white(0.04), action: {
            settings.themePreset = "custom"
            SettingsColorPanel.shared.open(current: settings.accentHex)
        }) { hover in
            VStack(spacing: 0) {
                Text("+")
                    .font(.ui(20))
                    .foregroundStyle(Theme.white(hover ? 0.5 : 0.3))
                    .frame(maxWidth: .infinity)
                    .frame(height: 64)
                Text(L("settings.themeCustom"))
                    .font(.ui(12, .medium))
                    .foregroundStyle(Theme.white(active ? 0.9 : 0.4))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .offset(y: 1)
                    .background(Theme.white(0.02))
            }
        }
    }

    private func swatch(_ hex: String) -> some View {
        let color = Color(hex: hex)!
        let on = settings.accentHex.lowercased() == hex
        return SettingsHover { hover in
            Button { settings.setCustomAccent(hex) } label: {
                Circle().fill(color)
                    .overlay(Circle().strokeBorder(on ? Color.white : .clear, lineWidth: 2))
                    .frame(width: 32, height: 32)
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 4)
                    .shadow(color: on ? color.opacity(0x60 / 255) : .clear, radius: 8)
                    .scaleEffect(hover ? 1.1 : 1)
                    .contentShape(Circle())
            }
            .buttonStyle(PressScale(scale: 0.95))
        }
    }
}

// MARK: Performance

private struct SettingsPerfCardDef {
    let id: String
    let labelKey: String
    let descKey: String
    let orbBlur: CGFloat
    let motes: Int
}

private let settingsPerfCards: [SettingsPerfCardDef] = [
    .init(id: "light", labelKey: "settings.perfLight", descKey: "settings.perfLightDesc", orbBlur: 0, motes: 0),
    .init(id: "medium", labelKey: "settings.perfMedium", descKey: "settings.perfMediumDesc", orbBlur: 9, motes: 2),
    .init(id: "beauty", labelKey: "settings.perfBeauty", descKey: "settings.perfBeautyDesc", orbBlur: 18, motes: 4),
]

/// `PerfPreview` — tiny mock of the atmosphere at each perf level.
private struct SettingsPerfPreview: View {
    let orbBlur: CGFloat
    let motes: Int
    @Environment(\.accent) private var accent

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color(hex: "#0c0c10")!
                if orbBlur > 0 {
                    Circle()
                        .fill(RadialGradient(colors: [accent.glow(), .clear], center: .center,
                                             startRadius: 0, endRadius: 32 * 0.7 / 0.7071))
                        .frame(width: 64, height: 64)
                        .blur(radius: orbBlur / 2)
                        .offset(x: -8, y: -12)
                }
                ForEach(0..<motes, id: \.self) { i in
                    Circle().fill(accent)
                        .frame(width: 4, height: 4)
                        .shadow(color: accent.glow(), radius: 2)
                        .offset(x: g.size.width * CGFloat(18 + i * 22) / 100,
                                y: g.size.height * CGFloat(28 + (i * 37) % 42) / 100)
                }
                VStack {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.white(orbBlur > 0 ? 0.05 : 0.025))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 1))
                        .frame(height: 12)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                }
            }
        }
        .frame(height: 64)
        .clipped()
    }
}

/// `cards/PerformanceCard.tsx`
struct SettingsPerformanceCard: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        SettingsCard(title: L("settings.performance"), desc: L("settings.performanceDesc")) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(settingsPerfCards, id: \.id) { card in
                    let active = settings.perfMode == card.id
                    SettingsTile(active: active, fillHeight: true, action: { settings.perfMode = card.id }) { _ in
                        VStack(alignment: .leading, spacing: 0) {
                            SettingsPerfPreview(orbBlur: card.orbBlur, motes: card.motes)
                            VStack(alignment: .leading, spacing: 0) {
                                SettingsText(L(card.labelKey), 12, .semibold, color: Theme.white(active ? 0.9 : 0.55))
                                SettingsText(L(card.descKey), 10, color: Theme.white(0.35), lineHeight: 1.25)
                                    .multilineTextAlignment(.leading)
                                    .padding(.top, 2)
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(Theme.white(0.03))
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Bar

/// `cards/BarCard.tsx`
struct SettingsBarCard: View {
    @State private var settings = SettingsStore.shared
    private static let keys = ["playback", "tuning", "eq", "lyrics", "queue", "volume", "cluster", "timeline"]

    var body: some View {
        SettingsCard(title: L("settings.bar"), desc: L("settings.barDesc"), icon: "SlidersHorizontal") {
            SettingsDividedRows(items: Self.keys) { key, first, last in
                SettingsRow(title: L("settings.bar_\(key)"), desc: L("settings.bar_\(key)Desc"), first: first, last: last) {
                    SettingsToggle(checked: value(key)) { toggle(key) }
                }
            }
        }
    }

    private func value(_ key: String) -> Bool {
        let b = settings.barElements
        switch key {
        case "playback": return b.playback
        case "tuning": return b.tuning
        case "eq": return b.eq
        case "lyrics": return b.lyrics
        case "queue": return b.queue
        case "volume": return b.volume
        case "cluster": return b.cluster
        default: return b.timeline
        }
    }

    private func toggle(_ key: String) {
        var b = settings.barElements
        switch key {
        case "playback": b.playback.toggle()
        case "tuning": b.tuning.toggle()
        case "eq": b.eq.toggle()
        case "lyrics": b.lyrics.toggle()
        case "queue": b.queue.toggle()
        case "volume": b.volume.toggle()
        case "cluster": b.cluster.toggle()
        default: b.timeline.toggle()
        }
        settings.barElements = b
    }
}
