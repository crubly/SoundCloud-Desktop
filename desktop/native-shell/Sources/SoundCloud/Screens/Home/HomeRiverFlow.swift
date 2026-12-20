import SwiftUI

// `river/RiverFlow.tsx` + `RiverSection.tsx` + `RiverBraid.tsx`.

enum HomeAnchorKind { case node, branch, delta }

struct HomeAnchorInfo: Equatable {
    var frame: CGRect
    var kind: HomeAnchorKind
    var order: Int
}

private struct HomeAnchorKey: PreferenceKey {
    static var defaultValue: [String: HomeAnchorInfo] = [:]
    static func reduce(value: inout [String: HomeAnchorInfo], nextValue: () -> [String: HomeAnchorInfo]) {
        value.merge(nextValue()) { $1 }
    }
}

private let homeRiverSpace = "home-river"
private let homeAnchorOrder: [String: Int] = [
    "wave": 1, "top_artists": 2, "fresh_drops": 3, "same_vibe": 4, "adjacent": 5, "deep_cuts": 6, "delta": 9,
]

private extension View {
    func homeRiverAnchor(_ id: String, _ kind: HomeAnchorKind) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: HomeAnchorKey.self, value: [
                id: HomeAnchorInfo(frame: g.frame(in: .named(homeRiverSpace)), kind: kind, order: homeAnchorOrder[id] ?? 8),
            ])
        })
    }
}

// MARK: RiverSection

