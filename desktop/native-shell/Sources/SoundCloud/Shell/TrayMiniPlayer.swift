import AppKit
import SwiftUI

/// Menu-bar tray (`app/tray.rs` + `tray/MiniPlayer.tsx`): left click toggles a
/// floating mini-player popover (384×248, transparent window), right click
/// shows Show / Mini player / Play·Pause / Previous / Next / Quit.
@MainActor
final class TrayController: NSObject, NSMenuDelegate {
    static let shared = TrayController()

    private var item: NSStatusItem?
    private var panel: NSPanel?
    private var pinned = false
    private var outsideMonitor: Any?

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let icon = NSApp.applicationIconImage.copy() as? NSImage ?? NSImage()
            icon.size = NSSize(width: 18, height: 18)
            button.image = icon
            button.toolTip = "SoundCloud"
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.item = item
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            toggle(pin: false)
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: "")
            mi.target = self
            menu.addItem(mi)
        }
        add("Show", #selector(showMain))
        add("Mini player", #selector(showMini))
        add("Play / Pause", #selector(playPause))
        add("Previous", #selector(prev))
        add("Next", #selector(next))
        add("Quit", #selector(quit))
        item?.menu = menu
        item?.button?.performClick(nil)
        item?.menu = nil
    }

    @objc func showMain() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.frame.width > 600 }?.makeKeyAndOrderFront(nil)
    }
    @objc private func showMini() { toggle(pin: true, forceOpen: true) }
    @objc private func playPause() { PlayerStore.shared.togglePlay() }
    @objc private func prev() { PlayerStore.shared.handlePrev() }
    @objc private func next() { PlayerStore.shared.next() }
    @objc private func quit() { NSApp.terminate(nil) }

    func toggle(pin: Bool, forceOpen: Bool = false) {
        if let panel, panel.isVisible, !forceOpen {
            hide()
            return
        }
        pinned = pin
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if let button = item?.button, let win = button.window {
            let r = win.convertToScreen(button.frame)
            let x = min(max(r.midX - 192, 8), (win.screen?.frame.maxX ?? r.midX + 200) - 392)
            panel.setFrameOrigin(NSPoint(x: x, y: r.minY - 248 - 4))
        }
        panel.contentView = NSHostingView(rootView: MiniPlayer(onClose: { [weak self] in self?.hide() })
            .environment(\.accent, SettingsStore.shared.accent)
            .preferredColorScheme(.dark))
        panel.orderFrontRegardless()
        panel.makeKey()
        if !pinned {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.hide() }
            }
        }
    }

    func hide() {
        panel?.orderOut(nil)
        if let m = outsideMonitor { NSEvent.removeMonitor(m) }
        outsideMonitor = nil
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 384, height: 248),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = true
        return p
    }
}

/// `tray/MiniPlayer.tsx` + `tray.css`.
struct MiniPlayer: View {
    let onClose: () -> Void
    @State private var player = PlayerStore.shared
    @State private var clock = PlaybackClock.shared
    @State private var likes = LikesStore.shared
    @State private var dislikes = DislikesStore.shared
    @State private var appeared = false
    @Environment(\.accent) private var accent

