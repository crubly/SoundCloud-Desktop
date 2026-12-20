import Observation
import SwiftUI

/// Radix `Popover.Content side="top" align="end" sideOffset={10} collisionPadding={12}`
/// as used by NowPlayingBar's TuningBtn and ConnectBtn: `rounded-[18px] border-white/10
/// bg-[#101012]/96 p-3 shadow-[0_18px_60px_rgba(0,0,0,0.55)] backdrop-blur-xl`,
/// entering with `animate-fade-in-up`. Rendered by `ShellPopoverHost` in RootView.
@MainActor
@Observable
final class ShellPopover {
    static let shared = ShellPopover()

    private(set) var activeID: String?
    private(set) var anchor: CGRect = .zero
    private(set) var width: CGFloat = 300
    private(set) var content: AnyView?

    func isOpen(_ id: String) -> Bool { activeID == id }

    func toggle<V: View>(_ id: String, anchor: CGRect, width: CGFloat, @ViewBuilder content: () -> V) {
        if activeID == id { close(); return }
        self.anchor = anchor
        self.width = width
        self.content = AnyView(content())
        withAnimation(Theme.ease(0.56)) { activeID = id }
    }

    func close() {
        withAnimation(Theme.ease(0.2)) {
            activeID = nil
        }
    }
}

/// Coordinate space of the whole shell (RootView); popover anchors live in it.
extension CoordinateSpace {
    static let shell = CoordinateSpace.named("sc.shell")
}

/// Tracks a view's frame in the shell coordinate space.
struct ShellFrameReader: ViewModifier {
    @Binding var frame: CGRect
    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            Color.clear
                .onAppear { frame = g.frame(in: .shell) }
                .onChange(of: g.frame(in: .shell)) { _, f in frame = f }
        })
    }
}

extension View {
    func readShellFrame(_ frame: Binding<CGRect>) -> some View { modifier(ShellFrameReader(frame: frame)) }
}

struct ShellPopoverHost: View {
    @State private var pop = ShellPopover.shared

    var body: some View {
        GeometryReader { geo in
            if let id = pop.activeID, let content = pop.content {
                let w = pop.width
                let x = min(max(pop.anchor.maxX - w, 12), geo.size.width - 12 - w)
                let bottom = pop.anchor.minY - 10
                ZStack(alignment: .topLeading) {
                    // dismiss on outside pointer-down
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { pop.close() }
                    PopoverCard(width: w) { content }
                        .alignmentGuide(.top) { d in d.height - bottom }
                        .alignmentGuide(.leading) { _ in -x }
                        .transition(.modifier(
                            active: FadeInUp(active: true),
                            identity: FadeInUp(active: false)
                        ))
                        .id(id)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
        }
        .ignoresSafeArea()
    }
}

private struct PopoverCard<C: View>: View {
    let width: CGFloat
    @ViewBuilder var content: () -> C

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content()
            .padding(12)
            .frame(width: width, alignment: .topLeading)
            .background {
                ZStack {
                    VisualEffect(material: .hudWindow, blending: .withinWindow)
                    Color(hex: "#101012")!.opacity(0.96)
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(Theme.white(0.10), lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 30, y: 18)
    }
}

/// `@keyframes fadeInUp` — opacity 0, blur 10, y +10, scale .992 (origin bottom-right).
struct FadeInUp: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .blur(radius: active ? 10 : 0)
            .scaleEffect(active ? 0.992 : 1, anchor: .bottomTrailing)
            .offset(y: active ? 10 : 0)
    }
}
