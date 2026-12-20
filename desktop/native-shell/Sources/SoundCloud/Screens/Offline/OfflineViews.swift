import SwiftUI

// MARK: - Palette / type / motion helpers

enum OfflineTW {
    static let emerald400 = Color(hex: "#34d399")!
    static let emerald200 = Color(hex: "#a7f3d0")!
    static let sky400 = Color(hex: "#38bdf8")!
    static let sky200 = Color(hex: "#bae6fd")!
    static let amber400 = Color(hex: "#fbbf24")!
    static let amber200 = Color(hex: "#fde68a")!
    static let rose400 = Color(hex: "#fb7185")!
    static let rose300 = Color(hex: "#fda4af")!
    static let rose200 = Color(hex: "#fecdd3")!
    static let ink = Color.rgb(10, 10, 12)
}

extension Font {
    static func offlineMono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// CSS keyframe loop driven by a TimelineView (`phase` 0..1). `offset` is the
/// negative CSS animation-delay in seconds.
struct OfflineLoop<Content: View>: View {
    let period: Double
    var offset: Double = 0
    var active = true
    @ViewBuilder let content: (Double) -> Content

    var body: some View {
        if active && SearchPerf.current.idleAnim {
            TimelineView(.animation) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate + offset
                content(t.truncatingRemainder(dividingBy: period) / period)
            }
        } else {
            content(0)
        }
    }
}

enum OfflineKeyframes {
    /// `off-pulse` 0/100% 1 · 50% .35 (ease-in-out).
    static func pulse(_ p: Double) -> Double { 1 - 0.65 * (1 - cos(2 * .pi * p)) / 2 }
    /// `off-pulse` under `steps(2)`.
    static func pulseSteps(_ p: Double) -> Double { p < 0.5 ? 1 : 0.35 }
    /// `off-flicker`.
    static func flicker(_ p: Double) -> Double {
        let k: [(Double, Double)] = [(0, 0.5), (0.38, 0.85), (0.62, 0.6), (0.8, 0.92), (1, 0.5)]
        for i in 1..<k.count where p <= k[i].0 {
            let (t0, v0) = k[i - 1], (t1, v1) = k[i]
            let x = (p - t0) / (t1 - t0)
            let e = x * x * (3 - 2 * x)
            return v0 + (v1 - v0) * e
        }
        return 0.5
    }
    static func easeInOut(_ p: Double) -> Double { p * p * (3 - 2 * p) }
}

// MARK: - OfflineHead

struct OfflineHead: View {
    let online: Bool
    let pending: Int
    let failed: Int
    let viewport: CGFloat
    let onTryOnline: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("offline.kicker").uppercased())
                    .font(.offlineMono(10, .semibold))
                    .tracking(2.4)
                    .foregroundStyle(Theme.white(0.30))
                    .frame(height: 15) // line-height 1.5
                Text(L("offline.title"))
                    .font(.ui(viewport >= 768 ? 34 : 30, .semibold))
                    .tracking(-0.04 * (viewport >= 768 ? 34 : 30))
                    .foregroundStyle(Theme.white(0.94))
                    .frame(height: viewport >= 768 ? 34 : 30) // leading-none
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if pending > 0 || failed > 0 { OfflinePendingChip(pending: pending, failed: failed) }
                OfflineNetChip(online: online)
                if !online { OfflineTryOnlineButton(action: onTryOnline) }
            }
        }
    }
}

private struct OfflinePendingChip: View {
    let pending: Int
    let failed: Int
    @Environment(\.accent) private var accent
    var body: some View {
        HStack(spacing: 6) {
            Icon("Clock", size: 11)
            Text(L("offline.pendingCount", ["count": pending]))
            if failed > 0 {
                Text("· " + L("offline.failedCount", ["count": failed])).foregroundStyle(OfflineTW.rose300.opacity(0.8))
            }
        }
        .font(.offlineMono(10.5, .medium)).monospacedDigit()
        .foregroundStyle(Theme.white(0.70))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(accent.opacity(0.08)))
        .overlay(Capsule().strokeBorder(accent.opacity(0.18)))
    }
}

