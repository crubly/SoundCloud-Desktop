import SwiftUI

@MainActor
@Observable
final class SearchQuery {
    static let shared = SearchQuery()
    var q = ""
}

/// `components/layout/Titlebar.tsx` — floating h-14 strip, px-4 (the
/// `@min-[760px]:px-6` variant never matches: the header is its own container),
/// back/forward pill on the left, search (+ source switch on /search) on the right.
struct Titlebar: View {
    @State private var router = Router.shared

    var body: some View {
        GeometryReader { geo in
            // `29cqi` against the header's content box (width − 2·16)
            let inner = geo.size.width - 32
            let wide = inner >= 760
            HStack(spacing: 8) {
                NavButtons()
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    GlobalSearch(width: min(330, max(138, inner * 0.29)), wide: wide)
                    if router.current == .search {
                        SearchSourceSwitch(showLabels: wide)
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(WindowDragArea())
        }
        .frame(height: 56)
    }
}

/// Lets the empty titlebar strip move the window.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// `pillBtnCls` — 28px circle, white/65 → white + white/10 bg, disabled 25%.
private struct PillButton: View {
    let icon: String
    let enabled: Bool
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 16, strokeWidth: 2.3)
                .frame(width: 28, height: 28)
                .foregroundStyle(hover && enabled ? .white : Theme.white(0.65))
                .background(Circle().fill(hover && enabled ? Theme.white(0.1) : .clear))
                .opacity(enabled ? 1 : 0.25)
                .contentShape(Circle())
        }
        .buttonStyle(PressScale(scale: 0.9))
        .disabled(!enabled)
        .onHover { h in withAnimation(Theme.ease(0.2)) { hover = h } }
        .accessibilityLabel(label)
    }
}

struct NavButtons: View {
    @State private var router = Router.shared
    @State private var hover = false

    var body: some View {
        HStack(spacing: 2) {
            PillButton(icon: "ChevronLeft", enabled: router.canGoBack, label: "Back") { router.back() }
            Rectangle().fill(Theme.white(0.1)).frame(width: 1, height: 14)
            // React never disables "Forward" (navigate(1) is a no-op at the end).
            PillButton(icon: "ChevronRight", enabled: true, label: "Forward") { router.forward() }
        }
        .padding(.horizontal, 4)
        .frame(height: 32)
        .liquidPill(Capsule(), hovered: hover)
        .onHover { hover = $0 }
    }
}

/// `components/layout/GlobalSearch.tsx`
struct GlobalSearch: View {
    let width: CGFloat
    var wide = true
    @State private var query = SearchQuery.shared
    @State private var history = SearchHistoryStore.shared
    @State private var router = Router.shared
    @FocusState private var focused: Bool
    @State private var showFocus = false
    @State private var hover = false
    @Environment(\.accent) private var accent

    private var isUrl: Bool { Self.isSoundCloudUrl(query.q) || Self.isYouTubeUrl(query.q) }

