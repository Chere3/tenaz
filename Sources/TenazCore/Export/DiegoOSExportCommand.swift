import Foundation

/// `tenaz-export --out <file.json> [--variant release|dev] [--db <path>] [--last-days <n>] [--stages <path>]`
/// (docs/diego-os-export.md). Reads the Release data folder unless `--variant dev` is passed, writes the
/// JSON atomically (a temporary file, then rename) and prints one line of counts. The file
/// `~/Library/Application Support/Tenaz/DISABLE_DIEGO_OS_EXPORT` turns it off: it then exits 0 silently,
/// before reading or writing anything. `main.swift` only calls `main(_:environment:)`.
public enum DiegoOSExportCommand {
    public static let disableFlag = "DISABLE_DIEGO_OS_EXPORT"
    /// The card-id HMAC key (64 hex characters), created by scripts/diego-os/install.sh.
    public static let keyFile = "diego-os-export.key"
    /// Installed beside the binary by scripts/diego-os/install.sh (a copy of Content/config/stages.json).
    public static let stagesFile = "stages.json"
    static let usage = "usage: tenaz-export --out <file.json> [--variant release|dev] [--db <path>] [--last-days <n>] [--stages <path>]"

    /// What comes from the process; tests inject their own.
    public struct Environment: Sendable {
        public var home: URL
        /// The binary's folder; `stages.json` sits beside it.
        public var executableDirectory: URL?
        public var applicationsDirectory: URL
        public var now: Date
        public var calendar: Calendar
        public var exportId: String

        public init(home: URL, executableDirectory: URL?, applicationsDirectory: URL, now: Date, calendar: Calendar, exportId: String) {
            self.home = home
            self.executableDirectory = executableDirectory
            self.applicationsDirectory = applicationsDirectory
            self.now = now
            self.calendar = calendar
            self.exportId = exportId
        }

        public static func current() -> Environment {
            let home = ProcessInfo.processInfo.environment["HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            return Environment(home: home ?? FileManager.default.homeDirectoryForCurrentUser,
                               executableDirectory: Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(),
                               applicationsDirectory: URL(fileURLWithPath: "/Applications", isDirectory: true),
                               now: Date(), calendar: .current, exportId: UUID().uuidString.lowercased())
        }
    }

    public enum Variant: String, Sendable {
        case release, dev

        /// The data folder under Application Support (`Paths.forApp`).
        var folder: String { self == .release ? "Tenaz" : "TenazDev" }
        var bundleId: String { self == .release ? "com.chere3.tenaz" : "com.chere3.tenaz.dev" }
    }

    struct Options: Equatable {
        var out: URL
        var variant = Variant.release
        var db: URL?
        var lastDays: Int?
        var stages: URL?
    }

    public enum Outcome: Equatable, Sendable {
        case exported(summary: String)
        case disabled
        case help
    }

    public static func run(_ arguments: [String], environment env: Environment) throws -> Outcome {
        let support = env.home.appendingPathComponent("Library/Application Support", isDirectory: true)
        let release = support.appendingPathComponent(Variant.release.folder, isDirectory: true)
        if FileManager.default.fileExists(atPath: release.appendingPathComponent(disableFlag).path) { return .disabled }
        guard let options = try parse(Array(arguments.dropFirst())) else { return .help }

        let database = options.db ?? Paths(root: support.appendingPathComponent(options.variant.folder, isDirectory: true)).database
        guard let stagesURL = options.stages ?? env.executableDirectory?.appendingPathComponent(stagesFile) else {
            throw DiegoOSExportError.missingConfig("no \(stagesFile) (pass --stages)")
        }
        let stages: StageConfig
        do { stages = try StageConfig.load(from: stagesURL) } catch {
            throw DiegoOSExportError.missingConfig("cannot read \(stagesURL.path)")
        }
        let context = DiegoOSExport.Context(
            exportId: env.exportId, now: env.now, calendar: env.calendar,
            app: appInfo(options.variant, applications: env.applicationsDirectory),
            cardKey: try loadKey(release.appendingPathComponent(keyFile)), stages: stages, lastDays: options.lastDays)
        let document = try DiegoOSExportDatabase.read(at: database) { try DiegoOSExport.build($0, context: context) }
        try write(DiegoOSExport.encode(document), to: options.out)
        return .exported(summary: summary(document))
    }

