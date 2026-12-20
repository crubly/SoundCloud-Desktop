import SwiftUI

// Storage category: SoundForgeCard, CacheCard.

// MARK: Cache

private struct SettingsCacheLikesProgress: Decodable {
    var phase: String
    var total: Int
    var done: Int
    var failed: Int
    var skipped: Int?
}

/// `CacheRow` — label + big size + red clear button.
private struct SettingsCacheRow: View {
    let label: String
    let size: Double?
    let clearing: Bool
    let clearLabel: String
    let onClear: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                SettingsText(label, 13, .medium, color: Theme.white(0.6))
                Group {
                    if let size {
                        Text(settingsFormatBytes(size))
                            .font(.ui(17, .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.white(0.9))
                    } else {
                        SettingsSkeleton(width: 100, height: 20)
                    }
                }
                .frame(height: 25)
            }
            Spacer(minLength: 16)
            SettingsButton(
                icon: "Trash2", spinning: clearing, label: clearLabel,
                spec: .init(font: 12, padH: 16, padV: 8, radius: 14, iconSize: 12,
                            bg: SettingsColors.red500.opacity(0.10), bgHover: SettingsColors.red500.opacity(0.20),
                            fg: SettingsColors.red400,
                            border: SettingsColors.red500.opacity(0.10), borderHover: SettingsColors.red500.opacity(0.20),
                            disabledOpacity: 0.3, duration: 0.3),
                disabled: clearing || size == 0
            ) { onClear() }
            .fixedSize()
        }
        .padding(.vertical, 12)
    }
}

/// `cards/CacheCard.tsx`
struct SettingsCacheCard: View {
    @State private var settings = SettingsStore.shared
    @State private var audioSize: Double?
    @State private var imagesSize: Double?
    @State private var likedSize: Double?
    @State private var clearingAudio = false
    @State private var clearingImages = false
    @State private var clearingLiked = false
    @State private var cachingLikes = false
    @State private var progress: SettingsCacheLikesProgress?
    @State private var sub: CoreBridge.Subscription?
    @Environment(\.accent) private var accent

