import Foundation
import Observation

/// A dictionary correction or a snippet: say `heard`, get `written`.
struct Rule: Codable, Identifiable {
    var id = UUID()
    var heard = ""
    var written = ""

    /// Replaces whole words only, ignoring case.
    static func apply(_ rules: [Rule], to text: String) -> String {
        rules.reduce(text) { text, rule in
            let heard = rule.heard.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !heard.isEmpty, !rule.written.isEmpty else { return text }
            // Not \b: it can split Hindi words at vowel signs.
            let edge = "[\\p{L}\\p{M}\\p{N}]"
            return text.replacingOccurrences(
                of: "(?<!\(edge))\(NSRegularExpression.escapedPattern(for: heard))(?!\(edge))",
                with: NSRegularExpression.escapedTemplate(for: rule.written),
                options: [.regularExpression, .caseInsensitive])
        }
    }

    /// The expansion when `text` is nothing but the phrase, so "My email." gains no stray full stop.
    static func exact(_ rules: [Rule], _ text: String) -> String? {
        func key(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
        }
        return rules.first { !key($0.heard).isEmpty && !$0.written.isEmpty && key($0.heard) == key(text) }?.written
    }
}

struct Entry: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var app: String
    var raw: String
    var text: String
    var seconds: Double

    var words: Int { text.split(whereSeparator: \.isWhitespace).count }
}

/// Settings, rules and the last 30 days of dictations. Everything stays on this Mac.
@MainActor @Observable
final class Store {
    static let retention: TimeInterval = 30 * 24 * 3600

    private(set) var entries: [Entry] = [] // newest first
    private(set) var problem: String?
    private(set) var totalWords: Int { didSet { defaults.set(totalWords, forKey: "totalWords") } }
    var language: String { didSet { defaults.set(language, forKey: "language") } }
    var cleanup: Bool { didSet { defaults.set(cleanup, forKey: "cleanup") } }
    var sounds: Bool { didSet { defaults.set(sounds, forKey: "sounds") } }
    var keepHistory: Bool { didSet { defaults.set(keepHistory, forKey: "keepHistory") } }
    var recordTeams: Bool { didSet { defaults.set(recordTeams, forKey: "recordTeams") } }
    var dictionary: [Rule] { didSet { save(dictionary, "dictionary") } }
    var snippets: [Rule] { didSet { save(snippets, "snippets") } }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let file: URL

    init(directory: URL = .applicationSupportDirectory.appending(path: "BolDaal"), defaults: UserDefaults = .standard) {
        func rules(_ key: String) -> [Rule] {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Rule].self, from: $0) } ?? []
        }
        self.defaults = defaults
        file = directory.appending(path: "history.json")
        totalWords = defaults.integer(forKey: "totalWords")
        language = defaults.string(forKey: "language") ?? "hi_IN"
        cleanup = defaults.object(forKey: "cleanup") as? Bool ?? true
        sounds = defaults.object(forKey: "sounds") as? Bool ?? true
        keepHistory = defaults.object(forKey: "keepHistory") as? Bool ?? true
        recordTeams = defaults.object(forKey: "recordTeams") as? Bool ?? true
        dictionary = rules("dictionary")
        snippets = rules("snippets")
        load()
    }

    func record(_ entry: Entry, saveText: Bool = true) {
        totalWords += entry.words
        guard keepHistory, saveText else { return }
        entries.insert(entry, at: 0)
        entries.removeAll { Self.expired($0) }
        write()
    }

    func delete(_ id: UUID) {
        entries.removeAll { $0.id == id }
        write()
    }

    func deleteAll() {
        entries = []
        write()
    }

    func purge() {
        guard entries.contains(where: Self.expired) else { return }
        entries.removeAll { Self.expired($0) }
        write()
    }

    private static func expired(_ entry: Entry) -> Bool { entry.date.timeIntervalSinceNow < -retention }

    private func load() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
            purge()
        } catch {
            // Keep the unreadable file instead of overwriting it with the next dictation.
            let aside = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: aside)
            problem = "Saved history could not be read. It was moved to \(aside.lastPathComponent)."
        }
    }

    // ponytail: rewrites the whole file each time; use SQLite if 30 days of text ever gets slow.
    private func write() {
        do {
            try writePrivately(JSONEncoder().encode(entries), to: file)
            problem = nil
        } catch {
            problem = "History could not be saved: \(error.localizedDescription)"
        }
    }

    private func save(_ rules: [Rule], _ key: String) {
        defaults.set(try? JSONEncoder().encode(rules), forKey: key)
    }
}
