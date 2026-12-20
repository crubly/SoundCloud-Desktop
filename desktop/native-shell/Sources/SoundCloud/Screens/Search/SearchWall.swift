import SwiftUI

// MARK: - Wall geometry (components/search/Wall.tsx)

enum SearchWallGeometry {
    static let gap: CGFloat = 12
    static let minCols = 2
    static let maxCols = 10

    static func target(_ width: CGFloat) -> CGFloat {
        if width >= 2200 { return 252 }
        if width >= 1600 { return 224 }
        if width >= 1100 { return 198 }
        return 172
    }

    /// `computeGrid(el.clientWidth)` — clientWidth includes the px-4 padding,
    /// so rows are a hair taller than the 1fr columns, exactly like the CSS.
    static func grid(_ clientWidth: CGFloat) -> (columns: Int, colW: CGFloat, rowH: CGFloat) {
        guard clientWidth > 0 else { return (4, 198, 198) }
        let t = target(clientWidth)
        let cols = max(minCols, min(maxCols, Int(((clientWidth + gap) / (t + gap)).rounded(.down))))
        let rowH = (clientWidth - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let inner = clientWidth - 32
        let colW = (inner - gap * CGFloat(cols - 1)) / CGFloat(cols)
        return (cols, colW, rowH)
    }

    struct Placement { let index: Int; let col: Int; let row: Int; let span: Int }
    struct Block: Identifiable {
        let id: Int // first row
        let rows: Int
        let placements: [Placement]
    }

    /// `grid-auto-flow: dense` packing of 1×1 / 2×2 cells, then split into
    /// row-blocks no 2×2 crosses, so the wall can be rendered lazily.
    static func pack(_ heroes: [Bool], columns: Int) -> [Block] {
        var occ: [[Bool]] = []
        var firstFree = 0
        var placements: [Placement] = []
        func ensure(_ r: Int) { while occ.count <= r { occ.append(Array(repeating: false, count: columns)) } }
        func free(_ r: Int, _ c: Int) -> Bool { ensure(r); return !occ[r][c] }

        for (i, hero) in heroes.enumerated() {
            let span = hero && columns >= 2 ? 2 : 1
            var r = firstFree
            search: while true {
                for c in 0...(columns - span) {
                    var ok = true
                    for dr in 0..<span { for dc in 0..<span where !free(r + dr, c + dc) { ok = false } }
                    if ok {
                        for dr in 0..<span { for dc in 0..<span { occ[r + dr][c + dc] = true } }
                        placements.append(Placement(index: i, col: c, row: r, span: span))
                        break search
                    }
                }
                r += 1
            }
            while firstFree < occ.count, !occ[firstFree].contains(false) { firstFree += 1 }
        }

        let rowCount = (placements.map { $0.row + $0.span }.max() ?? 0)
        guard rowCount > 0 else { return [] }
        var crosses = Set<Int>() // boundary after row r is crossed by a hero
        for p in placements where p.span == 2 { crosses.insert(p.row) }
        var byRow: [Int: [Placement]] = [:]
        for p in placements { byRow[p.row, default: []].append(p) }

        var blocks: [Block] = []
        var start = 0
        for r in 0..<rowCount where !crosses.contains(r) || r == rowCount - 1 {
            let ps = (start...r).flatMap { byRow[$0] ?? [] }
            blocks.append(Block(id: start, rows: r - start + 1, placements: ps))
            start = r + 1
        }
        return blocks
    }
}

/// Which tile the cursor is sampling (`.tg-wall:has(.tg-tile:hover)` dimming).
@MainActor
@Observable
final class SearchWallHover {
    var urn: String?
}

// MARK: - Wall

struct SearchWall: View {
    let items: [SearchWallItem]
    let width: CGFloat
    let isLoading: Bool
    let hasMore: Bool
    let isFetchingMore: Bool
    let onLoadMore: () -> Void
    let onDive: (Track) -> Void
    @State private var hover = SearchWallHover()