    var body: some View {
        let showHistory = showFocus && query.q.trimmingCharacters(in: .whitespaces).isEmpty && !history.queries.isEmpty
        HStack(spacing: 8) {
            Icon("Search", size: 15).foregroundStyle(Theme.white(0.55))
            TextField("", text: $query.q, prompt: Text(L("search.globalPlaceholder")).foregroundStyle(Theme.white(0.42)))
                .textFieldStyle(.plain)
                .font(.ui(12.5, .medium))
                .foregroundStyle(Theme.white(0.92))
                .focused($focused)
                .onSubmit {
                    goSearch()
                    focused = false
                }
                .onExitCommand { focused = false }
                .onChange(of: query.q) { _, v in if !v.isEmpty { goSearch() } }
            if isUrl && wide {
                Text(L("search.urlHint").uppercased())
                    .font(.ui(9))
                    .tracking(0.225)
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(accent.opacity(0.15)))
                    .overlay(Capsule().strokeBorder(accent.opacity(0.25)))
            }
            if !query.q.isEmpty {
                ClearButton { query.q = "" }
                    .help(L("search.clear"))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(width: width, height: 36)
        .liquidPill(RoundedRectangle(cornerRadius: 14, style: .continuous), hovered: hover)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.white(focused ? 0.4 : 0), lineWidth: 1)
        )
        .onHover { hover = $0 }
        .overlay(alignment: .topTrailing) {
            if showHistory {
                HistoryDropdown(history: history) { pick($0) }
                    .offset(y: 36 + 8)
                    .transition(.opacity)
            }
        }
        .onChange(of: focused) { _, f in
            if f { showFocus = true } else {
                // blur → hide after 150ms so a click on a row still lands
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if !focused { showFocus = false } }
            }
        }
        .onAppear {
            // AppKit makes the first text field first responder on launch; React's input isn't.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { focused = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in focused = true }
        .onReceive(NotificationCenter.default.publisher(for: .debugOverlay)) { n in
            if n.object as? String == "history" { focused = true }
        }
        .zIndex(10)
    }

    private func goSearch() {
        if router.current != .search { router.go(.search) }
    }

    private func pick(_ v: String) {
        query.q = v
        goSearch()
    }

    // components/search/utils.ts
    static func isSoundCloudUrl(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.range(of: #"^https?://(www\.|m\.|on\.)?soundcloud\.com/.+"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isYouTubeUrl(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.range(of: #"^https?://"#, options: [.regularExpression, .caseInsensitive]) != nil else { return false }
        return t.range(of: #"youtu(\.be/|be\.com/)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// `w-5 h-5 rounded-full text-white/45 hover:text-white hover:bg-white/10`
private struct ClearButton: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Icon("X", size: 12)
                .frame(width: 20, height: 20)
                .foregroundStyle(hover ? .white : Theme.white(0.45))
                .background(Circle().fill(hover ? Theme.white(0.1) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

/// History dropdown — w-280 p-1.5 rounded-2xl, rgba(18,18,22,.84) + blur(32).
private struct HistoryDropdown: View {
    let history: SearchHistoryStore
    let pick: (String) -> Void
    @State private var clearHover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("search.history").uppercased())
                    .font(.ui(10.5, .semibold))
                    .tracking(0.525)
                    .foregroundStyle(Theme.white(0.35))
                Spacer()
                Button { history.clearHistory() } label: {
                    Text(L("search.clearHistory"))
                        .font(.ui(11))
                        .foregroundStyle(clearHover ? Theme.white(0.8) : Theme.white(0.4))
                }
                .buttonStyle(.plain)
                .onHover { clearHover = $0 }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            ForEach(Array(history.queries.prefix(8)), id: \.self) { item in
                HistoryRow(item: item) { pick(item) } onRemove: { history.removeQuery(item) }
            }
        }
        .padding(6)
        .frame(width: 280)
        .background {
            ZStack {
                VisualEffect(material: .hudWindow, blending: .withinWindow)
                Color.rgb(18, 18, 22, SettingsStore.shared.perfMode == "light" ? 0.96 : 0.84)
            }
            .clipShape(shape)
        }
        .overlay(shape.strokeBorder(Theme.white(0.14), lineWidth: 1))
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.white(0.22)).frame(height: 0.5).padding(.horizontal, 16)
        }
        .shadow(color: .black.opacity(0.75), radius: 30, y: 24)
    }
}

private struct HistoryRow: View {
    let item: String
    let onPick: () -> Void
    let onRemove: () -> Void
    @State private var hover = false
    @State private var xHover = false

    var body: some View {
        HStack(spacing: 10) {
            Icon("Clock", size: 12).foregroundStyle(Theme.white(0.3))
            Text(item)
                .font(.ui(12.5))
                .foregroundStyle(Theme.white(0.8))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onRemove) {
                Icon("X", size: 12)
                    .frame(width: 20, height: 20)
                    .foregroundStyle(xHover ? .white : hover ? Theme.white(0.45) : .clear)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { xHover = $0 }
            .help(L("search.clear"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hover ? Theme.white(0.08) : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: onPick)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

/// `components/search/SearchControls.tsx` — SoundCloud / YouTube switch on /search.
struct SearchSourceSwitch: View {
    let showLabels: Bool
    @State private var prefs = SearchPrefsStore.shared

    var body: some View {
        HStack(spacing: 4) {
            SearchOption(active: prefs.source != .yt, label: L("search.source.sc"), showLabel: showLabels) {
                Icon("Cloud", size: 15)
            } action: { prefs.source = .sc }
            SearchOption(active: prefs.source == .yt, label: L("search.source.yt"), showLabel: showLabels) {
                SVGShape(paths: [YouTubeGlyph.path])
                    .fill(style: FillStyle(eoFill: true))
                    .frame(width: 15, height: 15)
            } action: { prefs.source = .yt }
        }
        .fixedSize()
    }
}

/// simple-icons `siYoutube` (24×24, filled).
enum YouTubeGlyph {
    static let path = "M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z"
}

/// `inline-flex h-8 gap-1.5 rounded-lg px-2 text-xs font-medium text-white/60
/// hover:bg-white/10 hover:text-white aria-pressed:bg-white/15 aria-pressed:text-white`
private struct SearchOption<I: View>: View {
    let active: Bool
    let label: String
    let showLabel: Bool
    @ViewBuilder var icon: () -> I
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                icon()
                if showLabel { Text(label).font(.ui(12, .medium)) }
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .foregroundStyle(active || hover ? .white : Theme.white(0.6))
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(active ? Theme.white(0.15) : hover ? Theme.white(0.1) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(label)
    }
}