    var body: some View {
        SettingsCard(title: L("settings.cache"), icon: "Database") {
            if let a = audioSize, let i = imagesSize, let l = likedSize {
                Text("\(L("settings.total")): \(settingsFormatBytes(a + i + l))")
                    .font(.ui(12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.white(0.3))
                    .padding(.top, 7) // inline span on the action div's 24px line
            } else {
                SettingsSkeleton(width: 80, height: 12)
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    SettingsCacheRow(label: L("settings.audioCacheSize"), size: audioSize, clearing: clearingAudio,
                                     clearLabel: L("settings.clearCache")) {
                        clear("track_clear_cache", busy: $clearingAudio, size: $audioSize)
                    }
                    SettingsDivider(opacity: 0.04)
                    SettingsCacheRow(label: L("settings.assetsCacheSize"), size: imagesSize, clearing: clearingImages,
                                     clearLabel: L("settings.clearCache")) {
                        clear("image_cache_clear", busy: $clearingImages, size: $imagesSize)
                    }
                    SettingsDivider(opacity: 0.04)
                    SettingsCacheRow(label: L("settings.likedCacheSize"), size: likedSize, clearing: clearingLiked,
                                     clearLabel: L("settings.clearCache")) {
                        clear("track_clear_liked_cache", busy: $clearingLiked, size: $likedSize)
                    }
                }

                likesSection.padding(.top, 12)

                SettingsDivider()

                // Inline range input on a 24px strut: track centre 28pt under the header.
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            SettingsText(L("settings.audioCacheLimit"), 13, .medium, color: Theme.white(0.6))
                            SettingsText(L("settings.audioCacheLimitDesc"), 11, color: Theme.white(0.3))
                        }
                        Spacer(minLength: 0)
                        Text(limitLabel).font(.ui(12)).monospacedDigit().foregroundStyle(Theme.white(0.3))
                    }
                    SettingsRangeSlider(value: settings.audioCacheLimitMB, min: 0, max: 8192, step: 256) {
                        settings.audioCacheLimitMB = $0
                    }
                    .padding(.top, 20)
                }
                .padding(.top, 12)
            }
        }
        .task { await load() }
        .onDisappear {
            sub?.cancel()
            sub = nil
        }
    }

    private var likesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsText(L("settings.cacheLikesDesc"), 11, color: Theme.white(0.3))
            if cachingLikes {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        HStack(spacing: 8) {
                            SettingsSpinner(size: 12)
                            Text(progress.map { L("settings.cacheLikesProgress", ["done": $0.done, "total": $0.total]) }
                                ?? L("settings.cacheLikesStarting"))
                        }
                        Spacer(minLength: 0)
                        if let p = progress, p.failed > 0 {
                            Text(L("settings.cacheLikesFailed", ["count": p.failed]))
                                .monospacedDigit()
                                .foregroundStyle(SettingsColors.red400.opacity(0.8))
                        }
                    }
                    .font(.ui(12))
                    .foregroundStyle(Theme.white(0.6))
                    .frame(minHeight: 18)

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.white(0.06))
                            Rectangle().fill(accent)
                                .frame(width: g.size.width * progressPct / 100)
                                .animation(.easeInOut(duration: 0.3), value: progressPct)
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 4)

                    SettingsButton(icon: "X", label: L("common.cancel"), spec: .init(
                        font: 12, padH: 16, padV: 8, radius: 14, iconSize: 12,
                        bg: Theme.white(0.04), bgHover: Theme.white(0.08), fg: Theme.white(0.6),
                        border: Theme.white(0.06), borderHover: Theme.white(0.12)
                    )) {
                        CoreBridge.shared.send("track_cancel_cache_likes")
                    }
                    .fixedSize()
                }
            } else {
                SettingsButton(icon: "Download", label: L("settings.cacheLikes"), spec: .init(
                    font: 12, padH: 16, padV: 8, radius: 14, iconSize: 12,
                    bg: Theme.white(0.06), bgHover: Theme.white(0.10), fg: Theme.white(0.75),
                    border: Theme.white(0.06), borderHover: Theme.white(0.12)
                )) {
                    Task { await startLikes() }
                }
                .fixedSize()
            }
        }
    }

    private var limitLabel: String {
        let mb = settings.audioCacheLimitMB
        if mb <= 0 { return L("settings.unlimited") }
        if mb >= 1024 {
            let whole = mb.truncatingRemainder(dividingBy: 1024) == 0
            return String(format: whole ? "%.0f GB" : "%.1f GB", mb / 1024)
        }
        return "\(Int(mb)) MB"
    }

    private var progressPct: CGFloat {
        guard let p = progress, p.total > 0 else { return 0 }
        return CGFloat(min(100, (Double(p.done) / Double(p.total) * 100).rounded()))
    }

    // MARK: data

    private func load() async {
        if sub == nil {
            sub = CoreBridge.shared.on("track:cache-likes-progress") { data in
                guard let p = try? JSONDecoder().decode(SettingsCacheLikesProgress.self, from: data) else { return }
                MainActor.assumeIsolated { onProgress(p) }
            }
        }
        if (try? await CoreBridge.shared.invoke("track_cache_likes_running", as: Bool.self)) == true {
            cachingLikes = true
        }
        async let a = CoreBridge.shared.invoke("track_cache_size", as: Double.self)
        async let i = CoreBridge.shared.invoke("image_cache_size", as: Double.self)
        audioSize = (try? await a) ?? 0
        imagesSize = (try? await i) ?? 0
        await refreshLiked()
    }

    private func refreshLiked() async {
        likedSize = (try? await CoreBridge.shared.invoke("track_liked_cache_size", as: Double.self)) ?? 0
    }

    private func onProgress(_ p: SettingsCacheLikesProgress) {
        switch p.phase {
        case "start":
            cachingLikes = true
            progress = SettingsCacheLikesProgress(phase: p.phase, total: p.total, done: 0, failed: 0, skipped: 0)
        case "progress":
            progress = p
        default:
            cachingLikes = false
            progress = nil
            Task { await refreshLiked() }
            if p.phase == "done" {
                Toasts.shared.show(L("settings.cacheLikesDone", ["done": p.done - p.failed, "total": p.total]))
            }
        }
    }

    private func clear(_ cmd: String, busy: Binding<Bool>, size: Binding<Double?>) {
        busy.wrappedValue = true
        Task {
            defer { busy.wrappedValue = false }
            do {
                _ = try await CoreBridge.shared.invokeRaw(cmd)
                size.wrappedValue = 0
                Toasts.shared.show(L("settings.cacheCleared"))
            } catch {
                Toasts.shared.show(L("common.error"), error: true)
            }
        }
    }

    /// `startCacheLikes()` — one cache request per liked track, run by the core.
    private func startLikes() async {
        cachingLikes = true
        let hq = settings.highQualityStreaming
        let entries: [[String: Any]] = LikesStore.shared.tracks.map { t in
            [
                "urn": t.urn,
                "urls": [API.shared.streamURL(urn: t.urn, hq: hq)],
                "downloadUrls": [API.shared.downloadURL(urn: t.urn)],
                "storageUrls": [String](),
                "sessionId": API.shared.sessionId ?? NSNull(),
                "hq": hq,
                "durationMs": t.duration,
            ]
        }
        if entries.isEmpty {
            cachingLikes = false
            Toasts.shared.show(L("settings.cacheLikesEmpty"))
            return
        }
        do {
            _ = try await CoreBridge.shared.invokeRaw("track_cache_likes", ["entries": entries])
        } catch {
            cachingLikes = false
            progress = nil
            Toasts.shared.show(error.localizedDescription, error: true)
        }
    }
}

