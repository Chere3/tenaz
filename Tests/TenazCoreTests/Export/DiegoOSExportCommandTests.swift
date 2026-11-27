import Foundation
import GRDB
import Testing
@testable import TenazCore

extension DiegoOSExportFixture {
    /// A temporary home with the card-id key installed (and the kill switch, if asked).
    static func home(disabled: Bool = false) throws -> URL {
        let home = try folder("tenaz-home")
        let support = home.appendingPathComponent("Library/Application Support/Tenaz", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data((keyHex + "\n").utf8).write(to: support.appendingPathComponent(DiegoOSExportCommand.keyFile))
        if disabled { try Data().write(to: support.appendingPathComponent(DiegoOSExportCommand.disableFlag)) }
        return home
    }

    static func environment(home: URL, applications: URL? = nil) -> DiegoOSExportCommand.Environment {
        .init(home: home, executableDirectory: nil,
              applicationsDirectory: applications ?? home.appendingPathComponent("Applications", isDirectory: true),
              now: now, calendar: calendar, exportId: "3f2a6c1e-8b4d-4e7f-9a10-5c6d7e8f9a0b")
    }
}

/// The command around the builder: read-only opening of a real file, the kill switch, defaults, config.
struct DiegoOSExportCommandTests {
    typealias Fixture = DiegoOSExportFixture

