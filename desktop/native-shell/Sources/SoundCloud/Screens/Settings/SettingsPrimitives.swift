import AppKit
import SwiftUI

// Port of `components/settings/primitives.tsx` + small shared helpers.
// Everything is `Settings`-prefixed to stay clear of other screens' names.

// MARK: Tailwind palette bits used by the settings cards

enum SettingsColors {
    static let cardBg = Color(hex: "#151517")!
    static let red500 = Color.rgb(239, 68, 68)
    static let red400 = Color.rgb(248, 113, 113)
    static let blue500 = Color.rgb(59, 130, 246)
    static let blue400 = Color.rgb(96, 165, 250)
    static let blue200 = Color.rgb(191, 219, 254)
    static let purple300 = Color.rgb(216, 180, 254)
    static let amber400 = Color.rgb(251, 191, 36)
    static let amber300 = Color.rgb(252, 211, 77)
}

// MARK: Text with CSS line-height

/// `Text` sized like CSS: `size`pt font inside a `size * lineHeight` line box.
/// Tailwind's body default is `leading-normal` (1.5).
struct SettingsText: View {
    let text: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    var color: Color? = Theme.white(0.9)
    var lineHeight: CGFloat = 1.5
    var tracking: CGFloat = 0
    var lineLimit: Int? = nil

    init(_ text: String, _ size: CGFloat, _ weight: Font.Weight = .regular, color: Color? = Theme.white(0.9),
         lineHeight: CGFloat = 1.5, tracking: CGFloat = 0, lineLimit: Int? = nil) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
        self.lineHeight = lineHeight
        self.tracking = tracking
        self.lineLimit = lineLimit
    }

    var body: some View {
        // Spread (CSS line box − natural system line height) as half-leading.
        let extra = max(0, size * lineHeight - settingsNaturalLineHeight(size, weight))
        Text(text)
            .font(.ui(size, weight))
            .tracking(tracking)
            .settingsForeground(color)
            .lineSpacing(extra)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
            .padding(.vertical, extra / 2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Natural line height of the system font, as SwiftUI lays out a `Text` line.
func settingsNaturalLineHeight(_ size: CGFloat, _ weight: Font.Weight = .regular) -> CGFloat {
    let f = NSFont.systemFont(ofSize: size)
    return f.ascender - f.descender + f.leading
}

extension View {
    @ViewBuilder
    func settingsForeground(_ color: Color?) -> some View {
        if let color { foregroundStyle(color) } else { self }
    }
}

// MARK: Hover wrapper

/// Gives a child closure its own hover flag (`hover:` variants).
struct SettingsHover<Content: View>: View {
    var duration: Double = 0.2
    @ViewBuilder var content: (Bool) -> Content
    @State private var hover = false

    var body: some View {
        content(hover)
            .onHover { h in withAnimation(.easeOut(duration: duration)) { hover = h } }
    }
}

// MARK: Toggle

/// `Toggle` — 42×26 pill, 22pt knob.
struct SettingsToggle: View {
    let checked: Bool
    var disabled = false
    let onChange: () -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        Button {
            guard !disabled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { onChange() }
        } label: {
            ZStack(alignment: .topLeading) {
                Capsule().fill(checked ? accent : Theme.white(0.16))
                Circle()
                    .fill(Color.white)
                    .frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 4)
                    .shadow(color: .black.opacity(0.1), radius: 2, y: 2)
                    .offset(x: checked ? 18 : 2, y: 2)
            }
            .frame(width: 42, height: 26)
            .animation(.easeInOut(duration: 0.2), value: checked)
            .opacity(disabled ? 0.4 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

/// `LockedToggle` — disabled 44×24 silhouette for premium-gated controls.
struct SettingsLockedToggle: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(Theme.white(0.10))
            Circle().fill(Color.white)
                .frame(width: 20, height: 20)
                .shadow(color: .black.opacity(0.1), radius: 3, y: 4)
                .offset(x: 2, y: 2)
        }
        .frame(width: 44, height: 24)
        .opacity(0.4)
    }
}

/// `PremiumBadge` — "Star" lock badge.
struct SettingsPremiumBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Icon("Star", size: 10, filled: true).foregroundStyle(SettingsColors.amber400)
            Text("Star").font(.ui(10, .semibold)).foregroundStyle(SettingsColors.purple300.opacity(0.8))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Capsule().fill(LinearGradient(
            colors: [.rgb(139, 92, 246, 0.2), .rgb(168, 85, 247, 0.12)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )))
        .overlay(Capsule().strokeBorder(Color.rgb(168, 85, 247, 0.25), lineWidth: 0.5))
    }
}