private struct OfflineNetChip: View {
    let online: Bool
    var body: some View {
        let c = online ? OfflineTW.emerald200.opacity(0.85) : OfflineTW.sky200.opacity(0.85)
        let base = online ? OfflineTW.emerald400 : OfflineTW.sky400
        HStack(spacing: 8) {
            OfflineLoop(period: 2.2, offset: 0.4, active: online) { p in
                Circle().fill(c).frame(width: 6, height: 6).opacity(OfflineKeyframes.pulse(p))
            }
            Icon(online ? "Wifi" : "WifiOff", size: 11)
            Text((online ? L("offline.netOnline") : L("offline.netOffline")).uppercased())
                .tracking(1.26)
        }
        .font(.offlineMono(10.5, .medium))
        .foregroundStyle(c)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(base.opacity(0.07)))
        .overlay(Capsule().strokeBorder(base.opacity(0.25)))
    }
}

private struct OfflineTryOnlineButton: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon("RotateCcw", size: 12)
                Text(L("offline.tryOnline")).font(.ui(12, .semibold))
            }
            .foregroundStyle(Theme.white(hover ? 0.95 : 0.75))
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Capsule().fill(Theme.white(hover ? 0.09 : 0.05)))
            .overlay(Capsule().strokeBorder(Theme.white(hover ? 0.16 : 0.10)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeInOut(duration: 0.15), value: hover)
    }
}

// MARK: - ForgeModule

private struct OfflineChevron: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let i: CGFloat = 0.75
        p.move(to: CGPoint(x: r.minX + i, y: r.minY + i))
        p.addLine(to: CGPoint(x: r.maxX - i, y: r.minY + i))
        p.addLine(to: CGPoint(x: r.maxX - i, y: r.maxY - i))
        return p
    }
}

private struct OfflineBelt: View {
    let active: Bool
    let warm: Bool

    var body: some View {
        let color = warm && active ? SearchAccent.hover : Theme.white(0.30)
        // 1fr grid track: the belt takes the leftover width only — the
        // chevron strip is an overlay so it never widens the layout.
        Color.clear
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 10)
            .overlay(alignment: .leading) {
                OfflineLoop(period: 1.4, active: active) { p in
                    HStack(spacing: 14) {
                        ForEach(0..<16, id: \.self) { _ in
                            OfflineChevron()
                                .stroke(color, lineWidth: 1.5)
                                .frame(width: 7, height: 7)
                                .rotationEffect(.degrees(45))
                                .opacity(active ? 1 : 0.45)
                        }
                    }
                    .fixedSize()
                    .offset(x: -42 + 21 * p, y: 1)
                }
            }
            .clipped()
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.18),
            .init(color: .black, location: 0.82), .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing))
        .padding(.top, 12)
    }
}

private struct OfflineStation: View {
    let label: String
    let value: Int
    let sub: String
    var hot = false
    let viewport: CGFloat
    @Environment(\.accent) private var accent

    var body: some View {
        let burning = hot && value > 0
        let perf = SearchPerf.current
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased())
                .font(.offlineMono(9.5, .semibold))
                .tracking(1.52)
                .foregroundStyle(Theme.white(0.35))
                .lineLimit(1)
                .fixedSize()
                .padding(.bottom, 10)
            let size: CGFloat = viewport >= 768 ? 44 : 40
            Text("\(value)")
                .font(.offlineMono(size, .semibold))
                .tracking(-0.03 * size)
                .monospacedDigit()
                .foregroundStyle(burning ? SearchAccent.hover : Theme.white(0.92))
                .shadow(color: burning && perf.glow ? accent.glow() : .clear, radius: 13)
                .shadow(color: burning && perf.glow ? accent.glow() : .clear, radius: 32)
                .frame(height: size, alignment: .leading)
            Text(sub)
                .font(.ui(11))
                .foregroundStyle(Theme.white(0.45))
                .lineLimit(1)
                .fixedSize()
                .padding(.top, 8)
        }
        .frame(minWidth: 84, alignment: .leading)
        .background(alignment: .topLeading) {
            if burning && perf.bloom {
                OfflineLoop(period: 3.4, offset: 1.1) { p in
                    Ellipse()
                        .fill(RadialGradient(colors: [accent.glow(), .clear],
                                             center: UnitPoint(x: 0.4, y: 0.6), startRadius: 0, endRadius: 70))
                        .frame(width: 150, height: 96)
                        .blur(radius: perf.blur(16) / 2)
                        .opacity(perf.idleAnim ? OfflineKeyframes.flicker(p) : 1)
                }
                .offset(x: -24, y: -8)
                .allowsHitTesting(false)
            }
        }
    }
}