    /// Prints the summary (stdout) or the error (stderr) and returns the exit code.
    public static func main(_ arguments: [String], environment: Environment) -> Int32 {
        do {
            switch try run(arguments, environment: environment) {
            case .disabled: return 0
            case .help: print(usage)
            case let .exported(summary): print(summary)
            }
            return 0
        } catch let error as DiegoOSExportError {
            printError(error.description)
            return error.exitCode
        } catch {
            printError("error: \(error.localizedDescription)")
            return 1
        }
    }

    // MARK: - Pieces

    /// nil for `--help`.
    static func parse(_ args: [String]) throws -> Options? {
        var out: URL?
        var options = Options(out: URL(fileURLWithPath: "/"))
        var i = 0
        func value() throws -> String {
            i += 1
            guard i < args.count, !args[i].hasPrefix("--") else { throw DiegoOSExportError.usage("\(args[i - 1]) needs a value") }
            return args[i]
        }
        while i < args.count {
            switch args[i] {
            case "-h", "--help": return nil
            case "--out": out = URL(fileURLWithPath: try value())
            case "--db": options.db = URL(fileURLWithPath: try value())
            case "--stages": options.stages = URL(fileURLWithPath: try value())
            case "--variant":
                guard let variant = Variant(rawValue: try value()) else { throw DiegoOSExportError.usage("--variant is release or dev") }
                options.variant = variant
            case "--last-days":
                guard let days = Int(try value()), days > 0 else { throw DiegoOSExportError.usage("--last-days takes a positive number") }
                options.lastDays = days
            default: throw DiegoOSExportError.usage("unknown argument \(args[i])")
            }
            i += 1
        }
        guard let out else { throw DiegoOSExportError.usage("--out is required") }
        options.out = out
        return options
    }

    /// 32 bytes from 64 hex characters.
    static func loadKey(_ url: URL) throws -> Data {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw DiegoOSExportError.missingConfig("no card-id key at \(url.path) (run scripts/diego-os/install.sh)")
        }
        let hex = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard hex.count == 64, hex.allSatisfy(\.isHexDigit) else {
            throw DiegoOSExportError.missingConfig("the card-id key at \(url.path) is not 64 hex characters")
        }
        return Data(stride(from: 0, to: hex.count, by: 2).map { UInt8(String(hex[$0 ... $0 + 1]), radix: 16)! })
    }

    /// Only the Release build has a fixed place (scripts/install-tenaz.sh); its Info.plist gives the
    /// version and build. Anything else leaves them out.
    static func appInfo(_ variant: Variant, applications: URL) -> DiegoOSExportDocument.App {
        var app = DiegoOSExportDocument.App(bundleId: variant.bundleId, version: nil, build: nil, variant: variant.rawValue)
        let plistURL = applications.appendingPathComponent("Tenaz.app/Contents/Info.plist")
        guard variant == .release, let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == variant.bundleId else { return app }
        app.version = plist["CFBundleShortVersionString"] as? String
        app.build = plist["CFBundleVersion"] as? String
        return app
    }

    /// A temporary file beside `url` (0600), then `rename(2)`: readers see the old file or the new one.
    static func write(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw DiegoOSExportError.failure("cannot write \(temporary.path)")
        }
        guard rename(temporary.path, url.path) == 0 else {
            let reason = String(cString: strerror(errno))
            try? FileManager.default.removeItem(at: temporary)
            throw DiegoOSExportError.failure("cannot move the export to \(url.path): \(reason)")
        }
    }

    /// Counts only, for push.sh's log line.
    static func summary(_ d: DiegoOSExportDocument) -> String {
        "reviews=\(d.counts.reviews) intrusions=\(d.counts.intrusions) exam_attempts=\(d.counts.examAttempts) "
            + "band_history=\(d.counts.bandHistory) writing=\(d.counts.writing) contract_ledger=\(d.contractLedger.count) "
            + "truncated=\(d.window.truncated)"
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data("tenaz-export: \(message)\n".utf8))
    }
}
