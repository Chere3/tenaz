import GRDB

/// Why `tenaz-export` stopped. Each case has its own exit code so `scripts/diego-os/push.sh` can log
/// a closed reason; messages name paths and schema items only, never data.
public enum DiegoOSExportError: Error, Equatable, CustomStringConvertible {
    case usage(String)
    /// The database is locked; the next hourly run tries again.
    case databaseBusy
    /// Missing, unreadable or unopenable read-only (for example its WAL files are gone).
    case databaseUnavailable(String)
    /// A migration or column the export reads is not there yet (an older app, or one mid-migration).
    case schemaNotReady(String)
    /// `stages.json` or the card-id key is missing or invalid.
    case missingConfig(String)
    case failure(String)

    public var exitCode: Int32 {
        switch self {
        case .failure: 1
        case .usage: 2
        case .databaseBusy: 3
        case .databaseUnavailable: 4
        case .schemaNotReady: 5
        case .missingConfig: 6
        }
    }

    public var description: String {
        switch self {
        case let .usage(message): "usage: \(message)"
        case .databaseBusy: "database busy: locked by another connection"
        case let .databaseUnavailable(message): "database unavailable: \(message)"
        case let .schemaNotReady(message): "schema not ready: \(message)"
        case let .missingConfig(message): "missing config: \(message)"
        case let .failure(message): "error: \(message)"
        }
    }

    /// SQLite's answer, reduced to the cases above (the message keeps the result code, not the SQL).
    init(_ error: DatabaseError) {
        switch error.resultCode {
        case .SQLITE_BUSY, .SQLITE_LOCKED:
            self = .databaseBusy
        case .SQLITE_CANTOPEN, .SQLITE_NOTADB, .SQLITE_CORRUPT, .SQLITE_READONLY, .SQLITE_IOERR, .SQLITE_PERM, .SQLITE_AUTH:
            self = .databaseUnavailable("SQLite result code \(error.extendedResultCode.rawValue)")
        default:
            self = .failure("SQLite result code \(error.extendedResultCode.rawValue)")
        }
    }
}
