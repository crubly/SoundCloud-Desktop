import AppKit
import Foundation
import Observation
import SwiftUI

/// Port of `lib/updater.ts` (`useUpdaterStore` + `initUpdater`): checks on
/// launch and then daily; the sidebar shows "Update vX" while one is available,
/// and a sonner info toast with an "Update" action fires once per version.
@MainActor
@Observable
final class ShellUpdater {
    static let shared = ShellUpdater()

    struct Info: Decodable {
        var available: Bool
        var currentVersion: String
        var latestVersion: String
        var downloadUrl: String?
        var assetName: String?
    }

    private(set) var updateInfo: Info?
    private(set) var checking = false
    private(set) var updating = false
    private(set) var stage = "downloading"
    private(set) var percent: Double = 0
    private(set) var error: String?

    @ObservationIgnored private var started = false
    @ObservationIgnored private var notifiedVersion: String?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var progressSub: CoreBridge.Subscription?

    /// `initUpdater()`
    func start() {
        guard !started else { return }
        started = true
        Task { await check() }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { _ in
            Task { @MainActor in await ShellUpdater.shared.check() }
        }
    }

    func check() async {
        guard !checking, !updating else { return }
        checking = true
        defer { checking = false }
        guard let info: Info = try? await CoreBridge.shared.invoke("check_app_update") else { return }
        updateInfo = info
        if info.available, !info.latestVersion.isEmpty, notifiedVersion != info.latestVersion {
            notifiedVersion = info.latestVersion
            Toasts.shared.info("v\(info.latestVersion)", action: .init(label: "Update") {
                Task { await ShellUpdater.shared.startUpdate() }
            })
        }
    }

    /// Snapshot aid (`SC_SNAPSHOT_OVERLAY=update`) — GitHub may rate-limit the real check.
    func debugAvailable(_ version: String) {
        updateInfo = Info(available: true, currentVersion: "0", latestVersion: version, downloadUrl: nil, assetName: nil)
    }

    func startUpdate() async {
        guard let info = updateInfo, info.available, let url = info.downloadUrl,
              let asset = info.assetName, !updating else { return }
        updating = true
        stage = "downloading"
        percent = 0
        error = nil
        progressSub?.cancel()
        progressSub = CoreBridge.shared.on("updater:progress") { data in
            struct P: Decodable { var stage: String; var percent: Double }
            guard let p = try? JSONDecoder().decode(P.self, from: data) else { return }
            MainActor.assumeIsolated {
                ShellUpdater.shared.stage = p.stage
                ShellUpdater.shared.percent = p.percent
            }
        }
        do {
            _ = try await CoreBridge.shared.invokeRaw("install_app_update", ["downloadUrl": url, "assetName": asset])
        } catch {
            updating = false
            self.error = String(describing: error)
            progressSub?.cancel()
            progressSub = nil
        }
    }

    func dismissError() {
        error = nil
    }
}

/// Fullscreen update screen matching `components/ui/UpdateOverlay.tsx`:
/// centered app icon, progress bar + percentage at the bottom.
struct UpdateOverlay: View {
    @State private var updater = ShellUpdater.shared

    var body: some View {
        if updater.updating || updater.error != nil {
            VStack {
                Spacer(minLength: 0)

                VStack(spacing: 20) {
                    if let nsImg = NSApp.applicationIconImage {
                        Image(nsImage: nsImg)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .shadow(color: .black.opacity(0.6), radius: 24, y: 12)
                    }

                    if let err = updater.error {
                        VStack(spacing: 10) {
                            Text(err)
                                .font(.ui(12))
                                .foregroundStyle(Color.rgb(254, 202, 202))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .frame(maxWidth: 420)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.red.opacity(0.12)))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.red.opacity(0.28), lineWidth: 1))

                            Button(L("common.close")) { updater.dismissError() }
                                .buttonStyle(.plain)
                                .font(.ui(12, .medium))
                                .foregroundStyle(Theme.white(0.75))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.white(0.08)))
                        }
                    }
                }

                Spacer(minLength: 0)

                VStack(spacing: 10) {
                    GeometryReader { g in
                        let pct = max(0.02, min(1.0, updater.percent / 100.0))
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.white(0.1))
                            Capsule()
                                .fill(Color.white)
                                .frame(width: g.size.width * pct)
                                .animation(.easeOut(duration: 0.2), value: updater.percent)
                        }
                    }
                    .frame(height: 6)

                    Text("\(Int(updater.percent.rounded()))%")
                        .font(.ui(12, .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.white(0.6))
                }
                .frame(maxWidth: 360)
                .padding(.bottom, 48)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "#08080a")!)
            .ignoresSafeArea()
        }
    }
}