    var body: some View {
        let g = SearchWallGeometry.grid(width)
        let showSkeleton = isLoading && items.isEmpty
        let heroes: [Bool] = showSkeleton
            ? (0..<max(g.columns * 5, 18)).map(SearchUtils.isHeroIndex)
            : items.map(\.hero)
        let blocks = SearchWallGeometry.pack(heroes, columns: g.columns)
        let queue = items.map(\.track)

        LazyVStack(spacing: SearchWallGeometry.gap) {
            ForEach(blocks) { block in
                ZStack(alignment: .topLeading) {
                    ForEach(block.placements, id: \.index) { p in
                        let w = g.colW * CGFloat(p.span) + SearchWallGeometry.gap * CGFloat(p.span - 1)
                        let h = g.rowH * CGFloat(p.span) + SearchWallGeometry.gap * CGFloat(p.span - 1)
                        Group {
                            if showSkeleton {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Theme.white(0.04))
                                    .modifier(SearchSkeletonPulse())
                            } else {
                                SearchCoverTile(item: items[p.index], size: CGSize(width: w, height: h),
                                                queue: queue, hover: hover, onDive: onDive)
                            }
                        }
                        .frame(width: w, height: h)
                        .zIndex(!showSkeleton && hover.urn == items[p.index].id ? 5 : 0)
                        .offset(x: CGFloat(p.col) * (g.colW + SearchWallGeometry.gap),
                                y: CGFloat(p.row - block.id) * (g.rowH + SearchWallGeometry.gap))
                    }
                }
                .frame(width: max(0, width - 32),
                       height: CGFloat(block.rows) * g.rowH + CGFloat(block.rows - 1) * SearchWallGeometry.gap,
                       alignment: .topLeading)
                .zIndex(block.placements.contains { !showSkeleton && hover.urn == items[$0.index].id } ? 5 : 0)
            }
            if !showSkeleton && hasMore {
                SearchSentinel(key: items.count, onLoadMore: onLoadMore)
            }
        }
        .padding(.horizontal, 16)
        .onDisappear { SearchPreview.shared.stop() }
    }
}

/// `InfiniteSentinel` — fires while visible and again each time the list grows
/// (covers the "auto-fill an under-filled screen" effect).
struct SearchSentinel: View {
    let key: Int
    let onLoadMore: () -> Void
    var body: some View {
        Color.clear.frame(height: 32)
            .task(id: key) { onLoadMore() }
    }
}

// MARK: - CoverTile

private let tileEase = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)

struct SearchCoverTile: View {
    let item: SearchWallItem
    let size: CGSize
    let queue: [Track]
    let hover: SearchWallHover
    let onDive: ((Track) -> Void)?

    @State private var player = PlayerStore.shared
    @State private var preview = SearchPreview.shared
    @State private var breath = false
    @Environment(\.accent) private var accent

