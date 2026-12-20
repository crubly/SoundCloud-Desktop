import Foundation
import Observation

/// Port of `lib/lan-sync.ts` — publishes this device's playback to the LAN
/// core every second, polls peers, and executes `lan:command` events.
@MainActor
@Observable
final class ShellLanSync {
    static let shared = ShellLanSync()

    struct Peer: Decodable, Identifiable, Hashable {
        var id: String { deviceId }
        var deviceId: String
        var deviceName: String
        var platform: String?
        var ip: String
        var lanPort: Int
        var isPlaying: Bool
        var trackUrn: String?
        var trackTitle: String?
        var trackArtist: String?
        var trackArtwork: String?
        var positionMs: Double
        var updatedAt: Double
    }

    private(set) var peers: [Peer] = []
    var activePeerId: String?

    @ObservationIgnored private var started = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sub: CoreBridge.Subscription?
    @ObservationIgnored private var lastPushed = ""

    func start() {
        guard !started else { return }
        started = true
        Task { await pushLocalState() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                let s = ShellLanSync.shared
                await s.pushLocalState()
                if AuthStore.shared.user?.urn != nil { await s.refresh() }
            }
        }
        sub = CoreBridge.shared.on("lan:command") { data in
            MainActor.assumeIsolated { ShellLanSync.shared.handle(data) }
        }
    }

    func pushLocalState() async {
        let p = PlayerStore.shared
        let t = p.currentTrack
        let args: [String: Any] = [
            "accountUrn": AuthStore.shared.user?.urn as Any? ?? NSNull(),
            "isPlaying": p.isPlaying,
            "positionMs": max(0, Int((PlaybackClock.shared.time * 1000).rounded())),
            "trackUrn": t?.urn as Any? ?? NSNull(),
            "trackTitle": t?.title as Any? ?? NSNull(),
            "trackArtist": t?.user?.username as Any? ?? NSNull(),
            "trackArtwork": t?.artworkUrl as Any? ?? NSNull(),
        ]
        _ = try? await CoreBridge.shared.invokeRaw("lan_set_state", args)
    }

    @discardableResult
    func refresh() async -> [Peer] {
        let list: [Peer] = (try? await CoreBridge.shared.invoke("lan_list_peers")) ?? []
        if list != peers { peers = list }
        return list
    }

    func send(_ peer: Peer, _ command: [String: Any]) async throws {
        _ = try await CoreBridge.shared.invokeRaw("lan_send_command", [
            "ip": peer.ip, "port": peer.lanPort, "command": command,
        ])
    }

    func pull(from peer: Peer) async throws {
        guard let urn = peer.trackUrn else { return }
        let drift = peer.isPlaying ? max(0, Date().timeIntervalSince1970 * 1000 - peer.updatedAt) : 0
        let target = (peer.positionMs + drift) / 1000
        let track: Track = try await API.shared.get("/tracks/\(API.enc(urn))")
        if peer.isPlaying { try? await send(peer, ["action": "pause"]) }
        PlayerStore.shared.play(track, queue: [track])
        seekWhenReady(track.urn, target)
        activePeerId = nil
        await pushLocalState()
    }

    func transfer(to peer: Peer) async throws {
        let p = PlayerStore.shared
        guard let cur = p.currentTrack else { return }
        let enc = JSONEncoder()
        func obj<T: Encodable>(_ v: T) -> Any {
            (try? enc.encode(v)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? NSNull()
        }
        try await send(peer, [
            "action": "transfer",
            "track": obj(cur),
            "queue": obj(Array(p.queue.prefix(30))),
            "positionMs": max(0, Int((PlaybackClock.shared.time * 1000).rounded())),
            "isPlaying": p.isPlaying,
        ])
        if p.isPlaying { p.pause() }
        activePeerId = peer.deviceId
    }

    private func seekWhenReady(_ urn: String, _ sec: Double) {
        guard sec > 1.5 else { return }
        Task { @MainActor in
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 150_000_000)
                let p = PlayerStore.shared
                if p.currentTrack?.urn == urn, p.isPlaying {
                    p.seek(sec)
                    return
                }
            }
        }
    }

    private func handle(_ data: Data) {
        struct Cmd: Decodable {
            var action: String?
            var positionMs: Double?
            var volume: Double?
            var track: Track?
            var queue: [Track]?
        }
        guard let cmd = try? JSONDecoder().decode(Cmd.self, from: data), let action = cmd.action else { return }
        let p = PlayerStore.shared
        switch action {
        case "play": p.resume()
        case "pause": p.pause()
        case "toggle": p.togglePlay()
        case "next": p.next()
        case "prev": p.prev()
        case "seek": if let ms = cmd.positionMs { p.seek(ms / 1000) }
        case "volume": if let v = cmd.volume { p.setVolume(v) }
        case "transfer":
            if let t = cmd.track {
                activePeerId = nil
                p.play(t, queue: (cmd.queue?.isEmpty == false) ? cmd.queue : [t])
                if let ms = cmd.positionMs, ms > 1500 { seekWhenReady(t.urn, ms / 1000) }
                Task { await pushLocalState() }
            }
        default: break
        }
    }
}
