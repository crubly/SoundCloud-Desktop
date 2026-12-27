import SwiftUI

// MARK: - Source switch (components/search/SearchControls.tsx)

/// SoundCloud / YouTube source toggle. In React it sits in the titlebar next
/// to the search field on /search; the native titlebar is shared, so the
/// Search page hosts it at its top-right edge.
struct SearchSourceControls: View {
    let containerWidth: CGFloat
    @State private var prefs = SearchPrefsStore.shared

    var body: some View {
        HStack(spacing: 4) {
            SearchSourceOption(active: prefs.source != .yt, label: L("search.source.sc"),
                               showLabel: containerWidth >= 760) {
                Icon("Cloud", size: 15)
            } action: { prefs.source = .sc }
            SearchSourceOption(active: prefs.source == .yt, label: L("search.source.yt"),
                               showLabel: containerWidth >= 760) {
                SearchYouTubeIcon(size: 15)
            } action: { prefs.source = .yt }
        }
    }
}

private struct SearchSourceOption<I: View>: View {
    let active: Bool
    let label: String
    let showLabel: Bool
    @ViewBuilder let icon: () -> I
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                icon()
                if showLabel { Text(label).font(.ui(12, .medium)) }
            }
            .foregroundStyle(active || hover ? .white : Theme.white(0.6))
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(active ? Theme.white(0.15) : hover ? Theme.white(0.10) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .onHover { hover = $0 }
        .animation(.easeInOut(duration: 0.15), value: hover)
    }
}

// MARK: - YouTubeWall

struct SearchYouTubeWall: View {
    let query: String
    let width: CGFloat
    @State private var model = SearchYouTubeModel()

    var body: some View {
        let hasQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
        Group {
            if !hasQuery {
                SearchEmptyState(icon: { SearchYouTubeIcon(size: 26) },
                                 title: L("yt.firstTimeTitle"), bodyText: L("yt.firstTimeBody"))
            } else if model.isError && model.items.isEmpty {
                SearchEmptyState(icon: { SearchYouTubeIcon(size: 26) },
                                 title: L("yt.errorTitle"), bodyText: L("yt.errorBody"))
            } else {
                grid
            }
        }
        .onAppear { model.update(query: query) }
        .onChange(of: query) { _, q in model.update(query: q) }
    }

    @ViewBuilder
    private var grid: some View {
        // repeat(auto-fill, minmax(min(100%, 260px), 1fr)), gap 16, px-4
        let inner = max(0, width - 32)
        let cols = max(1, Int(((inner + 16) / (260 + 16)).rounded(.down)))
        let colW = (inner - 16 * CGFloat(cols - 1)) / CGFloat(cols)
        let showSkeleton = model.isLoading && model.items.isEmpty
        let count = showSkeleton ? 12 : model.items.count
        let rows = Int((Double(count) / Double(cols)).rounded(.up))
        let queue = model.items

        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(r * cols..<min(count, (r + 1) * cols), id: \.self) { i in
                        if showSkeleton {
                            SearchYouTubeSkeleton(width: colW)
                        } else {
                            SearchYouTubeTile(track: model.items[i], queue: queue, width: colW)
                        }
                    }
                }
            }
            if !showSkeleton && model.items.isEmpty {
                SearchEmptyState(icon: { SearchYouTubeIcon(size: 26) },
                                 title: L("yt.emptyTitle"),
                                 bodyText: L("yt.emptyBody", ["query": query.trimmingCharacters(in: .whitespaces)]))
            }
            if !showSkeleton && model.hasMore {
                SearchSentinel(key: model.items.count) { model.loadMore() }
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct SearchYouTubeSkeleton: View {
    let width: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.white(0.04))
                .frame(width: width, height: width * 9 / 16)
            RoundedRectangle(cornerRadius: 4).fill(Theme.white(0.04))
                .frame(width: width * 0.8, height: 12).padding(.top, 8)
            RoundedRectangle(cornerRadius: 4).fill(Theme.white(0.04))
                .frame(width: width * 0.4, height: 10).padding(.top, 6)
        }
        .modifier(SearchSkeletonPulse())
    }
}

