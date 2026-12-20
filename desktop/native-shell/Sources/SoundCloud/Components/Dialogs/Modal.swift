import AppKit
import Observation
import SwiftUI

/// `components/ui/Modal.tsx` — portal modal shell: `bg-black/60 backdrop-blur-sm`
/// overlay + centered card (`rounded-xl border-white/10 bg-#18181b shadow-2xl`),
/// `max-w-[420|520|640|760]` / `95vw`, esc + click-outside close, optional ✕.
/// `.modal-content` animates opacity / blur(10) / scale(.96) over 0.38s ease-apple.
enum ModalSize {
    case sm, md, lg, xl
    var width: CGFloat {
        switch self {
        case .sm: 420
        case .md: 520
        case .lg: 640
        case .xl: 760
        }
    }
}

/// Global modal stack rendered by `ModalHost` (mounted once in `RootView`).
@MainActor
@Observable
final class ModalCenter {
    static let shared = ModalCenter()

    enum Chrome {
        /// `ModalContent` (Modal.tsx)
        case modal(size: ModalSize, showClose: Bool)
        /// Radix `Dialog.Content` used by AppShell's KeybindingsDialog:
        /// `max-w-[520px] bg-white/[0.06] backdrop-blur-2xl border-white/[0.08] rounded-[var(--radius-ui)]`.
        case glassDialog(width: CGFloat)
    }

    struct Entry: Identifiable {
        let id: String
        let chrome: Chrome
        let content: AnyView
        /// Return false to veto close (e.g. DownloadTrackModal while exporting).
        var canClose: () -> Bool
        var onClose: (() -> Void)?
    }

    private(set) var stack: [Entry] = []

    var isOpen: Bool { !stack.isEmpty }
    func isPresented(_ id: String) -> Bool { stack.contains { $0.id == id } }

    func present<V: View>(
        id: String = UUID().uuidString,
        chrome: Chrome = .modal(size: .md, showClose: true),
        canClose: @escaping () -> Bool = { true },
        onClose: (() -> Void)? = nil,
        @ViewBuilder content: () -> V
    ) {
        guard !isPresented(id) else { return }
        // `cardRef.focus()` — the open modal takes focus away from inputs behind it
        NSApp.keyWindow?.makeFirstResponder(nil)
        let entry = Entry(id: id, chrome: chrome, content: AnyView(content()), canClose: canClose, onClose: onClose)
        withAnimation(Theme.ease(0.38)) { stack.append(entry) }
    }

    func dismiss(_ id: String, force: Bool = false) {
        guard let e = stack.first(where: { $0.id == id }) else { return }
        if !force, !e.canClose() { return }
        withAnimation(Theme.ease(0.2)) { stack.removeAll { $0.id == id } }
        e.onClose?()
    }

    func toggle<V: View>(id: String, chrome: Chrome, @ViewBuilder content: () -> V) {
        if isPresented(id) { dismiss(id) } else { present(id: id, chrome: chrome, content: content) }
    }

    /// Esc — closes the top-most modal. Returns true if one was open.
    @discardableResult
    func dismissTop() -> Bool {
        guard let top = stack.last else { return false }
        dismiss(top.id)
        return true
    }
}

/// Lets modal content close itself (`ModalClose`).
private struct ModalDismissKey: EnvironmentKey {
    static let defaultValue: @MainActor () -> Void = {}
}

extension EnvironmentValues {
    var modalDismiss: @MainActor () -> Void {
        get { self[ModalDismissKey.self] }
        set { self[ModalDismissKey.self] = newValue }
    }
}

