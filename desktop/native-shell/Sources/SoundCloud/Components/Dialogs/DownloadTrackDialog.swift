import AppKit
import SwiftUI

/// `components/music/DownloadTrackModal.tsx` — format, speed/pitch and EQ
/// toggles, then `track_export` through a save panel.
enum DownloadTrackDialog {
    static let id = "download-track"

    @MainActor
    static func present(track: Track) {
        let state = DownloadTrackState()
        ModalCenter.shared.present(
            id: id,
            chrome: .modal(size: .sm, showClose: true),
            canClose: { !state.exporting }
        ) {
            DownloadTrackBody(track: track, state: state)
        }
    }
}

@MainActor
@Observable
final class DownloadTrackState {
    var exporting = false
}

private struct DownloadTrackBody: View {
    let track: Track
    let state: DownloadTrackState
    @State private var player = PlayerStore.shared
    @State private var settings = SettingsStore.shared
    @State private var format: String = UserDefaults.standard.string(forKey: "sc-download-format") == "mp3" ? "mp3" : "m4a"
    @State private var applySpeed = false
    @State private var applyEq = false
    @State private var cropCoverSquare = false
    @Environment(\.accent) private var accent
    @Environment(\.modalDismiss) private var dismiss

    private var isRu: Bool { Localizer.shared.language.hasPrefix("ru") }
    private var effectiveRate: Double { player.effectiveRate }
    private var hasSpeedOrPitch: Bool { abs(effectiveRate - 1) > 0.005 }
    private var hasActiveEq: Bool { settings.eqEnabled && settings.eqGains.contains { abs($0) > 0.05 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isRu ? "Скачать трек" : L("track.download"))
                .font(.ui(17, .bold))
                .tracking(-0.43)
                .foregroundStyle(.white)
            Text("\(track.artistName) — \(track.title)")
                .font(.ui(12.5))
                .foregroundStyle(Theme.white(0.5))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.top, 4)
                .padding(.trailing, 32)

