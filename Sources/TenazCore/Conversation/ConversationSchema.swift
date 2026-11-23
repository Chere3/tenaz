import GRDB

/// Conversation's own tables, if it needs any beyond `practice_session` (owned by the Conversation
/// builder; already wired into `Migrations`). Add `m.registerMigration("conversation_v1") { ... }` here.
enum ConversationSchema {
    static func register(_ m: inout DatabaseMigrator) {}
}
