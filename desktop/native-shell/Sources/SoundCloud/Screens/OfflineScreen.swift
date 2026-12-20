import SwiftUI

/// `pages/OfflinePage.tsx` — the local library "forge": transcode conveyor,
/// storage quota, likes coverage, and the offline track manifest.
struct OfflineScreen: View {
    @State private var lib = OfflineLibrary()
    @State private var settings = SettingsStore.shared
    @State private var section: OfflineSection = .likes
    @State private var sort: OfflineSort = .custom
    @State private var query = ""
    @State private var width: CGFloat = 1000
    @Environment(\.accent) private var accent

    private var viewport: CGFloat { width + (settings.sidebarCollapsed ? Theme.sidebarCollapsedWidth : Theme.sidebarWidth) }

    private var entries: [OfflineEntry] {
        let base = section == .likes ? lib.likesEntries : lib.cachedEntries
        return OfflineLib.sort(OfflineLib.filter(base, query), sort,
                               customOrder: section == .cached ? lib.cacheOrder : nil)
    }

    var body: some View {
        let entries = entries
        let playable = entries.filter { $0.inv != nil }.map(\.track)
        let px: CGFloat = viewport >= 768 ? 32 : 20

        VStack(alignment: .leading, spacing: 20) {
            OfflineHead(online: lib.online, pending: lib.pendingSync, failed: lib.failedSync,
                        viewport: viewport) { Router.shared.go(.home) }

            if lib.loading {
                skeleton
            } else {
                deck
                OfflineToolbar(
                    section: section, onSection: { section = $0 },
                    likesCount: lib.likesEntries.count, cachedCount: lib.cachedEntries.count,
                    playableCount: playable.count,
                    onPlayAll: { if let f = playable.first { PlayerStore.shared.play(f, queue: playable) } },
                    onShuffle: {
                        let q = playable.shuffled()
                        if let f = q.first { PlayerStore.shared.play(f, queue: q) }
                    },
                    query: $query, sort: $sort
                )
                .zIndex(10)

                OfflineTrackList(
                    entries: entries,
                    sortable: section == .cached && sort == .custom && query.trimmingCharacters(in: .whitespaces).isEmpty,
                    likesSection: section == .likes,
                    forgingUrns: Set(lib.forge?.transcodingUrns ?? []),
                    downloads: lib.downloads,
                    emptyText: !query.trimmingCharacters(in: .whitespaces).isEmpty
                        ? L("offline.searchEmpty")
                        : L(section == .likes ? "offline.likesEmpty" : "offline.cachedEmpty"),
                    showStamps: viewport >= 768,
                    onPlay: { e in PlayerStore.shared.play(e.track, queue: playable) },
                    onDownload: { lib.download($0) },
                    onSave: { lib.saveToFile($0) },
                    onRemove: { lib.removeCached($0) },
                    onReorder: { lib.reorderCached($0) }
                )
            }
        }
        .frame(maxWidth: 1180, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .top)
        .padding(.horizontal, px)
        .padding(.vertical, 24)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w }
        })
        .onAppear { lib.start() }
        .onDisappear { lib.stop() }
        .onChange(of: lib.likesEntries.count) { _, _ in autoSection() }
        .onChange(of: lib.cachedEntries.count) { _, _ in autoSection() }
        .onChange(of: section) { _, _ in autoSection() }
    }

    private func autoSection() {
        if section == .likes && lib.likesEntries.isEmpty && !lib.cachedEntries.isEmpty { section = .cached }
        if section == .cached && lib.cachedEntries.isEmpty && !lib.likesEntries.isEmpty { section = .likes }
    }

    private var forgingTitle: String? {
        guard let urns = lib.forge?.transcodingUrns, let urn = urns.first else { return nil }
        let title = lib.cachedEntries.first { $0.urn == urn }?.track.title
            ?? urn.split(separator: ":").last.map(String.init) ?? urn
        return urns.count > 1 ? "\(title) +\(urns.count - 1)" : title
    }

    // MARK: hero deck

    @ViewBuilder
    private var deck: some View {
        let lg = viewport >= 1024
        let blur = SearchPerf.current.blur(24)
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        let forge = OfflineForgeModule(status: lib.forge, forgingTitle: forgingTitle, viewport: viewport)
        let storage = OfflineStorageModule(
            totalBytes: lib.totalBytes, likedBytes: lib.likedBytes, fileCount: lib.inventory.count,
            likedCount: lib.likedTracks.count, likedCachedCount: lib.likedCachedCount,
            caching: lib.caching, progress: lib.cacheProgress, viewport: viewport,
            onStartLikes: { lib.startCacheLikes() }, onCancelLikes: { lib.cancelCacheLikes() })
        let divider = Theme.white(0.12)

        Group {
            if lg {
                let px: CGFloat = viewport >= 768 ? 32 : 20
                let unit = (min(1180, width - 2 * px) - 1) / 2.28
                HStack(spacing: 0) {
                    forge.frame(width: unit * 1.28).frame(maxHeight: .infinity)
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: divider, location: 0.3),
                        .init(color: divider, location: 0.7), .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(width: 1)
                    storage.frame(width: unit).frame(maxHeight: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    forge.frame(minHeight: 200)
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: divider, location: 0.3),
                        .init(color: divider, location: 0.7), .init(color: .clear, location: 1),
                    ], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1)
                    .padding(.horizontal, 20)
                    storage.frame(minHeight: 200)
                }
            }
        }
        .background {
            ZStack {
                if blur > 0 {
                    VisualEffect(material: .hudWindow).opacity(0.5)
                    LinearGradient(colors: [Theme.white(0.045), Theme.white(0.018)], startPoint: .top, endPoint: .bottom)
                } else {
                    Color.rgb(17, 17, 21)
                }
            }
        }
        .overlay(alignment: .top) {
            LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: accent.glow(), location: 0.18),
                .init(color: .clear, location: 0.42),
            ], startPoint: .leading, endPoint: .trailing)
            .frame(height: 1)
            .opacity(0.7)
            .allowsHitTesting(false)
        }
        .overlay {
            shape.strokeBorder(Theme.white(0.09))
            shape.strokeBorder(LinearGradient(colors: [Theme.white(0.06), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.02)))
        }
        .clipShape(shape)
        // 0 24px 60px -32px rgba(0,0,0,.8): negative spread → inset shadow source.
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 22, y: 20)
    }

    @ViewBuilder
    private var skeleton: some View {
        Group {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(Theme.white(0.02))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.white(0.06)))
                .frame(height: 224)
            GeometryReader { g in
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Theme.white(0.02))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.white(0.06)))
                    .frame(width: g.size.width * 2 / 3)
            }
            .frame(height: 36)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.white(0.02))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.white(0.06)))
                .frame(height: 480)
        }
        .modifier(OfflinePulseModifier())
    }
}

/// Tailwind `animate-pulse` (opacity 1 ↔ .5, 2s).
private struct OfflinePulseModifier: ViewModifier {
    @State private var dim = false
    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.5 : 1)
            .onAppear {
                withAnimation(.timingCurve(0.4, 0, 0.6, 1, duration: 1).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}
