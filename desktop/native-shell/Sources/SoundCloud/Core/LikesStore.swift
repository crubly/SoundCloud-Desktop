import Foundation
import Observation

/// Port of `stores/favorites.ts` + `lib/likes.ts`. Keeps `sc-favorites.json`
/// byte-compatible (insertion order matters — it is the Library order).
@MainActor
@Observable
final class LikesStore {
    static let shared = LikesStore()

    /// urn → raw track JSON (or NSNull), in insertion order (newest first).
    @ObservationIgnored private var raw: [(String, Any)] = []
    private(set) var likedUrns: Set<String> = []
    private(set) var version = 0

    @ObservationIgnored private let url = CoreBridge.dirs.data.appendingPathComponent("sc-favorites.json")
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored private var syncing = false

    private init() { load() }

    func isLiked(_ urn: String) -> Bool { likedUrns.contains(urn) }

    /// Locally liked tracks with a payload, Library order.
    var tracks: [Track] {
        _ = version
        return raw.compactMap { _, v in
            guard !(v is NSNull), let d = try? JSONSerialization.data(withJSONObject: v) else { return nil }
            return try? JSONDecoder().decode(Track.self, from: d)
        }
    }

    func toggle(_ track: Track) {
        set(track, liked: !isLiked(track.urn))
    }

    func set(_ track: Track, liked: Bool) {
        let urn = track.urn
        if liked {
            if let i = raw.firstIndex(where: { $0.0 == urn }) {
                raw[i].1 = Self.json(track)
            } else {
                raw.insert((urn, Self.json(track)), at: 0)
            }
            likedUrns.insert(urn)
        } else {
            raw.removeAll { $0.0 == urn }
            likedUrns.remove(urn)
        }
        version += 1
        save()
        guard AuthStore.shared.isAuthenticated else { return }
        Task {
            _ = try? await API.shared.send(liked ? "PUT" : "DELETE", "/likes/tracks/\(API.enc(urn))")
        }
    }

    /// Pull remote likes (up to 30 pages) and make SoundCloud the source of truth
    /// so deleted tracks don't resurrect and local PC tracks aren't prepended to the top.
    func sync() {
        guard !syncing else { return }
        syncing = true
        Task {
            defer { syncing = false }
            var remote: [(String, Any)] = []
            var seen = Set<String>()
            var fetchedAnyPage = false
            for page in 1...30 {
                guard let data = try? await API.shared.data("GET", "/me/likes/tracks?page=\(page)&page_size=100"),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    // Abort on network/auth failure so we never wipe local likes on transient errors.
                    return
                }
                fetchedAnyPage = true
                let coll = obj["collection"] as? [[String: Any]] ?? []
                var added = 0
                for t in coll {
                    guard let urn = t["urn"] as? String, seen.insert(urn).inserted else { continue }
                    remote.append((urn, t))
                    added += 1
                }
                if added == 0 || (obj["has_more"] as? Bool) != true { break }
            }
            guard fetchedAnyPage else { return }
            raw = remote
            likedUrns = Set(remote.map(\.0))
            version += 1
            save()
        }
    }

    // MARK: file io

    private static func json(_ t: Track) -> Any {
        guard let d = try? JSONEncoder().encode(t), let o = try? JSONSerialization.jsonObject(with: d) else {
            return NSNull()
        }
        return o
    }

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let state = obj["state"] as? [String: Any],
              let tracks = state["tracks"] as? [String: Any] else { return }
        let order = Self.keyOrder(data, path: ["state", "tracks"])
        var out: [(String, Any)] = []
        var seen = Set<String>()
        for k in order where tracks[k] != nil && seen.insert(k).inserted { out.append((k, tracks[k]!)) }
        for (k, v) in tracks where !seen.contains(k) { out.append((k, v)) }
        raw = out
        likedUrns = Set(out.map(\.0))
    }

    private func save() {
        saveWork?.cancel()
        var body = "{\"state\":{\"tracks\":{"
        body += raw.map { k, v -> String in
            let key = (try? JSONSerialization.data(withJSONObject: k, options: .fragmentsAllowed))
                .map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
            let val = (try? JSONSerialization.data(withJSONObject: v, options: .fragmentsAllowed))
                .map { String(decoding: $0, as: UTF8.self) } ?? "null"
            return "\(key):\(val)"
        }.joined(separator: ",")
        body += "}},\"version\":0}"
        let url = url
        let work = DispatchWorkItem { try? Data(body.utf8).write(to: url, options: .atomic) }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Object keys at `path`, in document order (Foundation dictionaries lose it).
    static func keyOrder(_ data: Data, path: [String]) -> [String] {
        let bytes = [UInt8](data)
        var i = 0
        var stack: [String?] = []   // key of each open object (nil for arrays)
        var pendingKey: String?
        var keys: [String] = []
        func readString() -> String {
            var out = [UInt8]()
            i += 1
            while i < bytes.count, bytes[i] != UInt8(ascii: "\"") {
                if bytes[i] == UInt8(ascii: "\\") { out.append(bytes[i]); i += 1 }
                if i < bytes.count { out.append(bytes[i]) }
                i += 1
            }
            i += 1
            return String(decoding: out, as: UTF8.self)
        }
        var expectKey = false
        var containerIsObject: [Bool] = []
        while i < bytes.count {
            let c = bytes[i]
            switch c {
            case UInt8(ascii: "{"):
                stack.append(pendingKey)
                containerIsObject.append(true)
                pendingKey = nil
                expectKey = true
                i += 1
            case UInt8(ascii: "["):
                stack.append(pendingKey)
                containerIsObject.append(false)
                pendingKey = nil
                i += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                _ = stack.popLast()
                _ = containerIsObject.popLast()
                pendingKey = nil
                expectKey = false
                i += 1
            case UInt8(ascii: ","):
                expectKey = containerIsObject.last == true
                i += 1
            case UInt8(ascii: "\""):
                let s = readString()
                if expectKey {
                    pendingKey = s
                    expectKey = false
                    let currentPath = stack.dropFirst().compactMap { $0 }
                    if Array(currentPath) == path, stack.count == path.count + 1 { keys.append(s) }
                }
            default:
                i += 1
            }
        }
        return keys
    }
}