// MARK: SoundForge

private struct SettingsTranscodeStatus: Decodable {
    var ffmpeg: String
    var incoming: Int
    var incomingBytes: Double
    var transcoding: Int
    var clean: Int
    var cleanBytes: Double
}

/// `cards/SoundForgeCard.tsx` — live view of the А→Б transcode pipeline.
struct SettingsSoundForgeCard: View {
    @State private var status: SettingsTranscodeStatus?
    @State private var settings = SettingsStore.shared
    @Environment(\.accent) private var accent

    private var engine: String { status?.ffmpeg ?? "preparing" }
    private var perf: SettingsPerfProfile { SettingsPerfProfile(mode: settings.perfMode) }

    /// `stateColor()`
    private var colors: (main: Color, glow: Color) {
        switch engine {
        case "preparing": (SettingsColors.amber400, .rgb(251, 191, 36, 0.30))
        case "unavailable": (Theme.white(0.42), Theme.white(0.10))
        default: (accent, accent.glow())
        }
    }

    var body: some View {
        let incoming = status?.incoming ?? 0
        let transcoding = status?.transcoding ?? 0
        let clean = status?.clean ?? 0
        let active = engine == "ready" && transcoding > 0
        let main = colors.main

        SettingsCard(title: L("forge.title"), desc: L("forge.desc"), icon: "Sparkles") {
            pill
        } content: {
            VStack(spacing: 0) {
                // Rail: glyph · conduit · core · conduit · glyph
                HStack(spacing: 0) {
                    SettingsForgeGlyph(icon: "AudioLines", accent: false, pulse: incoming > 0, perf: perf)
                        .frame(width: 68)
                    SettingsForgeConduit(active: incoming > 0 || active, color: main, perf: perf)
                    SettingsForgeCore(state: engine, transcoding: transcoding, main: main, glow: colors.glow, perf: perf)
                    SettingsForgeConduit(active: active, color: accent, perf: perf)
                    SettingsForgeGlyph(icon: "Disc3", accent: true, pulse: false, perf: perf)
                        .frame(width: 68)
                }
                .padding(.top, 4)

                // Meta row
                HStack(alignment: .top, spacing: 0) {
                    SettingsForgeMeta(label: L("forge.raw"), value: num(incoming),
                                      sub: incoming > 0 ? settingsFormatBytes(status?.incomingBytes ?? 0) : L("forge.empty"))
                        .frame(width: 68)
                    Spacer(minLength: 0)
                    Text(L("forge.engine").uppercased())
                        .font(.ui(10, .bold))
                        .tracking(0.16 * 10)
                        .foregroundStyle(engine == "ready" ? accent : main)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 104)
                        .padding(.top, 6)
                    Spacer(minLength: 0)
                    SettingsForgeMeta(label: L("forge.clean"), value: num(clean),
                                      sub: settingsFormatBytes(status?.cleanBytes ?? 0), accent: true)
                        .frame(width: 68)
                }
                .padding(.top, 12)

                // Plain-language status
                HStack(alignment: .top, spacing: 10) {
                    Group {
                        if engine == "unavailable" {
                            Icon("AlertCircle", size: 14)
                        } else if engine == "preparing" {
                            SettingsSpinner(size: 14)
                        } else {
                            Icon("Sparkles", size: 14)
                        }
                    }
                    .foregroundStyle(main)
                    .padding(.top, 1 + 12 * 0.625 / 2 + 1)
                    SettingsText(message(incoming: incoming, transcoding: transcoding), 12,
                                 color: Theme.white(0.55), lineHeight: 1.625)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.white(0.025)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.06), lineWidth: 0.5))
                .padding(.top, 20)
            }
        }
        .task {
            // POLL_MS = 1200 while visible (task is cancelled on disappear).
            while !Task.isCancelled {
                if let s: SettingsTranscodeStatus = try? await CoreBridge.shared.invoke("track_transcode_status") {
                    status = s
                }
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
        }
    }

    private func num(_ n: Int) -> String { status == nil ? "·" : String(n) }

    private func message(incoming: Int, transcoding: Int) -> String {
        switch engine {
        case "preparing": return L("forge.msgPreparing")
        case "unavailable": return L("forge.msgUnavailable")
        default:
            return transcoding > 0 || incoming > 0
                ? L("forge.msgWorking", ["active": transcoding, "queued": incoming])
                : L("forge.msgReady")
        }
    }

    private var pill: some View {
        let ready = engine == "ready"
        let active = ready && (status?.transcoding ?? 0) > 0
        let label = ready ? (active ? L("forge.working") : L("forge.ready"))
            : engine == "preparing" ? L("forge.preparing") : L("forge.unavailable")
        let main = colors.main
        return HStack(spacing: 6) {
            Circle().fill(main)
                .frame(width: 6, height: 6)
                .shadow(color: engine != "unavailable" ? main : .clear, radius: 4)
            Text(label)
                .font(.ui(11, .bold))
                .tracking(0.025 * 11)
                .lineLimit(1)
        }
        .foregroundStyle(main)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Capsule().fill(ready ? accent.glow() : Theme.white(0.05)))
        .overlay(Capsule().strokeBorder(ready ? accent.glow() : Theme.white(0.10), lineWidth: 0.5))
    }
}

