import AVFoundation
import FluidAudio

/// Works out who spoke when, on this Mac. The first use downloads the models.
enum Speakers {
    typealias Turn = (speaker: String, start: Double, end: Double)

    // ponytail: the whole call is held in memory (about 115 MB an hour, 3x that briefly here); stream it if calls get very long.
    static func turns(in audio: [AVAudioPCMBuffer]) async throws -> [Turn] {
        guard audio.allSatisfy({ $0.format.sampleRate == 16000 }) else { throw FlowError("Unexpected audio format") }
        var samples: [Float] = []
        samples.reserveCapacity(audio.reduce(0) { $0 + Int($1.frameLength) })
        for buffer in audio {
            let count = Int(buffer.frameLength)
            if let data = buffer.int16ChannelData {
                samples += UnsafeBufferPointer(start: data[0], count: count).lazy.map { Float($0) / 32768 }
            } else if let data = buffer.floatChannelData {
                samples += UnsafeBufferPointer(start: data[0], count: count)
            }
        }
        // Fa: higher finds more speakers. The default, 0.1, merged voices; 0.2 invented extra ones in real 30-minute meetings.
        do {
            let result = try await OfflineDiarizerManager(config: OfflineDiarizerConfig(Fa: 0.15)).process(audio: samples)
            return result.segments.map { ($0.speakerId, Double($0.startTimeSeconds), Double($0.endTimeSeconds)) }
        } catch OfflineDiarizationError.noSpeechDetected {
            return [] // a word or two is too little to tell a voice by
        }
    }

    /// Gives each word the nearest turn, then numbers speakers in the order they first talk.
    static func label(_ words: [Meetings.Word], _ turns: [Turn]) -> [Meeting.Line] {
        var numbers: [String: Int] = [:]
        var groups: [(speaker: String, words: [Meetings.Word])] = []
        for word in words {
            let middle = (word.start + word.end) / 2
            func distance(_ turn: Turn) -> Double { max(turn.start - middle, middle - turn.end, 0) }
            guard let turn = turns.min(by: { distance($0) < distance($1) }) else { return [] }
            if groups.last?.speaker != turn.speaker { groups.append((turn.speaker, [])) }
            groups[groups.count - 1].words.append(word)
        }
        return groups.flatMap { group in
            let lines = Meetings.split(group.words)
            if !lines.isEmpty, numbers[group.speaker] == nil { numbers[group.speaker] = numbers.count + 1 }
            return lines.map { Meeting.Line(speaker: "Speaker \(numbers[group.speaker] ?? 0)", start: $0.start, text: $0.text) }
        }
    }
}
