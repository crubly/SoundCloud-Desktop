import Foundation
import Observation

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
}