/// `Conduit` — static rail + travelling tick pattern (raw → clean).
private struct SettingsForgeConduit: View {
    let active: Bool
    let color: Color
    let perf: SettingsPerfProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let flow = active && perf.idleAnim && !reduceMotion
        ZStack {
            Capsule().fill(LinearGradient(colors: [.clear, Theme.white(0.10), .clear],
                                          startPoint: .leading, endPoint: .trailing))
            if flow {
                TimelineView(.animation) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    Canvas { gc, size in
                        // 200%-wide strip slides by one container width per 1.5s.
                        let shift = CGFloat((t.truncatingRemainder(dividingBy: 1.5)) / 1.5) * size.width
                        var x = shift.truncatingRemainder(dividingBy: 30) - 30
                        while x < size.width {
                            gc.fill(Path(CGRect(x: x + 13, y: 0, width: 3, height: size.height)), with: .color(color))
                            x += 30
                        }
                    }
                }
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                    .init(color: .black, location: 0.82), .init(color: .clear, location: 1),
                ], startPoint: .leading, endPoint: .trailing))
                .shadow(color: perf.glow ? color : .clear, radius: 2)
            }
        }
        .frame(height: 2)
        .clipShape(Capsule())
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
    }
}

/// `Glyph` — 60pt rounded-2xl terminal node.
private struct SettingsForgeGlyph: View {
    let icon: String
    let accent: Bool
    let pulse: Bool
    let perf: SettingsPerfProfile
    @Environment(\.accent) private var accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let bob = pulse && perf.idleAnim && !reduceMotion
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        TimelineView(.animation(paused: !bob)) { ctx in
            let s = bob ? 1 + 0.05 * settingsPingPong(ctx.date.timeIntervalSinceReferenceDate, period: 1.3) : 1
            Icon(icon, size: 22)
                .foregroundStyle(accent ? accentColor : Theme.white(0.55))
                .frame(width: 60, height: 60)
                .background(shape.fill(LinearGradient(
                    colors: accent ? [accentColor.glow(), Theme.white(0.03)] : [Theme.white(0.07), Theme.white(0.02)],
                    startPoint: UnitPoint(x: 0.25, y: 0.07), endPoint: UnitPoint(x: 0.75, y: 0.93))))
                .overlay(shape.strokeBorder(accent ? accentColor.glow() : Theme.white(0.10), lineWidth: 0.5))
                .overlay(alignment: .top) {
                    // inset 0 1px 0 rgba(255,255,255,.08/.12)
                    shape.strokeBorder(Theme.white(accent && perf.glow ? 0.12 : 0.08), lineWidth: 1)
                        .mask(VStack(spacing: 0) { Rectangle().frame(height: 1.5); Spacer(minLength: 0) })
                }
                .shadow(color: accent && perf.glow ? accentColor.glow() : .clear, radius: 11)
                .scaleEffect(s)
        }
        .frame(width: 60, height: 60)
    }
}

