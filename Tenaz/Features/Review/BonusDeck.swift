import Foundation
import TenazCore

/// Hands out bonus exercises for one Review session or the overlay: reads the exposure log and the
/// error ledger once, checks the neural audio cache for listening lines, and remembers what it has
/// handed out so a session never repeats one. `markShown` logs the exposure (exams then skip it).
@MainActor
final class BonusDeck {
    private let library: [ExamItem]
    private let reserved: Set<String>
    private let errors: [ErrorLedgerRecord]
    private let compact: Bool
    private let cache: URL
    private let store: BonusStore?
    private var history: [ExposureRecord]
    private var cachedLines: [String: Bool] = [:]
    private var last: BonusKind?
    private var lastId: String?
    private var rng = SeededRandom(seed: UInt64.random(in: 1 ... UInt64(Int64.max)))

    init(env: AppEnvironment, compact: Bool) {
        library = env.content.items
        reserved = Set(env.blueprints.blueprints.flatMap(\.sections).flatMap(\.picks).flatMap { $0.ids ?? [] })
        self.compact = compact
        cache = env.paths.audioCache
        store = env.database.map { BonusStore(database: $0) }
        history = (try? store?.history()) ?? []
        errors = (try? store?.mistakes()) ?? []
    }

    /// The next exercise, or nil when nothing quick is left. Not logged until `markShown`.
    func next(now: Date = .now) -> BonusExercise? {
        let picker = BonusPicker(library: library, history: history, errors: errors, now: now, compact: compact,
                                 reserved: reserved, isCached: isCached)
        guard let exercise = picker.pick(after: last, lastId: lastId, rng: &rng) else { return nil }
        last = exercise.kind
        lastId = exercise.id
        history.append(exercise.exposure(at: now))
        return exercise
    }

    func markShown(_ exercise: BonusExercise, at date: Date = .now) {
        do { try store?.shown(exercise, at: date) } catch { NSLog("Tenaz: bonus exposure not saved: \(error)") }
    }

    func record(_ result: BonusResultRecord) {
        do { try store?.record(result) } catch { NSLog("Tenaz: bonus result not saved: \(error)") }
    }

    private func isCached(_ text: String, _ voice: String?) -> Bool {
        let key = "\(voice ?? "")|\(text)"
        if let known = cachedLines[key] { return known }
        let found = NeuralSpeaker.files(for: [SpeechLine(text: text, voice: voice)], in: cache) != nil
        cachedLines[key] = found
        return found
    }
}

extension BonusExercise {
    /// The spoken line of a listening exercise, as `ExamScript` builds it for `listenResponse`.
    var speech: [SpeechLine] { kind == .listen ? [SpeechLine(text: text, voice: detail)] : [] }
}