struct OfflineForgeModule: View {
    let status: OfflineTranscodeStatus?
    let forgingTitle: String?
    let viewport: CGFloat
    @Environment(\.accent) private var accent

    var body: some View {
        let incoming = status?.incoming ?? 0
        let transcoding = status?.transcoding ?? 0
        let clean = status?.clean ?? 0
        let ffmpeg = status?.ffmpeg ?? "preparing"
        let (chipBase, chipText): (Color, Color) = {
            switch ffmpeg {
            case "ready": return (OfflineTW.emerald400, OfflineTW.emerald200)
            case "unavailable": return (OfflineTW.rose400, OfflineTW.rose200)
            default: return (OfflineTW.amber400, OfflineTW.amber200)
            }
        }()
        let log: String = {
            if transcoding > 0, let forgingTitle { return L("offline.forgeLogActive", ["title": forgingTitle]) }
            if incoming > 0 && ffmpeg != "ready" { return L("offline.forgeLogWaiting") }
            if incoming > 0 { return L("offline.forgeLogQueued", ["count": incoming]) }
            return L("offline.forgeLogIdle")
        }()

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text(L("offline.forgeTitle").uppercased())
                        .tracking(2)
                        .foregroundStyle(Theme.white(0.35))
                    Text("· " + L("offline.forgeSub"))
                        .tracking(0.8)
                        .foregroundStyle(Theme.white(0.55))
                }
                .font(.offlineMono(10, .semibold))
                .lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    OfflineLoop(period: 2.2, active: ffmpeg == "preparing") { p in
                        Circle().fill(chipText.opacity(0.9)).frame(width: 5, height: 5)
                            .opacity(OfflineKeyframes.pulse(p))
                    }
                    Text(L("offline.ffmpeg_\(ffmpeg)")).tracking(0.63)
                }
                .font(.offlineMono(10.5, .medium))
                .foregroundStyle(chipText.opacity(0.9))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(chipBase.opacity(0.08)))
                .overlay(Capsule().strokeBorder(chipBase.opacity(0.30)))
                .fixedSize()
            }
            .padding(.bottom, 16)

            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 16) {
                OfflineStation(label: L("offline.stRaw"), value: incoming, sub: L("offline.stRawSub"), viewport: viewport)
                OfflineBelt(active: incoming > 0 && ffmpeg == "ready", warm: false)
                OfflineStation(label: L("offline.stForge"), value: transcoding,
                               sub: L(transcoding > 0 ? "offline.stForgeSubActive" : "offline.stForgeSubIdle"),
                               hot: true, viewport: viewport)
                    .zIndex(1)
                OfflineBelt(active: transcoding > 0, warm: true)
                OfflineStation(label: L("offline.stClean"), value: clean, sub: L("offline.stCleanSub"), viewport: viewport)
            }
            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Text("›").foregroundStyle(accent)
                Text(log).lineLimit(1).truncationMode(.tail)
                if transcoding > 0 {
                    OfflineLoop(period: 1.1) { p in
                        Rectangle().fill(accent.glow()).frame(width: 6, height: 11)
                            .opacity(OfflineKeyframes.pulseSteps(p))
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.offlineMono(11))
            .foregroundStyle(Theme.white(0.45))
            .padding(.top, 12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.white(0.06)).frame(height: 1) }
            .padding(.top, 16)
        }
        .padding(.horizontal, viewport >= 768 ? 24 : 20)
        .padding(.vertical, 20)
    }
}

// MARK: - StorageModule

