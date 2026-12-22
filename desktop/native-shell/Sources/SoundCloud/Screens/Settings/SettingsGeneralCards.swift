import AppKit
import Observation
import SwiftUI

// General category: AccountCard, LanguageCard, StartupCard, UpdatesCard.

// MARK: Account

/// `cards/AccountCard.tsx`
struct SettingsAccountCard: View {
    @State private var auth = AuthStore.shared
    @State private var browserNonce: String?
    @State private var importOpen = false
    @State private var cookieInput = ""
    @State private var refreshTokenInput = ""
    @State private var importing = false
    @State private var exportFormat = "netscape"
    @Environment(\.accent) private var accent

    var body: some View {
        SettingsCard(title: L("settings.account"), icon: "User") {
            VStack(alignment: .leading, spacing: 14) {
                if auth.hasSession {
                    sessionRow
                    exportRow
                } else {
                    signInRow
                }
                if importOpen && !auth.hasSession {
                    importPanel
                }
            }
        }
    }

    // MARK: signed in

    private var sessionRow: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                if let avatar = auth.user?.avatarUrl, !avatar.isEmpty {
                    ArtworkImage(avatar, size: "small")
                        .frame(width: 36, height: 36)
                        .clipShape(Circle())
                } else {
                    Circle().fill(Theme.white(0.08))
                        .frame(width: 36, height: 36)
                        .overlay(Icon("User", size: 16).foregroundStyle(Theme.white(0.6)))
                }
                VStack(alignment: .leading, spacing: 0) {
                    SettingsText(auth.user?.username ?? L("auth.sessionActive", fallback: "SoundCloud Session Active"),
                                 13, .semibold, color: Theme.white(0.9), lineLimit: 1)
                    SettingsText(L("auth.cookieAuthDesc", fallback: "Requests use exported SoundCloud cookies & OAuth token"),
                                 11, color: Theme.white(0.45), lineLimit: 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            SettingsButton(label: L("auth.signOut"), spec: .init(
                font: 12, padH: 14, padV: 6, radius: 14,
                bg: SettingsColors.red500.opacity(0.10), bgHover: SettingsColors.red500.opacity(0.20),
                fg: SettingsColors.red400, border: SettingsColors.red500.opacity(0.15)
            )) {
                Task { await auth.logout() }
            }
            .fixedSize()
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 1))
    }

    private var exportRow: some View {
        let secondary = SettingsButtonStyleSpec(
            font: 12, padH: 14, padV: 8, radius: 14, gap: 6, iconSize: 13,
            bg: Theme.white(0.05), bgHover: Theme.white(0.10),
            fg: Theme.white(0.8), border: Theme.white(0.07)
        )
        return FlowLayout(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(["netscape", "header", "json"], id: \.self) { fmt in
                    let on = exportFormat == fmt
                    SettingsHover(duration: 0.15) { hover in
                        Button { exportFormat = fmt } label: {
                            SettingsText(fmt == "netscape" ? "cookies.txt" : fmt == "header" ? "Header" : "JSON",
                                         11, .medium,
                                         color: on ? .white : Theme.white(hover ? 0.75 : 0.45), lineLimit: 1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(on ? Theme.white(0.12) : .clear))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 1))

            SettingsButton(icon: "ClipboardCopy", label: L("auth.copyCookies", fallback: "Copy Cookies"), spec: secondary) {
                Task { await copyCookies() }
            }
            SettingsButton(icon: "Download", label: L("auth.exportCookies", fallback: "Export Cookies"), spec: secondary) {
                saveCookies()
            }
        }
    }

    // MARK: signed out

    private var signInRow: some View {
        FlowLayout(spacing: 10) {
            SettingsButton(icon: "User", label: L("auth.signInSoundCloud", fallback: "Sign in with SoundCloud"), spec: .init(
                font: 13, padH: 16, padV: 10, radius: 14, bg: accent, fg: .black,
                hoverOpacity: 0.9, disabledOpacity: 0.6, duration: 0.3
            )) {
                auth.login()
            }
            SettingsButton(icon: "KeyRound", label: L("auth.signInBrowser", fallback: "Passkey / Google (Browser)"), spec: .init(
                font: 13, padH: 16, padV: 10, radius: 14,
                bg: Theme.white(0.06), bgHover: Theme.white(0.11), fg: Theme.white(0.85),
                border: Theme.white(0.09), duration: 0.3
            )) {
                Task { await browserSignIn() }
            }
            SettingsButton(label: L("auth.importCookiesBtn", fallback: "Import Cookies"), spec: .init(
                font: 13, padH: 16, padV: 10, radius: 14,
                bg: Theme.white(0.04), bgHover: Theme.white(0.08), fg: Theme.white(0.75),
                border: Theme.white(0.06), duration: 0.3
            )) {
                importOpen.toggle()
            }
        }
    }

    private var importPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if browserNonce != nil {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Icon("Globe", size: 14).foregroundStyle(accent)
                        SettingsText(L("auth.browserStepHint",
                                       fallback: "After signing in on soundcloud.com, copy & run the quick link in the address bar or paste oauth_token below:"),
                                     12, color: Theme.white(0.75), lineLimit: 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    SettingsButton(icon: "ClipboardCopy", label: L("auth.copyQuickLink", fallback: "Copy quick link"), spec: .init(
                        font: 11, padH: 12, padV: 6, radius: 14, gap: 6, iconSize: 12,
                        bg: accent, fg: .black, hoverOpacity: 0.9, duration: 0.15
                    )) {
                        copyBookmarklet()
                    }
                    .fixedSize()
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 1))
            }

            SettingsTextArea(
                text: $cookieInput,
                placeholder: L("auth.importCookiesPlaceholder",
                               fallback: "Paste Cookie header (oauth_token=...), cookies.txt, JSON array, or oauth_token")
            )

            SettingsTextArea(
                text: $refreshTokenInput,
                placeholder: "refresh_token (optional)"
            )

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                SettingsButton(label: L("common.cancel", fallback: "Cancel"), spec: .init(
                    font: 12, weight: .regular, padH: 12, padV: 6, radius: 14,
                    fg: Theme.white(0.5), fgHover: Theme.white(0.8)
                )) {
                    importOpen = false
                }
                .fixedSize()
                SettingsButton(
                    label: importing ? L("common.loading", fallback: "Loading...") : L("auth.applyCookies", fallback: "Apply"),
                    spec: .init(font: 12, padH: 14, padV: 6, radius: 14,
                                bg: Theme.white(0.12), bgHover: Theme.white(0.18), fg: .white),
                    disabled: importing || (cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && refreshTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                ) {
                    Task { await importCookies() }
                }
                .fixedSize()
            }
        }
        .padding(15)
        // `backdrop-blur-xl` sits on the opaque card, so only the tint is visible.
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 1))
    }

    // MARK: actions

    private func browserSignIn() async {
        do {
            let nonce: String = try await CoreBridge.shared.invoke("sc_auth_open_browser_login")
            browserNonce = nonce
            importOpen = true
            Toasts.shared.show(L("auth.browserSignInOpened",
                                 fallback: "Browser opened. Sign in with Passkey or Google, then transfer your session."))
        } catch {
            Toasts.shared.show(error.localizedDescription, error: true)
        }
    }

    private func copyBookmarklet() {
        guard let nonce = browserNonce else { return }
        let base = API.shared.base
        let snippet = "javascript:location.href='\(base)/auth/browser-token?nonce=\(nonce)&t='+encodeURIComponent(document.cookie||'')"
        settingsCopy(snippet)
        Toasts.shared.show(L("auth.bookmarkletCopied",
                             fallback: "Link copied! Paste it into the SoundCloud browser address bar (or bookmark) and press Enter."))
    }

    private func copyCookies() async {
        do {
            let data: String = try await CoreBridge.shared.invoke("sc_auth_export_cookies", ["format": exportFormat])
            settingsCopy(data)
            Toasts.shared.show(L("auth.cookiesCopied", fallback: "SoundCloud cookies copied"))
        } catch {
            Toasts.shared.show(error.localizedDescription, error: true)
        }
    }

    private func saveCookies() {
        let format = exportFormat
        let panel = NSSavePanel()
        panel.nameFieldStringValue = format == "json" ? "soundcloud-cookies.json" : "soundcloud-cookies.txt"
        panel.allowedContentTypes = [format == "json" ? .json : .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                _ = try await CoreBridge.shared.invokeRaw("sc_auth_save_cookies", ["path": url.path, "format": format])
                Toasts.shared.show(L("auth.cookiesSaved", fallback: "SoundCloud cookies saved"))
            } catch {
                Toasts.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private func importCookies() async {
        let main = cookieInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let rt = refreshTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !main.isEmpty || !rt.isEmpty else { return }
        let combined: String
        if rt.isEmpty {
            combined = main
        } else if main.isEmpty {
            combined = "refresh_token=\(rt)"
        } else if main.contains("=") {
            combined = "\(main); refresh_token=\(rt)"
        } else {
            combined = "oauth_token=\(main); refresh_token=\(rt)"
        }
        importing = true
        defer { importing = false }
        do {
            try await auth.importCookies(combined)
            cookieInput = ""
            refreshTokenInput = ""
            importOpen = false
            Toasts.shared.show(L("auth.cookiesImported", fallback: "SoundCloud cookies imported"))
        } catch {
            Toasts.shared.show(error.localizedDescription, error: true)
        }
    }
}

/// `<textarea rows={3}>` — mono 12pt, `bg-black/30`, focus border white/20.
private struct SettingsTextArea: View {
    @Binding var text: String
    let placeholder: String
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.white(0.3))
                    .lineSpacing(3.6)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8 + 1.8)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.white(0.85))
                .lineSpacing(3.6)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($focused)
                .padding(.horizontal, 12 - 5) // NSTextView line fragment padding
                .padding(.vertical, 8)
        }
        .frame(height: 3 * 18 + 18, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.3)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Theme.white(focused ? 0.20 : 0.08), lineWidth: 1))
    }
}

