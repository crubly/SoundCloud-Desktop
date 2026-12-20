import CScCore
import Foundation

/// Swift side of the Rust core's C ABI: boot, `invoke`, event fan-out and the
/// webview callback. Thread-safe; events are delivered on the main queue.
final class CoreBridge: @unchecked Sendable {
    static let shared = CoreBridge()

    struct CoreError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let lock = NSLock()
    private var nextId: UInt64 = 1
    private var pending: [UInt64: CheckedContinuation<Data, Error>] = [:]
    private var listeners: [String: [UUID: (Data) -> Void]] = [:]
    private(set) var started = false

    /// Set by the app before `start()`; owns hidden/login WKWebViews.
    var webviewHandler: ((_ op: String, _ label: String, _ arg: Data) -> Bool)?

    static let identifier = "com.soundcloud.desktop"

    /// Same directories Tauri resolves for `com.soundcloud.desktop`, so the
    /// native shell shares the session, caches and stores with the old shell.
    static var dirs: (cache: URL, data: URL, log: URL) {
        let fm = FileManager.default
        let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return (
            lib.appendingPathComponent("Caches/\(identifier)", isDirectory: true),
            lib.appendingPathComponent("Application Support/\(identifier)", isDirectory: true),
            lib.appendingPathComponent("Logs/\(identifier)", isDirectory: true)
        )
    }

    func start() {
        guard !started else { return }
        started = true
        let d = Self.dirs
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let callbacks = ScHostCallbacks(
            ctx: ctx,
            on_event: { ctx, event, json in
                guard let ctx, let event else { return }
                let bridge = Unmanaged<CoreBridge>.fromOpaque(ctx).takeUnretainedValue()
                let name = String(cString: event)
                let data = json.map { Data(String(cString: $0).utf8) } ?? Data("null".utf8)
                bridge.dispatchEvent(name, data)
            },
            on_webview: { ctx, op, label, arg in
                guard let ctx, let op, let label else { return false }
                let bridge = Unmanaged<CoreBridge>.fromOpaque(ctx).takeUnretainedValue()
                let o = String(cString: op)
                let l = String(cString: label)
                let a = arg.map { Data(String(cString: $0).utf8) } ?? Data("null".utf8)
                return bridge.handleWebview(o, l, a)
            },
            on_reply: { ctx, reqId, ok, json in
                guard let ctx else { return }
                let bridge = Unmanaged<CoreBridge>.fromOpaque(ctx).takeUnretainedValue()
                let data = json.map { Data(String(cString: $0).utf8) } ?? Data("null".utf8)
                bridge.resolve(reqId, ok: ok, data: data)
            }
        )
        _ = sc_core_start(d.cache.path, d.data.path, d.log.path, callbacks)
    }

    // MARK: invoke

    func invokeRaw(_ cmd: String, _ args: [String: Any] = [:]) async throws -> Data {
        let json = (try? JSONSerialization.data(withJSONObject: args)) ?? Data("{}".utf8)
        let argString = String(decoding: json, as: UTF8.self)
        return try await withCheckedThrowingContinuation { cont in
            lock.lock()
            let id = nextId
            nextId += 1
            pending[id] = cont
            lock.unlock()
            sc_core_invoke(id, cmd, argString)
        }
    }

    @discardableResult
    func invoke<T: Decodable>(_ cmd: String, _ args: [String: Any] = [:], as: T.Type = T.self) async throws -> T {
        let data = try await invokeRaw(cmd, args)
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Fire-and-forget command; failures are logged.
    func send(_ cmd: String, _ args: [String: Any] = [:]) {
        Task {
            do { _ = try await invokeRaw(cmd, args) } catch {
                NSLog("[core] \(cmd) failed: \(error.localizedDescription)")
            }
        }
    }

    private func resolve(_ id: UInt64, ok: Bool, data: Data) {
        lock.lock()
        let cont = pending.removeValue(forKey: id)
        lock.unlock()
        guard let cont else { return }
        if ok {
            cont.resume(returning: data)
        } else {
            let msg = (try? JSONDecoder().decode(String.self, from: data)) ?? String(decoding: data, as: UTF8.self)
            cont.resume(throwing: CoreError(message: msg))
        }
    }

    // MARK: events

    struct Subscription {
        fileprivate let event: String
        fileprivate let id: UUID
        func cancel() { CoreBridge.shared.unsubscribe(self) }
    }

    @discardableResult
    func on(_ event: String, _ handler: @escaping (Data) -> Void) -> Subscription {
        let id = UUID()
        lock.lock()
        listeners[event, default: [:]][id] = handler
        lock.unlock()
        return Subscription(event: event, id: id)
    }

    fileprivate func unsubscribe(_ sub: Subscription) {
        lock.lock()
        listeners[sub.event]?[sub.id] = nil
        lock.unlock()
    }

    private func dispatchEvent(_ name: String, _ data: Data) {
        lock.lock()
        let handlers = listeners[name].map { Array($0.values) } ?? []
        lock.unlock()
        guard !handlers.isEmpty else { return }
        DispatchQueue.main.async {
            for h in handlers { h(data) }
        }
    }

    // MARK: webviews

    private func handleWebview(_ op: String, _ label: String, _ arg: Data) -> Bool {
        guard let handler = webviewHandler else { return false }
        if Thread.isMainThread { return handler(op, label, arg) }
        return DispatchQueue.main.sync { handler(op, label, arg) }
    }

    func webviewEvent(label: String, kind: String, payload: String) {
        sc_core_webview_event(label, kind, payload)
    }
}