private struct OfflineHatch: View {
    var body: some View {
        Canvas { ctx, size in
            // repeating-linear-gradient(-45deg, ink/.5 0 4px, transparent 4px 8px)
            let period: CGFloat = 8 * 1.41421356
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height))
                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                p.addLine(to: CGPoint(x: x + size.height + period / 2, y: 0))
                p.addLine(to: CGPoint(x: x + period / 2, y: size.height))
                p.closeSubpath()
                ctx.fill(p, with: .color(OfflineTW.ink.opacity(0.5)))
                x += period
            }
        }
    }
}

private struct OfflineTicks: View {
    var body: some View {
        Canvas { ctx, size in
            for k in 1...8 {
                let x = size.width * CGFloat(k) * 0.125
                ctx.fill(Path(CGRect(x: x - 1, y: 0, width: 1, height: size.height)),
                         with: .color(OfflineTW.ink.opacity(0.9)))
            }
        }
    }
}

struct OfflineStorageModule: View {
    let totalBytes: Int64
    let likedBytes: Int64
    let fileCount: Int
    let likedCount: Int
    let likedCachedCount: Int
    let caching: Bool
    let progress: OfflineCacheLikesProgress?
    let viewport: CGFloat
    let onStartLikes: () -> Void
    let onCancelLikes: () -> Void
    @State private var settings = SettingsStore.shared
    @Environment(\.accent) private var accent

    var body: some View {
        let limitMb = settings.audioCacheLimitMB
        let limitBytes: Int64? = limitMb > 0 ? Int64(limitMb * 1024 * 1024) : nil
        let denom = Double(max(limitBytes ?? totalBytes, 1))
        let likedPct = min(100, Double(likedBytes) / denom * 100)
        let cachePct = min(100 - likedPct, Double(totalBytes - likedBytes) / denom * 100)
        let freeBytes = limitBytes.map { max(0, $0 - totalBytes) }
        let coverage = likedCount > 0 ? Double(likedCachedCount) / Double(likedCount) : 0

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("offline.storeTitle").uppercased())
                    .font(.offlineMono(10, .semibold)).tracking(2)
                    .foregroundStyle(Theme.white(0.35))
                Spacer(minLength: 12)
                Text(L("offline.fileCount", ["count": fileCount]))
                    .font(.offlineMono(11)).monospacedDigit()
                    .foregroundStyle(Theme.white(0.30))
            }
            .padding(.bottom, 16)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(OfflineLib.formatBytes(totalBytes))
                    .font(.offlineMono(28, .semibold)).tracking(-0.56).monospacedDigit()
                    .foregroundStyle(Theme.white(0.92))
                Text(limitBytes.map { L("offline.storeOfLimit", ["limit": OfflineLib.formatBytes($0)]) } ?? L("offline.storeNoLimit"))
                    .font(.offlineMono(12))
                    .foregroundStyle(Theme.white(0.40))
                    .lineLimit(1)
            }

            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.white(0.05))
                    ZStack {
                        Rectangle().fill(accent).opacity(0.85)
                        OfflineHatch()
                    }
                    .frame(width: g.size.width * likedPct / 100)
                    Rectangle().fill(Theme.white(0.32))
                        .frame(width: g.size.width * max(0, cachePct) / 100)
                        .offset(x: g.size.width * likedPct / 100)
                    OfflineTicks()
                }
            }
            .frame(height: 10)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .padding(.top, 12)

            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Icon("Lock", size: 9).opacity(0.7)
                    Text(L("offline.legendLikes", ["size": OfflineLib.formatBytes(likedBytes)]))
                }
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.white(0.3)).frame(width: 8, height: 8)
                    Text(L("offline.legendCache", ["size": OfflineLib.formatBytes(max(0, totalBytes - likedBytes))]))
                }
                Spacer(minLength: 0)
                if let freeBytes {
                    Text(L("offline.legendFree", ["size": OfflineLib.formatBytes(freeBytes)]))
                        .foregroundStyle(Theme.white(0.30))
                }
            }
            .font(.offlineMono(10.5))
            .foregroundStyle(Theme.white(0.45))
            .lineLimit(1)
            .padding(.top, 10)

            if likedCount > 0 {
                Spacer(minLength: 16)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(L("offline.likesCoverage"))
                            .font(.ui(12.5, .medium)).foregroundStyle(Theme.white(0.55))
                        Spacer(minLength: 8)
                        (Text("\(likedCachedCount) ").font(.offlineMono(12, .semibold)).foregroundColor(Theme.white(0.9))
                         + Text(L("offline.coverageOf", ["total": likedCount])).font(.offlineMono(12)).foregroundColor(Theme.white(0.35)))
                            .monospacedDigit()
                    }
                    .padding(.bottom, 8)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Theme.white(0.07))
                            Rectangle()
                                .fill(LinearGradient(colors: [accent.glow(), accent], startPoint: .leading, endPoint: .trailing))
                                .frame(width: g.size.width)
                                .scaleEffect(x: coverage, anchor: .leading)
                                .animation(Theme.ease(0.4), value: coverage)
                        }
                    }
                    .frame(height: 3)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .padding(.bottom, 12)
                    OfflineCacheLikesCta(caching: caching, progress: progress,
                                         remaining: max(0, likedCount - likedCachedCount),
                                         onStart: onStartLikes, onCancel: onCancelLikes)
                }
                .padding(.top, 14)
                .overlay(alignment: .top) { Rectangle().fill(Theme.white(0.06)).frame(height: 1) }
            }
        }
        .padding(.horizontal, viewport >= 768 ? 24 : 20)
        .padding(.vertical, 20)
    }
}

