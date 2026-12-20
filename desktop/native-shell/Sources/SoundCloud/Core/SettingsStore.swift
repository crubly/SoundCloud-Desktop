import Foundation
import Observation
import SwiftUI

struct BarElements: Codable, Equatable {
    var playback = true
    var tuning = true
    var eq = false
    var lyrics = true
    var queue = true
    var volume = true
    var cluster = true
    var timeline = true
}

/// `TouchBarElementState` in `stores/settings.ts`.
struct TouchBarElementState: Codable, Hashable {
    var id: String
    var enabled: Bool
}

struct PinnedPlaylist: Codable, Hashable {
    var urn: String
    var title: String
    var artworkUrl: String?
}

/// Mirror of `stores/settings.ts`, persisted to the same `sc-settings.json`.
@Observable
final class SettingsStore {
    static let shared = SettingsStore()
    @ObservationIgnored private let file = PersistFile("sc-settings.json")

    var accentHex: String { didSet { file["accentColor"] = accentHex } }
    var language: String {
        didSet {
            file["language"] = language
            Localizer.shared.setLanguage(language)
        }
    }
    var sidebarCollapsed: Bool { didSet { file["sidebarCollapsed"] = sidebarCollapsed } }
    var perfMode: String { didSet { file["perfMode"] = perfMode } }
    var barElements: BarElements { didSet { file.encode("barElements", barElements) } }
    var eqEnabled: Bool { didSet { file["eqEnabled"] = eqEnabled } }
    var eqGains: [Double] { didSet { file["eqGains"] = eqGains } }
    var eqPreset: String { didSet { file["eqPreset"] = eqPreset } }
    var normalizeVolume: Bool { didSet { file["normalizeVolume"] = normalizeVolume } }
    var highQualityStreaming: Bool { didSet { file["highQualityStreaming"] = highQualityStreaming } }
    var pinnedPlaylists: [PinnedPlaylist] { didSet { file.encode("pinnedPlaylists", pinnedPlaylists) } }
    var audioCacheLimitMB: Double { didSet { file["audioCacheLimitMB"] = audioCacheLimitMB } }
    var startupPage: String { didSet { file["startupPage"] = startupPage } }
    var stereoWidth: Double { didSet { file["stereoWidth"] = stereoWidth } }
    var discordRpcEnabled: Bool { didSet { file["discordRpcEnabled"] = discordRpcEnabled } }

    // MARK: Settings page fields (same JSON keys as stores/settings.ts)
    static let defaultTouchBarElements: [TouchBarElementState] =
        ["cover", "info", "lyrics", "prev", "play", "next"].map { TouchBarElementState(id: $0, enabled: true) }

    var themePreset: String { didSet { file["themePreset"] = themePreset } }
    var bgPrimary: String { didSet { file["bgPrimary"] = bgPrimary } }
    var backgroundImage: String { didSet { file["backgroundImage"] = backgroundImage } }
    var backgroundOpacity: Double { didSet { file["backgroundOpacity"] = backgroundOpacity } }
    var backgroundDim: Double { didSet { file["backgroundDim"] = backgroundDim } }
    var backgroundBlur: Double { didSet { file["backgroundBlur"] = backgroundBlur } }
    var glassBlur: Double { didSet { file["glassBlur"] = glassBlur } }
    var floatingComments: Bool { didSet { file["floatingComments"] = floatingComments } }
    var lyricsVisualizer: Bool { didSet { file["lyricsVisualizer"] = lyricsVisualizer } }
    var fullscreenHideTuning: Bool { didSet { file["fullscreenHideTuning"] = fullscreenHideTuning } }
    var audioEffect: String { didSet { file["audioEffect"] = audioEffect } }
    var bypassWhitelist: Bool { didSet { file["bypassWhitelist"] = bypassWhitelist } }
    var discordRpcMode: String { didSet { file["discordRpcMode"] = discordRpcMode } }
    var discordRpcShowButton: Bool { didSet { file["discordRpcShowButton"] = discordRpcShowButton } }
    var discordRpcButtonText: String { didSet { file["discordRpcButtonText"] = discordRpcButtonText } }
    var discordRpcYouTubeButtonText: String {
        didSet { file["discordRpcYouTubeButtonText"] = discordRpcYouTubeButtonText }
    }
    var discordRpcHidePaused: Bool { didSet { file["discordRpcHidePaused"] = discordRpcHidePaused } }
    var touchBar: Bool { didSet { file["touchBar"] = touchBar } }
    var touchBarMode: String { didSet { file["touchBarMode"] = touchBarMode } }
    var touchBarElements: [TouchBarElementState] { didSet { file.encode("touchBarElements", touchBarElements) } }
    var touchBarLyricsAlways: Bool { didSet { file["touchBarLyricsAlways"] = touchBarLyricsAlways } }

