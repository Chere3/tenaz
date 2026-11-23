import GRDB

/// Pronunciation's own tables, if it needs any beyond `practice_session` (owned by the Pronunciation
/// builder; already wired into `Migrations`). Add `m.registerMigration("pronunciation_v1") { ... }` here.
enum PronunciationSchema {
    static func register(_ m: inout DatabaseMigrator) {}
}