struct HomeRiverSection<Content: View>: View {
    enum Tone { case open, panel, deep }
    let title: String
    let why: String
    var tone: Tone = .open
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.ui(21, .bold))
                    .tracking(-0.015 * 21)
                    .foregroundStyle(Theme.white(0.92))
                Text(why)
                    .font(.ui(13))
                    .foregroundStyle(Theme.white(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 16)

            switch tone {
            case .open:
                content()
            case .panel, .deep:
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                content()
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(shape.fill(tone == .deep ? Color.rgb(5, 5, 8, 0.55) : Theme.white(0.025)))
                    .overlay(shape.strokeBorder(Theme.white(tone == .deep ? 0.05 : 0.07), lineWidth: 1))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: RiverFlow

struct HomeRiverFlow: View {
    let tint: [HomeRGB]
    @State private var model = HomeRiverModel.shared
    @State private var auth = AuthStore.shared
    @State private var player = PlayerStore.shared
    @State private var likes = LikesStore.shared
    @State private var refreshing = false
    @State private var anchors: [String: HomeAnchorInfo] = [:]
    @State private var width: CGFloat = 1000

    var body: some View {
        if auth.isAuthenticated {
            content
                .task { await model.load() }
                .onChange(of: player.queueIndex) { _, _ in model.maybeRefill() }
                .onChange(of: player.queue.count) { _, _ in model.maybeRefill() }
                .onChange(of: player.currentTrack?.urn) { _, _ in model.maybeRefill() }
                .onChange(of: player.isPlaying) { _, _ in model.maybeRefill() }
        }
    }

    private var content: some View {
        _ = likes.version
        let clusters = model.filteredClusters
        let all = model.filteredAllTracks
        let byId = Dictionary(clusters.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let wave = byId["wave"]
        let waveTrack = player.currentTrack ?? all.first
        let isCurrent = player.currentTrack != nil && waveTrack?.urn == player.currentTrack?.urn
        let queue: [Track] = (wave?.tracks.isEmpty == false) ? wave!.tracks : !all.isEmpty ? all : waveTrack.map { [$0] } ?? []
        let showCold = !model.isLoading && clusters.isEmpty

        return VStack(alignment: .leading, spacing: 0) {
            HomeEstuaryDeck(
                track: waveTrack, queue: queue, isCurrent: isCurrent, model: model,
                spinning: refreshing || model.isFetching,
                onRefresh: {
                    refreshing = true
                    Task {
                        await model.load(force: true)
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        refreshing = false
                    }
                },
                onPlayWave: { if let f = all.first { player.play(f, queue: all) } },
                canPlay: !all.isEmpty
            )
            .zIndex(1) // language popover overflows onto the river below

            if model.isLoading {
                HomeClusterSkeleton().padding(.top, 40)
            } else if showCold {
                HomeClusterEmpty().padding(.top, 40)
            } else {
                river(byId: byId)
                    .padding(.top, 48)
            }
        }
    }

    private func river(byId: [String: HomeCluster]) -> some View {
        let lg = width >= 736
        let topArtists = byId["top_artists"], fresh = byId["fresh_drops"]
        let sameVibe = byId["same_vibe"], adjacent = byId["adjacent"], deep = byId["deep_cuts"]
        let wave = byId["wave"]
        return VStack(alignment: .leading, spacing: 48) {
            if let wave {
                HomeRiverSection(title: title("wave"), why: why("wave")) {
                    HomeWaveSchedule(tracks: wave.tracks, twoColumns: lg)
                }
                .homeRiverAnchor("wave", .node)
            }

            if topArtists != nil || fresh != nil {
                pairRow(lg: lg, leftId: "top_artists", left: topArtists.map { c in
                    AnyView(HomeRiverSection(title: title("top_artists"), why: why("top_artists")) { artistsBody(c) })
                }, rightId: "fresh_drops", right: fresh.map { c in
                    AnyView(HomeRiverSection(title: title("fresh_drops"), why: why("fresh_drops"), tone: .panel) {
                        HomeReleaseBrook(tracks: c.tracks)
                    })
                })
            }

            if sameVibe != nil || adjacent != nil {
                pairRow(lg: lg, leftId: "same_vibe", left: sameVibe.map { c in
                    AnyView(HomeRiverSection(title: title("same_vibe"), why: why("same_vibe")) { HomeVibeShelf(tracks: c.tracks) })
                }, rightId: "adjacent", right: adjacent.map { c in
                    AnyView(HomeRiverSection(title: title("adjacent"), why: why("adjacent"), tone: .panel) {
                        if c.neighbors?.isEmpty == false {
                            HomeNeighborsRow(cluster: c, model: model)
                        } else {
                            HomeClusterRow(tracks: c.tracks)
                        }
                    })
                })
            }

            if let deep {
                HomeRiverSection(title: title("deep_cuts"), why: why("deep_cuts"), tone: .deep) {
                    HomeDeepShelf(tracks: deep.tracks)
                }
                .homeRiverAnchor("deep_cuts", .node)
            }

            HomeDeltaNote().homeRiverAnchor("delta", .delta)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .coordinateSpace(name: homeRiverSpace)
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { width = g.size.width }
                    .onChange(of: g.size.width) { _, w in width = w }
                if lg {
                    HomeRiverBraid(anchors: anchors, size: g.size, tint: tint)
                }
            }
        }
        .onPreferenceChange(HomeAnchorKey.self) { anchors = $0 }
    }

    /// `grid lg:grid-cols-12` — 7/5 split (or a single 12-col cell).
    @ViewBuilder
    private func pairRow(lg: Bool, leftId: String, left: AnyView?, rightId: String, right: AnyView?) -> some View {
        if lg {
            let gap: CGFloat = 32
            let col = (width - gap * 11) / 12
            HStack(alignment: .top, spacing: gap) {
                if let left {
                    left.frame(width: right != nil ? col * 7 + gap * 6 : nil)
                        .frame(maxWidth: right != nil ? nil : .infinity, alignment: .leading)
                        .homeRiverAnchor(leftId, .node)
                }
                if let right {
                    right.frame(maxWidth: .infinity, alignment: .leading)
                        .homeRiverAnchor(rightId, left != nil ? .branch : .node)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 40) {
                if let left { left.homeRiverAnchor(leftId, .node) }
                if let right { right.homeRiverAnchor(rightId, left != nil ? .branch : .node) }
            }
        }
    }

    @ViewBuilder
    private func artistsBody(_ c: HomeCluster) -> some View {
        if c.neighbors?.isEmpty == false {
            HomeArtistWire(cluster: c, model: model)
        } else {
            HomeClusterRow(tracks: c.tracks)
        }
    }

    private func title(_ id: String) -> String { L("soundwave.home.cluster.\(id)") }
    private func why(_ id: String) -> String { L("soundwave.home.cluster.\(id)Desc") }
}

// MARK: Delta / skeleton / empty

private struct HomeDeltaNote: View {
    var body: some View {
        Text("∞ · \(L("soundwave.river.deltaNote"))")
            .font(.system(size: 12, design: .monospaced))
            .tracking(0.04 * 12)
            .foregroundStyle(Theme.white(0.4))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.white(0.1), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
    }
}

private struct HomeClusterSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        HomeSkeleton().frame(width: 24, height: 24)
                        HomeSkeleton(radius: 4).frame(width: 128, height: 16)
                    }
                    .padding(.leading, 4)
                    HStack(spacing: 12) {
                        ForEach(0..<6, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 0) {
                                HomeSkeleton().aspectRatio(1, contentMode: .fit)
                                HomeSkeleton(radius: 4).frame(width: 120, height: 12).padding(.top, 10)
                                HomeSkeleton(radius: 4).frame(width: 80, height: 10).padding(.top, 6)
                            }
                            .frame(width: 160)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                }
            }
        }
    }
}

private struct HomeClusterEmpty: View {
    var body: some View {
        VStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.white(0.04))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.white(0.08), lineWidth: 0.5))
                .overlay(Icon("Sparkles", size: 20).foregroundStyle(HomeAccent.current.color))
                .frame(width: 64, height: 64)
            VStack(spacing: 6) {
                Text(L("soundwave.coldTitle")).font(.ui(13, .semibold)).foregroundStyle(Theme.white(0.7))
                    .frame(minHeight: 19.5) // line-height 1.5
                Text(L("soundwave.coldDesc")).font(.ui(11.5)).lineSpacing(3).foregroundStyle(Theme.white(0.35))
                    .padding(.vertical, 1.5) // leading-relaxed half-leading
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 384)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }
}

// MARK: RiverBraid

/// The river SVG under the sections: glow → mid → core → two running dash lanes,
/// branches to the right tributaries, node dots.
struct HomeRiverBraid: View {
    let anchors: [String: HomeAnchorInfo]
    let size: CGSize
    let tint: [HomeRGB]

