import Foundation
import Observation
import TenazCore

/// One pronunciation session: plays model lines, listens (half duplex: never while a model plays),
/// scores locally and saves the session once. Typed path: choice steps work without a microphone,
/// shadowing takes a typed line (scored as listening, never as pronunciation), other speaking steps
/// can be skipped.
@Observable
@MainActor
final class PronunciationModel {
    enum Phase: Equatable {
        case ready, playing, listening, analysing
        case result(DrillFeedback)
        case done
    }

    struct Summary: Equatable {
        var score: Double?
        var attempts: Int
        var spoken: Int
        var misses: [String]
        var xp: Int
        var wpm: Double?
    }

    let drill: PronunciationDrill
    private(set) var steps: [DrillStep]
    private(set) var index = 0
    var phase: Phase = .ready
    var typed = ""
    private(set) var summary: Summary?
    /// The minimal-pair contrast being drilled.
    private(set) var pairSetId: String?
    let content: PronunciationContent

    @ObservationIgnored private let transcriber: any LiveTranscribing
    @ObservationIgnored private let player: ModelPlayer?
    @ObservationIgnored private let recorder: TakeRecorder?
    @ObservationIgnored private let store: PronunciationStore?
    @ObservationIgnored private let engine: GamificationEngine?
    @ObservationIgnored private let lines: [ExamItem]
    @ObservationIgnored private var session: PronunciationSession
    @ObservationIgnored private var saved = false
    @ObservationIgnored private var modelContours: [Int: (contour: [Double], source: DrillFeedback.ModelSource)] = [:]
    private(set) var hasTake = false

    init(drill: PronunciationDrill, content: PronunciationContent, lines: [ExamItem], transcriber: any LiveTranscribing,
         player: ModelPlayer?, recorder: TakeRecorder?, store: PronunciationStore?, engine: GamificationEngine?,
         pairSet: String? = nil) {
        self.drill = drill
        self.content = content
        self.lines = lines
        self.transcriber = transcriber
        self.player = player
        self.recorder = recorder
        self.store = store
        self.engine = engine
        let setId = pairSet ?? content.pairSets.first?.id
        pairSetId = setId
        session = PronunciationSession(drill: drill, startedAt: Date())
        var rng = SystemRandomNumberGenerator()
        steps = DrillPlan.steps(drill, content: content, lines: lines, pairSet: setId, using: &rng)
    }

    /// For snapshots: a fixed step list and phase.
    init(preview drill: PronunciationDrill, content: PronunciationContent, steps: [DrillStep], index: Int = 0,
         phase: Phase, summary: Summary? = nil, micStatus: SpeechRecorder.Status = .ready) {
        self.drill = drill
        self.content = content
        self.steps = steps
        self.index = index
        self.phase = phase
        self.summary = summary
        lines = []
        transcriber = ScriptedTranscriber(status: micStatus)
        player = nil
        recorder = nil
        store = nil
        engine = nil
        pairSetId = content.pairSets.first?.id
        session = PronunciationSession(drill: drill, startedAt: Date())
    }

    var step: DrillStep? { steps.indices.contains(index) ? steps[index] : nil }
    var micStatus: SpeechRecorder.Status { transcriber.status }
    var micReady: Bool { [.ready, .recording].contains(transcriber.status) }
    var partial: String { transcriber.partial }
    var pairSet: MinimalPairSet? { content.pairSets.first { $0.id == pairSetId } }

    // MARK: Flow

    /// Called on appear: plays the first model line where the step starts with one.
    func begin() async {
        guard phase == .ready else { return }
        await autoPlay()
    }

    func playModel() async {
        guard let step, let player else { return }
        recorder?.stopPlayback()
        phase = .playing
        let mine = index
        switch step {
        case let .shadow(text, voice): await player.play(text, voice: voice)
        case let .stressSay(w): await player.play(w.carrier)
        default: await player.play(step.line)
        }
        if case .intonation = step, modelContours[mine] == nil { await measureModel(at: mine) }
        if index == mine, phase == .playing { phase = .ready }
    }

    /// Listens for the current speaking step and shows its feedback.
    func listen() async {
        guard let step, step.speaks, micReady, phase != .listening else { return }
        player?.stop()
        recorder?.discard()
        hasTake = false
        // The second input tap only runs for the real recogniser (never in automation).
        if transcriber is LiveTranscriber { recorder?.start() }
        phase = .listening
        let mine = index
        let heard = await transcriber.listen(step.listenOptions)
        recorder?.stop()
        guard index == mine, phase == .listening else { return }
        guard let heard else { phase = .ready; return }
        hasTake = recorder?.hasTake ?? false
        phase = .analysing
        let feedback = await score(step, heard: heard)
        guard index == mine else { return }
        phase = .result(feedback)
    }

