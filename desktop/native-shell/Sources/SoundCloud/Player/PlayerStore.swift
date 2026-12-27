import Foundation
import Observation

enum RepeatMode: String, Codable { case off, one, all }

struct ABLoop: Codable, Equatable {
    var a: Double
    var b: Double?
}

/// High-frequency playback clock (audio:tick ~10Hz). Kept apart from
/// `PlayerStore` so only progress views re-render on ticks.
@Observable
final class PlaybackClock {
    static let shared = PlaybackClock()
    var time: Double = 0
    var duration: Double = 0
    /// SC → local cache download progress (0…1) or nil.
    var loadProgress: Double?
}

/// Port of `stores/player.ts` + `lib/audio.ts` orchestration.
@MainActor
@Observable
final class PlayerStore {
    static let shared = PlayerStore()

    var currentTrack: Track?
    var queue: [Track] = []
    var originalQueue: [Track]?
    var queueIndex = -1
    var isPlaying = false
    var volume: Double = 50 { didSet { volumeChanged() } }
    var volumeBeforeMute: Double = 50
    var shuffle = false
    var repeatMode: RepeatMode = .off
    var abLoop: ABLoop?
    var playbackQuality: String?
    var playbackSource: String?
    var playbackRate: Double = 1
    var pitchSemitones: Double = 0
    var pitchControlMode = "auto"

    @ObservationIgnored private let file = PersistFile("sc-player.json")
    @ObservationIgnored private var loadedUrn: String?
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private var autopilotInFlight = false
    @ObservationIgnored private var subs: [CoreBridge.Subscription] = []
    @ObservationIgnored private let core = CoreBridge.shared
    @ObservationIgnored private var restoring = true

    private init() {
        restore()
        restoring = false
    }

    // MARK: persistence (same shape as zustand persist in stores/player.ts)

    private func restore() {
        volume = file.double("volume") ?? 50
        volumeBeforeMute = file.double("volumeBeforeMute") ?? 50
        currentTrack = file.decode("currentTrack", as: Track.self)
        queue = file.decode("queue", as: [Lenient<Track>].self)?.compactMap(\.value) ?? []
        queueIndex = Int(file.double("queueIndex") ?? -1)
        shuffle = file.bool("shuffle") ?? false
        repeatMode = RepeatMode(rawValue: file.string("repeat") ?? "off") ?? .off
        playbackRate = file.double("playbackRate") ?? 1
        pitchSemitones = file.double("pitchSemitones") ?? 0
        pitchControlMode = file.string("pitchControlMode") ?? "auto"
        if let t = currentTrack { PlaybackClock.shared.duration = t.durationSecs }
    }

    func persist() {
        guard !restoring else { return }
        file["volume"] = volume
        file["volumeBeforeMute"] = volumeBeforeMute
        let start = max(0, queueIndex - 30)
        let window = Array(queue.dropFirst(start).prefix(300))
        file.encodeRaw("currentTrack", currentTrack)
        file.encodeRaw("queue", window)
        file["queueIndex"] = queueIndex - start
        file["shuffle"] = shuffle
        file["repeat"] = repeatMode.rawValue
        file["playbackRate"] = playbackRate
        file["pitchSemitones"] = pitchSemitones
        file["pitchControlMode"] = pitchControlMode
    }

    // MARK: events

