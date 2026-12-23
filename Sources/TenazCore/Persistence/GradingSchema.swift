import GRDB

/// Corrected grades and miss counters. `Regrader` fills them, because it needs the vocabulary.
enum GradingSchema {
    static let migration = "grading_v1"

    static func register(_ m: inout DatabaseMigrator) {
        m.registerMigration(migration) { db in
            try db.alter(table: "review_log") { t in
                t.add(column: "regraded", .integer)
            }
            try db.alter(table: "card") { t in
                t.add(column: "misses", .integer).notNull().defaults(to: 0)
                t.add(column: "missesToday", .integer).notNull().defaults(to: 0)
                t.add(column: "missDay", .integer)
                t.add(column: "easeNext", .boolean).notNull().defaults(to: false)
            }
        }
        m.registerMigration("bonus_result_v1") { db in
            try db.create(table: "bonus_result") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("ts", .integer).notNull().indexed()
                t.column("exerciseId", .text).notNull().indexed()
                t.column("kind", .text).notNull()
                t.column("surface", .text).notNull() // session / overlay
                t.column("correct", .boolean).notNull()
                t.column("gaveUp", .boolean).notNull()
                t.column("answerText", .text)
                t.column("durationMs", .integer).notNull()
            }
        }
    }
}
