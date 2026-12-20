import AppKit
import SwiftUI

// Audio category: PlaybackCard, EffectsCard, AudioDeviceCard.

// MARK: Playback

/// `cards/PlaybackCard.tsx`
struct SettingsPlaybackCard: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        SettingsCard(title: L("settings.playback"), icon: "Headphones") {
            VStack(spacing: 0) {
                SettingsRow(title: L("settings.floatingComments"), desc: L("settings.floatingCommentsDesc"), first: true) {
                    SettingsToggle(checked: settings.floatingComments) { settings.floatingComments.toggle() }
                }
                SettingsDivider(opacity: 0.05)
                SettingsRow(title: L("settings.lyricsVisualizer"), desc: L("settings.lyricsVisualizerDesc")) {
                    SettingsToggle(checked: settings.lyricsVisualizer) {
                        settings.lyricsVisualizer.toggle()
                        // TODO: React gates `audio_set_visualizer` on `lyricsVisualizer && lyricsPanelOpen`;
                        // the native lyrics panel owns that sync.
                    }
                }
                SettingsDivider(opacity: 0.05)
                SettingsRow(title: L("settings.normalizeVolume"), desc: L("settings.normalizeVolumeDesc")) {
                    SettingsToggle(checked: settings.normalizeVolume) {
                        settings.normalizeVolume.toggle()
                        CoreBridge.shared.send("audio_set_normalization", ["enabled": settings.normalizeVolume])
                        // TODO: React also reloads the current track (reloadCurrentTrack) to re-analyse loudness.
                    }
                }
                SettingsDivider(opacity: 0.05)
                SettingsRow(title: L("settings.highQualityStreaming"), desc: L("settings.highQualityStreamingDesc")) {
                    SettingsToggle(checked: settings.highQualityStreaming) { settings.highQualityStreaming.toggle() }
                }
                SettingsDivider(opacity: 0.05)
                SettingsRow(title: L("settings.fullscreenHideTuning"), desc: L("settings.fullscreenHideTuningDesc"), last: true) {
                    SettingsToggle(checked: settings.fullscreenHideTuning) { settings.fullscreenHideTuning.toggle() }
                }
            }
        }
    }
}

// MARK: Effects

/// `cards/EffectsCard.tsx`
struct SettingsEffectsCard: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        SettingsCard(title: L("settings.effects"), icon: "AudioLines") {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        SettingsText(L("settings.effectsAudioEffect"), 13, .medium, color: Theme.white(0.6))
                        SettingsText(L("settings.effectsAudioEffectDesc"), 11, color: Theme.white(0.3))
                    }
                    SettingsSegmented(
                        value: settings.audioEffect,
                        options: [
                            (id: "off", label: L("settings.effectsOff")),
                            (id: "nightcore", label: L("settings.effectsNightcore")),
                            (id: "vaporwave", label: L("settings.effectsVaporwave")),
                        ]
                    ) { effect in
                        settings.audioEffect = effect
                        Self.pushPlaybackRate()
                    }
                }

                SettingsDivider()

                // CSS: the inline range input sits on a 24px line strut, so the track
                // centre lands 28pt under the header and the labels 14pt under it.
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            SettingsText(L("settings.effectsStereoWidth"), 13, .medium, color: Theme.white(0.6))
                            SettingsText(L("settings.effectsStereoWidthDesc"), 11, color: Theme.white(0.3))
                        }
                        Spacer(minLength: 0)
                        SettingsText(String(format: "%.2f×", settings.stereoWidth), 12, color: Theme.white(0.3))
                            .monospacedDigit()
                    }
                    SettingsRangeSlider(value: settings.stereoWidth, min: 0, max: 2, step: 0.05) { w in
                        settings.stereoWidth = w
                        CoreBridge.shared.send("audio_set_stereo", ["width": w])
                    }
                    .padding(.top, 20)
                    HStack {
                        Text(L("settings.effectsMono").uppercased())
                        Spacer(minLength: 0)
                        Text(L("settings.effectsWide").uppercased())
                    }
                    .font(.ui(10, .medium))
                    .tracking(0.05 * 10)
                    .foregroundStyle(Theme.white(0.25))
                    .frame(minHeight: 15)
                    .padding(.top, 6)
                }
            }
        }
    }

    /// `getEffectivePlaybackRate()` — user rate × manual pitch × effect multiplier.
    @MainActor
    static func pushPlaybackRate() {
        var rate = PlayerStore.shared.effectiveRate
        switch SettingsStore.shared.audioEffect {
        case "nightcore": rate *= 1.25
        case "vaporwave": rate *= 0.85
        default: break
        }
        CoreBridge.shared.send("audio_set_playback_rate", ["rate": rate])
    }
}

// MARK: Audio device

private struct SettingsAudioSink: Decodable, Hashable {
    var name: String
    var description: String
    var isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case name, description
        case isDefault = "is_default"
    }
}

/// `cards/AudioDeviceCard.tsx` — hidden until the core reports sinks.
struct SettingsAudioDeviceCard: View {
    @State private var sinks: [SettingsAudioSink] = []
    @State private var switching = false

    var body: some View {
        Group {
            if !sinks.isEmpty {
                SettingsCard(title: L("settings.audioDevice"), icon: "Volume2") {
                    FlowLayout(spacing: 8) {
                        ForEach(sinks, id: \.name) { sink in
                            SettingsChoiceButton(label: sink.description, active: sink.isDefault,
                                                 inactiveFg: 0.4, disabled: switching) {
                                Task { await handleSwitch(sink.name) }
                            }
                        }
                    }
                }
            }
        }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await refresh() }
        }
    }

    private func refresh() async {
        do {
            sinks = try await CoreBridge.shared.invoke("audio_list_devices")
        } catch {
            NSLog("[settings] audio_list_devices failed: \(error.localizedDescription)")
        }
    }

    /// `switchAudioDevice(name, manual: true)`
    private func handleSwitch(_ name: String) async {
        if switching || sinks.first(where: \.isDefault)?.name == name { return }
        switching = true
        defer { switching = false }
        do {
            _ = try await CoreBridge.shared.invokeRaw("audio_set_follow_default_output", ["follow": false])
            _ = try await CoreBridge.shared.invokeRaw("audio_switch_device", ["deviceName": name])
            sinks = sinks.map { var s = $0; s.isDefault = s.name == name; return s }
            Toasts.shared.show(L("settings.audioDeviceSwitched"))
        } catch {
            Toasts.shared.show(error.localizedDescription, error: true)
        }
    }
}