    var body: some View {
        let track = item.track
        let hero = item.hero
        let vibe = item.kind == .vibe
        let hovered = hover.urn == item.id
        let dimmed = hover.urn != nil && !hovered
        let isThis = player.currentTrack?.urn == track.urn
        let isThisPlaying = isThis && player.isPlaying
        let previewing = preview.activeUrn == track.urn
        let perf = SearchPerf.current
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let lift: CGFloat = hovered ? (vibe ? 1.06 : 1.05) : (vibe ? 1.02 : 1)

        ZStack {
            if vibe {
                if perf.blur(18) <= 0 {
                    shape.strokeBorder(accent, lineWidth: 1.5)
                        .opacity(hovered ? 1 : 0)
                        .animation(.easeOut(duration: 0.5), value: hovered)
                } else {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(RadialGradient(colors: [accent.glow(), .clear], center: .center,
                                             startRadius: 0, endRadius: max(size.width, size.height) * 0.42))
                        .padding(-6)
                        .blur(radius: perf.blur(18) / 2)
                        .blendMode(.screen)
                        .opacity(hovered ? 1 : 0.5)
                        .animation(.easeOut(duration: 0.7), value: hovered)
                        .allowsHitTesting(false)
                }
            }

            ZStack {
                // .tg-lift
                ZStack {
                    ArtworkImage(url: track.artworkUrl, size: hero ? "t500x500" : "t300x300") {
                        LinearGradient(colors: [Theme.white(0.06), Theme.white(0.01)],
                                       startPoint: UnitPoint(x: 0.18, y: 0.1), endPoint: UnitPoint(x: 0.82, y: 0.9))
                    }
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(hovered ? 1.08 : 1)
                    .animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.7), value: hovered)

                    // Title/artist reveal.
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title)
                            .font(.ui(hero ? 14 : 12, .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track.artistName)
                            .font(.ui(11))
                            .foregroundStyle(Theme.white(0.55))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.top, 32)
                    .padding(.bottom, 10)
                    .background(LinearGradient(colors: [.black.opacity(0.78), .clear], startPoint: .bottom, endPoint: .top))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(hovered ? 1 : 0)
                    .animation(.easeInOut(duration: 0.5), value: hovered)
                    .allowsHitTesting(false)

                    if vibe {
                        Icon("Sparkles", size: hero ? 16 : 12)
                            .foregroundStyle(accent.opacity(hovered ? 1 : 0.7))
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .animation(.easeInOut(duration: 0.3), value: hovered)
                    }

                    // Play affordance
                    let d: CGFloat = hero ? 40 : 30
                    Icon(isThisPlaying ? "Pause" : "Play", size: hero ? 18 : 14, filled: true)
                        .foregroundStyle(.white)
                        .offset(x: isThisPlaying ? 0 : 1)
                        .frame(width: d, height: d)
                        .background(Circle().fill(.black.opacity(0.62)))
                        .overlay(Circle().strokeBorder(Theme.white(0.18), lineWidth: 0.5))
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .opacity(isThisPlaying || hovered ? 1 : 0)
                        .animation(.easeInOut(duration: 0.3), value: hovered)
                        .allowsHitTesting(false)

                    if hero, let onDive {
                        Button {
                            SearchPreview.shared.hardStop()
                            onDive(track)
                        } label: {
                            HStack(spacing: 4) {
                                Icon("Compass", size: 12)
                                Text(L("search.dive")).font(.ui(11))
                            }
                            .foregroundStyle(Theme.white(0.85))
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Capsule().fill(.black.opacity(0.62)))
                            .overlay(Capsule().strokeBorder(Theme.white(0.18), lineWidth: 0.5))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .opacity(hovered ? 1 : 0)
                        .animation(.easeInOut(duration: 0.3), value: hovered)
                    }
                }
                .frame(width: size.width, height: size.height)
                .background(Theme.white(0.03))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.white(hovered ? 0.10 : 0.06), lineWidth: 0.5))
                .shadow(color: .black.opacity(hovered ? 0.55 : 0.45), radius: hovered ? 35 : 16, y: hovered ? 28 : 14)
                .scaleEffect(lift)
                .offset(y: hovered ? -4 : 0)
                .animation(tileEase, value: hovered)

                // Rings live outside the lift so they don't inflate.
                if isThis {
                    shape.strokeBorder(accent, lineWidth: 2)
                        .shadow(color: accent.glow(), radius: 12)
                        .allowsHitTesting(false)
                }
                if previewing {
                    SearchPreviewRing(size: size, color: accent)
                }
            }
            .scaleEffect(breath ? 1 : 0.972)
            .opacity(breath ? 1 : 0.9)
        }
        .frame(width: size.width, height: size.height)
        .opacity(dimmed ? 0.55 : 1)
        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6), value: dimmed)
        .contentShape(Rectangle())
        .onHover { h in
            if h {
                hover.urn = item.id
                SearchPreview.shared.start(track)
            } else if hover.urn == item.id {
                hover.urn = nil
                SearchPreview.shared.stop()
            }
        }
        .onTapGesture {
            SearchPreview.shared.hardStop()
            if isThis { player.togglePlay() } else { player.play(track, queue: queue) }
        }
        .contextMenu { TrackContextMenu(track: track) }
        .onAppear {
            guard perf.idleAnim else { breath = true; return }
            let h = SearchUtils.hashStr(track.urn)
            let dur = 7 + Double(h % 35) / 10
            let delay = Double(h % 90) / 10
            withAnimation(.easeInOut(duration: dur / 2).repeatForever(autoreverses: true).delay(delay)) {
                breath = true
            }
        }
    }
}

