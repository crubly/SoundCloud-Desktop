import Foundation
import Observation

/// Port of `lib/discord.ts`: mirrors the current track into Discord Rich
/// Presence when enabled in settings. Driven by `withObservationTracking`.
@MainActor
final class DiscordPresence {
    static let shared = DiscordPresence()
    private var connected = false
    private var lastKey = ""
    private var pushTask: Task<Void, Never>?

    func start() {
        observe()
        // Elapsed drifts with seeks; refresh every 15s while playing.
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated { DiscordPresence.shared.push(force: true) }
        }
    }

    private func observe() {
        withObservationTracking {
            _ = PlayerStore.shared.currentTrack?.urn
            _ = PlayerStore.shared.isPlaying
            _ = SettingsStore.shared.discordRpcEnabled
        } onChange: {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    DiscordPresence.shared.push(force: false)
                    DiscordPresence.shared.observe()
                }
            }
        }
        push(force: false)
    }

    private func push(force: Bool) {
        let settings = SettingsStore.shared
        let player = PlayerStore.shared
        guard settings.discordRpcEnabled else {
            if connected {
                CoreBridge.shared.send("discord_disconnect")
                connected = false
            }
            return
        }
        guard let t = player.currentTrack else {
            if connected { CoreBridge.shared.send("discord_clear_activity") }
            return
        }
        let key = "\(t.urn)|\(player.isPlaying)"
        guard force || key != lastKey else { return }
        lastKey = key
        pushTask?.cancel()
        pushTask = Task {
            if !connected {
                connected = (try? await CoreBridge.shared.invoke("discord_connect", as: Bool.self)) ?? false
                guard connected else { return }
            }
            guard !Task.isCancelled else { return }
            let file = PersistFile("sc-settings.json")
            _ = try? await CoreBridge.shared.invokeRaw("discord_set_activity", ["track": [
                "title": t.title,
                "artist": t.artistName,
                "artwork_url": t.displayArtwork?.replacingOccurrences(of: "-large", with: "-t500x500") as Any? ?? NSNull(),
                "track_url": t.permalinkUrl as Any? ?? NSNull(),
                "duration_secs": Int(PlaybackClock.shared.duration),
                "elapsed_secs": Int(PlaybackClock.shared.time),
                "is_playing": player.isPlaying,
                "mode": file.string("discordRpcMode") ?? "track",
                "show_button": file.bool("discordRpcShowButton") ?? true,
                "button_label": (file.string("discordRpcButtonText").flatMap { $0.isEmpty ? nil : $0 }) as Any? ?? NSNull(),
                "hide_on_pause": file.bool("discordRpcHidePaused") ?? true,
            ]])
        }
    }
}