    func attach() {
        let clock = PlaybackClock.shared
        subs.append(core.on("audio:tick") { data in
            if let t = try? JSONDecoder().decode(Double.self, from: data) { clock.time = t }
        })
        subs.append(core.on("audio:ended") { [weak self] _ in
            MainActor.assumeIsolated { self?.handleTrackEnd() }
        })
        subs.append(core.on("track:download-progress") { [weak self] data in
            struct P: Decodable { var urn: String; var progress: Double }
            guard let p = try? JSONDecoder().decode(P.self, from: data) else { return }
            MainActor.assumeIsolated {
                guard p.urn == self?.currentTrack?.urn else { return }
                clock.loadProgress = p.progress >= 1 ? nil : p.progress
            }
        })
        let media: [(String, (PlayerStore, Data) -> Void)] = [
            ("media:play", { s, _ in s.resume() }),
            ("media:pause", { s, _ in s.pause() }),
            ("media:toggle", { s, _ in s.togglePlay() }),
            ("media:next", { s, _ in s.next() }),
            ("media:prev", { s, _ in s.handlePrev() }),
            ("media:seek", { s, d in
                if let v = try? JSONDecoder().decode(Double.self, from: d) { s.seek(v) }
            }),
            ("media:seek-relative", { s, d in
                if let v = try? JSONDecoder().decode(Double.self, from: d) {
                    s.seek(min(max(0, clock.time + v), clock.duration))
                }
            }),
        ]
        for (name, fn) in media {
            subs.append(core.on(name) { [weak self] data in
                MainActor.assumeIsolated { if let self { fn(self, data) } }
            })
        }
    }

    // MARK: queue ops

    func play(_ track: Track, queue newQueue: [Track]? = nil) {
        if let newQueue {
            var seen = Set<String>()
            var q = newQueue.filter { seen.insert($0.urn).inserted }
            if !q.contains(where: { $0.urn == track.urn }) { q.insert(track, at: 0) }
            if shuffle {
                originalQueue = q
                let rest = q.filter { $0.urn != track.urn }.shuffled()
                queue = [track] + rest
                queueIndex = 0
            } else {
                originalQueue = nil
                queue = q
                queueIndex = q.firstIndex { $0.urn == track.urn } ?? 0
            }
        } else if let idx = queue.firstIndex(where: { $0.urn == track.urn }) {
            queueIndex = idx
        } else {
            queue.append(track)
            queueIndex = queue.count - 1
        }
        isPlaying = true
        setCurrent(track)
    }

    func playQueue(_ tracks: [Track], startAt index: Int = 0) {
        guard tracks.indices.contains(index) else { return }
        play(tracks[index], queue: tracks)
    }

    func next() {
        guard !queue.isEmpty else {
            if let last = currentTrack {
                continueWithRelated(from: last)
            }
            return
        }
        var idx = queueIndex + 1
        if idx >= queue.count {
            if repeatMode == .all {
                idx = 0
            } else {
                if let last = currentTrack ?? queue.last {
                    continueWithRelated(from: last)
                } else {
                    isPlaying = false
                    syncPlayState()
                }
                return
            }
        }
        queueIndex = idx
        isPlaying = true
        setCurrent(queue[idx])
    }

    func continueWithRelated(from seed: Track) {
        guard !autopilotInFlight else { return }
        autopilotInFlight = true
        Task { @MainActor in
            defer { autopilotInFlight = false }
            let existing = Set(queue.map(\.urn))
            let disliked = DislikesStore.shared.urns
            var fresh: [Track] = []
            var seen = existing
            seen.insert(seed.urn)

            // 1. Try SC related tracks for the finished track.
            if !seed.urn.hasPrefix("youtube:tracks:") {
                struct RelatedResp: Decodable {
                    var collection: [Lenient<Track>]?
                }
                if let resp: RelatedResp = try? await API.shared.get("/tracks/\(API.enc(seed.urn))/related") {
                    for item in (resp.collection ?? []).compactMap(\.value) {
                        if item.access == "blocked" || disliked.contains(item.urn) { continue }
                        if seen.insert(item.urn).inserted {
                            fresh.append(item)
                        }
                    }
                }
            }

            // 2. Fallback to trending chart if related returned nothing.
            if fresh.isEmpty {
                struct ChartResp: Decodable {
                    var collection: [Lenient<Track>]?
                }
                if let resp: ChartResp = try? await API.shared.get("/charts?limit=25") {
                    for item in (resp.collection ?? []).compactMap(\.value) {
                        if item.access == "blocked" || disliked.contains(item.urn) { continue }
                        if seen.insert(item.urn).inserted {
                            fresh.append(item)
                        }
                    }
                }
            }

            guard !fresh.isEmpty else {
                isPlaying = false
                syncPlayState()
                return
            }
            let startIdx = queue.count
            queue.append(contentsOf: fresh)
            queueIndex = startIdx
            isPlaying = true
            setCurrent(fresh[0])
        }
    }