    struct Geo {
        var path: Path
        var branches: [Path]
        var nodes: [CGPoint]
        var bbox: CGRect
    }

    private var geo: Geo? {
        let w = size.width, h = size.height
        guard w > 0, h > 0 else { return nil }
        let sorted = anchors.values.sorted { $0.order < $1.order }
        let channel = sorted.filter { $0.kind != .branch }
        guard !channel.isEmpty else { return nil }
        var pts = [CGPoint(x: w * 0.56, y: -36)]
        for a in channel {
            pts.append(a.kind == .delta
                ? CGPoint(x: a.frame.minX + a.frame.width / 2, y: a.frame.minY + 18)
                : CGPoint(x: a.frame.minX + 26, y: a.frame.minY + 12))
        }
        var p = Path()
        p.move(to: pts[0])
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let dy = b.y - a.y
            let bulge = (i % 2 == 1 ? 1 : -1) * min(170, abs(dy) * 0.55)
            p.addCurve(to: b,
                       control1: CGPoint(x: a.x + bulge, y: a.y + dy * 0.45),
                       control2: CGPoint(x: b.x + bulge * 0.5, y: b.y - dy * 0.45))
        }
        var branches: [Path] = []
        for a in sorted where a.kind == .branch {
            let tx = a.frame.minX + 14, ty = a.frame.minY + 46
            var sx = pts[0].x
            for q in pts where q.y <= ty { sx = q.x }
            let sy = ty - 170
            var bp = Path()
            bp.move(to: CGPoint(x: sx, y: sy))
            bp.addCurve(to: CGPoint(x: tx, y: ty), control1: CGPoint(x: sx + 60, y: sy + 90), control2: CGPoint(x: tx - 160, y: ty))
            branches.append(bp)
        }
        return Geo(path: p, branches: branches, nodes: Array(pts.dropFirst()), bbox: p.boundingRect)
    }

    private let pad: CGFloat = 90

    var body: some View {
        if let geo {
            let accent = HomeAccent.current
            let c0 = tint.first?.color() ?? accent.color
            let c1 = tint.count > 1 ? tint[1].color() : c0
            let c2 = tint.count > 2 ? tint[2].color() : c1
            let grad = Gradient(stops: [
                .init(color: c0.opacity(0.8), location: 0),
                .init(color: c1.opacity(0.55), location: 0.5),
                .init(color: c2.opacity(0.3), location: 1),
            ])
            ZStack {
                // Static layers: bloom, mid, core, branches, nodes.
                Canvas { ctx, _ in
                    ctx.translateBy(x: pad, y: pad)
                    let shading = GraphicsContext.Shading.linearGradient(grad, startPoint: CGPoint(x: 0, y: geo.bbox.minY), endPoint: CGPoint(x: 0, y: geo.bbox.maxY))
                    if HomePerf.bloom {
                        var g = ctx; g.opacity = 0.085
                        g.stroke(geo.path, with: shading, style: StrokeStyle(lineWidth: 72, lineCap: .round))
                        var m = ctx; m.opacity = 0.1
                        m.stroke(geo.path, with: shading, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    }
                    var core = ctx; core.opacity = 0.75
                    core.stroke(geo.path, with: shading, style: StrokeStyle(lineWidth: 1.7))
                    for b in geo.branches {
                        var bc = ctx; bc.opacity = 0.35
                        let bs = GraphicsContext.Shading.linearGradient(grad, startPoint: CGPoint(x: 0, y: b.boundingRect.minY), endPoint: CGPoint(x: 0, y: b.boundingRect.maxY))
                        bc.stroke(b, with: bs, style: StrokeStyle(lineWidth: 1.2))
                    }
                    for n in geo.nodes {
                        ctx.fill(Path(ellipseIn: CGRect(x: n.x - 9, y: n.y - 9, width: 18, height: 18)), with: .color(accent.rgb.color(0.1)))
                        ctx.fill(Path(ellipseIn: CGRect(x: n.x - 2.8, y: n.y - 2.8, width: 5.6, height: 5.6)), with: .color(accent.rgb.color(0.6)))
                    }
                }
                // Running current: two dash lanes (18s / 9s loops).
                if HomePerf.idleAnim {
                    HomeTicker(fps: 30) { t in
                        Canvas { ctx, _ in
                            ctx.translateBy(x: pad, y: pad)
                            let o1 = -680 * (t / 18).truncatingRemainder(dividingBy: 1)
                            let o2 = -640 * (t / 9).truncatingRemainder(dividingBy: 1)
                            var a = ctx; a.opacity = 0.5
                            a.stroke(geo.path, with: .color(accent.color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [3, 15], dashPhase: o1))
                            var b = ctx; b.opacity = 0.75
                            b.stroke(geo.path, with: .color(accent.hover), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [2, 30], dashPhase: o2))
                        }
                    }
                }
            }
            .frame(width: size.width + pad * 2, height: size.height + pad * 2)
            .offset(x: -pad, y: -pad)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
        }
    }
}
