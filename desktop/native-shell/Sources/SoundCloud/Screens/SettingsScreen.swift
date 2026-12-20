import SwiftUI

/// Port of `pages/Settings.tsx` + `components/settings/{SettingsFrame,SettingsNav,registry}.tsx`.
struct SettingsScreen: View {
    // Debug hook: SC_SETTINGS_CATEGORY=<id> opens a given category (snapshot parity checks).
    @State private var active: SettingsCategoryID = ProcessInfo.processInfo.environment["SC_SETTINGS_CATEGORY"]
        .flatMap(SettingsCategoryID.init(rawValue:)) ?? .general
    @State private var touchBarSupported = false
    @State private var localizer = Localizer.shared

    private var categories: [SettingsCategoryID] {
        SettingsCategoryID.allCases.filter { $0 != .touchbar || touchBarSupported }
    }

    var body: some View {
        let _ = localizer.language // re-render on language change
        let category = categories.contains(active) ? active : categories[0]

        // SettingsFrame: `relative min-h-full w-full` (flat, no aura).
        // `mx-auto max-w-[1080px] md:flex-row md:gap-8 md:px-8 md:pt-14 pb-32`
        HStack(alignment: .top, spacing: 32) {
            SettingsNav(categories: categories, active: category) { id in active = id }
            VStack(alignment: .leading, spacing: 0) {
                Text(L(category.labelKey))
                    .font(.ui(32, .bold))
                    .tracking(-0.025 * 32)
                    .foregroundStyle(.white)
                    .frame(height: 32)
                    .padding(.bottom, 28)
                VStack(alignment: .leading, spacing: 20) {
                    category.body
                }
                .id(category)
                .modifier(SettingsPageBlurEnter())
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 32)
        .padding(.top, 56)
        .padding(.bottom, 128)
        .frame(maxWidth: 1080, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .task {
            touchBarSupported = (try? await CoreBridge.shared.invoke("touchbar_supported", as: Bool.self)) ?? false
        }
    }
}

// MARK: Registry

enum SettingsCategoryID: String, CaseIterable, Hashable {
    case general, appearance, audio, integrations, storage, touchbar

    var labelKey: String {
        switch self {
        case .general: "settings.catGeneral"
        case .appearance: "settings.catAppearance"
        case .audio: "settings.catAudio"
        case .integrations: "settings.catIntegrations"
        case .storage: "settings.catStorage"
        case .touchbar: "settings.catTouchBar"
        }
    }

    var icon: String {
        switch self {
        case .general: "Globe"
        case .appearance: "Sparkles"
        case .audio: "Headphones"
        case .integrations: "Link"
        case .storage: "Database"
        case .touchbar: "Laptop"
        }
    }

    @ViewBuilder
    var body: some View {
        switch self {
        case .general:
            SettingsAccountCard()
            SettingsLanguageCard()
            SettingsStartupCard()
            SettingsUpdatesCard()
        case .appearance:
            SettingsThemeCard()
            SettingsPerformanceCard()
            SettingsBarCard()
        case .audio:
            SettingsPlaybackCard()
            SettingsEffectsCard()
            SettingsAudioDeviceCard()
        case .integrations:
            SettingsDiscordCard()
        case .storage:
            SettingsSoundForgeCard()
            SettingsCacheCard()
        case .touchbar:
            SettingsTouchBarCard()
        }
    }
}

// MARK: Nav

/// `SettingsNav` — 196pt left rail of h-10 rounded-lg buttons.
struct SettingsNav: View {
    let categories: [SettingsCategoryID]
    let active: SettingsCategoryID
    let onChange: (SettingsCategoryID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(categories, id: \.self) { c in
                let on = c == active
                SettingsHover(duration: 0.15) { hover in
                    Button { onChange(c) } label: {
                        HStack(spacing: 10) {
                            Icon(c.icon, size: 17).frame(width: 20, height: 20)
                            Text(L(c.labelKey))
                                .font(.ui(14, on ? .semibold : .regular))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .foregroundStyle(on || hover ? Color.white : Theme.white(0.65))
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(on ? Theme.white(0.10) : (hover ? Theme.white(0.05) : .clear)))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressScale(scale: 0.98))
                }
            }
        }
        .frame(width: 196, alignment: .topLeading)
    }
}
