import Foundation

/// HTTP client for the core's local API (`http://127.0.0.1:{proxyPort}`),
/// same contract as `lib/api-client.ts`.
final class API: @unchecked Sendable {
    static let shared = API()

    struct HTTPError: LocalizedError {
        let status: Int
        let body: String
        var errorDescription: String? { "API \(status): \(body)" }
    }

    private(set) var proxyPort: Int = 0
    private(set) var staticPort: Int = 0
    private var ipcToken = ""
    /// The real token lives in Rust; the frontend only signals "has session".
    var sessionId: String?

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 90
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    var base: String { "http://127.0.0.1:\(proxyPort)" }

    func configure() async throws {
        let ports: [Int] = try await CoreBridge.shared.invoke("get_server_ports")
        staticPort = ports.first ?? 0
        proxyPort = ports.count > 1 ? ports[1] : 0
        ipcToken = try await CoreBridge.shared.invoke("get_local_ipc_token", as: String.self)
    }

    private func request(_ method: String, _ path: String, body: Any? = nil) -> URLRequest {
        var req = URLRequest(url: URL(string: base + path)!)
        req.httpMethod = method
        if !ipcToken.isEmpty { req.setValue(ipcToken, forHTTPHeaderField: "x-local-auth") }
        if let sid = sessionId { req.setValue(sid, forHTTPHeaderField: "x-session-id") }
        if let body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.timeoutInterval = path.hasPrefix("/auth/") ? 30 : 90
        return req
    }

    func data(_ method: String = "GET", _ path: String, body: Any? = nil) async throws -> Data {
        let (data, resp) = try await session.data(for: request(method, path, body: body))
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw HTTPError(status: status, body: String(decoding: data, as: UTF8.self))
        }
        return data
    }

    func get<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T {
        let d = try await data("GET", path)
        return try JSONDecoder().decode(T.self, from: d)
    }

    @discardableResult
    func send(_ method: String, _ path: String, body: Any? = nil) async throws -> Data {
        try await data(method, path, body: body)
    }

    // MARK: URLs

    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_.!~*'()"))) ?? s
    }

    /// `art()` from `lib/formatters.ts`: swap `-large` for the size, then route
    /// through the permanent image cache (`/img/{b64(JSON([url,"direct"]))}`).
    func art(_ url: String?, _ size: String = "t500x500") -> URL? {
        guard var u = url, !u.isEmpty else { return nil }
        u = u.replacingOccurrences(of: "-large", with: "-\(size)")
        guard u.hasPrefix("http"), proxyPort > 0 else { return URL(string: u) }
        if let host = URL(string: u)?.host, host == "localhost" || host == "127.0.0.1" {
            return URL(string: u)
        }
        let json = (try? JSONSerialization.data(withJSONObject: [u, "direct"], options: [.withoutEscapingSlashes]))
            ?? Data()
        let b64 = json.base64EncodedString()
        return URL(string: "\(base)/img/\(Self.enc(b64))")
    }

    func streamURL(urn: String, hq: Bool) -> String {
        "\(base)/stream/\(Self.enc(urn))?\(hq ? "hq=true&" : "")session_id=sc-session"
    }

    func downloadURL(urn: String) -> String {
        "\(base)/download/\(Self.enc(urn))?hq=true&session_id=sc-session"
    }
}