// MARK: Language

/// `cards/LanguageCard.tsx`
struct SettingsLanguageCard: View {
    @State private var localizer = Localizer.shared
    private static let languages = [("en", "English"), ("ru", "Русский"), ("pl", "Polski")]

    var body: some View {
        SettingsCard(title: L("settings.language"), icon: "Globe") {
            FlowLayout(spacing: 8) {
                ForEach(Self.languages, id: \.0) { code, label in
                    let active = localizer.language == code
                    SettingsChoiceButton(label: label, icon: "Globe", active: active, inactiveFg: 0.45) {
                        SettingsStore.shared.language = code
                    }
                }
            }
        }
    }
}

/// Language / audio-device chip: `px-4 py-2.5 rounded-xl text-[13px] font-semibold border`.
struct SettingsChoiceButton: View {
    let label: String
    var icon: String? = nil
    let active: Bool
    var inactiveFg: Double = 0.45
    var disabled = false
    let action: () -> Void

    var body: some View {
        SettingsHover { hover in
            Button(action: action) {
                HStack(spacing: 8) {
                    if let icon { Icon(icon, size: 14, strokeWidth: 1.8) }
                    SettingsText(label, 13, .semibold, color: nil, lineLimit: 1)
                }
                .foregroundStyle(active ? Theme.white(0.9) : Theme.white(hover ? 0.6 : inactiveFg))
                .padding(.horizontal, 17)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? Theme.white(0.10) : Theme.white(hover ? 0.06 : 0.02)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(active ? Theme.white(0.15) : Theme.white(0.05), lineWidth: 1))
                .opacity(disabled ? 0.5 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(disabled)
        }
    }
}

// MARK: Startup

/// `cards/StartupCard.tsx`
struct SettingsStartupCard: View {
    @State private var settings = SettingsStore.shared

