import Foundation
import Observation

enum Route: Hashable {
    case home, new, radio, search
    case libraryArtists, libraryAlbums, librarySongs, libraryPlaylists, libraryLikes
    case offline, settings
    case playlist(String)
    case track(String)
    case user(String)
    case artist(String)
    case album(String)

    static func fromStartup(_ s: String) -> Route {
        switch s {
        case "library": return .libraryLikes
        case "search": return .search
        case "offline": return .offline
        default: return .home
        }
    }
}

/// History stack with back/forward, like react-router's memory history.
@MainActor
@Observable
final class Router {
    static let shared = Router()

    private(set) var stack: [Route] = [.home]
    private(set) var index = 0
    /// Bumps on every navigation so pages replay their enter animation.
    private(set) var generation = 0

    var current: Route { stack[index] }
    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index < stack.count - 1 }

    func go(_ r: Route) {
        guard r != current else { return }
        stack = Array(stack.prefix(index + 1)) + [r]
        index = stack.count - 1
        generation += 1
    }

    func back() {
        guard canGoBack else { return }
        index -= 1
        generation += 1
    }

    func forward() {
        guard canGoForward else { return }
        index += 1
        generation += 1
    }

    func reset(_ r: Route) {
        stack = [r]
        index = 0
        generation += 1
    }
}
