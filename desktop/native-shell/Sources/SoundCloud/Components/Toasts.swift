import Observation
import SwiftUI

/// sonner `<Toaster theme="dark" position="top-right" offset={48}>` with the
/// app's toastOptions style (rgba(30,30,34,.9), blur 20, 1px white/.08, 13px,
/// rgba(255,255,255,.85)). Collapsed pile (front toast + up to 2 peeking behind),
/// expands on hover, 4s lifetime, optional action button.
@MainActor
@Observable
final class Toasts {
    static let shared = Toasts()

    enum Kind { case plain, success, error, info }

    struct Action {
        let label: String
        let run: () -> Void
    }

    struct Item: Identifiable {
        let id = UUID()
        let text: String
        let kind: Kind
        var action: Action?
        var isError: Bool { kind == .error }
    }

    private(set) var items: [Item] = []
    var hovering = false {
        didSet { if !hovering { scheduleExpired() } }
    }
    @ObservationIgnored private var deadlines: [UUID: Date] = [:]

    /// `toast(text)` / `toast.error(text)` — kept for existing callers.
    func show(_ text: String, error: Bool = false) {
        push(Item(text: text, kind: error ? .error : .plain))
    }

    func success(_ text: String) { push(Item(text: text, kind: .success)) }
    func error(_ text: String) { push(Item(text: text, kind: .error)) }
    func info(_ text: String, action: Action? = nil) { push(Item(text: text, kind: .info, action: action)) }

    func dismiss(_ id: UUID) {
        withAnimation(Theme.ease(0.4)) { items.removeAll { $0.id == id } }
        deadlines[id] = nil
    }

    private func push(_ item: Item) {
        withAnimation(Theme.ease(0.4)) { items.insert(item, at: 0) }
        deadlines[item.id] = Date().addingTimeInterval(4)
        if items.count > 3 {
            // sonner keeps them mounted but only 3 are visible
            let drop = items.suffix(from: 3).map(\.id)
            withAnimation(Theme.ease(0.4)) { items.removeLast(items.count - 3) }
            drop.forEach { deadlines[$0] = nil }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.05) { [weak self] in self?.scheduleExpired() }
    }

    private func scheduleExpired() {
        guard !hovering else { return }
        let now = Date()
        for item in items where (deadlines[item.id] ?? now) <= now {
            dismiss(item.id)
        }
    }
}

struct ToastOverlay: View {
    @State private var toasts = Toasts.shared
    @State private var heights: [UUID: CGFloat] = [:]

    var body: some View {
        let expanded = toasts.hovering
        let frontH = toasts.items.first.flatMap { heights[$0.id] } ?? 54
        ZStack(alignment: .top) {
            ForEach(Array(toasts.items.enumerated()), id: \.element.id) { idx, t in
                let offset: CGFloat = expanded
                    ? toasts.items.prefix(idx).reduce(0) { $0 + (heights[$1.id] ?? 54) + 14 }
                    : CGFloat(idx) * 14
                ToastCard(item: t)
                    .background(GeometryReader { g in
                        Color.clear.onAppear { heights[t.id] = g.size.height }
                    })
                    .frame(height: expanded || idx == 0 ? nil : frontH, alignment: .bottom)
                    .clipped()
                    .scaleEffect(expanded ? 1 : 1 - CGFloat(idx) * 0.05, anchor: .bottom)
                    .opacity(!expanded && idx > 0 ? 1 : 1)
                    .offset(y: offset)
                    .zIndex(Double(100 - idx))
                    .transition(.asymmetric(
                        insertion: .offset(y: -frontH).combined(with: .opacity),
                        removal: .opacity
                    ))
            }
        }
        .frame(width: 356, alignment: .top)
        .onHover { toasts.hovering = $0 }
        .padding(.top, 48)
        .padding(.trailing, 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(Theme.ease(0.4), value: expanded)
    }
}

private struct ToastCard: View {
    let item: Toasts.Item

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .frame(width: 16, height: 16)
                    .padding(.leading, -3)
                    .padding(.trailing, 4)
            }
            Text(item.text)
                .font(.ui(13, .medium))
                .lineSpacing(3)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action = item.action {
                Button {
                    action.run()
                    Toasts.shared.dismiss(item.id)
                } label: {
                    Text(action.label)
                        .font(.ui(12, .medium))
                        .foregroundStyle(Color(hex: "#000000")!)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: "#ededed")!))
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Theme.white(0.85))
        .padding(16)
        .frame(width: 356, alignment: .leading)
        .background(GlassSurface(
            shape: RoundedRectangle(cornerRadius: 8, style: .continuous),
            tint: .rgb(30, 30, 34, 0.9),
            border: Theme.white(0.08)
        ))
        .shadow(color: .black.opacity(0.1), radius: 6, y: 4)
    }

    private var symbol: String? {
        switch item.kind {
        case .plain: nil
        case .success: "checkmark.circle.fill"
        case .error: "exclamationmark.circle.fill"
        case .info: "info.circle.fill"
        }
    }
}