    var body: some View {
        SettingsCard(title: L("settings.startup"), desc: L("settings.startupPageDesc"), icon: "Home") {
            SettingsSegmented(
                value: settings.startupPage,
                options: [
                    ("home", L("nav.home")),
                    ("search", L("nav.search")),
                    ("library", L("nav.library")),
                    ("settings", L("nav.settings")),
                ].map { (id: $0.0, label: $0.1) }
            ) { settings.startupPage = $0 }
        }
    }
}

// MARK: Updates

/// `cards/UpdatesCard.tsx`
struct SettingsUpdatesCard: View {
    @State private var updater = ShellUpdater.shared

    private var version: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !v.isEmpty { return v }
        return updater.updateInfo?.currentVersion ?? ""
    }

    var body: some View {
        SettingsCard(
            title: L("settings.updates", fallback: "Updates"),
            desc: version.isEmpty ? nil : "\(L("settings.currentVersion", fallback: "Current version")): v\(version)"
        ) {
            FlowLayout(spacing: 10) {
                SettingsButton(
                    icon: "RefreshCw", spinning: updater.checking,
                    label: L("settings.checkUpdates", fallback: "Check for updates"),
                    spec: .init(font: 13, padH: 16, padV: 10, radius: 14,
                                bg: Theme.white(0.06), bgHover: Theme.white(0.11), fg: Theme.white(0.85),
                                border: Theme.white(0.09), duration: 0.15),
                    disabled: updater.checking || updater.updating
                ) {
                    Task { await updater.check() }
                }
                if let info = updater.updateInfo, info.available {
                    SettingsButton(
                        icon: "Download",
                        label: "\(L("common.update", fallback: "Update")) v\(info.latestVersion)",
                        spec: .init(font: 13, padH: 16, padV: 10, radius: 14,
                                    bg: SettingsColors.blue500.opacity(0.2), bgHover: SettingsColors.blue500.opacity(0.3),
                                    fg: SettingsColors.blue200, border: SettingsColors.blue400.opacity(0.3), duration: 0.15),
                        disabled: updater.updating
                    ) {
                        Task { await updater.startUpdate() }
                    }
                }
            }
        }
    }
}