    func prev() {
        guard !queue.isEmpty else { return }
        let idx = queueIndex - 1 < 0 ? (repeatMode == .all ? queue.count - 1 : 0) : queueIndex - 1
        queueIndex = idx
        isPlaying = true
        setCurrent(queue[idx])
    }

    func handlePrev() {
        if PlaybackClock.shared.time > 3 { seek(0) } else { prev() }
    }

    func togglePlay() {
        isPlaying ? pause() : resume()
    }

    func pause() {
        isPlaying = false
        syncPlayState()
    }

    func resume() {
        guard currentTrack != nil else { return }
        isPlaying = true
        syncPlayState()
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard let cur = currentTrack else { persist(); return }
        if shuffle {
            originalQueue = queue
            let rest = queue.filter { $0.urn != cur.urn }.shuffled()
            queue = [cur] + rest
            queueIndex = 0
        } else if let orig = originalQueue {
            queue = orig
            queueIndex = orig.firstIndex { $0.urn == cur.urn } ?? 0
            originalQueue = nil
        }
        persist()
    }

    func toggleRepeat() {
        repeatMode = repeatMode == .off ? .all : repeatMode == .all ? .one : .off
        persist()
    }

    func setVolume(_ v: Double) {
        volume = min(200, max(0, v.rounded()))
    }

    func toggleMute() {
        if volume > 0 {
            volumeBeforeMute = volume
            setVolume(0)
        } else {
            setVolume(volumeBeforeMute > 0 ? volumeBeforeMute : 50)
        }
    }

    func cycleAbPoint(_ t: Double) {
        if abLoop == nil { abLoop = ABLoop(a: t, b: nil) }
        else if abLoop?.b == nil, let a = abLoop?.a, t > a + 0.5 { abLoop?.b = t }
        else { abLoop = nil }
        core.send("audio_set_ab_loop", ["a": abLoop?.a as Any? ?? NSNull(), "b": abLoop?.b as Any? ?? NSNull()])
    }

    func setPlaybackRate(_ r: Double) {
        playbackRate = (min(2, max(0.5, r)) * 100).rounded() / 100
        core.send("audio_set_playback_rate", ["rate": effectiveRate])
        persist()
    }

    var effectiveRate: Double {
        pitchControlMode == "manual" ? playbackRate * pow(2, pitchSemitones / 12) : playbackRate
    }

    func removeFromQueue(at idx: Int) {
        guard queue.indices.contains(idx), idx != queueIndex else { return }
        queue.remove(at: idx)
        if idx < queueIndex { queueIndex -= 1 }
        persist()
    }

    /// Drop a (disliked) track from the upcoming queue.
    func purgeFromQueue(_ urn: String) {
        guard urn != currentTrack?.urn else { return }
        if let i = queue.firstIndex(where: { $0.urn == urn }) { removeFromQueue(at: i) }
    }

    func addNext(_ track: Track) {
        queue.removeAll { $0.urn == track.urn && $0.urn != currentTrack?.urn }
        let at = min(queue.count, max(0, queueIndex + 1))
        queue.insert(track, at: at)
        persist()
    }

    // MARK: engine

    func setCurrent(_ track: Track) {
        let changed = currentTrack?.urn != track.urn || loadedUrn != track.urn
        currentTrack = track
        persist()
        if changed {
            core.send("audio_clear_lyrics_timeline")
            core.send("touchbar_reset_lyrics")
            load(track)
            syncTouchBarLyrics(for: track)
        } else {
            syncPlayState()
        }
    }