private struct OfflineCacheLikesCta: View {
    let caching: Bool
    let progress: OfflineCacheLikesProgress?
    let remaining: Int
    let onStart: () -> Void
    let onCancel: () -> Void
    @Environment(\.accent) private var accent
    @State private var cancelHover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        if !caching {
            if remaining == 0 {
                HStack(spacing: 8) {
                    Icon("Check", size: 13)
                    Text(L("offline.likesAllCached")).font(.ui(12, .medium))
                }
                .foregroundStyle(OfflineTW.emerald200.opacity(0.7))
                .frame(height: 40)
            } else {
                Button(action: onStart) {
                    HStack(spacing: 10) {
                        Icon("ArrowDownToLine", size: 13).foregroundStyle(SearchAccent.hover)
                        Text(L("offline.ctaCacheLikes")).font(.ui(12.5, .semibold)).foregroundStyle(Theme.white(0.85))
                        Spacer(minLength: 0)
                        Text("\(remaining)").font(.offlineMono(12, .semibold)).monospacedDigit()
                            .foregroundStyle(SearchAccent.hover)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .frame(maxWidth: .infinity)
                    .background(shape.fill(Theme.white(0.02)))
                    .overlay(shape.strokeBorder(accent.glow()))
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
            }
        } else {
            let pct = progress.map { $0.total > 0 ? min(1, Double($0.done) / Double($0.total)) : 0 } ?? 0
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        OfflineLoop(period: 1.6) { p in
                            Circle().fill(SearchAccent.hover).frame(width: 6, height: 6)
                                .opacity(OfflineKeyframes.pulse(p))
                        }
                        Text(progress != nil ? L("offline.ctaCaching") : L("offline.ctaStarting"))
                            .font(.ui(12.5, .semibold)).foregroundStyle(Theme.white(0.9))
                    }
                    Spacer(minLength: 0)
                    if let progress {
                        Text("\(progress.done) / \(progress.total)")
                            .font(.offlineMono(12, .semibold)).monospacedDigit()
                            .foregroundStyle(SearchAccent.hover)
                    }
                    Button(action: onCancel) {
                        Icon("X", size: 12)
                            .foregroundStyle(Theme.white(cancelHover ? 0.85 : 0.45))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(cancelHover ? Theme.white(0.08) : .clear))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L("common.cancel"))
                    .onHover { cancelHover = $0 }
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .frame(maxWidth: .infinity)
                .background {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            LinearGradient(colors: [accent.glow(), accent.opacity(0.3)], startPoint: .leading, endPoint: .trailing)
                                .frame(width: g.size.width)
                                .scaleEffect(x: pct, anchor: .leading)
                                .animation(Theme.ease(0.4), value: pct)
                            OfflineLoop(period: 2.6, offset: 0.9) { p in
                                LinearGradient(colors: [.clear, Theme.white(0.07), .clear],
                                               startPoint: UnitPoint(x: 0, y: 0.4), endPoint: UnitPoint(x: 1, y: 0.6))
                                    .frame(width: g.size.width * 0.36)
                                    .offset(x: -g.size.width * 0.4 + g.size.width * 0.36 * 4.2 * OfflineKeyframes.easeInOut(p))
                            }
                        }
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(accent.glow()))

