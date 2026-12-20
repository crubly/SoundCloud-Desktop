import Foundation

/// Reads/writes the zustand-persist files (`{ "state": {...}, "version": N }`)
/// in the app data dir, so both shells share settings/player/likes stores.
/// All `PersistFile("x.json")` handles share one in-memory state per file, so
/// different stores touching different keys never clobber each other.
/// Unknown keys are preserved on write.
final class PersistFile: @unchecked Sendable {
    private final class Storage: @unchecked Sendable {
        let url: URL
        var state: [String: Any]
        var version: Int
        var saveWork: DispatchWorkItem?
        let lock = NSLock()

        init(url: URL) {
            self.url = url
            if let data = try? Data(contentsOf: url),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                state = obj["state"] as? [String: Any] ?? [:]
                version = obj["version"] as? Int ?? 0
            } else {
                state = [:]
                version = 0
            }
        }
    }

    private static var registry: [String: Storage] = [:]
    private static let registryLock = NSLock()
    private static let queue = DispatchQueue(label: "persist-file")

    private let storage: Storage
    var url: URL { storage.url }

    init(_ name: String) {
        Self.registryLock.lock()
        defer { Self.registryLock.unlock() }
        if let s = Self.registry[name] {
            storage = s
        } else {
            let s = Storage(url: CoreBridge.dirs.data.appendingPathComponent(name))
            Self.registry[name] = s
            storage = s
        }
    }

    var state: [String: Any] {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.state
    }

    subscript(key: String) -> Any? {
        get { state[key] }
        set {
            storage.lock.lock()
            storage.state[key] = newValue
            storage.lock.unlock()
            scheduleSave()
        }
    }

    func string(_ key: String) -> String? { state[key] as? String }
    func bool(_ key: String) -> Bool? { state[key] as? Bool }
    func double(_ key: String) -> Double? { (state[key] as? NSNumber)?.doubleValue }

    /// Decode a sub-value via Codable.
    func decode<T: Decodable>(_ key: String, as: T.Type) -> T? {
        guard let v = state[key], !(v is NSNull),
              let data = try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed])
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func encode<T: Encodable>(_ key: String, _ value: T) {
        guard let data = try? JSONEncoder().encode(value),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        else { return }
        self[key] = obj
    }

    private func scheduleSave() {
        let s = storage
        s.lock.lock()
        s.saveWork?.cancel()
        let work = DispatchWorkItem {
            s.lock.lock()
            let snapshot: [String: Any] = ["state": s.state, "version": s.version]
            s.lock.unlock()
            guard let data = try? JSONSerialization.data(withJSONObject: snapshot) else { return }
            try? data.write(to: s.url, options: .atomic)
        }
        s.saveWork = work
        s.lock.unlock()
        Self.queue.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}