    init() {
        let f = file
        accentHex = f.string("accentColor") ?? "#ff5500"
        language = f.string("language") ?? Locale.preferredLanguages.first ?? "en"
        sidebarCollapsed = f.bool("sidebarCollapsed") ?? false
        perfMode = f.string("perfMode") ?? "beauty"
        barElements = f.decode("barElements", as: BarElements.self) ?? BarElements()
        eqEnabled = f.bool("eqEnabled") ?? false
        eqGains = f.decode("eqGains", as: [Double].self) ?? Array(repeating: 0, count: 10)
        eqPreset = f.string("eqPreset") ?? "flat"
        normalizeVolume = f.bool("normalizeVolume") ?? true
        highQualityStreaming = f.bool("highQualityStreaming") ?? true
        pinnedPlaylists = f.decode("pinnedPlaylists", as: [PinnedPlaylist].self) ?? []
        audioCacheLimitMB = f.double("audioCacheLimitMB") ?? 1024
        startupPage = f.string("startupPage") ?? "home"
        stereoWidth = f.double("stereoWidth") ?? 1
        discordRpcEnabled = f.bool("discordRpcEnabled") ?? false
        themePreset = f.string("themePreset") ?? "soundcloud"
        bgPrimary = f.string("bgPrimary") ?? "#000000"
        backgroundImage = f.string("backgroundImage") ?? ""
        backgroundOpacity = f.double("backgroundOpacity") ?? 0.15
        backgroundDim = f.double("backgroundDim") ?? 0
        backgroundBlur = f.double("backgroundBlur") ?? 0
        glassBlur = f.double("glassBlur") ?? 40
        floatingComments = f.bool("floatingComments") ?? true
        lyricsVisualizer = f.bool("lyricsVisualizer") ?? false
        fullscreenHideTuning = f.bool("fullscreenHideTuning") ?? true
        audioEffect = f.string("audioEffect") ?? "off"
        bypassWhitelist = f.bool("bypassWhitelist") ?? false
        discordRpcMode = f.string("discordRpcMode") ?? "track"
        discordRpcShowButton = f.bool("discordRpcShowButton") ?? true
        discordRpcButtonText = f.string("discordRpcButtonText") ?? ""
        discordRpcYouTubeButtonText = f.string("discordRpcYouTubeButtonText") ?? "Listen on YouTube"
        discordRpcHidePaused = f.bool("discordRpcHidePaused") ?? true
        touchBar = f.bool("touchBar") ?? true
        touchBarMode = f.string("touchBarMode") ?? "always"
        let tbIds = Set(Self.defaultTouchBarElements.map(\.id))
        let tb = (f.decode("touchBarElements", as: [TouchBarElementState].self) ?? []).filter { tbIds.contains($0.id) }
        touchBarElements = tb.isEmpty ? Self.defaultTouchBarElements : tb
        touchBarLyricsAlways = f.bool("touchBarLyricsAlways") ?? true
        Localizer.shared.setLanguage(language)
    }

    var accent: Color { Color(hex: accentHex) ?? Theme.defaultAccent }

    /// `setThemePreset` — presets also set accent + bg.
    func applyThemePreset(_ id: String, accent: String?, bg: String?) {
        themePreset = id
        if let accent { accentHex = accent }
        if let bg { bgPrimary = bg }
    }

    /// `setAccentColor` — a manual accent switches to the custom preset.
    func setCustomAccent(_ hex: String) {
        accentHex = hex
        themePreset = "custom"
    }

    /// `resetTheme`
    func resetTheme() {
        accentHex = "#ff5500"
        bgPrimary = "#000000"
        themePreset = "soundcloud"
        backgroundImage = ""
        backgroundOpacity = 0.15
        backgroundDim = 0
        backgroundBlur = 0
        glassBlur = 40
    }

    func cycleLanguage() {
        language = language == "ru" ? "pl" : language == "pl" ? "en" : "ru"
    }
}
