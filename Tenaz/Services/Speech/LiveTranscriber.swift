import AVFoundation
import Observation
import Speech
import TenazCore

/// Turn-by-turn speech-to-text for Practice (docs/design/practice.md §4). Half duplex: callers never
/// listen while Tena speaks (her voice would be transcribed); barge-in = `TenaVoicing.stop()` then `listen`.
/// Permission is the same pair SpeechRecorder uses and is only asked from a main-window button
/// (`requestAccess`), never from automation. While `status != .ready`, the caller shows the typed path.
@MainActor
protocol LiveTranscribing: AnyObject {
    var status: SpeechRecorder.Status { get }
    /// The live partial of the current turn ("" between turns).
    var partial: String { get }
    /// Re-reads authorization without prompting.
    func refresh()
    /// Shows the system prompts (main window only).
    func requestAccess() async
    /// Listens for one turn and returns it when the learner stops (silence), presses done (`finish`),
    /// or the limit runs out. nil when not ready, cancelled, or the engine failed.
    func listen(_ options: ListenOptions) async -> SpokenUtterance?
    /// "I'm done": ends the turn now and still returns the final result.
    func finish()
    /// Drops the turn: `listen` returns nil.
    func cancel()
}

/// The real one: SFSpeechRecognizer, en-US, on-device when supported.
@Observable
final class LiveTranscriber: LiveTranscribing {
    private(set) var status: SpeechRecorder.Status = .notAsked
    private(set) var partial = ""

    @ObservationIgnored private let access = SpeechRecorder()
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var continuation: CheckedContinuation<SpokenUtterance?, Never>?
    @ObservationIgnored private var endpoint: EndOfUtterance?
    @ObservationIgnored private var ending: SpokenUtterance.Ending = .manual
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var finalTimeout: Task<Void, Never>?
    @ObservationIgnored private var lastResult: SFSpeechRecognitionResult?
    @ObservationIgnored private let clock = ContinuousClock()
    @ObservationIgnored private var origin: ContinuousClock.Instant?

    init() { refresh() }

    func refresh() {
        guard status != .recording else { return }
        access.refresh()
        status = access.status
    }

    func requestAccess() async {
        await access.requestAccess()
        status = access.status
    }

    private var now: Double { origin.map { (clock.now - $0).seconds } ?? 0 }

    func listen(_ options: ListenOptions) async -> SpokenUtterance? {
        cancel()
        refresh()
        guard status == .ready, let recognizer else { return nil }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = options.addsPunctuation
        request.contextualStrings = options.contextualStrings
        request.taskHint = options.addsPunctuation ? .dictation : .confirmation
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 2048, format: input.outputFormat(forBus: 0), block: Self.tap(request))
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            status = .unavailable("The microphone didn't start.")
            return nil
        }
        self.engine = engine
        self.request = request
        partial = ""
        lastResult = nil
        origin = clock.now
        endpoint = EndOfUtterance(options: options, now: 0)
        status = .recording
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler { [weak self] result, failed in
            self?.received(result, failed: failed)
        })
        return await withCheckedContinuation { cont in
            continuation = cont
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let self, let endpoint = self.endpoint else { return }
                    if let why = endpoint.check(at: self.now) { self.end(why) }
                }
            }
        }
    }

    func finish() { end(.manual) }

    func cancel() {
        teardown()
        resume(nil)
    }

    /// Stops the audio and waits (at most 2 s) for the recogniser's final result, which carries confidences.
    private func end(_ why: SpokenUtterance.Ending) {
        guard continuation != nil, engine != nil else { return }
        ending = why
        ticker?.cancel()
        endpoint = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        request?.endAudio()
        if why == .noSpeech, lastResult == nil { return deliver() }
        finalTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.deliver()
        }
    }

    private func received(_ result: SFSpeechRecognitionResult?, failed: Bool) {
        guard continuation != nil else { return }
        if let result {
            lastResult = result
            partial = result.bestTranscription.formattedString
            endpoint?.heard(partial, at: now)
            if result.isFinal { return deliver() }
        } else if failed {
            if engine != nil { end(.manual) } else { deliver() }
        }
    }

    private func deliver() {
        let duration = now
        let result = lastResult
        teardown()
        guard let result else { return resume(ending == .noSpeech ? SpokenUtterance(text: "", ending: .noSpeech, duration: duration) : nil) }
        resume(Self.utterance(result, ending: ending, duration: duration))
    }

    private func teardown() {
        ticker?.cancel()
        finalTimeout?.cancel()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        request?.endAudio()
        task?.cancel()
        engine = nil
        request = nil
        task = nil
        endpoint = nil
        partial = ""
        if status == .recording { status = .ready }
    }

    private func resume(_ value: SpokenUtterance?) {
        continuation?.resume(returning: value)
        continuation = nil
    }

    static func utterance(_ r: SFSpeechRecognitionResult, ending: SpokenUtterance.Ending, duration: Double) -> SpokenUtterance {
        let t = r.bestTranscription
        let words = t.segments.map {
            SpokenWord(text: $0.substring, confidence: Double($0.confidence), start: $0.timestamp, duration: $0.duration)
        }
        let meta = r.speechRecognitionMetadata
        let pitch = meta?.voiceAnalytics?.pitch
        return SpokenUtterance(text: t.formattedString, words: words, ending: ending, duration: duration,
                               speakingRate: meta?.speakingRate, averagePause: meta?.averagePauseDuration,
                               pitch: pitch?.acousticFeatureValuePerFrame ?? [], pitchFrame: pitch?.frameDuration ?? 0)
    }

    private nonisolated static func tap(_ request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func handler(_ update: @escaping @MainActor (SFSpeechRecognitionResult?, Bool) -> Void)
        -> (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { result, error in
            nonisolated(unsafe) let result = result
            let failed = error != nil
            Task { @MainActor in update(result, failed) }
        }
    }
}

/// For snapshots, smokes and self-tests: never touches the microphone. Returns the scripted
/// utterances in order, then nil.
@Observable
final class ScriptedTranscriber: LiveTranscribing {
    private(set) var status: SpeechRecorder.Status
    var partial = ""
    @ObservationIgnored var script: [SpokenUtterance]

    init(status: SpeechRecorder.Status = .ready, script: [SpokenUtterance] = []) {
        self.status = status
        self.script = script
    }

    func refresh() {}
    func requestAccess() async {}
    func listen(_ options: ListenOptions) async -> SpokenUtterance? {
        guard status == .ready, !script.isEmpty else { return nil }
        return script.removeFirst()
    }
    func finish() {}
    func cancel() {}
}
