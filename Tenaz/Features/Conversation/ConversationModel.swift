import Foundation
import Observation
import TenazCore

/// Drives one conversation around `ConversationState`: Tena speaks, the mic opens (never while she
/// speaks), the turn goes to Claude, her reply is spoken. One driver task at a time; cancelling it
/// (barge-in, End, close) leaves the state machine to drop whatever arrives late.
@Observable
final class ConversationModel {
    private(set) var state: ConversationState
    /// What the learner is typing (typing always works, mic or not).
    var draft = ""
    /// The mic opened for this turn (false = idle; tap to talk).
    private(set) var micOpen = false
    /// TOEFL: seconds left on the prep or answer clock.
    private(set) var secondsLeft: Int?
    /// The learner tapped/held but nothing was heard.
    private(set) var heardNothing = false
    private(set) var xp: Int?

    let transcriber: any LiveTranscribing
    @ObservationIgnored private let voice: any TenaVoicing
    @ObservationIgnored private let replier: any ConversationReplying
    @ObservationIgnored private let save: (ConversationState, Date) -> Int?
    @ObservationIgnored private let tick: Duration
    @ObservationIgnored private var driver: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var saved = false
    @ObservationIgnored private let startedAt = Date()

    /// `save` stores the finished session once and returns its XP. `tick` is one clock second
    /// (shortened by the self-test).
    init(situation: ConversationSituation, voice: any TenaVoicing, transcriber: any LiveTranscribing,
         replier: any ConversationReplying, tick: Duration = .seconds(1), save: @escaping (ConversationState, Date) -> Int?) {
        state = ConversationState(situation: situation)
        self.voice = voice
        self.transcriber = transcriber
        self.replier = replier
        self.tick = tick
        self.save = save
    }

    /// For snapshots: a model already in the given state, with nothing running.
    init(preset: ConversationState, draft: String = "", micOpen: Bool = false, secondsLeft: Int? = nil, xp: Int? = nil,
         voice: any TenaVoicing, transcriber: any LiveTranscribing) {
        state = preset
        self.draft = draft
        self.micOpen = micOpen
        self.secondsLeft = secondsLeft
        self.xp = xp
        self.voice = voice
        self.transcriber = transcriber
        replier = OfflineReplier()
        tick = .seconds(1)
        save = { _, _ in nil }
        saved = true
    }

    var micReady: Bool { transcriber.status == .ready || transcriber.status == .recording }
    var isSpeaking: Bool { state.phase == .tenaSpeaking }

    // MARK: Flow

    func begin() {
        guard driver == nil, state.phase == .tenaSpeaking, state.learnerTurns == 0 else { return }
        speak(state.turns[0].text)
    }

    private func speak(_ line: String) {
        driver?.cancel()
        driver = Task {
            _ = await voice.say(line)
            guard !Task.isCancelled else { return }
            state.tenaDone()
            await afterTena()
        }
    }

    /// What follows Tena's line: the TOEFL prep clock, the learner's turn, or the summary.
    private func afterTena() async {
        if state.phase == .preparing, let task = state.currentTask {
            await countdown(task.prepSeconds)
            guard !Task.isCancelled else { return }
            state.prepDone()
        }
        if state.phase == .listening { await listen() }
        if state.phase == .summarizing { await summarize() }
    }

    private var listenOptions: ListenOptions { state.currentTask?.listenOptions ?? .conversation }

    /// Opens the mic for one turn when it is allowed; a nil result means the typed path.
    private func listen() async {
        guard state.phase == .listening, micReady else { return }
        heardNothing = false
        micOpen = true
        if let task = state.currentTask { startClock(task.answerSeconds) }
        let heard = await transcriber.listen(listenOptions)
        // A cancelled driver was replaced (or the screen closed): the new owner already reset the mic and clock.
        guard !Task.isCancelled else { return }
        micOpen = false
        stopClock()
        guard state.phase == .listening else { return }
        guard let heard else { return }
        guard heard.ending != .noSpeech, !heard.text.trimmingCharacters(in: .whitespaces).isEmpty else {
            heardNothing = true
            return
        }
        submit(heard.text, typed: false, rate: heard.speakingRate, pause: heard.averagePause)
    }