private struct SearchYouTubeTile: View {
    let track: Track
    let queue: [Track]
    let width: CGFloat
    @State private var player = PlayerStore.shared
    @State private var pipeline = SearchYouTubePipeline.shared
    @State private var hover = false
    @Environment(\.accent) private var accent

    private var videoId: String { String(track.urn.dropFirst(SearchTrackFactory.ytPrefix.count)) }

    var body: some View {
        let isThis = player.currentTrack?.urn == track.urn
        let isThisPlaying = isThis && player.isPlaying
        let preparing = pipeline.activeId == videoId
        let height = width * 9 / 16
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                ZStack {
                    ArtworkImage(url: track.artworkUrl, size: "t500x500") {
                        LinearGradient(colors: [Theme.white(0.06), Theme.white(0.01)],
                                       startPoint: UnitPoint(x: 0.18, y: 0.1), endPoint: UnitPoint(x: 0.82, y: 0.9))
                    }
                    .frame(width: width, height: height)
                    .scaleEffect(hover ? 1.06 : 1)
                    .animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.7), value: hover)

                    if track.duration > 0 && !preparing {
                        Text(Self.formatDuration(track.duration))
                            .font(.ui(11, .medium)).monospacedDigit()
                            .foregroundStyle(Theme.white(0.9))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.72)))
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }

                    if preparing {
                        VStack(spacing: 6) {
                            SearchSpinner(size: 18, color: accent)
                            Text(pipeline.stageLabel)
                                .font(.ui(11, .medium))
                                .foregroundStyle(Theme.white(0.85))
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.62))
                    } else {
                        Icon(isThisPlaying ? "Pause" : "Play", size: 14, filled: true)
                            .foregroundStyle(.white)
                            .offset(x: isThisPlaying ? 0 : 1)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(.black.opacity(0.62)))
                            .overlay(Circle().strokeBorder(Theme.white(0.18), lineWidth: 0.5))
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .opacity(isThisPlaying || hover ? 1 : 0)
                            .animation(.easeInOut(duration: 0.3), value: hover)
                    }
                }
                .frame(width: width, height: height)
                .background(Theme.white(0.03))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.white(hover ? 0.10 : 0.06), lineWidth: 0.5))
                .shadow(color: .black.opacity(hover ? 0.55 : 0.45), radius: hover ? 35 : 16, y: hover ? 28 : 14)
                .scaleEffect(hover ? 1.05 : 1)
                .offset(y: hover ? -4 : 0)
                .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5), value: hover)

                if isThis {
                    shape.strokeBorder(accent, lineWidth: 2)
                        .shadow(color: accent.glow(), radius: 12)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture { togglePlay(isThis) }

            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .font(.ui(13, .medium))
                    .foregroundStyle(Theme.white(0.9))
                    .lineLimit(2)
                    .lineSpacing(1)
                Text(track.artistName)
                    .font(.ui(11))
                    .foregroundStyle(Theme.white(0.45))
                    .lineLimit(1)
                    .padding(.top, 2)
            }
            .padding(.top, 8)
            .padding(.horizontal, 2)
            .contentShape(Rectangle())
            .onTapGesture { Router.shared.go(.track(track.urn)) }
        }
        .frame(width: width, alignment: .leading)
        .zIndex(hover ? 5 : 0)
        .onHover { hover = $0 }
    }

    private func togglePlay(_ isThis: Bool) {
        if isThis { player.togglePlay(); return }
        let id = videoId
        let t = track
        Task {
            let ok = await SearchYouTubePipeline.shared.prepare(id)
            if ok {
                PlayerStore.shared.play(t, queue: [t])
            }
        }
    }

    static func formatDuration(_ ms: Int) -> String {
        let total = Int((Double(ms) / 1000).rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

// MARK: - ResolveCard

/// SC link → resolve + navigate; YouTube link → resolve meta + prepare audio.
struct SearchResolveCard: View {
    let url: String
    let onDone: () -> Void
    @State private var error = false
    @State private var converting = false
    @State private var pipeline = SearchYouTubePipeline.shared
    @Environment(\.accent) private var accent

    var body: some View {
        let yt = SearchUtils.isYouTubeURL(url)
        let busy = !yt || converting
        VStack(spacing: 16) {
            ZStack {
                if error {
                    Icon("AlertCircle", size: 24).foregroundStyle(Theme.white(0.5))
                } else {
                    SearchSpinner(size: 24, color: accent)
                }
            }
            .frame(width: 56, height: 56)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.white(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 0.5))

            VStack(spacing: 4) {
                Text(error
                     ? L(yt ? "yt.resolve.errorTitle" : "search.resolve.errorTitle")
                     : L(yt ? "yt.resolve.loading" : "search.resolve.loading"))
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Theme.white(0.9))
                if converting && !error {
                    Text(pipeline.stageLabel)
                        .font(.ui(12))
                        .foregroundStyle(Theme.white(0.5))
                }
                HStack(spacing: 6) {
                    Icon("Link2", size: 12)
                    Text(url).lineLimit(1).truncationMode(.tail).frame(maxWidth: 300)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.white(0.4))
            }
            .multilineTextAlignment(.center)

            if error || busy {
                SearchOutlineButton(label: L("search.back"), action: onDone)
            }
        }
        .padding(32)
        .frame(maxWidth: 440)
        .modifier(SearchGlassPlaque())
        .padding(.horizontal, 16)
        .padding(.top, 64)
        .frame(maxWidth: .infinity)
        .task(id: url) { await resolve(yt: yt) }
    }

    private func resolve(yt: Bool) async {
        error = false
        converting = false
        if yt {
            do {
                let meta: SearchYTItem = try await CoreBridge.shared.invoke("yt_resolve", ["url": url])
                guard !Task.isCancelled else { return }
                converting = true
                let ok = await SearchYouTubePipeline.shared.prepare(meta.id)
                guard !Task.isCancelled else { return }
                if ok {
                    if let t = SearchTrackFactory.youtube(meta) {
                        PlayerStore.shared.play(t, queue: [t])
                    }
                    onDone()
                } else {
                    error = true
                }
            } catch {
                if !Task.isCancelled { self.error = true }
            }
            return
        }
        struct Resolved: Decodable {
            var kind: String?
            var urn: String?
            var id: String?
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: AnyCodingKey.self)
                kind = c.str("kind"); urn = c.str("urn"); id = c.str("id")
            }
        }
        do {
            let r: Resolved = try await API.shared.get("/resolve?url=\(API.enc(url.trimmingCharacters(in: .whitespacesAndNewlines)))")
            guard !Task.isCancelled else { return }
            let kind = r.kind ?? "track"
            let ns: String? = ["track": "tracks", "user": "users", "playlist": "playlists"][kind]
            guard let ns, let urn = r.urn ?? r.id.map({ "soundcloud:\(ns):\($0)" }) else { error = true; return }
            switch kind {
            case "user": Router.shared.go(.user(urn))
            case "playlist": Router.shared.go(.playlist(urn))
            default: Router.shared.go(.track(urn))
            }
            onDone()
        } catch {
            if !Task.isCancelled { self.error = true }
        }
    }
}

struct SearchOutlineButton: View {
    let label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ui(13))
                .foregroundStyle(Theme.white(0.8))
                .padding(.horizontal, 20)
                .frame(height: 36)
                .background(Capsule().fill(hover ? Theme.white(0.06) : .clear))
                .overlay(Capsule().strokeBorder(Theme.white(0.12), lineWidth: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeInOut(duration: 0.15), value: hover)
    }
}
