import Foundation
import Observation
import TenazCore

/// The persistent `scripts/tts/serve.py` process (bundled as `tts/` in Resources), started with
/// `uv run --frozen` so its environment lives in `<app support>/tts-venv`, never inside the signed
/// bundle. One JSON line per request; WAVs cached in `<app support>/audio-cache/live`. It never
/// downloads anything: a missing model or uv leaves it `.failed` and Tena uses the system voice.
@Observable
final class KokoroHelper {
    enum State: Equatable { case idle, starting, ready, failed(String) }

    private(set) var state: State = .idle
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var input: FileHandle?
    @ObservationIgnored private var nextId = 0
    @ObservationIgnored private var waiting: [Int: CheckedContinuation<URL?, Never>] = [:]
    @ObservationIgnored private let paths: Paths
    /// First run builds the venv (measured: about 5 min on this Mac); after that the helper is ready in about 1 s.
    static let startLimit: Duration = .seconds(600)

    init(paths: Paths = Paths.forApp(bundleIdentifier: Bundle.main.bundleIdentifier)) {
        self.paths = paths
    }

    static var uv: URL? {
        ["\(NSHomeDirectory())/.local/bin/uv", "/opt/homebrew/bin/uv", "/usr/local/bin/uv"]
            .map(URL.init(fileURLWithPath:)).first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var scriptDirectory: URL? {
        Bundle.main.resourceURL.map { $0.appendingPathComponent("tts") }
            .flatMap { FileManager.default.fileExists(atPath: $0.appendingPathComponent("serve.py").path) ? $0 : nil }
    }

    var output: URL { paths.audioCache.appendingPathComponent("live", isDirectory: true) }

    /// Idempotent; a failed helper is retried on the next call.
    func start() {
        switch state {
        case .starting, .ready: return
        case .idle, .failed: break
        }
        guard let uv = Self.uv else { return state = .failed("uv not found") }
        guard let dir = Self.scriptDirectory else { return state = .failed("serve.py not bundled") }
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = uv
        p.arguments = ["run", "--frozen", "--quiet", "--project", dir.path, "python", dir.appendingPathComponent("serve.py").path,
                       "--out", output.path]
        var env = ClaudeCLI.environment(from: ProcessInfo.processInfo.environment)
        env["UV_PROJECT_ENVIRONMENT"] = paths.root.appendingPathComponent("tts-venv").path
        env["PYTHONWARNINGS"] = "ignore"
        p.environment = env
        p.currentDirectoryURL = paths.root
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in Task { @MainActor in self?.ended() } }
        do { try p.run() } catch { return state = .failed("launch: \(error.localizedDescription)") }
        process = p
        input = stdin.fileHandleForWriting
        state = .starting
        let lines = stdout.fileHandleForReading.bytes.lines
        Task { @concurrent [weak self] in
            do {
                for try await line in lines { await self?.received(line) }
            } catch {}
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.startLimit)
            guard let self, self.state == .starting else { return }
            self.stopProcess("start timed out")
        }
    }

    /// The WAV for the text, or nil when the helper is not ready by the deadline, failed, or the
    /// calling task was cancelled (a stale request's audio is simply cached for next time).
    func synthesize(_ text: String, voice: String, speed: Double = 0.95, deadline: Duration) async -> URL? {
        start()
        let began = ContinuousClock.now
        while state == .starting, ContinuousClock.now - began < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard state == .ready, let input, !Task.isCancelled else { return nil }
        nextId += 1
        let id = nextId
        let body: [String: Any] = ["id": id, "text": text, "voice": voice, "speed": speed]
        guard var line = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        line.append(0x0A)
        let timer = Task { [weak self] in
            try? await Task.sleep(for: deadline)
            guard !Task.isCancelled else { return }
            self?.resolve(id, nil)
        }
        defer { timer.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                waiting[id] = cont
                do { try input.write(contentsOf: line) } catch { resolve(id, nil) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resolve(id, nil) }
        }
    }

    func shutdown() { stopProcess(nil) }

    private func received(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let ready = obj["ready"] as? Bool {
            if ready { state = .ready } else { stopProcess(obj["error"] as? String ?? "not ready") }
            return
        }
        guard let id = obj["id"] as? Int else { return }
        resolve(id, (obj["path"] as? String).map(URL.init(fileURLWithPath:)))
    }

    private func resolve(_ id: Int, _ url: URL?) {
        waiting.removeValue(forKey: id)?.resume(returning: url)
    }

    private func ended() {
        if state == .starting || state == .ready { state = .failed("helper exited") }
        process = nil
        input = nil
        waiting.values.forEach { $0.resume(returning: nil) }
        waiting = [:]
    }

    private func stopProcess(_ reason: String?) {
        state = reason.map { .failed($0) } ?? .idle
        try? input?.close()
        process?.terminate()
        ended()
    }
}