    private func submit(_ text: String, typed: Bool, rate: Double? = nil, pause: Double? = nil) {
        guard state.learner(text, typed: typed, speakingRate: rate, averagePause: pause) else { return }
        if typed { draft = "" }
        requestReply()
    }

    private func requestReply() {
        driver?.cancel()
        driver = Task {
            while case .thinking = state.phase {
                do {
                    let reply = try await replier.reply(state.situation, turns: state.turns, closing: state.isLastExchange)
                    guard !Task.isCancelled, let line = state.replyArrived(reply) else { return }
                    _ = await voice.say(line)
                    guard !Task.isCancelled else { return }
                    state.tenaDone()
                    await afterTena()
                    return
                } catch {
                    if Task.isCancelled || error is CancellationError { return }
                    guard state.replyFailed(Self.message(error)) else { return }
                }
            }
        }
    }

    private func summarize() async {
        stopClock()
        let summary = try? await replier.summarize(state.situation, turns: state.turns)
        guard !Task.isCancelled else { return }
        state.summaryArrived(summary)
        store()
    }

    private func store() {
        guard !saved, state.learnerTurns > 0 else { return }
        saved = true
        xp = save(state, startedAt)
    }

    // MARK: Learner actions

    /// The talk button (Space). Tena speaking → barge-in and listen. Idle → listen. Listening → done.
    func talk() {
        if micOpen { transcriber.finish(); return }
        switch state.phase {
        case .tenaSpeaking, .preparing:
            driver?.cancel()
            voice.stop()
            stopClock()
            state.bargeIn()
            startListening()
        case .listening:
            startListening()
        default:
            break
        }
    }

    /// Hold-to-talk release: ends the turn now instead of waiting for silence.
    func release() {
        if micOpen { transcriber.finish() }
    }

    private func startListening() {
        guard state.phase == .listening else {
            if state.phase == .summarizing { driver = Task { await summarize() } }
            return
        }
        driver?.cancel()
        driver = Task { await listen() }
    }

    func sendTyped() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if state.phase == .tenaSpeaking || state.phase == .preparing {
            voice.stop()
            state.bargeIn()
        }
        guard state.phase == .listening else { return }
        driver?.cancel()
        transcriber.cancel()
        micOpen = false
        stopClock()
        submit(text, typed: true)
    }

    func retry() {
        state.retry()
        requestReply()
    }

    /// Ends early: stop everything and summarise what there is.
    func end() {
        guard !state.isFinished else { return }
        driver?.cancel()
        transcriber.cancel()
        voice.stop()
        micOpen = false
        guard state.requestEnd() else { return }
        if state.learnerTurns == 0 { state.summaryArrived(nil); return }
        driver = Task { await summarize() }
    }

    /// Leaving the screen: cut the mic and the voice; a session with turns is stored unscored.
    func close() {
        driver?.cancel()
        driver = nil
        transcriber.cancel()
        voice.stop()
        stopClock()
        micOpen = false
        store()
    }

    // MARK: Clock

    private func countdown(_ seconds: Int) async {
        secondsLeft = seconds
        while let left = secondsLeft, left > 0, !Task.isCancelled {
            try? await Task.sleep(for: tick)
            guard !Task.isCancelled else { return }
            secondsLeft = left - 1
        }
        if !Task.isCancelled { secondsLeft = nil }
    }

    private func startClock(_ seconds: Int) {
        clock?.cancel()
        clock = Task { await countdown(seconds) }
    }

    private func stopClock() {
        clock?.cancel()
        clock = nil
        secondsLeft = nil
    }

    static func message(_ error: Error) -> String {
        if let e = error as? ClaudeCLIError { return e.description }
        return "Claude didn't answer."
    }
}

/// For snapshots: never answers.
struct OfflineReplier: ConversationReplying {
    func reply(_ situation: ConversationSituation, turns: [ConversationTurn], closing: Bool) async throws -> ConversationReply {
        throw ClaudeCLIError.notInstalled
    }
    func summarize(_ situation: ConversationSituation, turns: [ConversationTurn]) async throws -> ConversationSummary {
        throw ClaudeCLIError.notInstalled
    }
}