    private func object(_ data: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// The app keeps the database open in WAL mode (sidecars present). The seeded file is built the way
    /// the app builds its own, then checkpointed so the main file holds everything.
    private func seededOnDisk() throws -> (folder: URL, pool: DatabasePool) {
        let folder = try Fixture.folder()
        let pool = try DatabasePool(path: folder.appendingPathComponent("tenaz.sqlite").path)
        _ = try TenazDatabase(writer: pool)
        try pool.write(Fixture.seed)
        _ = try pool.writeWithoutTransaction { try $0.checkpoint(.truncate) }
        return (folder, pool)
    }

    private func fingerprint(_ url: URL) throws -> (Data, Date?) {
        (try Data(contentsOf: url), try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    }

    private func export(_ database: URL, out: URL) throws -> DiegoOSExportCommand.Outcome {
        try DiegoOSExportCommand.run(["tenaz-export", "--out", out.path, "--db", database.path, "--stages", Fixture.stagesURL.path],
                                     environment: Fixture.environment(home: Fixture.home()))
    }

    // MARK: Read-only

    /// Exports a copy of the database (main file plus its WAL sidecars, as a quit app leaves them) and
    /// checks the main file's bytes and mtime did not change; writes through the read-only connection throw.
    @Test func exportReadsACopyWithoutChangingIt() throws {
        let (source, pool) = try seededOnDisk()
        let copy = try Fixture.folder("tenaz-copy")
        for suffix in ["", "-wal", "-shm"] {
            try FileManager.default.copyItem(at: source.appendingPathComponent("tenaz.sqlite\(suffix)"),
                                             to: copy.appendingPathComponent("tenaz.sqlite\(suffix)"))
        }
        try pool.close()
        let database = copy.appendingPathComponent("tenaz.sqlite")
        try #require(FileManager.default.fileExists(atPath: copy.appendingPathComponent("tenaz.sqlite-wal").path))
        let before = try fingerprint(database)

        let out = copy.appendingPathComponent("export.json")
        guard case .exported = try export(database, out: out) else { Issue.record("not exported"); return }
        #expect(try object(Data(contentsOf: out))["counts"] as? [String: Int] == [
            "reviews": 6, "intrusions": 2, "exam_attempts": 1, "band_history": 7, "writing": 1,
        ])

        #expect(throws: (any Error).self) {
            try DiegoOSExportDatabase.read(at: database) { db in try db.execute(sql: "DELETE FROM review_log") }
        }
        #expect(throws: (any Error).self) {
            try DiegoOSExportDatabase.read(at: database) { db in try db.execute(sql: "CREATE TABLE x(a)") }
        }
        #expect(throws: (any Error).self) {
            try DiegoOSExportDatabase.read(at: database) { db in try db.execute(sql: "PRAGMA user_version = 9") }
        }
        let after = try fingerprint(database)
        #expect(after.0 == before.0, "database bytes changed")
        #expect(after.1 == before.1, "database mtime changed")
        let rows = try DiegoOSExportDatabase.read(at: database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM review_log") }
        #expect(rows == 6)
    }

    /// While the app holds the database open (its normal state), the export reads alongside it.
    @Test func exportReadsWhileTheAppHasItOpen() throws {
        let (folder, pool) = try seededOnDisk()
        let database = folder.appendingPathComponent("tenaz.sqlite")
        let before = try fingerprint(database)
        let outcome = try export(database, out: folder.appendingPathComponent("export.json"))
        #expect(outcome == .exported(summary: "reviews=6 intrusions=2 exam_attempts=1 band_history=7 writing=1 contract_ledger=3 truncated=false"))
        let after = try fingerprint(database)
        #expect(after.0 == before.0 && after.1 == before.1)
        try pool.close()
    }

    /// A WAL database whose sidecars are gone can't be opened read-only: exit 4, and nothing is created.
    @Test func missingWALFilesFailWithoutCreatingAnything() throws {
        let (folder, pool) = try seededOnDisk()
        try pool.close()
        let database = folder.appendingPathComponent("tenaz.sqlite")
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(at: folder.appendingPathComponent("tenaz.sqlite\(suffix)")) }
        let listing = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        let out = folder.appendingPathComponent("export.json")
        #expect(throws: DiegoOSExportError.self) { try export(database, out: out) }
        let args = ["tenaz-export", "--out", out.path, "--db", database.path, "--stages", Fixture.stagesURL.path]
        #expect(DiegoOSExportCommand.main(args, environment: Fixture.environment(home: try Fixture.home())) == 4)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == listing)
    }

    @Test func missingDatabaseIsUnavailableAndNotCreated() throws {
        let folder = try Fixture.folder()
        let database = folder.appendingPathComponent("tenaz.sqlite")
        #expect(throws: DiegoOSExportError.databaseUnavailable("no database at \(database.path)")) {
            try export(database, out: folder.appendingPathComponent("export.json"))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    // MARK: Kill switch, empty install, defaults

    /// `DISABLE_DIEGO_OS_EXPORT` present: exit 0, nothing read or written.
    @Test func killSwitchExitsZeroWithoutWritingAnything() throws {
        let home = try Fixture.home(disabled: true)
        let folder = try Fixture.folder()
        let out = folder.appendingPathComponent("export.json")
        let args = ["tenaz-export", "--out", out.path, "--db", folder.appendingPathComponent("missing.sqlite").path]
        #expect(try DiegoOSExportCommand.run(args, environment: Fixture.environment(home: home)) == .disabled)
        #expect(DiegoOSExportCommand.main(args, environment: Fixture.environment(home: home)) == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    /// A fresh install on disk: migrated, no rows. The command exports empty lists.
    @Test func emptyDatabaseOnDiskExportsThroughTheCommand() throws {
        let folder = try Fixture.folder()
        let path = folder.appendingPathComponent("tenaz.sqlite")
        let queue = try DatabaseQueue(path: path.path)
        _ = try TenazDatabase(writer: queue)
        try queue.close()
        let out = folder.appendingPathComponent("export.json")
        let outcome = try DiegoOSExportCommand.run(
            ["tenaz-export", "--out", out.path, "--db", path.path, "--stages", Fixture.stagesURL.path],
            environment: Fixture.environment(home: Fixture.home()))
        #expect(outcome == .exported(summary: "reviews=0 intrusions=0 exam_attempts=0 band_history=0 writing=0 contract_ledger=0 truncated=false"))
        #expect(try object(Data(contentsOf: out))["schema"] as? String == DiegoOSExport.schema)
    }

    @Test func commandDefaultsToTheReleaseFolderAndReadsTheInstalledApp() throws {
        let home = try Fixture.home()
        let support = home.appendingPathComponent("Library/Application Support/Tenaz")
        let queue = try DatabaseQueue(path: support.appendingPathComponent("tenaz.sqlite").path)
        _ = try TenazDatabase(writer: queue)
        try queue.close()
        let applications = try Fixture.folder("apps")
        let contents = applications.appendingPathComponent("Tenaz.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "com.chere3.tenaz", "CFBundleShortVersionString": "9.8.7", "CFBundleVersion": "42"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        let bin = try Fixture.folder("bin")
        try FileManager.default.copyItem(at: Fixture.stagesURL, to: bin.appendingPathComponent(DiegoOSExportCommand.stagesFile))
        var environment = Fixture.environment(home: home, applications: applications)
        environment.executableDirectory = bin
        let out = bin.appendingPathComponent("export.json")

        _ = try DiegoOSExportCommand.run(["tenaz-export", "--out", out.path], environment: environment)
        let app = try #require(try object(Data(contentsOf: out))["app"] as? [String: String])
        #expect(app == ["bundle_id": "com.chere3.tenaz", "version": "9.8.7", "build": "42", "variant": "release"])
        // Dev data only on request: its folder does not exist here.
        #expect(throws: DiegoOSExportError.self) {
            try DiegoOSExportCommand.run(["tenaz-export", "--out", out.path, "--variant", "dev"], environment: environment)
        }
    }

    // MARK: Errors

    @Test func badArgumentsAreUsageErrors() throws {
        let environment = Fixture.environment(home: try Fixture.home())
        for args in [["x"], ["x", "--out"], ["x", "--out", "a.json", "--variant", "beta"], ["x", "--out", "a.json", "--last-days", "0"],
                     ["x", "--out", "a.json", "--bogus"]] {
            #expect(DiegoOSExportCommand.main(args, environment: environment) == 2)
        }
        #expect(try DiegoOSExportCommand.run(["x", "--help"], environment: environment) == .help)
    }

    @Test func missingOrMalformedKeyIsMissingConfig() throws {
        let home = try Fixture.home()
        let key = home.appendingPathComponent("Library/Application Support/Tenaz/\(DiegoOSExportCommand.keyFile)")
        try Data("not-hex".utf8).write(to: key)
        let folder = try Fixture.folder()
        let args = ["x", "--out", folder.appendingPathComponent("e.json").path, "--db", folder.appendingPathComponent("db").path,
                    "--stages", Fixture.stagesURL.path]
        #expect(DiegoOSExportCommand.main(args, environment: Fixture.environment(home: home)) == 6)
        try FileManager.default.removeItem(at: key)
        #expect(DiegoOSExportCommand.main(args, environment: Fixture.environment(home: home)) == 6)
    }
}