    /// The main-window "Set up microphone" button (never automation).
    func requestMicrophone() async { await transcriber.requestAccess() }

    /// "Done" while listening.
    func stopListening() { transcriber.finish() }

    func playTake() async {
        player?.stop()
        await recorder?.play()
    }

    /// Listen-and-choose: `first` = picked the pair's first word.
    func choose(first: Bool) {
        guard case let .pairListen(set, pair, played)? = step, phase != .listening else { return }
        let correct = first == played
        session.add(PronunciationAttempt(kind: .pairListen, target: pair.word(played), heard: pair.word(first), spoken: false,
                                         correct: correct, note: set.sounds))
        phase = .result(.choice(correct: correct, played: pair.word(played), picked: pair.word(first)))
    }

    func chooseSyllable(_ i: Int) {
        guard case let .stressChoose(w)? = step else { return }
        let correct = i == w.stress
        session.add(PronunciationAttempt(kind: .stressChoose, target: w.syllables[w.stress], heard: w.syllables[i], spoken: false,
                                         correct: correct, note: w.word))
        phase = .result(.stressChoice(correct: correct, picked: i))
    }

    /// No microphone: shadowing accepts the line typed from memory (scored as listening, not pronunciation).
    func submitTyped() {
        guard case let .shadow(text, _)? = step else { return }
        let words = WordAlignment.tokens(typed).map { SpokenWord(text: $0, confidence: 0, start: 0, duration: 0) }
        let r = WordAlignment.align(target: text, heard: words)
        session.add(PronunciationAttempt(kind: .shadow, target: text, heard: typed, spoken: false, correct: r.score >= 0.8))
        typed = ""
        phase = .result(.words(r, wpm: nil, typed: true))
    }

    func retry() {
        recorder?.discard()
        hasTake = false
        phase = .ready
    }

    func next() async {
        player?.stop()
        recorder?.discard()
        hasTake = false
        typed = ""
        index += 1
        guard index < steps.count else { return finish() }
        phase = .ready
        await autoPlay()
    }

    /// Switches the minimal-pair contrast and restarts the session's steps (attempts so far are kept).
    func selectPairSet(_ id: String) async {
        guard id != pairSetId else { return }
        pairSetId = id
        player?.stop()
        var rng = SystemRandomNumberGenerator()
        steps = Array(steps.prefix(index)) + DrillPlan.steps(drill, content: content, lines: lines, pairSet: id, using: &rng)
        phase = .ready
        await autoPlay()
    }

    /// Leaving: stops audio and the microphone and saves what was done (once).
    func close() {
        transcriber.cancel()
        player?.stop()
        recorder?.discard()
        save()
    }

    private func finish() {
        player?.stop()
        save()
        phase = .done
    }

    private func save() {
        guard !saved else { return }
        saved = true
        var xp = 0
        if !session.isEmpty, let store {
            do { xp = try store.finish(session, engine: engine).session.xp } catch { NSLog("Tenaz: pronunciation save failed: \(error)") }
        }
        let wpms = session.attempts.compactMap(\.wpm)
        summary = Summary(score: session.score, attempts: session.attempts.count, spoken: session.attempts.filter(\.spoken).count,
                          misses: Array(unique(session.misses.map(\.word)).prefix(8)),
                          xp: xp, wpm: wpms.isEmpty ? nil : wpms.reduce(0, +) / Double(wpms.count))
    }

