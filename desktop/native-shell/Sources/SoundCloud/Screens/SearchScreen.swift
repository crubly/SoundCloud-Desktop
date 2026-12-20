import SwiftUI

/// `pages/Search.tsx` — one surface: browse categories on landing, entity
/// strip + packed cover wall for SoundCloud text search, "dive" smart-wave
/// from a hero tile, YouTube wall, and SC/YT link resolving.
struct SearchScreen: View {
    @State private var query = SearchQuery.shared
    @State private var prefs = SearchPrefsStore.shared
    @State private var wall = SearchWallModel()
    @State private var debounced = SearchQuery.shared.q
    @State private var dive: SearchDiveSeed?
    @State private var width: CGFloat = 1000
    @State private var player = PlayerStore.shared

    var body: some View {
        let q = query.q
        let isURL = SearchUtils.isSoundCloudURL(q) || SearchUtils.isYouTubeURL(q)
        let ytMode = prefs.source == .yt
        let effective = ytMode ? debounced : (isURL ? "" : debounced)
        let hasQuery = effective.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2

        // The SC/YT source switch lives in the titlebar (React `SearchControls`
        // is rendered by the titlebar search field), not in the page body.
        VStack(spacing: 0) {
            if isURL {
                SearchResolveCard(url: q) { query.q = "" }
                    .id(q)
            } else if ytMode {
                SearchYouTubeWall(query: effective, width: width)
            } else {
                scContent(hasQuery: hasQuery, query: effective)
            }
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w }
        })
        .onAppear { wall.update(query: ytMode ? "" : effective, dive: dive) }
        .onChange(of: effective) { _, e in wall.update(query: ytMode ? "" : e, dive: dive) }
        .onChange(of: dive) { _, d in wall.update(query: ytMode ? "" : effective, dive: d) }
        .onChange(of: prefs.source) { _, s in wall.update(query: s == .yt ? "" : effective, dive: dive) }
        .onChange(of: q) { _, _ in dive = nil }
        .task(id: q) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            debounced = q
            let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.count >= 2, !SearchUtils.isSoundCloudURL(t), !SearchUtils.isYouTubeURL(t) {
                SearchHistoryStore.shared.addQuery(t)
            }
        }
        // Kill any hover sample the moment real playback starts / changes.
        .onChange(of: player.isPlaying) { _, playing in if playing { SearchPreview.shared.stop() } }
        .onChange(of: player.currentTrack?.urn) { _, _ in SearchPreview.shared.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            SearchPreview.shared.stop()
        }
        .onDisappear { SearchPreview.shared.stop() }
    }

    @ViewBuilder
    private func scContent(hasQuery: Bool, query: String) -> some View {
        if let dive {
            SearchDiveBackButton(title: dive.title) { self.dive = nil }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
        } else if !hasQuery {
            SearchBrowseCategories(viewportWidth: width + Theme.sidebarWidth) { key in
                prefs.source = .sc
                self.query.q = key
            }
            .padding(.bottom, 4)
        }

        if !wall.entities.isEmpty {
            SearchEntityStrip(items: wall.entities)
                .frame(maxWidth: 1100)
                .padding(.bottom, 8)
        } else if wall.entitiesLoading {
            HStack(spacing: 12) {
                ForEach(0..<5, id: \.self) { _ in
                    Capsule().fill(Theme.white(0.04)).frame(width: 128, height: 44)
                        .modifier(SearchSkeletonPulse())
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: 1100)
            .padding(.bottom, 8)
        }

        if hasQuery || dive != nil {
            if !wall.isLoading && wall.items.isEmpty {
                emptyState(hasQuery: hasQuery, query: query)
            } else {
                SearchWall(items: wall.items, width: width, isLoading: wall.isLoading,
                           hasMore: wall.hasMore, isFetchingMore: wall.isFetchingMore,
                           onLoadMore: { wall.loadMore() },
                           onDive: { t in dive = SearchDiveSeed(urn: t.urn, title: t.title) })
            }
        }
    }

    @ViewBuilder
    private func emptyState(hasQuery: Bool, query: String) -> some View {
        if let dive {
            SearchEmptyState(icon: { Icon("Compass", size: 26) },
                             title: L("search.diveEmpty", ["title": dive.title]),
                             bodyText: L("search.diveEmptyBody"),
                             cta: L("search.back"), ctaIcon: "ArrowLeft",
                             onAction: { self.dive = nil })
        } else if !hasQuery {
            SearchEmptyState(icon: { Icon("Sparkles", size: 26) },
                             title: L("search.firstTimeTitle"), bodyText: L("search.firstTimeBody"))
        } else {
            SearchEmptyState(icon: { Icon("Cloud", size: 26) },
                             title: L("search.empty.scTitle"),
                             bodyText: L("search.empty.scBody", ["query": query.trimmingCharacters(in: .whitespaces)]))
        }
    }
}

private struct SearchDiveBackButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon("ArrowLeft", size: 14)
                Text(L("search.diveFrom", ["title": title])).font(.ui(12)).lineLimit(1)
            }
            .foregroundStyle(hover ? .white : Theme.white(0.7))
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .frame(height: 32)
            .background(Capsule().fill(Theme.white(0.05)))
            .overlay(Capsule().strokeBorder(Theme.white(0.1), lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeInOut(duration: 0.15), value: hover)
        .frame(maxWidth: .infinity)
    }
}