            VStack(spacing: 12) {
                // Format selector
                HStack(spacing: 12) {
                    Text(isRu ? "Формат файла" : "Format")
                        .font(.ui(13, .medium))
                        .foregroundStyle(Theme.white(0.85))
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        ForEach(["m4a", "mp3"], id: \.self) { fmt in
                            FormatChip(label: fmt, active: format == fmt) {
                                format = fmt
                                UserDefaults.standard.set(fmt, forKey: "sc-download-format")
                            }
                        }
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.08)))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(0.03)))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.08)))

                ToggleRow(
                    title: isRu ? "Применить замедление и питч" : "Apply speed & pitch",
                    subtitle: player.playbackRate != 1 || abs(player.pitchSemitones) > 0.05 || settings.audioEffect != "off"
                        ? speedSummary : (isRu ? "1.0x · без изменений" : "1.0x · normal"),
                    on: applySpeed
                ) { applySpeed.toggle() }

                ToggleRow(
                    title: isRu ? "Применить эквалайзер" : "Apply equalizer",
                    subtitle: eqSummary,
                    on: applyEq
                ) { applyEq.toggle() }

                ToggleRow(
                    title: isRu ? "Обрезать обложку в квадрат 1:1" : "Crop cover to 1:1 square",
                    subtitle: isRu ? "Убирает чёрные полосы у превью YouTube" : "Removes letterboxing on YouTube thumbnails",
                    on: cropCoverSquare
                ) { cropCoverSquare.toggle() }
            }
            .padding(.top, 20)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                GhostButton(label: L("common.cancel", fallback: isRu ? "Отмена" : "Cancel")) {
                    dismiss()
                }
                .disabled(state.exporting)
                .opacity(state.exporting ? 0.4 : 1)
                Button { Task { await download() } } label: {
                    HStack(spacing: 8) {
                        if state.exporting {
                            ProgressView().controlSize(.mini).tint(accent.contrastText)
                        } else {
                            Icon("Download", size: 14)
                        }
                        Text(isRu ? "Скачать" : L("track.download"))
                    }
                    .font(.ui(13, .semibold))
                    .foregroundStyle(accent.contrastText)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(accent))
                    .contentShape(Rectangle())
                }
                .buttonStyle(HoverOpacity())
                .disabled(state.exporting)
                .opacity(state.exporting ? 0.6 : 1)
            }
            .padding(.top, 24)
        }
        .padding(24)
        .onAppear {
            applySpeed = hasSpeedOrPitch
            applyEq = hasActiveEq
            cropCoverSquare = track.urn.hasPrefix(SearchTrackFactory.ytPrefix)
        }
    }

    private var speedSummary: String {
        var r = String(format: "%.2f", effectiveRate)
        while r.hasSuffix("0") { r.removeLast() }
        if r.hasSuffix(".") { r.removeLast() }
        var parts = ["\(r)x"]
        if player.pitchControlMode == "manual" && abs(player.pitchSemitones) > 0.05 {
            parts.append("\(player.pitchSemitones > 0 ? "+" : "")\(String(format: "%.1f", player.pitchSemitones)) st")
        }
        if settings.audioEffect != "off" { parts.append(settings.audioEffect) }
        if !hasSpeedOrPitch { parts.append(isRu ? "без изменений" : "normal") }
        return parts.joined(separator: " · ")
    }

    private var eqSummary: String {
        if !settings.eqEnabled { return isRu ? "выключен" : "off" }
        if let p = EQ.presets.first(where: { $0.id == settings.eqPreset }) { return isRu ? p.labelRu : p.label }
        return isRu ? "Пользовательский" : "Custom"
    }

    private func download() async {
        guard !state.exporting else { return }
        let ext = format == "mp3" ? "mp3" : "m4a"
        let artist = track.artistName.isEmpty ? "Unknown" : track.artistName
        let filename = "\(artist) - \(track.title).\(ext)"
            .replacingOccurrences(of: #"[<>:"/\\|?*]"#, with: "_", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.allowedContentTypes = []
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return }

        state.exporting = true
        defer { state.exporting = false }
        if track.urn.hasPrefix(SearchTrackFactory.ytPrefix) {
            let ytId = String(track.urn.dropFirst(SearchTrackFactory.ytPrefix.count))
            do {
                _ = try await CoreBridge.shared.invokeRaw("yt_ensure_audio", ["id": ytId])
            } catch {
                Toasts.shared.error(String(describing: error))
                return
            }
        }
        let hq = settings.highQualityStreaming
        var options: [String: Any] = ["format": ext, "cropCoverSquare": cropCoverSquare]
        if applySpeed && hasSpeedOrPitch { options["speed"] = effectiveRate }
        if applyEq && hasActiveEq { options["eqGains"] = settings.eqGains }
        let request: [String: Any] = [
            "urn": track.urn,
            "urls": [API.shared.streamURL(urn: track.urn, hq: hq)],
            "downloadUrls": [API.shared.downloadURL(urn: track.urn)],
            "storageUrls": [String](),
            "sessionId": "sc-session",
            "hq": hq,
            "durationMs": track.duration,
        ]
        do {
            _ = try await CoreBridge.shared.invokeRaw("track_export", [
                "request": request,
                "destPath": dest.path,
                "coverUrl": track.artworkUrl.map { $0.replacingOccurrences(of: "-large", with: "-t500x500") } as Any? ?? NSNull(),
                "options": options,
            ])
            Toasts.shared.success(L("track.downloaded"))
            state.exporting = false
            ModalCenter.shared.dismiss(DownloadTrackDialog.id, force: true)
        } catch {
            Toasts.shared.error(String(describing: error))
        }
    }
}

private struct FormatChip: View {
    let label: String
    let active: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label.uppercased())
                .font(.ui(12, .semibold))
                .foregroundStyle(active ? .white : hover ? Theme.white(0.85) : Theme.white(0.5))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? Theme.white(0.15) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct ToggleRow: View {
    let title: String
    let subtitle: String
    let on: Bool
    let action: () -> Void
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.ui(13, .medium)).foregroundStyle(Theme.white(0.85))
                    Text(subtitle).font(.ui(11.5)).foregroundStyle(Theme.white(0.45)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Icon("Check", size: 13, strokeWidth: 2.5)
                    .foregroundStyle(on ? accent.contrastText : .clear)
                    .frame(width: 20, height: 20)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? accent : Theme.white(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(on ? accent : Theme.white(0.2)))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.white(hover ? 0.05 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// `h-9 px-3.5 rounded-[var(--radius-ui)] text-[13px] font-medium text-white/60 hover:text-white hover:bg-white/[0.07]`
private struct GhostButton: View {
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ui(13, .medium))
                .foregroundStyle(hover ? .white : Theme.white(0.6))
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.white(0.07) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// `hover:opacity-90`
struct HoverOpacity: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { HoverOpacityBody(configuration: configuration) }
    private struct HoverOpacityBody: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            configuration.label.opacity(hover ? 0.9 : 1).onHover { hover = $0 }
        }
    }
}

extension Color {
    /// `--color-accent-contrast` — black on light accents, white on dark ones.
    var contrastText: Color {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        let l = 0.299 * ns.redComponent + 0.587 * ns.greenComponent + 0.114 * ns.blueComponent
        return l * 255 > 160 ? .black : .white
    }
}
