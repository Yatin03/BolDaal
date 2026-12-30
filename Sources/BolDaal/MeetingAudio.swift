import AVFoundation
import CoreAudio
import os
import Speech

/// Converts one side of a meeting for the recognizer. Fills gaps with silence so timestamps stay correct.
/// `push` is only ever called from one audio thread at a time.
final class Feed: @unchecked Sendable {
    let stream: AsyncStream<AnalyzerInput>
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let format: AVAudioFormat
    private let started = SuspendingClock.now // stops while the Mac sleeps
    private var converter: AVAudioConverter?
    private var sent = 0.0 // frames
    private let keepsAudio: Bool
    /// In memory only, for telling speakers apart. Read it after the source has stopped.
    private(set) var kept: [AVAudioPCMBuffer] = []
    private let status = OSAllocatedUnfairLock(initialState: (last: SuspendingClock.now, heard: false))

    init(format: AVAudioFormat, keepsAudio: Bool = false) {
        self.format = format
        self.keepsAudio = keepsAudio
        (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
    }

    var isStalled: Bool { SuspendingClock.now - status.withLock { $0.last } > .seconds(5) }
    /// False while macOS withholds the audio: without permission it delivers pure silence.
    var hasHeardSound: Bool { status.withLock { $0.heard } }

    func push(_ buffer: AVAudioPCMBuffer) {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        guard let converter, let out = Transcriber.convert(buffer, converter) else { return }
        let elapsed = (SuspendingClock.now - started) / .seconds(1)
        var gap = elapsed * format.sampleRate - sent - Double(out.frameLength)
        if gap > format.sampleRate / 2 {
            while gap >= 1, let quiet = silence(min(gap, format.sampleRate * 10)) {
                send(quiet)
                gap -= Double(quiet.frameLength)
            }
        }
        send(out)
        let loud = buffer.floatChannelData.map { data in
            (0..<Int(buffer.frameLength)).contains { abs(data[0][$0]) > 0.001 }
        } ?? true
        status.withLock { $0 = (SuspendingClock.now, $0.heard || loud) }
    }

    func finish() { input.finish() }

    private func send(_ buffer: AVAudioPCMBuffer) {
        sent += Double(buffer.frameLength)
        if keepsAudio { kept.append(buffer) }
        input.yield(AnalyzerInput(buffer: buffer))
    }

    private func silence(_ frames: Double) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        buffer.frameLength = buffer.frameCapacity
        for part in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList) {
            if let data = part.mData { memset(data, 0, Int(part.mDataByteSize)) }
        }
        return buffer
    }
}

protocol AudioSource: AnyObject {
    func start(_ feed: Feed) throws
    func stop()
}

final class MicrophoneSource: AudioSource {
    private var engine: AVAudioEngine?

    func start(_ feed: Feed) throws {
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw FlowError("No usable microphone") }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in feed.push(buffer) }
        self.engine = engine
        do { try engine.start() } catch { stop(); throw error }
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}

/// Everything the Mac plays, through a private Core Audio tap. Playback itself is not affected.
final class SystemAudioSource: AudioSource {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var callback: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "io.github.yatin03.boldaal.system-audio")

    func start(_ feed: Feed) throws {
        do {
            let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
            description.isPrivate = true
            try check(AudioHardwareCreateProcessTap(description, &tap))

            var address = AudioObjectPropertyAddress(
                mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var layout = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &layout))
            guard let format = AVAudioFormat(streamDescription: &layout) else { throw FlowError("Unknown Mac audio format") }

            // A tap can only be read through an aggregate device.
            let settings: [String: Any] = [
                kAudioAggregateDeviceNameKey: "BolDaal Meeting",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [
                    [kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]
                ],
            ]
            try check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device))
            try check(AudioDeviceCreateIOProcIDWithBlock(&callback, device, queue) { _, audio, _, _, _ in
                if let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: audio, deallocator: nil) {
                    feed.push(buffer)
                }
            })
            try check(AudioDeviceStart(device, callback))
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if let callback {
            AudioDeviceStop(device, callback)
            AudioDeviceDestroyIOProcID(device, callback)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        callback = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func check(_ status: OSStatus) throws {
        guard status == noErr else { throw FlowError("Mac audio capture failed (error \(status))") }
    }
}