/// 15s accent arc sweeping around the tile while a hover preview plays.
private struct SearchPreviewRing: View {
    let size: CGSize
    let color: Color
    @State private var progress: CGFloat = 0

    var body: some View {
        let sx = size.width / 100, sy = size.height / 100
        let s = (sx + sy) / 2
        RoundedRectangle(cornerRadius: 7 * s, style: .continuous)
            .inset(by: 1.5 * s)
            .trim(from: 0, to: progress)
            .stroke(color, lineWidth: 2.6 * s)
            .shadow(color: color.glow(), radius: 5)
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.linear(duration: SearchPreview.windowSecs)) { progress = 1 }
            }
    }
}

// MARK: - BrowseCategories

struct SearchBrowseCategories: View {
    let viewportWidth: CGFloat
    let onSelect: (String) -> Void

    private static let tiles: [(String, String)] = [
        ("#f2467c", "#ff7aa2"), ("#4a7de8", "#7fa4ff"), ("#e8532b", "#ff8a5c"), ("#12b35b", "#46d985"),
        ("#c0188e", "#e65bc0"), ("#e5b200", "#ffd23f"), ("#8a3ffc", "#b78bff"), ("#1aa7b8", "#4fd6e6"),
    ]

    var body: some View {
        // grid-cols-2 md:grid-cols-3 xl:grid-cols-4 (viewport breakpoints)
        let cols = viewportWidth >= 1280 ? 4 : viewportWidth >= 768 ? 3 : 2
        VStack(alignment: .leading, spacing: 12) {
            Text(L("search.browseCategories"))
                .font(.ui(15, .semibold))
                .foregroundStyle(.white)
                .frame(height: 22.5) // line-height 1.5
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: cols), spacing: 16) {
                ForEach(Array(SearchUtils.genres.enumerated()), id: \.element.key) { i, g in
                    let pair = Self.tiles[i % Self.tiles.count]
                    SearchCategoryTile(label: g.label, a: Color(hex: pair.0)!, b: Color(hex: pair.1)!) {
                        onSelect(g.key)
                    }
                }
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 8)
        .padding(.bottom, 24)
    }
}

private struct SearchCategoryTile: View {
    let label: String
    let a: Color
    let b: Color
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ui(14, .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 88, maxHeight: 88, alignment: .bottomLeading)
                .background(LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .scaleEffect(hover ? 1.03 : 1)
                .animation(.easeInOut(duration: 0.2), value: hover)
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
    }
}

// MARK: - EntityStrip

struct SearchEntityStrip: View {
    let items: [SearchEntity]

    var body: some View {
        if !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { SearchEntityChip(item: $0) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: 0.02),
                .init(color: .black, location: 0.96), .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing))
        }
    }
}

private struct SearchEntityChip: View {
    let item: SearchEntity
    @State private var hover = false