    private func syncTouchBarLyrics(for track: Track) {
        let settings = SettingsStore.shared
        guard settings.touchBar, settings.touchBarLyricsAlways else { return }
        let urn = track.urn
        Task { @MainActor in
            let res = await LyricsAPI.forTrack(track)
            guard currentTrack?.urn == urn else { return }
            guard let synced = res?.synced, !synced.isEmpty else {
                CoreBridge.shared.send("audio_clear_lyrics_timeline")
                CoreBridge.shared.send("touchbar_reset_lyrics")
                return
            }
            let display = LyricsAPI.displayLines(synced)
            let payload: [[String: Any]] = display.map { l in
                ["timeSecs": l.time, "text": l.text, "endSecs": l.end.map { $0 as Any } ?? NSNull(), "pause": l.pause]
            }
            CoreBridge.shared.send("audio_set_lyrics_timeline", ["lines": payload])
        }
    }

    private func volumeChanged() {
        guard !restoring else { return }
        core.send("audio_set_volume", ["volume": volume])
        persist()
    }

    func syncPlayState() {
        if isPlaying, loadedUrn != currentTrack?.urn, let t = currentTrack {
            load(t)
            return
        }
        core.send(isPlaying ? "audio_play" : "audio_pause")
        core.send("audio_set_playback_state", ["playing": isPlaying])
        persist()
    }

