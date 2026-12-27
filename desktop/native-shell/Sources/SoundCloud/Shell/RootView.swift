import SwiftUI

/// `components/layout/AppShell.tsx`: sidebar | (titlebar overlay + page),
/// floating now-playing dock, queue / lyrics overlays, global hotkeys.
struct RootView: View {
    @State private var settings = SettingsStore.shared
    @State private var router = Router.shared
    @State private var boot = BootState.shared
    @State private var localizer = Localizer.shared
    @State private var queueOpen = false
    @State private var lyricsOpen = false
    @State private var modals = ModalCenter.shared

    private var sidebarWidth: CGFloat {
        settings.sidebarCollapsed ? Theme.sidebarCollapsedWidth : Theme.sidebarWidth
    }

    var body: some View {
        GeometryReader { geo in
            let narrow = geo.size.width < 768
            let sw = narrow ? 60 : sidebarWidth
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    CustomBackground()

                    HStack(spacing: 0) {
                        Sidebar(collapsed: settings.sidebarCollapsed || narrow, compact: narrow)
                            .frame(width: sw)
                        MainCanvas(hasWallpaper: !settings.backgroundImage.isEmpty)
                    }

                    if !lyricsOpen {
                        FloatingCommentsOverlay()
                            .padding(.leading, sw)
                            .padding(.bottom, 96)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }

                    NowPlayingBar(queueOpen: $queueOpen, lyricsOpen: $lyricsOpen, windowWidth: geo.size.width)
                        .padding(.leading, sw)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                    // QueuePanel (mounted only while open, like React) + its black/45 backdrop.
                    if queueOpen {
                        QueueBackdrop(open: $queueOpen)
                        QueuePanel(open: $queueOpen)
                    }

                    if lyricsOpen {
                        NowPlayingFullscreen(open: $lyricsOpen)
                            .transition(.opacity)
                    }
                }
                // modal overlay `backdrop-blur-sm` (8px) over everything beneath it
                .blur(radius: modals.isOpen ? 8 : 0)
                .animation(Theme.ease(0.32), value: modals.isOpen)
                ShellPopoverHost()
                ModalHost()
                ToastOverlay()
                UpdateOverlay()
            }
            .coordinateSpace(name: "sc.shell")
            .animation(Theme.ease(0.2), value: settings.sidebarCollapsed)
            .animation(Theme.ease(0.45), value: lyricsOpen)
        }
        .environment(\.accent, settings.accent)
        .tint(settings.accent)
        .id(localizer.language)
        .background(KeyboardShortcuts(queueOpen: $queueOpen, lyricsOpen: $lyricsOpen))
        .task {
            ShellUpdater.shared.start()
            ShellLanSync.shared.start()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openLyrics)) { _ in lyricsOpen = true }
        .onReceive(NotificationCenter.default.publisher(for: .debugOverlay)) { n in
            switch n.object as? String {
            case "queue": queueOpen = true
            case "lyrics": lyricsOpen = true
            case "kb": KeybindingsDialog.toggle()
            case "create": CreatePlaylistDialog.present()
            case "addto":
                if let t = PlayerStore.shared.currentTrack { AddToPlaylistDialog.present(tracks: [t]) }
            case "download":
                if let t = PlayerStore.shared.currentTrack { DownloadTrackDialog.present(track: t) }
            case "update": ShellUpdater.shared.debugAvailable("8.4.49")
            case "toast":
                Toasts.shared.success(L("playlist.addedToPlaylist"))
                Toasts.shared.info("v9.9.9", action: .init(label: "Update") {})
            default: break
            }
        }
        .ignoresSafeArea()
    }
}

/// AppShell `CustomBackground` — wallpaper from the static server, opacity
/// (1 − backgroundOpacity)·(1 − dim), optional blur.
struct CustomBackground: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        let name = settings.backgroundImage
        if !name.isEmpty, API.shared.staticPort > 0,
           let url = URL(string: "http://127.0.0.1:\(API.shared.staticPort)/wallpapers/\(name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-._~"))) ?? name)") {
            AsyncImage(url: url) { phase in
                if let img = phase.image {
                    img.resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .opacity((1 - settings.backgroundOpacity) * (1 - settings.backgroundDim))
            .blur(radius: settings.perfMode == "light" ? 0 : settings.backgroundBlur)
            .allowsHitTesting(false)
            .ignoresSafeArea()
        }
    }
}