/// `NodeMeta` — label / big number / size.
private struct SettingsForgeMeta: View {
    let label: String
    let value: String
    let sub: String
    var accent = false
    @Environment(\.accent) private var accentColor

    var body: some View {
        VStack(spacing: 0) {
            Text(label.uppercased())
                .font(.ui(10, .bold))
                .tracking(0.16 * 10)
                .foregroundStyle(accent ? accentColor : Theme.white(0.35))
                .lineLimit(1).fixedSize()
                .frame(height: 10)
            Text(value)
                .font(.ui(20, .black))
                .monospacedDigit()
                .foregroundStyle(Theme.white(0.9))
                .frame(height: 20)
                .padding(.top, 6)
            Text(sub)
                .font(.ui(10.5))
                .monospacedDigit()
                .foregroundStyle(Theme.white(0.35))
                .lineLimit(1).fixedSize()
                .frame(height: 10.5)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }
}

/// `Core` — the ffmpeg reactor: bloom, emitted pulses, counter-rotating rings, disc.
private struct SettingsForgeCore: View {
    let state: String
    let transcoding: Int
    let main: Color
    let glow: Color
    let perf: SettingsPerfProfile
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let side: CGFloat = 104

    var body: some View {
        let active = state == "ready" && transcoding > 0
        let spin = perf.idleAnim && state != "unavailable" && !reduceMotion
        let blur = perf.blur(26)
        let unavailable = state == "unavailable"

        TimelineView(.animation(paused: !spin)) { ctx in
            let t = spin ? ctx.date.timeIntervalSinceReferenceDate : 0
            ZStack {
                // ambient bloom (inset -14%), forge-breathe 3.4s
                let breathe = spin ? settingsPingPong(t, period: 1.7) : 0.5
                Circle()
                    .fill(RadialGradient(colors: [glow, .clear], center: .center,
                                         startRadius: 0, endRadius: side * 1.28 / 2 * 0.68 / 0.7071))
                    .frame(width: side * 1.28, height: side * 1.28)
                    .blur(radius: blur / 2)
                    .opacity((blur > 0 ? 1 : 0.55) * (spin ? 0.5 + 0.4 * breathe : 1))
                    .scaleEffect(spin ? 0.9 + 0.2 * breathe : 1)

                // emanating pulses while transcoding (forge-emit 2.2s, staggered 1.1s)
                if active && perf.idleAnim && perf.glow && !reduceMotion {
                    ForEach(0..<2, id: \.self) { i in
                        let p = ((t - Double(i) * 1.1).truncatingRemainder(dividingBy: 2.2) + 2.2)
                            .truncatingRemainder(dividingBy: 2.2) / 2.2
                        let e = 1 - pow(1 - p, 2) // ease-out
                        Circle().strokeBorder(main, lineWidth: 1)
                            .frame(width: side * 0.72, height: side * 0.72)
                            .scaleEffect(0.72 + (1.9 - 0.72) * e)
                            .opacity(0.45 * (1 - e))
                    }
                }

                // outer ring (inset 6%): conic sweep border
                Circle()
                    .strokeBorder(AngularGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: main, location: 0.3),
                        .init(color: .clear, location: 0.6),
                        .init(color: .clear, location: 1),
                    ], center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)), lineWidth: 1.5)
                    .frame(width: side * 0.88, height: side * 0.88)
                    .opacity(unavailable ? 0.4 : 0.95)
                    .rotationEffect(.degrees(spin ? (t / (active ? 3.5 : 9)).truncatingRemainder(dividingBy: 1) * 360 : 0))

