import AppKit
import SwiftUI

/// Image loader for artwork routed through the core's `/img/` cache.
/// Memory-cached decoded images; disk cache lives in Rust (`app_data/images`).
@MainActor
final class ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSURL, NSImage>()
    private var inflight: [URL: Task<NSImage?, Never>] = [:]

    init() { cache.totalCostLimit = 256 * 1024 * 1024 }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> NSImage? {
        if let img = cached(url) { return img }
        if let t = inflight[url] { return await t.value }
        let task = Task<NSImage?, Never> { () -> NSImage? in
            guard let (data, resp) = try? await URLSession.shared.data(from: url),
                  (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                  let img = NSImage(data: data) else { return nil }
            return img
        }
        inflight[url] = task
        let img = await task.value
        inflight[url] = nil
        if let img { cache.setObject(img, forKey: url as NSURL, cost: Int(img.size.width * img.size.height * 4)) }
        return img
    }
}

/// `<img src={art(url, size)}>` with fade-in, or a placeholder.
struct ArtworkImage<Placeholder: View>: View {
    let url: String?
    var size: String = "t500x500"
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var image: NSImage?

    private var resolved: URL? { API.shared.art(url, size) }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .task(id: resolved) {
            guard let u = resolved else { image = nil; return }
            if let c = ImageLoader.shared.cached(u) { image = c; return }
            let img = await ImageLoader.shared.load(u)
            withAnimation(.easeOut(duration: 0.25)) { image = img }
        }
    }
}

extension ArtworkImage where Placeholder == Color {
    init(_ url: String?, size: String = "t500x500") {
        self.url = url
        self.size = size
        self.placeholder = { Theme.white(0.04) }
    }
}
