import AppKit
import SwiftUI
import UniformTypeIdentifiers

// `lyrics/LyricsPane.tsx` + `lyrics/SyncedLyrics.tsx` (karaoke sweep,
// per-line states, auto-centering, ♪♪♪ pause bars) + PlainLyrics + source badge.

func lyricsClamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(hi, max(lo, v)) }

// MARK: Pane

struct LyricsPane: View {
    let track: Track
    let viewport: CGSize
    @State private var result: LyricsResult?
    @State private var loading = true
    @State private var editing = false
    @State private var manual: (artist: String, title: String)?

    var body: some View {
        GeometryReader { g in
            let cqi = g.size.width / 100
            VStack(spacing: 0) {
                if editing {
                    LyricsManualSearch(
                        initialArtist: manual?.artist ?? (track.artistLine.isEmpty ? (track.user?.username ?? "") : track.artistLine),
                        initialTitle: manual?.title ?? track.displayTitle,
                        onCancel: { editing = false },
                        onSubmit: { a, t in
                            manual = (a, t)
                            editing = false
                            Task { await run() }
                        },
                        onImportLrc: { rawText in
                            guard let imported = LyricsAPI.importLrc(rawText: rawText, urn: track.urn) else {
                                return false
                            }
                            result = imported
                            loading = false
                            manual = nil
                            editing = false
                            if imported.synced == nil {
                                CoreBridge.shared.send("audio_clear_lyrics_timeline")
                            }
                            return true
                        }
                    )
                } else if loading {
                    VStack(spacing: 12) {
                        LyricsSpinner(size: 24).foregroundStyle(Theme.white(0.55))
                        Text(L("track.lyricsLoading")).font(.ui(14)).foregroundStyle(Theme.white(0.65))
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let r = result, let synced = r.synced, !synced.isEmpty {
                    LyricsSourceBadge(source: r.source, cqi: cqi) { editing = true }
                    LyricsSyncedView(lines: LyricsAPI.displayLines(synced), viewport: viewport)
                        .id(track.urn)
                } else if let r = result, let plain = r.plain, !plain.isEmpty {
                    LyricsSourceBadge(source: r.source, cqi: cqi) { editing = true }
                    ScrollView(showsIndicators: false) {
                        Text(plain)
                            .font(.ui(lyricsClamp(5.5 * cqi, 16, 23)))
                            .lineSpacing(lyricsClamp(5.5 * cqi, 16, 23) * 0.4)
                            .foregroundStyle(Theme.white(0.85))
                            .textSelection(.enabled)
                            .frame(maxWidth: 680, alignment: .leading)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, lyricsClamp(6 * cqi, 16, 48))
                            .padding(.vertical, 32)
                    }
                } else {
                    VStack(spacing: 12) {
                        Text(L("track.lyricsNotFound")).font(.ui(16, .semibold)).foregroundStyle(Theme.white(0.9))
                            .frame(height: 24)
                        // text-sm leading-relaxed: 14px / 22.75px. (+6pt: WebKit sets SF tighter.)
                        Text(L("track.lyricsNotFoundHint"))
                            .font(.ui(14)).lineSpacing(22.75 - 16.7)
                            .padding(.vertical, (22.75 - 16.7) / 2)
                            .foregroundStyle(Theme.white(0.6))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 300)
                        LyricsOutlineButton(icon: "Search", label: L("track.manualSearch")) { editing = true }
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .task(id: track.urn) {
            result = nil
            loading = true
            manual = nil
            editing = false
            CoreBridge.shared.send("audio_clear_lyrics_timeline")
            await run()
        }
    }

    private func run() async {
        loading = true
        let urn = track.urn
        let r: LyricsResult?
        if let m = manual {
            r = await LyricsAPI.search(artist: m.artist, title: m.title, durationMs: track.duration, urn: urn)
        } else {
            r = await LyricsAPI.forTrack(track)
        }
        guard !Task.isCancelled, urn == track.urn else { return }
        result = r
        loading = false
    }
}

struct LyricsSpinner: View {
    var size: CGFloat
    var body: some View {
        HomeTicker(fps: 60) { t in
            Icon("Loader2", size: size).rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 1) * 360))
        }
        .frame(width: size, height: size)
    }
}

private struct LyricsOutlineButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(icon, size: 15)
                Text(label).font(.ui(14))
            }
            .foregroundStyle(Theme.white(0.85))
            .padding(.horizontal, 13) // px-3 + 1px border
            .frame(minHeight: 36)
            .background(RoundedRectangle(cornerRadius: 14).fill(hover ? Theme.white(0.1) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.white(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
    }
}

struct LyricsSourceBadge: View {
    let source: LyricsSource
    let cqi: CGFloat
    let onSearch: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Spacer()
            if !source.label.isEmpty {
                Text(source.label).font(.ui(11)).foregroundStyle(Theme.white(0.5))
            }
            LyricsIconButton(icon: "Search", iconSize: 14, size: 32, radius: 14, hoverBg: 0.1, action: onSearch)
                .help(L("track.manualSearch"))
        }
        .frame(minHeight: 36)
        .padding(.horizontal, lyricsClamp(2.4 * cqi, 8, 28))
    }
}

