import AVFoundation
import CoreAudio
import CoreMedia
import CScCore
import Foundation

/// Pulls interleaved 48 kHz stereo f32 PCM from the Rust `rodio::mixer` and
/// feeds it into `AVSampleBufferAudioRenderer` + `AVSampleBufferRenderSynchronizer`.
/// Routing through AVFoundation with an explicit stereo `AudioChannelLayout` and
/// `allowedAudioSpatializationFormats = .monoAndStereo` enables macOS Spatial Audio
/// ("Spatialize Stereo" & head tracking) for AirPods / Beats in Control Center.
final class SpatialAudioOutput: @unchecked Sendable {
    static let shared = SpatialAudioOutput()

    private let sampleRate: Int32 = 48_000
    private let channels: UInt32 = 2
    private let framesPerBuffer: Int = 1024
    private let samplesPerBuffer: Int = 2048
    /// 350 ms lookahead satisfies Bluetooth A2DP / Off / Fixed AirPods buffering
    /// while `updateLatency()` compensates the queued tail for smooth lyrics.
    private let maxAheadSecs: Double = 0.35
    private let idleBuffersBeforePause: Int = 96

    private let queue = DispatchQueue(label: "com.soundcloud.spatial-audio", qos: .userInteractive)
    private var renderer = AVSampleBufferAudioRenderer()
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private let formatDescription: CMAudioFormatDescription

    private var currentDeviceUID: String?
    private var running = false
    private var silentCount = 0
    private var sampleTime: Int64 = 0
    private var feedTimer: DispatchSourceTimer?
    private var wakeSub: CoreBridge.Subscription?
    private var flushSub: CoreBridge.Subscription?
    private var deviceSub: CoreBridge.Subscription?
    private var flushObserver: NSObjectProtocol?

    private init() {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Double(sampleRate),
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8,
            mFramesPerPacket: 1,
            mBytesPerFrame: 8,
            mChannelsPerFrame: channels,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var layout = AudioChannelLayout(
            mChannelLayoutTag: kAudioChannelLayoutTag_Stereo,
            mChannelBitmap: AudioChannelBitmap(rawValue: 0),
            mNumberChannelDescriptions: 0,
            mChannelDescriptions: AudioChannelDescription()
        )
        var desc: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: MemoryLayout<AudioChannelLayout>.size,
            layout: &layout,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &desc
        )
        precondition(status == noErr && desc != nil, "Failed to create CMAudioFormatDescription: \(status)")
        self.formatDescription = desc!