    private func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert($0).inserted }
    }

    private func autoPlay() async {
        guard let step else { return }
        switch step {
        case .shadow, .pairListen, .intonation, .stressSay: await playModel()
        default: break
        }
    }

    // MARK: Scoring

    private func score(_ step: DrillStep, heard u: SpokenUtterance) async -> DrillFeedback {
        let text = u.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard u.ending != .noSpeech, !text.isEmpty else { return .nothingHeard }
        switch step {
        case let .shadow(target, _):
            let r = WordAlignment.align(target: target, heard: words(u))
            let wpm = WordAlignment.wordsPerMinute(u)
            session.add(PronunciationAttempt(kind: .shadow, target: target, heard: text, spoken: true, score: r.score,
                                             correct: r.score >= 0.8, misses: PronunciationAttempt.misses(from: r), wpm: wpm))
            return .words(r, wpm: wpm, typed: false)
        case let .readAloud(p):
            let r = WordAlignment.align(target: p.text, heard: words(u))
            let wpm = WordAlignment.wordsPerMinute(u)
            // One attempt per sentence, so a paragraph counts like the lines it holds.
            var offset = 0
            var first = true
            for sentence in SentenceChunker.chunks(p.text) {
                let n = WordAlignment.tokens(sentence).count
                let part = WordAlignment.Result(words: Array(r.words[min(offset, r.words.count) ..< min(offset + n, r.words.count)]),
                                                extra: [], score: 0, confidencesMissing: r.confidencesMissing)
                offset += n
                defer { first = false }
                let points = part.words.reduce(0.0) { $0 + ($1.status == .matched ? 1 : $1.status == .unsure ? 0.5 : 0) }
                let s = part.words.isEmpty ? 0 : points / Double(part.words.count)
                // The heard text goes on the first sentence only, so the word count is not repeated.
                session.add(PronunciationAttempt(kind: .readAloud, target: sentence, heard: first ? text : "", spoken: true, score: s,
                                                 correct: s >= 0.8, misses: PronunciationAttempt.misses(from: part), wpm: wpm))
            }
            return .words(r, wpm: wpm, typed: false)
        case let .pairSay(set, pair, first):
            let v = PronunciationJudge.pair(pair, intendedFirst: first, heard: text)
            // "Unclear" says nothing about the contrast: ask again, record nothing.
            if v != .unclear {
                session.add(PronunciationAttempt(kind: .pairSay, target: pair.word(first), heard: text, spoken: true,
                                                 score: v == .intended ? 1 : 0, correct: v == .intended,
                                                 misses: v == .heardPair ? [.init(word: WordAlignment.normalize(pair.word(first)),
                                                                                  heard: WordAlignment.normalize(pair.word(!first)),
                                                                                  reason: "sounded like \"\(pair.word(!first))\" (\(set.sounds))")] : [],
                                                 note: set.sounds))
            }
            return .pair(v, heard: text)
        case let .stressSay(w):
            let recognised = WordAlignment.tokens(text).map(WordAlignment.normalize).contains(WordAlignment.normalize(w.word))
            let contour = await learnerContour(u)
            let peak = contour.flatMap { PronunciationJudge.stressedSyllable(contour: $0, syllables: w.syllables.count) }
            let s = recognised ? (peak == nil ? 0.75 : peak == w.stress ? 1 : 0.5) : 0
            session.add(PronunciationAttempt(kind: .stressSay, target: w.word, heard: text, spoken: true, score: s, correct: recognised,
                                             misses: recognised ? [] : [.init(word: WordAlignment.normalize(w.word), heard: text,
                                                                              reason: "stress \(w.note)")]))
            return .stressSaid(recognised: recognised, peak: peak)
        case let .intonation(line):
            if modelContours[index] == nil { await measureModel(at: index) }
            let model = modelContours[index] ?? (PitchTracker.template(line.tune), .template)
            let learner = await learnerContour(u)
            let c = learner.map { PitchTracker.compare(learner: $0, model: model.contour) }
            session.add(PronunciationAttempt(kind: .intonation, target: line.text, heard: text, spoken: true, score: c?.score,
                                             correct: c.map { $0.learnerEnding == $0.modelEnding }, note: line.tune.rawValue))
            return .tune(c, learner: learner, model: model.contour, modelSource: model.source, heard: text)
        case .pairListen, .stressChoose:
            return .nothingHeard
        }
    }

    /// The recogniser's words, or the bare text when it gave no segments.
    private func words(_ u: SpokenUtterance) -> [SpokenWord] {
        u.words.isEmpty ? WordAlignment.tokens(u.text).map { SpokenWord(text: $0, confidence: 0, start: 0, duration: 0) } : u.words
    }

    /// From the in-memory take (autocorrelation), else from the recogniser's voice analytics.
    private func learnerContour(_ u: SpokenUtterance) async -> [Double]? {
        if let recorder, recorder.hasTake, let c = await AudioSamples.contour(of: recorder.samples, rate: recorder.sampleRate) {
            return c
        }
        return PitchTracker.contour(PitchTracker.analyticsTrack(u.pitch, frame: u.pitchFrame))
    }

    private func measureModel(at i: Int) async {
        guard steps.indices.contains(i), case let .intonation(line) = steps[i] else { return }
        if let url = player?.liveFile(line.text), let c = await AudioSamples.contour(of: url) {
            modelContours[i] = (c, .recording)
        } else {
            modelContours[i] = (PitchTracker.template(line.tune), .template)
        }
    }
}