    var body: some View {
        let track = player.currentTrack
        ZStack {
            if let art = track?.displayArtwork, SettingsStore.shared.perfMode != "light" {
                ArtworkImage(art, size: "t500x500")
                    .scaleEffect(1.3)
                    .blur(radius: 36)
                    .saturation(1.5)
                    .opacity(0.24)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            GlassSurface(shape: RoundedRectangle(cornerRadius: 24, style: .continuous),
                         tint: .rgb(23, 23, 25, 0.84), border: Theme.white(0.14))

            VStack(spacing: 9) {
                HStack(spacing: 12) {
                    Group {
                        if let track { PillArt(track: track) } else {
                            RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [accent, Color(hex: "#3a2bd0")!], startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                    }
                    .frame(width: 48, height: 48)
                    .scaleEffect(48 / 40)
                    .onTapGesture { TrayController.shared.showMain() }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track?.title ?? L("player.notPlaying"))
                            .font(.ui(13.5, .semibold)).foregroundStyle(Theme.white(0.96)).lineLimit(1)
                        if let a = track?.artistName {
                            Text(a).font(.ui(11.5, .medium)).foregroundStyle(Theme.white(0.5)).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    TrayIconButton(icon: "Maximize2", size: 15) { TrayController.shared.showMain() }
                    TrayIconButton(icon: "X", size: 16, action: onClose)
                }

                VStack(spacing: 3) {
                    TrayScrubber()
                    HStack {
                        Text(formatTime(clock.time))
                        Spacer()
                        Text(formatTime(clock.duration))
                    }
                    .font(.ui(10.5, .medium)).monospacedDigit().foregroundStyle(Theme.white(0.4))
                }

                HStack(spacing: 6) {
                    TrayIconButton(icon: "Shuffle", size: 16, active: player.shuffle) { player.toggleShuffle() }
                    TrayIconButton(icon: "SkipBack", size: 19) { player.handlePrev() }
                    Button { player.togglePlay() } label: {
                        Icon(player.isPlaying ? "Pause" : "Play", size: 20, fillAndStroke: true)
                            .frame(width: 44, height: 44)
                            .foregroundStyle(.white)
                            .contentShape(Circle())
                    }
                    .buttonStyle(HoverCircle(opacity: 0.11))
                    .padding(.horizontal, 4)
                    TrayIconButton(icon: "SkipForward", size: 19) { player.next() }
                    TrayIconButton(icon: player.repeatMode == .one ? "Repeat1" : "Repeat", size: 16, active: player.repeatMode != .off) {
                        player.toggleRepeat()
                    }
                }

                HStack(spacing: 4) {
                    let liked = track.map { likes.isLiked($0.urn) } ?? false
                    let disliked = track.map { dislikes.isDisliked($0.urn) } ?? false
                    TrayIconButton(icon: "Heart", size: 16, active: liked, filled: liked) {
                        if let track { likes.toggle(track) }
                    }
                    TrayIconButton(icon: "ThumbsDown", size: 16, tint: disliked ? Color(hex: "#fb7185") : nil, filled: disliked) {
                        if let track {
                            dislikes.toggle(track)
                            if !disliked { player.next() }
                        }
                    }
                    VolumeSlider().padding(.leading, 4)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
        }
        .shadow(color: .black.opacity(0.82), radius: 30, y: 26)
        .shadow(color: accent.glow(), radius: 30)
        .padding(14)
        .frame(width: 384, height: 248)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 10)
        .scaleEffect(appeared ? 1 : 0.97)
        .onAppear { withAnimation(Theme.ease(0.42)) { appeared = true } }
    }
}

private struct TrayIconButton: View {
    let icon: String
    var size: CGFloat = 16
    var active = false
    var tint: Color?
    var filled = false
    let action: () -> Void
    @Environment(\.accent) private var accent
    @State private var hover = false

    init(icon: String, size: CGFloat = 16, active: Bool = false, tint: Color? = nil, filled: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.size = size
        self.active = active
        self.tint = tint
        self.filled = filled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Icon(icon, size: size, fillAndStroke: filled)
                .frame(width: 34, height: 34)
                .foregroundStyle(tint ?? (active ? accent : hover ? .white : Theme.white(0.55)))
                .background(Circle().fill(hover ? Theme.white(0.08) : .clear))
                .offset(y: hover ? -1 : 0)
                .contentShape(Circle())
        }
        .buttonStyle(PressScale(scale: 0.9))
        .onHover { h in withAnimation(Theme.ease(0.18)) { hover = h } }
    }
}

private struct TrayScrubber: View {
    @State private var clock = PlaybackClock.shared
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        GeometryReader { g in
            let pct = clock.duration > 0 ? min(1, clock.time / clock.duration) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.white(0.1)).frame(height: hover ? 5 : 3)
                Capsule().fill(accent).frame(width: g.size.width * pct, height: hover ? 5 : 3)
                    .shadow(color: accent.glow(), radius: 5)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                PlayerStore.shared.seek(min(1, max(0, v.location.x / g.size.width)) * clock.duration)
            })
            .onHover { h in withAnimation(Theme.ease(0.15)) { hover = h } }
        }
        .frame(height: 14)
    }
}
