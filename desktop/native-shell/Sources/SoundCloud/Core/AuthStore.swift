import Foundation
import Observation
import SwiftUI

/// Port of `stores/auth.ts` + `lib/auth-session.ts`.
@MainActor
@Observable
final class AuthStore {
    static let shared = AuthStore()

    var hasSession = false
    var isAuthenticated = false
    var premium = false
    var user: UserLite?
    var checked = false

    @ObservationIgnored private var sub: CoreBridge.Subscription?

    func bootstrap() async {
        sub = CoreBridge.shared.on("auth:changed") { data in
            guard let s = try? JSONDecoder().decode(AuthPublicState.self, from: data) else { return }
            MainActor.assumeIsolated {
                AuthStore.shared.apply(s.authenticated, premium: s.premium)
            }
        }
        for attempt in 0..<3 {
            if let s: AuthPublicState = try? await CoreBridge.shared.invoke("auth_status") {
                apply(s.authenticated, premium: s.premium)
                break
            }
            if attempt < 2 { try? await Task.sleep(nanoseconds: 300_000_000) }
        }
        checked = true
    }

    func apply(_ authenticated: Bool, premium: Bool?) {
        if authenticated {
            API.shared.sessionId = "sc-session"
            if let premium { self.premium = premium }
            let wasSession = hasSession
            hasSession = true
            if !wasSession || user == nil { Task { await fetchUser() } }
        } else {
            API.shared.sessionId = nil
            self.premium = false
            hasSession = false
            isAuthenticated = false
            user = nil
        }
        checked = true
    }

    func fetchUser() async {
        guard hasSession else { return }
        do {
            let raw = try await API.shared.data("GET", "/me/cold")
            let u = try JSONDecoder().decode(UserLite.self, from: raw)
            guard u.numericId != 0 || !u.username.isEmpty else {
                NSLog("[auth] /me/cold returned no user: \(String(decoding: raw.prefix(300), as: UTF8.self))")
                return
            }
            user = u
            isAuthenticated = true
            LikesStore.shared.sync()
        } catch {
            NSLog("[auth] fetchUser failed: \(error.localizedDescription)")
        }
    }

    func login() {
        WebviewHost.shared.openLogin()
    }

    func importCookies(_ input: String) async throws {
        let s: AuthPublicState = try await CoreBridge.shared.invoke("sc_auth_import_cookies", ["input": input])
        apply(s.authenticated, premium: s.premium)
        if s.authenticated {
            await fetchUser()
        }
    }

    func logout() async {
        _ = try? await CoreBridge.shared.invokeRaw("auth_logout", ["apiBase": API.shared.base])
        apply(false, premium: nil)
    }
}
