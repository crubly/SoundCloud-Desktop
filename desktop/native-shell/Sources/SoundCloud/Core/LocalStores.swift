import Foundation
import Observation

/// `sc-dislikes.json` — `{ state: { urns: { [urn]: true } } }`.
@MainActor
@Observable
final class DislikesStore {
    static let shared = DislikesStore()
    @ObservationIgnored private let file = PersistFile("sc-dislikes.json")
    private(set) var urns: Set<String> = []

    private init() {
        urns = Set((file["urns"] as? [String: Any])?.keys.map { $0 } ?? [])
    }

    func isDisliked(_ urn: String) -> Bool { urns.contains(urn) }

    func toggle(_ track: Track) {
        if urns.contains(track.urn) {
            urns.remove(track.urn)
        } else {
            urns.insert(track.urn)
            if LikesStore.shared.isLiked(track.urn) { LikesStore.shared.set(track, liked: false) }
            PlayerStore.shared.purgeFromQueue(track.urn)
        }
        file["urns"] = Dictionary(uniqueKeysWithValues: urns.map { ($0, true) })
    }
}

struct LocalPlaylist: Codable, Hashable, Identifiable {
    var id: String { urn }
    var urn: String
    var title: String
    var tracks: [Track]

    init(urn: String, title: String, tracks: [Track]) {
        self.urn = urn
        self.title = title
        self.tracks = tracks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        urn = c.str("urn") ?? UUID().uuidString
        title = c.str("title") ?? ""
        tracks = c.obj("tracks", [Lenient<Track>].self)?.compactMap(\.value) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyCodingKey.self)
        try c.encode(urn, forKey: AnyCodingKey("urn"))
        try c.encode(title, forKey: AnyCodingKey("title"))
        try c.encode(tracks, forKey: AnyCodingKey("tracks"))
    }
}

/// `sc-local-playlists.json` (on-device playlists).
@MainActor
@Observable
final class LocalPlaylists {
    static let shared = LocalPlaylists()
    @ObservationIgnored private let file = PersistFile("sc-local-playlists.json")
    private(set) var playlists: [LocalPlaylist] = []

    private init() {
        playlists = file.decode("playlists", as: [LocalPlaylist].self) ?? []
    }

    @discardableResult
    func create(_ title: String) -> LocalPlaylist {
        let bytes = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let p = LocalPlaylist(urn: "local:playlist:\(bytes)", title: title, tracks: [])
        playlists.insert(p, at: 0)
        save()
        return p
    }

    func add(_ track: Track, to urn: String) {
        guard let i = playlists.firstIndex(where: { $0.urn == urn }),
              !playlists[i].tracks.contains(where: { $0.urn == track.urn }) else { return }
        playlists[i].tracks.append(track)
        save()
    }

    func remove(_ trackUrn: String, from urn: String) {
        guard let i = playlists.firstIndex(where: { $0.urn == urn }) else { return }
        playlists[i].tracks.removeAll { $0.urn == trackUrn }
        save()
    }

    func delete(_ urn: String) {
        playlists.removeAll { $0.urn == urn }
        save()
    }

    func playlist(_ urn: String) -> LocalPlaylist? { playlists.first { $0.urn == urn } }

    private func save() { file.encode("playlists", playlists) }
}