    func seek(_ s: Double) {
        PlaybackClock.shared.time = s
        core.send("audio_seek", ["position": s])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            CoreBridge.shared.send("audio_set_media_position", ["position": s])
        }
    }

    private func load(_ track: Track) {
        loadGeneration += 1
        let gen = loadGeneration
        loadedUrn = track.urn
        let clock = PlaybackClock.shared
        clock.time = 0
        clock.duration = track.durationSecs
        clock.loadProgress = nil
        abLoop = nil
        let settings = SettingsStore.shared
        let startPaused = !isPlaying

        Task { @MainActor in
            let core = CoreBridge.shared
            _ = try? await core.invokeRaw("audio_stop")
            core.send("audio_set_ab_loop", ["a": NSNull(), "b": NSNull()])
            core.send("audio_set_eq", ["enabled": settings.eqEnabled, "gains": settings.eqGains])
            core.send("audio_set_normalization", ["enabled": settings.normalizeVolume])
            core.send("audio_set_volume", ["volume": volume])
            core.send("audio_set_playback_rate", ["rate": effectiveRate])
            updateMetadata(track, duration: track.durationSecs)

            do {
                let info: TrackCacheInfo
                if track.urn.hasPrefix("youtube:tracks:") {
                    let ytId = String(track.urn.dropFirst("youtube:tracks:".count))
                    if let cached: TrackCacheInfo = try? await core.invoke("track_get_cache_info", ["urn": track.urn]) {
                        info = cached
                    } else {
                        clock.loadProgress = 0
                        struct YtAudioReady: Decodable {
                            var path: String
                            var durationMs: Int?
                        }
                        let ready: YtAudioReady = try await core.invoke("yt_ensure_audio", ["id": ytId])
                        info = TrackCacheInfo(path: ready.path, quality: "mp3", source: "youtube")
                    }
                } else {
                    var cached: TrackCacheInfo? = try? await core.invoke("track_get_cache_info", ["urn": track.urn])
                    if cached == nil {
                        clock.loadProgress = 0
                        cached = try await ensureCached(track, hq: settings.highQualityStreaming)
                    }
                    guard let resolved = cached else { return }
                    info = resolved
                }
                guard gen == loadGeneration else { return }
                playbackQuality = info.quality
                playbackSource = info.source
                let res: AudioLoadResult = try await core.invoke("audio_load_file", [
                    "path": info.path, "cacheKey": track.urn, "startPaused": startPaused,
                ])
                guard gen == loadGeneration else { return }
                clock.loadProgress = nil
                recordHistory(track)
                if let d = res.durationSecs, d > 0 {
                    clock.duration = d
                    updateMetadata(track, duration: d)
                }
                afterLoad()
            } catch {
                guard gen == loadGeneration else { return }
                clock.loadProgress = nil
                recordHistory(track)
                NSLog("[player] load failed: \(error.localizedDescription)")
                Toasts.shared.show(L("track.loadError"))
                isPlaying = false
                loadedUrn = nil
            }
        }
        hydrate(track)
    }

    /// `stores/listening-history.ts`: newest first, deduped, capped at 100.
    private func recordHistory(_ t: Track) {
        let f = PersistFile("sc-listening-history.json")
        var list = (f["tracks"] as? [Any]) ?? []
        list.removeAll { (($0 as? [String: Any])?["urn"] as? String) == t.urn }
        if let d = try? JSONEncoder().encode(t), let o = try? JSONSerialization.jsonObject(with: d) {
            list.insert(o, at: 0)
        }
        f["tracks"] = Array(list.prefix(100))
    }

    private func cacheRequest(_ t: Track, hq: Bool) -> [String: Any] {
        [
            "urn": t.urn,
            "urls": [API.shared.streamURL(urn: t.urn, hq: hq)],
            "downloadUrls": [API.shared.downloadURL(urn: t.urn)],
            "storageUrls": [String](),
            "sessionId": "sc-session",
            "hq": hq,
            "durationMs": t.duration,
        ]
    }

    private func ensureCached(_ t: Track, hq: Bool) async throws -> TrackCacheInfo {
        do {
            return try await core.invoke("track_ensure_cached", ["request": cacheRequest(t, hq: hq)])
        } catch where hq {
            return try await core.invoke("track_ensure_cached", ["request": cacheRequest(t, hq: false)])
        }
    }

    private func afterLoad() {
        core.send(isPlaying ? "audio_play" : "audio_pause")
        core.send("audio_set_playback_state", ["playing": isPlaying])
        let upcoming = queue.dropFirst(queueIndex + 1).prefix(3).filter { !$0.urn.hasPrefix("youtube:tracks:") }
        let hq = SettingsStore.shared.highQualityStreaming
        if !upcoming.isEmpty {
            core.send("track_preload", ["entries": upcoming.map { cacheRequest($0, hq: hq) }])
        }
        core.send("track_enforce_cache_limit", ["limitMb": Int(SettingsStore.shared.audioCacheLimitMB)])
    }

    private func updateMetadata(_ t: Track, duration: Double) {
        core.send("audio_set_metadata", [
            "title": t.title,
            "artist": t.artistName,
            "coverUrl": t.displayArtwork.map { $0.replacingOccurrences(of: "-large", with: "-t500x500") } as Any? ?? NSNull(),
            "durationSecs": duration,
        ])
    }

    /// Fill in full metadata (stub tracks from playlists) in the background.
    private func hydrate(_ track: Track) {
        guard !track.urn.hasPrefix("youtube:tracks:") else { return }
        guard track.user == nil || track.title.isEmpty else { return }
        Task { @MainActor in
            guard let full: Track = try? await API.shared.get("/tracks/\(API.enc(track.urn))") else { return }
            if currentTrack?.urn == full.urn { currentTrack = full }
            if let i = queue.firstIndex(where: { $0.urn == full.urn }) { queue[i] = full }
        }
    }

    private func handleTrackEnd() {
        core.send("audio_clear_lyrics_timeline")
        core.send("touchbar_reset_lyrics")
        if let loop = abLoop, loop.b != nil, repeatMode != .one, queueIndex + 1 < queue.count {
            next()
            return
        }
        if repeatMode == .one, let t = currentTrack {
            loadedUrn = nil
            load(t)
            syncTouchBarLyrics(for: t)
            return
        }
        next()
    }
}

extension PersistFile {
    /// Encode an optional Codable as raw JSON (null when nil).
    func encodeRaw<T: Encodable>(_ key: String, _ value: T?) {
        guard let value else {
            self[key] = NSNull()
            return
        }
        encode(key, value)
    }
}