/// `grid size-N place-items-center rounded-* text-white/65 hover:text-white hover:bg-white/[x]`.
struct LyricsIconButton: View {
    let icon: String
    var iconSize: CGFloat = 17
    var size: CGFloat = 32
    var radius: CGFloat = 14
    var hoverBg: Double = 0.08
    var pressed = false
    var fill = false
    var base: Double = 0.65
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            // Play/Pause use strokeWidth 0 (fill only); the rest keep their stroke.
            Icon(icon, size: iconSize, filled: fill && (icon == "Play" || icon == "Pause"),
                 fillAndStroke: fill && icon != "Play" && icon != "Pause")
                .frame(width: size, height: size)
                .foregroundStyle(hover || pressed ? .white : Theme.white(base))
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(pressed ? Theme.white(0.1) : hover ? Theme.white(hoverBg) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

// MARK: Manual search

private struct LyricsManualSearch: View {
    let onCancel: () -> Void
    let onSubmit: (String, String) -> Void
    let onImportLrc: (String) -> Bool
    @State private var artist: String
    @State private var title: String
    @State private var importError: String?

    init(
        initialArtist: String,
        initialTitle: String,
        onCancel: @escaping () -> Void,
        onSubmit: @escaping (String, String) -> Void,
        onImportLrc: @escaping (String) -> Bool
    ) {
        self.onCancel = onCancel
        self.onSubmit = onSubmit
        self.onImportLrc = onImportLrc
        _artist = State(initialValue: initialArtist)
        _title = State(initialValue: initialTitle)
    }

    private var valid: Bool {
        !artist.trimmingCharacters(in: .whitespaces).isEmpty && !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func pickLrcFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.plainText]
        if let lrcType = UTType(filenameExtension: "lrc") {
            types.insert(lrcType, at: 0)
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url) else {
            importError = L("track.importLrcError")
            return
        }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1251)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .isoLatin1)
        guard let text, onImportLrc(text) else {
            importError = L("track.importLrcError")
            return
        }
        importError = nil
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("track.manualSearch")).font(.ui(16, .semibold)).foregroundStyle(Theme.white(0.95))
                field(L("table.artist"), $artist)
                field(L("table.song"), $title)
                if let importError {
                    Text(importError)
                        .font(.ui(12))
                        .foregroundStyle(Color(hex: "#f87171")!)
                }
                HStack(spacing: 8) {
                    LyricsTextButton(label: L("track.addLyrics"), action: pickLrcFile)
                    Spacer()
                    LyricsTextButton(label: L("common.back"), action: onCancel)
                    Button {
                        if valid { onSubmit(artist.trimmingCharacters(in: .whitespaces), title.trimmingCharacters(in: .whitespaces)) }
                    } label: {
                        Text(L("track.search"))
                            .font(.ui(14, .semibold))
                            .foregroundStyle(Color(hex: "#111111")!)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: "#f3f3f3")!))
                    }
                    .buttonStyle(PressScale(scale: 0.98))
                    .disabled(!valid)
                    .opacity(valid ? 1 : 0.4)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(maxWidth: 360)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: "#151517")!))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.white(0.07)))
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
    }

    private func field(_ label: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.ui(12)).foregroundStyle(Theme.white(0.65))
            TextField("", text: value)
                .textFieldStyle(.plain)
                .font(.ui(14))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: "#09090a")!))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.white(0.1)))
        }
    }
}

private struct LyricsTextButton: View {
    let label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(label).font(.ui(14))
                .foregroundStyle(hover ? .white : Theme.white(0.7))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 14).fill(hover ? Theme.white(0.1) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.95))
        .onHover { hover = $0 }
    }
}

// MARK: Synced lyrics

/// Per-frame karaoke state (mutated from the render loop, never observed).
final class LyricsKaraokeState {
    var progress: [Int: Double] = [:]
    var clockValue: Double = -1
    var clockStamp = Date()

    /// `getCurrentTime()` — the 10Hz clock interpolated between ticks.
    func now(_ date: Date, playing: Bool, rate: Double) -> Double {
        let v = PlaybackClock.shared.time
        if v != clockValue { clockValue = v; clockStamp = date }
        guard playing else { return v }
        return v + min(0.25, date.timeIntervalSince(clockStamp)) * rate
    }

