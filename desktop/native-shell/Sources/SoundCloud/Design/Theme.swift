import AppKit
import SwiftUI

/// Design tokens mirrored from `src/index.css` (@theme + :root).
enum Theme {
    static let defaultAccent = Color(red: 1, green: 85 / 255, blue: 0)

    static let bgPrimary = Color.black
    static let bgSecondary = Color(hex: "#070709")!
    static let bgTertiary = Color(hex: "#111114")!
    static let textPrimary = Color.white.opacity(0.96)
    static let textSecondary = Color.white.opacity(0.56)
    static let textTertiary = Color.white.opacity(0.32)
    static let borderGlass = Color.white.opacity(0.09)

    static let radius: CGFloat = 14
    static let sidebarWidth: CGFloat = 224
    static let sidebarCollapsedWidth: CGFloat = 64

    /// `--ease-apple: cubic-bezier(0.16, 1, 0.3, 1)`
    static func ease(_ duration: Double) -> Animation {
        .timingCurve(0.16, 1, 0.3, 1, duration: duration)
    }

    static func white(_ o: Double) -> Color { Color.white.opacity(o) }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        let r, g, b, a: Double
        if s.count == 8 {
            r = Double((v >> 24) & 0xFF) / 255; g = Double((v >> 16) & 0xFF) / 255
            b = Double((v >> 8) & 0xFF) / 255; a = Double(v & 0xFF) / 255
        } else {
            r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255
            b = Double(v & 0xFF) / 255; a = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    /// `rgb(r g b / a)` helper.
    static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
        Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }
}

// MARK: Accent environment

private struct AccentKey: EnvironmentKey {
    static let defaultValue = Theme.defaultAccent
}

extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

extension Color {
    /// `--color-accent-glow` (alpha 0.22)
    func glow(_ a: Double = 0.22) -> Color { opacity(a) }
}

// MARK: Native blur (backdrop-filter)

/// `backdrop-filter: blur()` equivalent: behind-content vibrancy inside the window.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .withinWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blending
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
    }
}

/// Frosted surface: blur + translucent tint + hairline border, like `.glass`,
/// `.liquid-pill`, `.npb-glass` in CSS.
struct GlassSurface<S: InsettableShape>: View {
    var shape: S
    var tint: Color
    var border: Color = Theme.white(0.10)
    var blur = true

    var body: some View {
        ZStack {
            if blur && SettingsStore.shared.perfMode != "light" {
                VisualEffect().clipShape(shape)
            }
            shape.fill(tint)
            shape.strokeBorder(border, lineWidth: 1)
        }
    }
}

extension View {
    /// `.liquid-pill` — rgb(28 28 30 / .84) + blur(18) + 1px white/.10
    func liquidPill<S: InsettableShape>(_ shape: S, hovered: Bool = false) -> some View {
        background(GlassSurface(
            shape: shape,
            tint: hovered ? .rgb(38, 38, 40, 0.90) : .rgb(28, 28, 30, 0.84),
            border: Theme.white(hovered ? 0.15 : 0.10)
        ))
    }

    /// `.glass` — rgb(22 22 24 / .78) + blur(40) + 1px white/.10
    func glass<S: InsettableShape>(_ shape: S) -> some View {
        background(GlassSurface(shape: shape, tint: .rgb(22, 22, 24, 0.78)))
    }
}

// MARK: Hover helper

struct HoverState: ViewModifier {
    @Binding var hovering: Bool
    func body(content: Content) -> some View {
        content.onHover { h in
            withAnimation(Theme.ease(0.2)) { hovering = h }
        }
    }
}

/// Generic press-scale button style (`active:scale-90` etc.).
struct PressScale: ButtonStyle {
    var scale: CGFloat = 0.92
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Theme.ease(0.2), value: configuration.isPressed)
    }
}

/// `tabular-nums`
extension Font {
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

extension View {
    func tabular() -> some View { monospacedDigit() }
    /// letter-spacing in em, like CSS `tracking-[x]`.
    func trackingEm(_ em: CGFloat, size: CGFloat) -> some View { tracking(em * size) }
}
