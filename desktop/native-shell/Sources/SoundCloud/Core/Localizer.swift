import Foundation
import Observation

/// i18next-compatible lookup over the shared `locales/{en,ru,pl}.json`
/// (nested keys, `{{var}}` interpolation, `_one/_few/_many/_other` plurals).
@Observable
final class Localizer {
    static let shared = Localizer()
    static let supported = ["en", "ru", "pl"]

    private(set) var language: String = "en"
    private var tables: [String: [String: String]] = [:]

    init() {
        for lang in Self.supported {
            tables[lang] = Self.load(lang)
        }
    }

    func setLanguage(_ lang: String) {
        let code = String(lang.split(separator: "-").first ?? "en")
        language = Self.supported.contains(code) ? code : "en"
    }

    func t(_ key: String, _ vars: [String: CustomStringConvertible] = [:], fallback: String? = nil) -> String {
        var resolvedKey = key
        if let count = vars["count"].flatMap({ Double($0.description) }) {
            let suffix = Self.pluralSuffix(count, language)
            if lookup(key + "_" + suffix) != nil {
                resolvedKey = key + "_" + suffix
            } else if lookup(key + "_other") != nil, suffix != "one" {
                resolvedKey = key + "_other"
            } else if lookup(key + "_one") != nil, suffix == "one" {
                resolvedKey = key + "_one"
            }
        }
        var s = lookup(resolvedKey) ?? fallback ?? key
        for (k, v) in vars {
            s = s.replacingOccurrences(of: "{{\(k)}}", with: v.description)
            s = s.replacingOccurrences(of: "{{ \(k) }}", with: v.description)
        }
        return s
    }

    private func lookup(_ key: String) -> String? {
        tables[language]?[key] ?? tables["en"]?[key]
    }

    private static func pluralSuffix(_ n: Double, _ lang: String) -> String {
        let i = Int(abs(n))
        guard n == n.rounded() else { return "other" }
        switch lang {
        case "ru":
            if i % 10 == 1 && i % 100 != 11 { return "one" }
            if (2...4).contains(i % 10) && !(12...14).contains(i % 100) { return "few" }
            return "many"
        case "pl":
            if i == 1 { return "one" }
            if (2...4).contains(i % 10) && !(12...14).contains(i % 100) { return "few" }
            return "many"
        default:
            return i == 1 ? "one" : "other"
        }
    }

    private static func load(_ lang: String) -> [String: String] {
        let bundle = AppResources.bundle
        guard let url = bundle.url(forResource: lang, withExtension: "json", subdirectory: "locales")
            ?? bundle.url(forResource: lang, withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var out: [String: String] = [:]
        flatten(obj, prefix: "", into: &out)
        return out
    }

    private static func flatten(_ obj: [String: Any], prefix: String, into out: inout [String: String]) {
        for (k, v) in obj {
            let key = prefix.isEmpty ? k : "\(prefix).\(k)"
            if let s = v as? String {
                out[key] = s
            } else if let d = v as? [String: Any] {
                flatten(d, prefix: key, into: &out)
            }
        }
    }
}

/// Shorthand: `L("nav.home")`, `L("track.plays", ["count": 3])`.
func L(_ key: String, _ vars: [String: CustomStringConvertible] = [:], fallback: String? = nil) -> String {
    Localizer.shared.t(key, vars, fallback: fallback)
}

/// SwiftPM resource bundle lookup that works inside a packaged .app.
/// `Bundle.module` only checks `<App>.app/<name>.bundle` and the build
/// directory baked in at compile time (it traps if neither exists), but the
/// bundle script ships it in `Contents/Resources`.
enum AppResources {
    static let bundleName = "SoundCloudNative_SoundCloud.bundle"

    /// The resource bundle inside the packaged app, if present.
    static var packaged: Bundle? {
        let candidates = [Bundle.main.resourceURL, Bundle.main.bundleURL].compactMap { $0 }
        for base in candidates {
            if let b = Bundle(url: base.appendingPathComponent(bundleName)) { return b }
        }
        return nil
    }

    static let bundle: Bundle = packaged ?? Bundle.module
}