                if let progress, progress.failed > 0 {
                    HStack {
                        Text(L("offline.ctaPhase"))
                        Spacer()
                        Text(L("offline.failedCount", ["count": progress.failed])).foregroundStyle(OfflineTW.rose300.opacity(0.8))
                    }
                    .font(.offlineMono(10.5)).tracking(0.3)
                    .foregroundStyle(Theme.white(0.30))
                    .padding(.top, 8)
                }
            }
        }
    }
}

// MARK: - Toolbar

struct OfflineToolbar: View {
    let section: OfflineSection
    let onSection: (OfflineSection) -> Void
    let likesCount: Int
    let cachedCount: Int
    let playableCount: Int
    let onPlayAll: () -> Void
    let onShuffle: () -> Void
    @Binding var query: String
    @Binding var sort: OfflineSort

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                left
                Spacer(minLength: 0)
                right
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) { left }
                HStack(spacing: 10) { right; Spacer(minLength: 0) }
            }
        }
    }

    @ViewBuilder private var left: some View {
        HStack(spacing: 2) {
            OfflineTab(label: L("offline.likesTitle"), count: likesCount, active: section == .likes) { onSection(.likes) }
            OfflineTab(label: L("offline.cachedTitle"), count: cachedCount, active: section == .cached) { onSection(.cached) }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.white(0.02)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.white(0.08)))
        .fixedSize()

        OfflinePlayAllButton(disabled: playableCount == 0, action: onPlayAll)
        OfflineGhostButton(icon: "Shuffle", label: L("offline.shuffle"), disabled: playableCount == 0, action: onShuffle)
    }

    @ViewBuilder private var right: some View {
        OfflineSearchField(query: $query)
        OfflineSortMenu(section: section, sort: $sort)
    }
}

private struct OfflineTab: View {
    let label: String
    let count: Int
    let active: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(label).font(.ui(12.5, .medium))
                    .foregroundStyle(active ? Theme.white(0.92) : Theme.white(hover ? 0.80 : 0.50))
                Text("\(count)").font(.offlineMono(10.5, .medium)).monospacedDigit()
                    .foregroundStyle(Theme.white(0.35))
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(active ? Theme.white(0.08) : .clear))
            .overlay(alignment: .top) {
                if active {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Theme.white(0.06), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.1)))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeInOut(duration: 0.15), value: hover)
    }
}

private struct OfflinePlayAllButton: View {
    let disabled: Bool
    let action: () -> Void
    @State private var hover = false
    @Environment(\.accent) private var accent
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon("Play", size: 12, filled: true)
                Text(L("offline.playAll")).font(.ui(12.5, .semibold))
            }
            .foregroundStyle(SearchAccent.contrast)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(accent))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(hover && !disabled ? 0.1 : 0)))
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Theme.white(0.25), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.1)))
            }
            .shadow(color: accent.glow(), radius: 11, y: 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(OfflineNudge())
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .onHover { hover = $0 }
    }
}

/// `active:translate-y-px`.
private struct OfflineNudge: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.offset(y: configuration.isPressed ? 1 : 0)
    }
}

private struct OfflineGhostButton: View {
    let icon: String
    let label: String
    let disabled: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let on = hover && !disabled
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(icon, size: 13)
                Text(label).font(.ui(12.5, .semibold))
            }
            .foregroundStyle(Theme.white(on ? 0.9 : 0.6))
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.white(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.white(on ? 0.14 : 0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .onHover { hover = $0 }
        .animation(.easeInOut(duration: 0.15), value: hover)
    }
}