    var body: some View {
        Button { Router.shared.go(item.route) } label: {
            HStack(spacing: 10) {
                ArtworkImage(url: item.image, size: "t120x120") {
                    ZStack {
                        Theme.white(0.05)
                        Text(item.label.prefix(1).uppercased())
                            .font(.ui(13, .bold)).foregroundStyle(Theme.white(0.4))
                    }
                }
                .frame(width: 36, height: 36)
                .background(Theme.white(0.05))
                .clipShape(RoundedRectangle(cornerRadius: item.round ? 18 : 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.label)
                        .font(.ui(12.5))
                        .foregroundStyle(hover ? .white : Theme.white(0.8))
                        .lineLimit(1)
                        .frame(maxWidth: 140, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                    if let sub = item.sub, !sub.isEmpty {
                        Text(sub).font(.ui(10.5)).foregroundStyle(Theme.white(0.35)).lineLimit(1)
                    }
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 14)
            .padding(.vertical, 4)
            .background(Capsule().fill(hover ? Theme.white(0.06) : .clear))
            .overlay(Capsule().strokeBorder(Theme.white(0.08), lineWidth: 0.5))
            .contentShape(Capsule())
            .animation(.easeInOut(duration: 0.3), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - EmptyState

struct SearchEmptyState<IconView: View>: View {
    @ViewBuilder var icon: () -> IconView
    let title: String
    let bodyText: String
    var cta: String?
    var ctaIcon: String?
    var onAction: (() -> Void)?
    @Environment(\.accent) private var accent

    var body: some View {
        VStack(spacing: 20) {
            icon()
                .foregroundStyle(accent)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.white(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 0.5))
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(accent.glow()).blur(radius: 15))
            VStack(spacing: 6) {
                Text(title)
                    .font(.ui(18, .bold))
                    .foregroundStyle(Theme.white(0.9))
                Text(bodyText)
                    .font(.ui(13))
                    .lineSpacing(13 * 0.625 - 3)
                    .foregroundStyle(Theme.white(0.45))
            }
            .multilineTextAlignment(.center)
            if let cta, let onAction {
                SearchAccentCTA(label: cta, icon: ctaIcon, action: onAction)
            }
        }
        .padding(40)
        .frame(maxWidth: 460)
        .modifier(SearchGlassPlaque())
        .padding(.horizontal, 16)
        .padding(.top, 56)
        .frame(maxWidth: .infinity)
    }
}

/// Gradient accent pill with a hover sheen sweep.
struct SearchAccentCTA: View {
    let label: String
    var icon: String?
    let action: () -> Void
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Icon(icon, size: 15) }
                Text(label).font(.ui(13, .semibold))
            }
            .foregroundStyle(SearchAccent.contrast)
            .padding(.horizontal, 24)
            .frame(height: 44)
            .background(LinearGradient(colors: [accent, SearchAccent.hover], startPoint: .top, endPoint: .bottom))
            .overlay {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, Theme.white(0.25), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width)
                        .offset(x: hover ? g.size.width : -g.size.width)
                        .animation(.easeInOut(duration: 0.7), value: hover)
                }
            }
            .overlay(alignment: .top) {
                Capsule().strokeBorder(LinearGradient(colors: [Theme.white(0.25), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.1)), lineWidth: 1)
            }
            .clipShape(Capsule())
            .shadow(color: accent.glow(), radius: 16, y: 12)
            .scaleEffect(hover ? 1.03 : 1)
            .animation(.easeInOut(duration: 0.5), value: hover)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: 0.97))
        .onHover { hover = $0 }
    }
}

// MARK: - GenreTicker (kept for parity; the page uses BrowseCategories)

struct SearchGenreTicker: View {
    var genres: [SearchGenreChip]?
    let onSelect: (String) -> Void
    @State private var paused = false
    @State private var contentWidth: CGFloat = 0
    @State private var pausedAt: Date?
    @State private var pauseOffset: TimeInterval = 0

    var body: some View {
        let base = (genres?.count ?? 0) >= 4 ? genres! : SearchUtils.genres
        let reps = max(2, Int((28.0 / Double(base.count)).rounded(.up)))
        let wide = Array(repeating: base, count: reps).flatMap { $0 }
        let chips = wide + wide
        TimelineView(.animation(paused: paused || !SearchPerf.current.idleAnim)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate - pauseOffset
            let phase = (t.truncatingRemainder(dividingBy: 60)) / 60
            HStack(spacing: 20) {
                ForEach(Array(chips.enumerated()), id: \.offset) { _, g in
                    SearchTickerChip(chip: g) { onSelect(g.key) }
                }
            }
            .fixedSize()
            .background(GeometryReader { geo in Color.clear.onAppear { contentWidth = geo.size.width } })
            .offset(x: -CGFloat(phase) * contentWidth / 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 28)
        .clipped()
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.05),
            .init(color: .black, location: 0.95), .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing))
        .onHover { h in
            if h { pausedAt = Date() } else if let p = pausedAt { pauseOffset += Date().timeIntervalSince(p); pausedAt = nil }
            paused = h
        }
    }
}

private struct SearchTickerChip: View {
    let chip: SearchGenreChip
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(chip.color).frame(width: 6, height: 6)
                    .shadow(color: chip.color, radius: 4)
                    .scaleEffect(hover ? 1.5 : 1)
                Text(chip.label).font(.ui(12)).foregroundStyle(Theme.white(hover ? 0.9 : 0.45))
            }
            .animation(.easeInOut(duration: 0.3), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
