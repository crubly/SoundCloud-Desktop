import SwiftUI

/// AppShell.tsx `KeybindingsDialog` (⌘/ toggles it).
enum KeybindingsDialog {
    static let id = "keybindings"

    struct Binding: Identifiable {
        let id: String
        let label: String
        let display: String
    }

    static let groups: [(label: String, bindings: [Binding])] = [
        ("kb.groupPlayback", [
            .init(id: " ", label: "kb.playPause", display: "Space"),
            .init(id: "ArrowLeft", label: "kb.seekBack", display: "←"),
            .init(id: "ArrowRight", label: "kb.seekForward", display: "→"),
            .init(id: "n", label: "kb.nextTrack", display: "N"),
            .init(id: "p", label: "kb.prevTrack", display: "P"),
            .init(id: "s", label: "kb.shuffle", display: "S"),
            .init(id: "r", label: "kb.repeat", display: "R"),
            .init(id: "b", label: "kb.abLoop", display: "B"),
            .init(id: "ArrowUp", label: "kb.volumeUp", display: "↑"),
            .init(id: "ArrowDown", label: "kb.volumeDown", display: "↓"),
            .init(id: "m", label: "kb.mute", display: "M"),
        ]),
        ("kb.groupNavigation", [
            .init(id: "/", label: "kb.search", display: "/"),
            .init(id: "Ctrl+K", label: "kb.search", display: "⌘ K"),
        ]),
        ("kb.groupPanels", [
            .init(id: "q", label: "kb.queue", display: "Q"),
            .init(id: "l", label: "kb.lyrics", display: "L"),
            .init(id: "[", label: "kb.sidebar", display: "["),
            .init(id: "F11", label: "kb.fullscreen", display: "F11"),
            .init(id: "Escape", label: "kb.close", display: "Esc"),
            .init(id: "Ctrl+/", label: "kb.showBindings", display: "⌘ /"),
        ]),
    ]

    @MainActor static var isOpen: Bool { ModalCenter.shared.isPresented(id) }

    @MainActor
    static func toggle() {
        ModalCenter.shared.toggle(id: id, chrome: .glassDialog(width: 520)) { KeybindingsBody() }
    }
}

private struct KeybindingsBody: View {
    @Environment(\.modalDismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("kb.title"))
                    .font(.ui(18, .bold))
                    .tracking(-0.45)
                    .foregroundStyle(Theme.white(0.9))
                Text("⌘ + / \(L("kb.toToggle"))")
                    .font(.ui(12))
                    .foregroundStyle(Theme.white(0.3))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 16)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.white(0.06)).frame(height: 1) }

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(KeybindingsDialog.groups, id: \.label) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(L(group.label).uppercased())
                                .font(.ui(11, .bold))
                                .tracking(1.1)
                                .foregroundStyle(Theme.white(0.3))
                                .padding(.bottom, 12)
                            VStack(spacing: 4) {
                                ForEach(group.bindings) { KeyRow(binding: $0) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: (NSApp.keyWindow?.contentLayoutRect.height ?? 820) * 0.6)

            HStack {
                Spacer()
                KbCloseButton(label: L("kb.close"), action: dismiss)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
            .overlay(alignment: .top) { Rectangle().fill(Theme.white(0.06)).frame(height: 1) }
        }
    }
}

private struct KeyRow: View {
    let binding: KeybindingsDialog.Binding
    @State private var hover = false

    var body: some View {
        HStack {
            Text(L(binding.label)).font(.ui(13)).foregroundStyle(Theme.white(0.6))
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(Array(binding.display.split(separator: " ").enumerated()), id: \.offset) { _, part in
                    KeyCap(text: String(part))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hover ? Theme.white(0.03) : .clear))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

/// `<kbd>` — min-w/h 28, rounded-lg, white/8 bg, white/10 border, 12px mono semibold.
private struct KeyCap: View {
    let text: String
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.white(0.7))
            .padding(.horizontal, 6)
            .frame(minWidth: 28, minHeight: 28)
            .background(shape.fill(Theme.white(0.08)))
            .overlay(alignment: .top) {
                Rectangle().fill(Theme.white(0.06)).frame(height: 1).padding(.horizontal, 6).padding(.top, 1)
            }
            .overlay(shape.strokeBorder(Theme.white(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
    }
}

private struct KbCloseButton: View {
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ui(13, .semibold))
                .foregroundStyle(hover ? .white : Theme.white(0.7))
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(hover ? 0.12 : 0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
    }
}