// MARK: Row / Divider / Card

/// `Row` — title + optional desc on the left, control on the right. `py-3`
/// with `first:pt-0 last:pb-0` expressed as explicit flags.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var desc: String? = nil
    var first = false
    var last = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                SettingsText(title, 13.5, .medium, color: Theme.white(0.9))
                if let desc, !desc.isEmpty {
                    SettingsText(desc, 12, color: Theme.white(0.45), lineHeight: 1.375)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { trailing() }
                .fixedSize()
        }
        .padding(.top, first ? 0 : 12)
        .padding(.bottom, last ? 0 : 12)
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(title: String, desc: String? = nil, first: Bool = false, last: Bool = false) {
        self.init(title: title, desc: desc, first: first, last: last) { EmptyView() }
    }
}

/// `Divider` — `border-t border-white/[0.07]` (or a `divide-white/[x]` line).
struct SettingsDivider: View {
    var opacity: Double = 0.07
    var body: some View {
        Rectangle().fill(Theme.white(opacity)).frame(height: 1)
    }
}

/// `divide-y` list of rows: inserts hairlines and applies first/last padding.
struct SettingsDividedRows<Item: Hashable, RowContent: View>: View {
    let items: [Item]
    var divider: Double = 0.05
    @ViewBuilder var row: (Item, _ first: Bool, _ last: Bool) -> RowContent

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element) { i, item in
                if i > 0 { SettingsDivider(opacity: divider) }
                row(item, i == 0, i == items.count - 1)
            }
        }
    }
}

/// `Card` — `rounded-xl border-white/[0.07] bg-[#151517] p-5`.
struct SettingsCard<Action: View, Content: View>: View {
    let title: String
    var desc: String? = nil
    var icon: String? = nil
    @ViewBuilder var action: () -> Action
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    if let icon {
                        Icon(icon, size: 17)
                            .foregroundStyle(Theme.white(0.6))
                            .frame(width: 28, height: 28)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        SettingsText(title, 15, .semibold, color: .white, tracking: -0.025 * 15)
                        if let desc, !desc.isEmpty {
                            SettingsText(desc, 12, color: Theme.white(0.45), lineHeight: 1.375)
                                .padding(.top, 2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                action().fixedSize()
            }
            .padding(.bottom, 16)
            content()
        }
        .padding(21) // p-5 + 1px border
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SettingsColors.cardBg))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.07), lineWidth: 1))
    }
}

extension SettingsCard where Action == EmptyView {
    init(title: String, desc: String? = nil, icon: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, desc: desc, icon: icon, action: { EmptyView() }, content: content)
    }
}

// MARK: Segmented

/// `Segmented` — equal-width pill tabs inside a `bg-white/[0.07]` track.
struct SettingsSegmented: View {
    let value: String
    let options: [(id: String, label: String)]
    let onChange: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.id) { o in
                let active = o.id == value
                SettingsHover { hover in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { onChange(o.id) }
                    } label: {
                        SettingsText(o.label, 12.5, .medium,
                                     color: active ? .white : Theme.white(hover ? 0.8 : 0.55),
                                     lineLimit: 1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(Capsule().fill(active ? Theme.white(0.18) : .clear)
                                .shadow(color: .black.opacity(active ? 0.05 : 0), radius: 1, y: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.white(0.07)))
    }
}

// MARK: Range slider

/// `RangeSlider` — 4pt `bg-white/10` track with a 16pt white thumb.
struct SettingsRangeSlider: View {
    let value: Double
    let min: Double
    let max: Double
    let step: Double
    let onChange: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let thumb: CGFloat = 16
            let ratio = max > min ? (value - min) / (max - min) : 0
            let x = CGFloat(Swift.min(1, Swift.max(0, ratio))) * (w - thumb)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.white(0.10)).frame(height: 4)
                Circle().fill(Color.white)
                    .frame(width: thumb, height: thumb)
                    .shadow(color: .black.opacity(0.1), radius: 7, y: 10)
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 4)
                    .offset(x: x)
            }
            .frame(width: w, height: g.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let r = Double(Swift.min(1, Swift.max(0, (v.location.x - thumb / 2) / Swift.max(1, w - thumb))))
                var nv = min + r * (max - min)
                nv = (nv / step).rounded() * step
                nv = Swift.min(max, Swift.max(min, nv))
                if abs(nv - value) > step / 1000 { onChange(nv) }
            })
        }
        .frame(height: 16)
    }
}

// MARK: Skeleton / spinner