    /// `driveLine` smoothing.
    func drive(_ line: LyricLine, next: LyricLine?, time: Double) -> Double {
        let dur = max(0.4, (line.end ?? next?.time ?? line.time + 2.6) - line.time)
        let target = min(1, max(0, (time - line.time) / dur))
        progress[line.id] = target
        return target
    }
}

enum LyricLineState { case active, hold, pastNear, nextNear, past, next }

struct LyricsSyncedView: View {
    let lines: [LyricLine]
    let viewport: CGSize
    @State private var active = -1
    @State private var manual = false
    @State private var hovering = false
    @State private var karaoke = LyricsKaraokeState()
    @State private var sub: CoreBridge.Subscription?
    @State private var monitor: Any?
    @State private var lastScroll = Date.distantPast
    @State private var player = PlayerStore.shared

    private func state(_ i: Int) -> LyricLineState {
        let idx = active
        let activeIsPause = idx >= 0 && idx < lines.count && lines[idx].pause
        if i == idx { return .active }
        if activeIsPause && i == idx - 1 { return .hold }
        if activeIsPause { return i == idx + 1 ? .nextNear : i < idx ? .past : .next }
        if i == idx - 1 { return .pastNear }
        if i == idx + 1 { return .nextNear }
        if idx >= 0 && i < idx { return .past }
        return .next
    }

    var body: some View {
        GeometryReader { g in
            let cqi = g.size.width / 100
            let fontSize = lyricsClamp(6.5 * cqi, 20, 44)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: lyricsClamp(viewport.height * 0.013, 6, 16)) {
                        ForEach(lines) { line in
                            let st = state(line.id)
                            LyricsLineView(
                                line: line,
                                next: line.id + 1 < lines.count ? lines[line.id + 1] : nil,
                                state: st, fontSize: fontSize,
                                trailingPad: (min(680, g.size.width) - 2 * lyricsClamp(2.4 * cqi, 8, 28)) * 0.05,
                                karaoke: karaoke,
                                perChar: SettingsStore.shared.perfMode != "light"
                            ) {
                                manual = false
                                PlayerStore.shared.seek(line.time)
                            }
                            .id(line.id)
                        }
                    }
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, lyricsClamp(2.4 * cqi, 8, 28))
                    .padding(.top, lyricsClamp(viewport.height * 0.15, 52, 150))
                    .padding(.bottom, viewport.height * 0.4)
                }
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.13),
                    .init(color: .black, location: 0.84), .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom))
                .onChange(of: active) { prev, idx in
                    guard idx >= 0, idx < lines.count, !manual else { return }
                    let now = Date()
                    let instant = now.timeIntervalSince(lastScroll) < 0.22 || prev == -1 || abs(idx - prev) > 2
                    if instant {
                        proxy.scrollTo(idx, anchor: .center)
                    } else {
                        withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(idx, anchor: .center) }
                    }
                    lastScroll = now
                }
            }
        }
        .onHover { hovering = $0 }
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private func start() {
        active = -1
        manual = false
        karaoke.progress = [:]
        let payload: [[String: Any]] = lines.map { l in
            ["timeSecs": l.time, "text": l.text, "endSecs": l.end.map { $0 as Any } ?? NSNull(), "pause": l.pause]
        }
        CoreBridge.shared.send("audio_set_lyrics_timeline", ["lines": payload])
        sub = CoreBridge.shared.on("lyrics:active_line") { data in
            let idx = (try? JSONDecoder().decode(Int?.self, from: data)).flatMap { $0 } ?? -1
            MainActor.assumeIsolated {
                guard idx != active else { return }
                if idx >= 0 { karaoke.progress[idx] = 0 }
                active = idx
            }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            MainActor.assumeIsolated { if hovering { manual = true } }
            return e
        }
    }

    private func stop() {
        sub?.cancel()
        sub = nil
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        if !LyricsSettings.touchBarLyricsAlways {
            CoreBridge.shared.send("audio_clear_lyrics_timeline")
        }
    }
}

private struct LyricsLineView: View {
    let line: LyricLine
    let next: LyricLine?
    let state: LyricLineState
    let fontSize: CGFloat
    let trailingPad: CGFloat
    let karaoke: LyricsKaraokeState
    let perChar: Bool
    let onTap: () -> Void
    @State private var hover = false
    @State private var player = PlayerStore.shared

    private var baseColor: Color {
        switch state {
        case .active: return .white
        case .pastNear, .nextNear: return hover && !line.pause ? Theme.white(0.8) : Theme.white(0.34)
        default: return hover && !line.pause ? Theme.white(0.8) : Theme.white(0.22)
        }
    }