        attachRenderer()
    }

    private func attachRenderer() {
        if let flushObserver {
            NotificationCenter.default.removeObserver(flushObserver)
            self.flushObserver = nil
        }
        renderer.allowedAudioSpatializationFormats = .monoAndStereo
        if let uid = currentDeviceUID {
            renderer.audioOutputDeviceUniqueID = uid
        }
        synchronizer.addRenderer(renderer)

        flushObserver = NotificationCenter.default.addObserver(
            forName: .AVSampleBufferAudioRendererWasFlushedAutomatically,
            object: renderer,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                self.sampleTime = 0
                sc_audio_set_latency_ms(0)
                self.synchronizer.setRate(self.running ? 1.0 : 0.0, time: .zero)
                if self.running {
                    self.renderer.requestMediaDataWhenReady(on: self.queue) { [weak self] in
                        self?.feed()
                    }
                }
            }
        }
    }

    private func rebuildRendererIfFailed() -> Bool {
        guard renderer.status == .failed else { return false }
        NSLog("[spatial-audio] renderer failed (%@), rebuilding", renderer.error?.localizedDescription ?? "unknown")
        renderer.stopRequestingMediaData()
        renderer.flush()
        synchronizer.removeRenderer(renderer, at: .invalid)
        renderer = AVSampleBufferAudioRenderer()
        sampleTime = 0
        sc_audio_set_latency_ms(0)
        attachRenderer()
        if running {
            synchronizer.setRate(1.0, time: .zero)
            renderer.requestMediaDataWhenReady(on: queue) { [weak self] in
                self?.feed()
            }
        }
        return true
    }

    func start() {
        wakeSub = CoreBridge.shared.on("audio:wake") { [weak self] _ in
            self?.wake()
        }
        flushSub = CoreBridge.shared.on("audio:flush") { [weak self] _ in
            self?.flush()
        }
        deviceSub = CoreBridge.shared.on("audio:output_device") { [weak self] data in
            let raw = (try? JSONDecoder().decode(String?.self, from: data)) ?? nil
            let uid = raw.flatMap { s -> String? in
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { return nil }
                let clean = trimmed.hasPrefix("CoreAudio:") ? String(trimmed.dropFirst("CoreAudio:".count)) : trimmed
                return Self.resolveValidDeviceUID(clean)
            }
            self?.queue.async {
                guard let self else { return }
                self.currentDeviceUID = uid
                if self.renderer.audioOutputDeviceUniqueID != uid {
                    // Only assign a non-nil validated CoreAudio UID; setting nil when
                    // already nil (or during AirPods route teardown) throws NSInvalidArgumentException.
                    if let uid {
                        self.renderer.audioOutputDeviceUniqueID = uid
                    }
                }
            }
        }
        wake()
    }

    func wake() {
        queue.async { [weak self] in
            guard let self else { return }
            self.silentCount = 0
            _ = self.rebuildRendererIfFailed()
            if self.running { return }
            self.running = true
            self.sampleTime = 0
            sc_audio_set_latency_ms(0)
            self.renderer.flush()
            self.synchronizer.setRate(1.0, time: .zero)
            self.startTimer()
            self.renderer.requestMediaDataWhenReady(on: self.queue) { [weak self] in
                self?.feed()
            }
        }
    }

    func flush() {
        queue.async { [weak self] in
            guard let self else { return }
            self.running = false
            self.silentCount = 0
            self.stopTimer()
            self.renderer.stopRequestingMediaData()
            self.synchronizer.rate = 0
            self.renderer.flush()
            self.sampleTime = 0
            sc_audio_set_latency_ms(0)
        }
    }

    private func startTimer() {
        stopTimer()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(25), repeating: .milliseconds(25))
        timer.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            if self.rebuildRendererIfFailed() { return }
            self.feed()
            self.updateLatency()
        }
        timer.resume()
        feedTimer = timer
    }

    private func stopTimer() {
        feedTimer?.cancel()
        feedTimer = nil
    }

    private func playedSeconds() -> Double {
        let secs = CMTimeGetSeconds(synchronizer.currentTime())
        return secs.isFinite && secs > 0 ? secs : 0.0
    }

    private func updateLatency() {
        let queued = Double(sampleTime) / Double(sampleRate)
        let played = playedSeconds()
        let ms = UInt32(max(0.0, min(10_000.0, (queued - played) * 1000.0)))
        sc_audio_set_latency_ms(ms)
    }

    private func feed() {
        if rebuildRendererIfFailed() { return }
        while running && renderer.isReadyForMoreMediaData {
            let queued = Double(sampleTime) / Double(sampleRate)
            let played = playedSeconds()
            if queued - played >= maxAheadSecs {
                break
            }

            let byteCount = samplesPerBuffer * MemoryLayout<Float>.size
            var blockBuf: CMBlockBuffer?
            let blockStatus = CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: byteCount,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: byteCount,
                flags: 0,
                blockBufferOut: &blockBuf
            )
            guard blockStatus == noErr, let block = blockBuf else { break }

            let assureStatus = CMBlockBufferAssureBlockMemory(block)
            guard assureStatus == noErr else { break }

            var rawPtr: UnsafeMutablePointer<CChar>?
            let ptrStatus = CMBlockBufferGetDataPointer(
                block,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: nil,
                dataPointerOut: &rawPtr
            )
            guard ptrStatus == noErr, let charPtr = rawPtr else { break }

            let floatPtr = UnsafeMutableRawPointer(charPtr).assumingMemoryBound(to: Float.self)
            let active = sc_audio_pull_pcm(floatPtr, UInt32(samplesPerBuffer))
            silentCount = active ? 0 : (silentCount + 1)

            if silentCount >= idleBuffersBeforePause {
                running = false
                stopTimer()
                renderer.stopRequestingMediaData()
                synchronizer.rate = 0
                renderer.flush()
                sampleTime = 0
                sc_audio_set_latency_ms(0)
                return
            }

            var sampleBuf: CMSampleBuffer?
            let pts = CMTime(value: sampleTime, timescale: sampleRate)
            let sbStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: kCFAllocatorDefault,
                dataBuffer: block,
                formatDescription: formatDescription,
                sampleCount: framesPerBuffer,
                presentationTimeStamp: pts,
                packetDescriptions: nil,
                sampleBufferOut: &sampleBuf
            )
            guard sbStatus == noErr, let sb = sampleBuf else { break }

            sampleTime += Int64(framesPerBuffer)
            renderer.enqueue(sb)
        }
        updateLatency()
    }

    /// Validates that `candidate` matches an existing CoreAudio output device UID
    /// so `AVSampleBufferAudioRenderer.audioOutputDeviceUniqueID` never throws `NSInvalidArgumentException`.
    private static func resolveValidDeviceUID(_ candidate: String) -> String? {
        var propAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &propAddr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else { return nil }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propAddr, 0, nil, &dataSize, &devices) == noErr else {
            return nil
        }
        var uidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for dev in devices {
            var uidRef: Unmanaged<CFString>?
            var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            if AudioObjectGetPropertyData(dev, &uidAddr, 0, nil, &size, &uidRef) == noErr,
               let cfStr = uidRef?.takeRetainedValue() {
                let uid = cfStr as String
                if uid == candidate {
                    return uid
                }
            }
        }
        return nil
    }
}