/// `.main-canvas` — rgba(0,0,0,.96) on macOS, holds titlebar + scrolling page.
struct MainCanvas: View {
    var hasWallpaper = false
    @State private var router = Router.shared
    @State private var boot = BootState.shared

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(hasWallpaper ? 0.66 : 0.96)
            if boot.ready {
                PageHost(route: router.current)
                    .id(router.generation)
                    .transition(.pageBlurEnter)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Titlebar()
        }
        .clipped()
    }
}

/// `@keyframes pageBlurEnter`: opacity 0→1, blur 14→0, y 10→0, scale .992→1, 0.52s.
struct PageBlurModifier: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .blur(radius: active ? 14 : 0)
            .offset(y: active ? 10 : 0)
            .scaleEffect(active ? 0.992 : 1)
    }
}

extension AnyTransition {
    static var pageBlurEnter: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: PageBlurModifier(active: true), identity: PageBlurModifier(active: false))
                .animation(Theme.ease(0.52)),
            removal: .identity
        )
    }
}

/// Global hotkeys from AppShell (only when no text field has focus).
struct KeyboardShortcuts: NSViewRepresentable {
    @Binding var queueOpen: Bool
    @Binding var lyricsOpen: Bool

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            context.coordinator.handle(event) ? nil : event
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let m = coordinator.monitor { NSEvent.removeMonitor(m) }
    }

    @MainActor
    final class Coordinator {
        var parent: KeyboardShortcuts
        var monitor: Any?
        private var holdKey: UInt16?
        private var holdCount = 0
        private var lastAt = Date.distantPast

        init(parent: KeyboardShortcuts) { self.parent = parent }

        func handle(_ e: NSEvent) -> Bool {
            let cmd = e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control)
            let inInput = e.window?.firstResponder is NSTextView
            // ⌘/ — keybindings dialog (always)
            if cmd, e.keyCode == 44 {
                KeybindingsDialog.toggle()
                return true
            }
            // ⌘K — focus the header search (always)
            if cmd, e.keyCode == 40 {
                NotificationCenter.default.post(name: .focusSearch, object: nil)
                return true
            }
            // F11 — fullscreen (always)
            if e.keyCode == 103, !e.isARepeat {
                e.window?.toggleFullScreen(nil)
                return true
            }
            // / — focus search (not in input)
            if e.keyCode == 44, !inInput, !cmd {
                NotificationCenter.default.post(name: .focusSearch, object: nil)
                return true
            }
            if e.keyCode == 53 { // Esc
                if KeybindingsDialog.isOpen { ModalCenter.shared.dismiss(KeybindingsDialog.id); return true }
                if ModalCenter.shared.dismissTop() { return true }
                if ShellPopover.shared.activeID != nil { ShellPopover.shared.close(); return true }
                if inInput { return false }
                if parent.lyricsOpen { parent.lyricsOpen = false; return true }
                if parent.queueOpen { parent.queueOpen = false; return true }
                return false
            }
            if inInput { return false }
            if cmd { return false }
            let player = PlayerStore.shared
            switch e.keyCode {
            case 49: player.togglePlay(); return true // space
            case 124: player.seek(min(PlaybackClock.shared.time + 5, PlaybackClock.shared.duration)); return true
            case 123: player.seek(max(PlaybackClock.shared.time - 5, 0)); return true
            case 126, 125:
                let now = Date()
                let same = e.isARepeat && holdKey == e.keyCode && now.timeIntervalSince(lastAt) < 0.25
                holdCount = same ? holdCount + 1 : 0
                holdKey = e.keyCode
                lastAt = now
                let step: Double = holdCount < 4 ? 1 : holdCount < 10 ? 2 : holdCount < 18 ? 4 : 8
                player.setVolume(player.volume + (e.keyCode == 126 ? step : -step))
                return true
            default: break
            }
            // physical keys (e.code), so non-Latin layouts work like React
            switch e.keyCode {
            case 46: player.toggleMute()        // KeyM
            case 45: player.next()              // KeyN
            case 35: player.handlePrev()        // KeyP
            case 1: player.toggleShuffle()      // KeyS
            case 15: player.toggleRepeat()      // KeyR
            case 11: player.cycleAbPoint(PlaybackClock.shared.time) // KeyB
            case 37: parent.lyricsOpen.toggle() // KeyL
            case 12: parent.queueOpen.toggle()  // KeyQ
            case 33: SettingsStore.shared.sidebarCollapsed.toggle() // BracketLeft
            default: return false
            }
            return true
        }
    }
}

extension Notification.Name {
    static let focusSearch = Notification.Name("sc.focusSearch")
}