    private var animating: Bool { state == .active || state == .hold }

    var body: some View {
        Group {
            if line.pause {
                content(progress: state == .past || state == .pastNear ? 1 : 0)
            } else {
                Button(action: onTap) { content(progress: state == .past || state == .pastNear ? 1 : 0) }
                    .buttonStyle(.plain)
                    .onHover { h in withAnimation(Theme.ease(0.34)) { hover = h } }
            }
        }
        .padding(.vertical, 9)
        .padding(.trailing, trailingPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .scaleEffect(state == .active ? 1.045 : 1, anchor: .leading)
        .animation(Theme.ease(0.42), value: state == .active)
        .animation(Theme.ease(0.34), value: state)
    }

    @ViewBuilder
    private func content(progress: Double) -> some View {
        if animating {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying)) { ctx in
                let t = karaoke.now(ctx.date, playing: player.isPlaying, rate: player.playbackRate)
                let p = karaoke.drive(line, next: next, time: t)
                lineBody(progress: p, time: t, chars: perChar)
            }
        } else {
            lineBody(progress: progress, time: nil, chars: false)
        }
    }

    @ViewBuilder
    private func lineBody(progress: Double, time: Double?, chars: Bool) -> some View {
        if line.pause {
            HStack(spacing: 10) {
                Icon("Music", size: 16)
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.white(0.14))
                    Capsule().fill(Color(hex: "#f3f3f3")!).frame(width: 80 * progress)
                }
                .frame(width: 80, height: 3)
                .clipShape(Capsule())
            }
            .foregroundStyle(baseColor)
            .padding(.vertical, (fontSize * 1.25 - 16) / 2)
            .contentShape(Rectangle())
        } else if chars && animating {
            let shown = sweep(progress, time: time, glow: false)
            shown
                .background(sweep(progress, time: time, glow: true).blur(radius: 11).allowsHitTesting(false))
                .contentShape(Rectangle())
        } else {
            styled(Text(line.text))
                .foregroundStyle(baseColor)
                .contentShape(Rectangle())
        }
    }

    private func styled(_ t: Text) -> some View {
        t.font(.system(size: fontSize, weight: .bold))
            .tracking(-0.025 * fontSize)
            .lineSpacing(fontSize * 0.06)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Per-char karaoke sweep: uses exact Enhanced LRC `<mm:ss.xx>` spans when present
    /// (zero bleed during pauses between words), otherwise smooth per-char sweep across the line.
    private func sweep(_ value: Double, time: Double?, glow: Bool) -> some View {
        if let spans = line.spans, !spans.isEmpty, let t = time {
            var text = Text("")
            var pendingWS = ""
            for span in spans {
                let animCount = span.text.filter { !$0.isWhitespace }.count
                let sp: Double
                if t <= span.start {
                    sp = 0
                } else if t >= span.end {
                    sp = 1
                } else {
                    sp = (t - span.start) / max(0.01, span.end - span.start)
                }
                var j = 0
                for ch in span.text {
                    if ch.isWhitespace {
                        pendingWS.append(ch)
                        continue
                    }
                    if !pendingWS.isEmpty {
                        text = text + Text(pendingWS)
                        pendingWS = ""
                    }
                    let e: Double
                    if sp <= 0 {
                        e = 0
                    } else if sp >= 1 {
                        e = 1
                    } else {
                        let local = min(1, max(0, sp * Double(max(1, animCount)) - Double(j)))
                        e = local * local * (3 - 2 * local)
                    }
                    let c: Color = glow ? Theme.white(0.28 * e) : Theme.white(0.42 + 0.58 * e)
                    text = text + Text(String(ch)).foregroundColor(c)
                    j += 1
                }
            }
            if !pendingWS.isEmpty { text = text + Text(pendingWS) }
            return styled(text)
        }

        let animatedCount = line.text.filter { !$0.isWhitespace }.count
        let head = value * Double(animatedCount)
        var text = Text("")
        var ai = 0
        var pendingWS = ""
        for ch in line.text {
            if ch.isWhitespace { pendingWS.append(ch); continue }
            if !pendingWS.isEmpty { text = text + Text(pendingWS); pendingWS = "" }
            let local = min(1, max(0, (head - Double(ai) + 0.6) / 1.4))
            let e = local * local * (3 - 2 * local)
            let c: Color = glow ? Theme.white(0.28 * e) : Theme.white(0.42 + 0.58 * e)
            text = text + Text(String(ch)).foregroundColor(c)
            ai += 1
        }
        if !pendingWS.isEmpty { text = text + Text(pendingWS) }
        return styled(text)
    }
}
