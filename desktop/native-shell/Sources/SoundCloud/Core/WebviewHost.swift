import AppKit
import WebKit

/// Owns the WKWebViews the core asks for (hidden `sc-bridge` that runs
/// SoundCloud's own JS for DataDome-protected mutations) and the interactive
/// SoundCloud sign-in window.
@MainActor
final class WebviewHost: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    static let shared = WebviewHost()

    private struct Entry {
        let webView: WKWebView
        let window: NSWindow
        var titleObservation: NSKeyValueObservation?
    }

    private struct PopupEntry {
        let webView: WKWebView
        let window: NSWindow
    }

    private var entries: [String: Entry] = [:]
    private var popups: [ObjectIdentifier: PopupEntry] = [:]
    private var loginPoll: Timer?

    func install() {
        CoreBridge.shared.webviewHandler = { op, label, arg in
            MainActor.assumeIsolated {
                WebviewHost.shared.handle(op: op, label: label, arg: arg)
            }
        }
    }

    private func handle(op: String, label: String, arg: Data) -> Bool {
        switch op {
        case "exists":
            return entries[label] != nil
        case "open":
            let opts = (try? JSONSerialization.jsonObject(with: arg)) as? [String: Any] ?? [:]
            open(label: label, opts: opts)
            return true
        case "eval":
            guard let entry = entries[label],
                  let js = try? JSONDecoder().decode(String.self, from: arg) else { return false }
            entry.webView.evaluateJavaScript(js, completionHandler: nil)
            return true
        case "show":
            entries[label]?.window.makeKeyAndOrderFront(nil)
            return true
        case "clear":
            guard let entry = entries[label] else { return true }
            let store = entry.webView.configuration.websiteDataStore
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
            return true
        case "close":
            close(label: label)
            return true
        default:
            return false
        }
    }

    private func open(label: String, opts: [String: Any]) {
        if entries[label] != nil { return }
        let width = (opts["width"] as? NSNumber)?.doubleValue ?? 320
        let height = (opts["height"] as? NSNumber)?.doubleValue ?? 240
        let visible = opts["visible"] as? Bool ?? false

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height), configuration: config)
        web.autoresizingMask = [.width, .height]
        web.customUserAgent = opts["userAgent"] as? String
        web.navigationDelegate = self
        web.uiDelegate = self

        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: width, height: height),
            styleMask: visible ? [.titled, .closable, .miniaturizable, .resizable] : [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = opts["title"] as? String ?? label
        if visible {
            window.minSize = NSSize(width: 640, height: 520)
            window.setContentSize(NSSize(width: width, height: height))
        }
        window.contentView = web
        if visible {
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            window.makeFirstResponder(web)
        } else {
            // Off-screen but "on screen" so WebKit doesn't throttle its JS.
            window.orderBack(nil)
            window.alphaValue = 0
            window.ignoresMouseEvents = true
        }

        var entry = Entry(webView: web, window: window, titleObservation: nil)
        entry.titleObservation = web.observe(\.title, options: [.new]) { webView, _ in
            let title = webView.title ?? ""
            MainActor.assumeIsolated {
                CoreBridge.shared.webviewEvent(label: label, kind: "title", payload: title)
            }
        }
        entries[label] = entry

        if let s = opts["url"] as? String, let url = URL(string: s) {
            web.load(URLRequest(url: url))
        }
    }

    private func close(label: String) {
        guard let entry = entries.removeValue(forKey: label) else { return }
        entry.titleObservation?.invalidate()
        entry.webView.stopLoading()
        entry.window.orderOut(nil)
        entry.window.close()
        if label == Self.loginLabel {
            loginPoll?.invalidate()
            loginPoll = nil
            closeAllPopups()
        }
    }

    private func closeAllPopups() {
        let all = Array(popups.values)
        popups.removeAll()
        for p in all {
            p.webView.stopLoading()
            p.window.delegate = nil
            p.window.orderOut(nil)
            p.window.close()
        }
    }

    private func label(of webView: WKWebView) -> String? {
        entries.first { $0.value.webView === webView }?.key
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            guard let label = label(of: webView) else { return }
            CoreBridge.shared.webviewEvent(label: label, kind: "loaded", payload: "")
        }
    }

    // Popups (Google / Apple / OAuth sign-in) open in a real child WKWebView window
    // with the exact WKWebViewConfiguration so `window.opener` and `postMessage` work.
    nonisolated func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        MainActor.assumeIsolated {
            let width = max(460.0, windowFeatures.width?.doubleValue ?? 560.0)
            let height = max(560.0, windowFeatures.height?.doubleValue ?? 700.0)

            configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
            let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height), configuration: configuration)
            popup.autoresizingMask = [.width, .height]
            popup.customUserAgent = webView.customUserAgent
            popup.navigationDelegate = self
            popup.uiDelegate = self

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.title = L("auth.signInSoundCloud")
            window.minSize = NSSize(width: 420, height: 500)
            window.contentView = popup
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            window.makeFirstResponder(popup)

            popups[ObjectIdentifier(popup)] = PopupEntry(webView: popup, window: window)
            return popup
        }
    }

    nonisolated func webViewDidClose(_ webView: WKWebView) {
        MainActor.assumeIsolated {
            let key = ObjectIdentifier(webView)
            guard let entry = popups.removeValue(forKey: key) else { return }
            entry.webView.stopLoading()
            entry.window.delegate = nil
            entry.window.orderOut(nil)
            entry.window.close()
        }
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let win = notification.object as? NSWindow else { return }
            if let pair = popups.first(where: { $0.value.window === win }) {
                popups.removeValue(forKey: pair.key)
                pair.value.webView.stopLoading()
            }
        }
    }

    // MARK: Sign-in window

    static let loginLabel = "sc-login"
    private static let signinURL = "https://soundcloud.com/signin"
    private static let loginUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"

    /// Opens SoundCloud sign-in; once the `oauth_token` cookie shows up, all
    /// `.soundcloud.com` cookies are handed to the core and the window closes.
    func openLogin() {
        if let entry = entries[Self.loginLabel] {
            entry.window.makeKeyAndOrderFront(nil)
            return
        }
        open(label: Self.loginLabel, opts: [
            "url": Self.signinURL,
            "userAgent": Self.loginUA,
            "visible": true,
            "title": L("auth.signInSoundCloud"),
            "width": 960.0,
            "height": 740.0,
        ])
        loginPoll?.invalidate()
        loginPoll = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { _ in
            MainActor.assumeIsolated { WebviewHost.shared.pollLoginCookies() }
        }
    }

    private func pollLoginCookies() {
        guard let entry = entries[Self.loginLabel] else {
            loginPoll?.invalidate()
            loginPoll = nil
            return
        }
        if !entry.window.isVisible {
            close(label: Self.loginLabel)
            return
        }
        entry.webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            MainActor.assumeIsolated {
                let sc = cookies.filter { $0.domain.hasSuffix("soundcloud.com") }
                guard sc.contains(where: { $0.name == "oauth_token" && $0.value.count > 10 }) else { return }
                WebviewHost.shared.loginPoll?.invalidate()
                WebviewHost.shared.loginPoll = nil
                let payload: [[String: Any]] = sc.map { c in
                    var d: [String: Any] = [
                        "name": c.name, "value": c.value, "domain": c.domain, "path": c.path,
                        "http_only": c.isHTTPOnly, "secure": c.isSecure,
                    ]
                    if let exp = c.expiresDate { d["expires"] = Int(exp.timeIntervalSince1970) }
                    return d
                }
                let json = (try? JSONSerialization.data(withJSONObject: payload)).map {
                    String(decoding: $0, as: UTF8.self)
                } ?? "[]"
                Task { @MainActor in
                    _ = try? await CoreBridge.shared.invokeRaw("sc_auth_import_cookies", ["input": json])
                    WebviewHost.shared.close(label: Self.loginLabel)
                }
            }
        }
    }
}