/// `Skeleton` — `skeleton-shimmer rounded-lg` (pulse 1 → .45, 1.6s).
struct SettingsSkeleton: View {
    var width: CGFloat
    var height: CGFloat
    @State private var dim = false

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Theme.white(0.05))
            .frame(width: width, height: height)
            .opacity(dim ? 0.45 : 1)
            .onAppear {
                guard SettingsStore.shared.perfMode != "light" else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// `<Loader2 className="animate-spin" />`
struct SettingsSpinner: View {
    var size: CGFloat
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Icon("Loader2", size: size)
                .rotationEffect(.degrees((t.truncatingRemainder(dividingBy: 1)) * 360))
        }
        .frame(width: size, height: size)
    }
}

// MARK: Button

/// Shared look for the many one-off Tailwind buttons on the settings cards.
struct SettingsButtonStyleSpec {
    var font: CGFloat = 13
    var weight: Font.Weight = .semibold
    var padH: CGFloat = 16
    var padV: CGFloat = 10
    var radius: CGFloat = 14
    var gap: CGFloat = 8
    var iconSize: CGFloat = 14
    var bg: Color = .clear
    var bgHover: Color? = nil
    var fg: Color = Theme.white(0.85)
    var fgHover: Color? = nil
    var border: Color? = nil
    var borderHover: Color? = nil
    /// `hover:opacity-90`
    var hoverOpacity: Double = 1
    var disabledOpacity: Double = 0.5
    var duration: Double = 0.2
}

struct SettingsButton: View {
    var icon: String? = nil
    var spinning = false
    let label: String
    var spec = SettingsButtonStyleSpec()
    var disabled = false
    var fullWidth = false
    let action: () -> Void

    var body: some View {
        SettingsHover(duration: spec.duration) { hover in
            Button(action: action) {
                HStack(spacing: spec.gap) {
                    if spinning {
                        SettingsSpinner(size: spec.iconSize)
                    } else if let icon {
                        Icon(icon, size: spec.iconSize)
                    }
                    SettingsText(label, spec.font, spec.weight, color: nil, lineLimit: 1)
                }
                .foregroundStyle(hover && !disabled ? (spec.fgHover ?? spec.fg) : spec.fg)
                // CSS borders add to the box; SwiftUI strokeBorder draws inside.
                .padding(.horizontal, spec.padH + (spec.border != nil ? 1 : 0))
                .padding(.vertical, spec.padV + (spec.border != nil ? 1 : 0))
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(RoundedRectangle(cornerRadius: spec.radius, style: .continuous)
                    .fill(hover && !disabled ? (spec.bgHover ?? spec.bg) : spec.bg))
                .overlay {
                    if let b = spec.border {
                        RoundedRectangle(cornerRadius: spec.radius, style: .continuous)
                            .strokeBorder(hover && !disabled ? (spec.borderHover ?? b) : b, lineWidth: 1)
                    }
                }
                .opacity(disabled ? spec.disabledOpacity : (hover ? spec.hoverOpacity : 1))
                .contentShape(RoundedRectangle(cornerRadius: spec.radius, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(disabled)
        }
    }
}

// MARK: Formatting / misc

/// `formatBytes` from `lib/formatters.ts`.
func settingsFormatBytes(_ bytes: Double) -> String {
    if bytes <= 0 { return "0 B" }
    if bytes < 1024 { return "\(Int(bytes)) B" }
    if bytes < 1024 * 1024 { return String(format: "%.1f KB", bytes / 1024) }
    if bytes < 1024 * 1024 * 1024 { return String(format: "%.1f MB", bytes / (1024 * 1024)) }
    return String(format: "%.2f GB", bytes / (1024 * 1024 * 1024))
}

/// `lib/perf.ts` profile for the active perf mode.
struct SettingsPerfProfile {
    let mode: String
    var idleAnim: Bool { mode != "light" }
    var glow: Bool { mode == "beauty" }
    func blur(_ px: CGFloat) -> CGFloat {
        switch mode {
        case "light": 0
        case "medium": (px * 0.5).rounded()
        default: px
        }
    }

    static var current: SettingsPerfProfile { SettingsPerfProfile(mode: SettingsStore.shared.perfMode) }
}

func settingsCopy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// `page-blur-enter`: opacity 0 / blur 14 / y+10 / scale .992 → identity, 0.52s ease-apple.
struct SettingsPageBlurEnter: ViewModifier {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 14)
            .offset(y: shown ? 0 : 10)
            .scaleEffect(shown ? 1 : 0.992)
            .onAppear {
                if reduceMotion { shown = true; return }
                withAnimation(Theme.ease(0.52)) { shown = true }
            }
    }
}