struct ModalHost: View {
    @State private var center = ModalCenter.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(center.stack) { entry in
                    ZStack {
                        // .modal-overlay — black/60 (+ backdrop-blur-sm)
                        Color.black.opacity(0.6)
                            .contentShape(Rectangle())
                            .onTapGesture { center.dismiss(entry.id) }
                            .transition(.opacity.animation(Theme.ease(0.32)))
                        card(entry, maxWidth: geo.size.width * 0.95)
                            .environment(\.modalDismiss) { center.dismiss(entry.id) }
                            .transition(.modifier(
                                active: ModalEnter(active: true),
                                identity: ModalEnter(active: false)
                            ))
                    }
                    .zIndex(Double(center.stack.firstIndex { $0.id == entry.id } ?? 0))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(center.isOpen)
    }

    @ViewBuilder
    private func card(_ entry: ModalCenter.Entry, maxWidth: CGFloat) -> some View {
        switch entry.chrome {
        case let .modal(size, showClose):
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            entry.content
                .frame(width: min(size.width, maxWidth), alignment: .topLeading)
                .background(shape.fill(Color(hex: "#18181b")!))
                .overlay(alignment: .topTrailing) {
                    if showClose {
                        ModalCloseX { center.dismiss(entry.id) }
                            .padding(.top, 16)
                            .padding(.trailing, 16)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.white(0.1), lineWidth: 1))
                .shadow(color: .black.opacity(0.55), radius: 25, y: 25)
        case let .glassDialog(width):
            let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            entry.content
                .frame(width: min(width, maxWidth), alignment: .topLeading)
                .background {
                    // white/6 over a 40px blur of the already-dimmed page
                    ZStack {
                        VisualEffect(material: .hudWindow, blending: .withinWindow)
                        Color.black.opacity(0.72)
                        Theme.white(0.06)
                    }
                    .clipShape(shape)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.white(0.08), lineWidth: 1))
                .overlay(alignment: .top) {
                    // inset 0 1px 0 rgba(255,255,255,.08)
                    Rectangle().fill(Theme.white(0.08)).frame(height: 1).padding(.horizontal, 14)
                }
                .shadow(color: .black.opacity(0.45), radius: 40, y: 30)
        }
    }
}

/// `.modal-content` closed ⇄ open: opacity 0, blur 10, scale .96.
private struct ModalEnter: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .blur(radius: active ? 10 : 0)
            .scaleEffect(active ? 0.96 : 1)
    }
}

/// `absolute right-4 top-4 h-8 w-8 rounded-full text-white/40 hover:text-white/90 hover:bg-white/[0.08]`
struct ModalCloseX: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon("X", size: 16)
                .frame(width: 32, height: 32)
                .foregroundStyle(hover ? Theme.white(0.9) : Theme.white(0.4))
                .background(Circle().fill(hover ? Theme.white(0.08) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .help(L("common.close"))
    }
}

/// `ModalTitle` default — `text-[16px] font-bold text-white/92 tracking-tight`.
struct ModalTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.ui(16, .bold))
            .tracking(-0.4)
            .foregroundStyle(Theme.white(0.92))
            .frame(minHeight: 24)
    }
}

// MARK: Shared form controls (index.css `.catalog-action` / `.catalog-primary`)

struct CatalogButtonStyle: ButtonStyle {
    var primary: Bool
    func makeBody(configuration: Configuration) -> some View {
        CatalogBody(configuration: configuration, primary: primary)
    }

    private struct CatalogBody: View {
        let configuration: Configuration
        let primary: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            configuration.label
                .font(.ui(13, .semibold))
                .foregroundStyle(primary ? Color(hex: "#111113")! : Color(hex: "#f3f3f3")!)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .frame(minHeight: 36)
                .background(shape.fill(
                    primary
                        ? (hover && enabled ? Color.white : Color(hex: "#f3f3f3")!)
                        : Theme.white(hover && enabled ? 0.10 : 0.045)
                ))
                .overlay(shape.strokeBorder(Theme.white(0.10), lineWidth: 1))
                .scaleEffect(configuration.isPressed && enabled ? 0.98 : 1)
                .opacity(enabled ? 1 : 0.45)
                .contentShape(shape)
                .onHover { hover = $0 }
        }
    }
}