                // inner ring (inset 20%), counter-rotating; dashed when unavailable
                Circle()
                    .strokeBorder(unavailable ? Theme.white(0.28) : main,
                                  style: StrokeStyle(lineWidth: 1, dash: unavailable ? [3, 3] : []))
                    .frame(width: side * 0.6, height: side * 0.6)
                    .opacity(unavailable ? 0.5 : 0.35)
                    .rotationEffect(.degrees(spin ? -(t / (active ? 5 : 14)).truncatingRemainder(dividingBy: 1) * 360 : 0))

                // core disc
                ZStack {
                    Circle().fill(RadialGradient(colors: [Theme.white(0.10), .rgb(8, 8, 12, 0.85)],
                                                 center: UnitPoint(x: 0.35, y: 0.30), startRadius: 0, endRadius: 40))
                    // inset glow
                    Circle().strokeBorder(glow, lineWidth: perf.glow ? 6 : 5).blur(radius: perf.glow ? 6 : 5)
                        .clipShape(Circle())
                    Circle().strokeBorder(main, lineWidth: 0.5)
                    center
                }
                .foregroundStyle(main)
                .frame(width: 52, height: 52)
                .shadow(color: perf.glow ? glow : .clear, radius: 10)
            }
            .frame(width: side, height: side)
        }
        .frame(width: side, height: side)
        .overlay(alignment: .topTrailing) {
            if active {
                Text("\(transcoding)")
                    .font(.ui(11, .black))
                    .monospacedDigit()
                    .foregroundStyle(.white) // --color-accent-contrast
                    .padding(.horizontal, 6)
                    .frame(minWidth: 22, minHeight: 22, maxHeight: 22)
                    .background(Capsule().fill(accent))
                    .shadow(color: accent.glow(), radius: 7)
                    .offset(x: 2, y: -2)
            }
        }
    }

    @ViewBuilder
    private var center: some View {
        if state == "preparing" || (state == "ready" && transcoding > 0) {
            SettingsSpinner(size: 26)
        } else if state == "unavailable" {
            Icon("AlertCircle", size: 26)
        } else {
            Icon("AudioLines", size: 26)
        }
    }
}
