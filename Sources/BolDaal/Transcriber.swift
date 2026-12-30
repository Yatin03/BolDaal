import AVFoundation
import Speech

struct FlowError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class Transcriber {
    private var locale: Locale?
    private var format: AVAudioFormat?
    private var engine: AVAudioEngine?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var task: Task<String, Error>?

    /// Resolves the language, downloading Apple's model on first use.
    func prepare(language: String) async throws {
        let (locale, format) = try await Self.install(language: language)
        self.locale = locale
        self.format = format
    }

    /// `onPartial` receives the whole transcript so far, about once a second.
    func start(onPartial: @escaping @Sendable (String) -> Void) throws {
        guard let locale, let format else { throw FlowError("Speech model is not ready") }
        // A fresh engine picks up whichever microphone is current.
        let engine = AVAudioEngine()
        let micFormat = engine.inputNode.outputFormat(forBus: 0)
        guard micFormat.sampleRate > 0, micFormat.channelCount > 0,
              let converter = AVAudioConverter(from: micFormat, to: format)
        else { throw FlowError("No usable microphone") }

        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        Self.tap(engine.inputNode, micFormat, converter, input)
        do { try engine.start() } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
        self.input = input
        // Audio queues in the stream while the analyzer starts, so first words are kept.
        task = Task { try await Self.transcribe(stream, locale: locale, onPartial: onPartial) }
    }

    func stop() async throws -> String {
        endAudio()
        defer { task = nil }
        return try await task?.value ?? ""
    }

    func cancel() {
        endAudio()
        task?.cancel()
        task = nil
    }

    private func endAudio() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        input?.finish()
        input = nil
    }

    // MARK: - Off the main actor

    nonisolated static func install(language: String) async throws -> (Locale, AVAudioFormat) {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language))
        else { throw FlowError("\(language) is not supported on this Mac") }
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
        else { throw FlowError("No compatible audio format") }
        return (locale, format)
    }

    /// Two transcribers share the audio: Apple's live one is quick but less accurate, so it only feeds the display.
    nonisolated static func transcribe(
        _ stream: AsyncStream<AnalyzerInput>, locale: Locale, onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        let live = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let analyzer = SpeechAnalyzer(modules: [module, live])
        let display = Task {
            var settled = ""
            for try await result in live.results {
                let text = String(result.text.characters)
                onPartial(settled + text)
                if result.isFinal { settled += text }
            }
        }
        defer { display.cancel() }
        let results = Task {
            var text = ""
            for try await result in module.results where result.isFinal {
                text += String(result.text.characters)
            }
            return text
        }
        do {
            if let end = try await analyzer.analyzeSequence(stream) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            results.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await results.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Nonisolated because the tap runs on the audio thread.
    private nonisolated static func tap(
        _ node: AVAudioInputNode, _ micFormat: AVAudioFormat,
        _ converter: AVAudioConverter, _ input: AsyncStream<AnalyzerInput>.Continuation
    ) {
        node.installTap(onBus: 0, bufferSize: 2048, format: micFormat) { buffer, _ in
            if let out = convert(buffer, converter) { input.yield(AnalyzerInput(buffer: out)) }
        }
    }

    nonisolated static func convert(_ buffer: AVAudioPCMBuffer, _ converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}
