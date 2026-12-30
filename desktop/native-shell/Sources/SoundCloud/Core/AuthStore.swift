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
    @ObservationIgnored private let cacheFile = PersistFile("sc-auth-cache.json")
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var userSyncedOnline = false

    func bootstrap() async {
        if let cached = cacheFile.decode("user", as: UserLite.self) {
            user = cached
        }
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
            // Keep authenticated state immediately when a valid session exists locally
            // so launching without internet does not deactivate the session.
            isAuthenticated = true
            if user == nil, let cached = cacheFile.decode("user", as: UserLite.self) {
                user = cached
            }
            if !wasSession || !userSyncedOnline {
                Task { await fetchUser() }
            }
        } else {
            retryTask?.cancel()
            retryTask = nil
            userSyncedOnline = false
            API.shared.sessionId = nil
            self.premium = false
            hasSession = false
            isAuthenticated = false
            user = nil
            cacheFile["user"] = NSNull()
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
            cacheFile.encode("user", u)
            isAuthenticated = true
            userSyncedOnline = true
            retryTask?.cancel()
            retryTask = nil
            LikesStore.shared.sync()
        } catch {
            // Network/offline error: keep session & cached profile active and retry quietly later.
            NSLog("[auth] fetchUser failed (keeping session active): \(error.localizedDescription)")
            scheduleUserRetry()
        }
    }

    private func scheduleUserRetry() {
        guard hasSession, !userSyncedOnline, retryTask == nil else { return }
        retryTask = Task { [weak self] in
            defer { self?.retryTask = nil }
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, let self, self.hasSession, !self.userSyncedOnline else { return }
            await self.fetchUser()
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