private struct OfflineSearchField: View {
    @Binding var query: String
    @FocusState private var focused: Bool
    @State private var clearHover = false
    var body: some View {
        HStack(spacing: 8) {
            Icon("Search", size: 13, strokeWidth: 1.8)
                .foregroundStyle(Theme.white(focused ? 0.55 : 0.35))
            TextField("", text: $query, prompt: Text(L("offline.searchPlaceholder")).foregroundStyle(Theme.white(0.30)))
                .textFieldStyle(.plain)
                .font(.ui(12.5, .medium))
                .foregroundStyle(Theme.white(0.9))
                .focused($focused)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Icon("X", size: 11, strokeWidth: 2.2)
                        .foregroundStyle(Theme.white(clearHover ? 0.8 : 0.4))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(clearHover ? Theme.white(0.08) : .clear))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { clearHover = $0 }
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 220, height: 36)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.white(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.white(focused ? 0.16 : 0.08)))
        .animation(.easeInOut(duration: 0.15), value: focused)
    }
}

/// Radix popover → custom anchored panel; closes on any outside click.
private struct OfflineSortMenu: View {
    let section: OfflineSection
    @Binding var sort: OfflineSort
    @State private var open = false
    @State private var hover = false
    @State private var monitor: Any?
    @State private var panelHover = false

    var body: some View {
        Button {
            setOpen(!open)
        } label: {
            HStack(spacing: 8) {
                (Text(L("offline.sortLabel") + " · ").foregroundColor(Theme.white(hover ? 0.85 : 0.55))
                 + Text(L(sort.labelKey(section))).foregroundColor(Theme.white(0.85)))
                    .font(.ui(12, .medium))
                Icon("ChevronDown", size: 11).foregroundStyle(Theme.white(hover ? 0.85 : 0.55))
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.white(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.white(hover ? 0.14 : 0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hover = $0 }
        .overlay(alignment: .topTrailing) {
            if open {
                panel
                    .offset(y: 36 + 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .zIndex(open ? 100 : 0)
        .onDisappear { setOpen(false) }
    }

    private var panel: some View {
        let b = SearchPerf.current.blur(30)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 0) {
            ForEach(OfflineSort.allCases, id: \.self) { mode in
                OfflineSortRow(label: L(mode.labelKey(section)), active: sort == mode) {
                    sort = mode
                    setOpen(false)
                }
            }
        }
        .padding(6)
        .frame(width: 200)
        .background {
            ZStack {
                if b > 0 {
                    VisualEffect(material: .hudWindow).clipShape(shape)
                    shape.fill(Color.rgb(18, 18, 22, 0.88))
                } else {
                    shape.fill(Color.rgb(22, 22, 26))
                }
            }
        }
        .overlay(shape.strokeBorder(Theme.white(0.08)))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 20)
        .onHover { panelHover = $0 }
    }

    private func setOpen(_ v: Bool) {
        withAnimation(Theme.ease(0.18)) { open = v }
        if v {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { e in
                if e.type == .keyDown, e.keyCode != 53 { return e }
                if e.type != .keyDown, panelHover || hover { return e }
                DispatchQueue.main.async { if open { setOpen(false) } }
                return e
            }
        } else {
            if let m = monitor { NSEvent.removeMonitor(m) }
            monitor = nil
            panelHover = false
        }
    }
}

private struct OfflineSortRow: View {
    let label: String
    let active: Bool
    let action: () -> Void
    @State private var hover = false
    @Environment(\.accent) private var accent
    var body: some View {
        Button(action: action) {
            HStack {
                Text(label).font(.ui(12.5, .medium))
                    .foregroundStyle(active ? Theme.white(0.92) : Theme.white(hover ? 0.85 : 0.55))
                Spacer(minLength: 0)
                if active { Icon("Check", size: 12).foregroundStyle(accent) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(active ? Theme.white(0.07) : hover ? Theme.white(0.05) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
