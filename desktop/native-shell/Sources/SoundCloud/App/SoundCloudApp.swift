import AppKit
import SwiftUI

@main
struct SoundCloudApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .frame(minWidth: 800, minHeight: 470)
                .preferredColorScheme(.dark)
                .background(WindowConfigurator())
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(L("player.playback", fallback: "Playback")) {
                Button(L("kb.nextTrack")) { PlayerStore.shared.next() }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                Button(L("kb.prevTrack")) { PlayerStore.shared.handlePrev() }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Packaging smoke test (bundle.sh): resources must load from the .app.
        if ProcessInfo.processInfo.environment["SC_SELFTEST"] != nil {
            let ok = AppResources.packaged != nil && L("nav.home") != "nav.home"
            print(ok ? "selftest ok" : "selftest FAILED: resource bundle not found in app")
            exit(ok ? 0 : 2)
        }
        NSApp.appearance = NSAppearance(named: .darkAqua)
        if AppBoot.headless {
            // Dev: core + debug RPC only (design reference), no window/dock/tray.
            NSApp.setActivationPolicy(.prohibited)
        } else if ProcessInfo.processInfo.environment["SC_SNAPSHOT_DIR"] == nil {
            ensureSingleInstance()
        }
        MainActor.assumeIsolated {
            WebviewHost.shared.install()
        }
        CoreBridge.shared.start()
        if !AppBoot.headless {
            SpatialAudioOutput.shared.start()
        }
    }

    /// One process per data dir: a second launch focuses the running copy and
    /// exits (like `tauri-plugin-single-instance`). The native build ships under
    /// the Tauri bundle id, so the old WebView app counts as the same app.
    private func ensureSingleInstance() {
        let me = NSRunningApplication.current
        guard let id = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != me.processIdentifier }
        if let other = others.first {
            other.activate()
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppBoot.headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.windows.forEach { $0.orderOut(nil) } }
        }
        Task { @MainActor in
            await AppBoot.run()
        }
    }

    // Closing the window hides it (like the Tauri shell); Dock click restores.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil) }
        return true
    }
}

@MainActor
enum AppBoot {
    private(set) static var ready = false
    nonisolated static let headless = ProcessInfo.processInfo.environment["SC_HEADLESS"] != nil

    static func run() async {
        do {
            try await API.shared.configure()
        } catch {
            NSLog("[boot] server ports failed: \(error)")
        }
        PlayerStore.shared.attach()
        if !headless {
            TrayController.shared.install()
            DiscordPresence.shared.start()
        }
        applyTouchBar()
        await AuthStore.shared.bootstrap()
        Router.shared.reset(.fromStartup(SettingsStore.shared.startupPage))
        ready = true
        BootState.shared.ready = true
        DebugSnapshots.runIfRequested()
    }
}

/// `lib/touchbar.ts` boot sync: enabled flag + mode/elements from sc-settings.json.
@MainActor
func applyTouchBar() {
    let f = PersistFile("sc-settings.json")
    CoreBridge.shared.send("touchbar_set_enabled", ["enabled": f.bool("touchBar") ?? true])
    let elements = (f["touchBarElements"] as? [[String: Any]] ?? [])
        .filter { ($0["enabled"] as? Bool) ?? false }
        .compactMap { $0["id"] as? String }
    CoreBridge.shared.send("touchbar_set_config", ["config": [
        "mode": f.string("touchBarMode") ?? "overall",
        "elements": elements.isEmpty ? ["cover", "info", "lyrics", "next"] : elements,
        "lyricsAlways": f.bool("touchBarLyricsAlways") ?? true,
    ]])
}

@MainActor
@Observable
final class BootState {
    static let shared = BootState()
    var ready = false
}

/// Window chrome like `macos_glass.rs`: transparent titlebar over full-size
/// content, native traffic lights, clear background so the sidebar's
/// behind-window vibrancy shows through. Close button hides instead of quits.
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.styleMask.insert(.fullSizeContentView)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = true
            w.isMovableByWindowBackground = false
            w.delegate = context.coordinator
            w.setFrameAutosaveName("SoundCloudMain")
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, NSWindowDelegate {
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            sender.orderOut(nil)
            return false
        }
    }
}
