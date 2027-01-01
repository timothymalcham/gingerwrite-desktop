import Foundation

// SQL stays inside persistence. Every domain record is decoded through this boundary,
// both during normal reads and while validating a restore candidate.
extension Dictionary where Key == String, Value == String {
    func text(_ column: String) throws -> String {
        guard let value = self[column] else {
            throw StorageError.invalid("Missing database value: \(column)")
        }
        return value
    }

    func integer(_ column: String, minimum: Int = .min) throws -> Int {
        guard let value = Int(try text(column)), value >= minimum else {
            throw StorageError.invalid("Invalid database integer: \(column)")
        }
        return value
    }

    func validateTimestamps() throws {
        for column in ["created", "updated"] {
            guard let value = Double(try text(column)), value.isFinite else {
                throw StorageError.invalid("Invalid database timestamp: \(column)")
            }
        }
    }

    func timeZone(_ column: String = "time_zone") throws -> String {
        let value = try text(column)
        guard TimeZone(identifier: value) != nil else {
            throw StorageError.invalid("Invalid database time zone")
        }
        return value
    }

    func dateKey(_ column: String) throws -> String {
        let value = try text(column)
        guard GoalCalculator.date(value, calendar: GoalCalculator.calendar(timeZone: "UTC")) != nil else {
            throw StorageError.invalid("Invalid database date: \(column)")
        }
        return value
    }
}

enum Records {
    static func novel(_ row: [String: String]) throws -> Novel {
        try row.validateTimestamps()
        return try Novel(
            id: row.text("id"), title: row.text("title"), language: row.text("language"),
            timeZone: row.timeZone())
    }

    static func act(_ row: [String: String]) throws -> Act {
        try row.validateTimestamps()
        return try Act(
            id: row.text("id"), novelID: row.text("novel_id"), title: row.text("title"),
            position: row.integer("position", minimum: 0))
    }

    static func chapterSummary(_ row: [String: String]) throws -> ChapterSummary {
        try row.validateTimestamps()
        _ = try row.integer("count_version", minimum: 1)
        return try ChapterSummary(
            id: row.text("id"), actID: row.text("act_id"), title: row.text("title"),
            position: row.integer("position", minimum: 0), revision: row.integer("revision", minimum: 0),
            wordCount: row.integer("word_count", minimum: 0))
    }

    static func chapter(_ row: [String: String]) throws -> Chapter {
        try Chapter(summary: chapterSummary(row), body: row.text("body"))
    }

    static func goal(_ row: [String: String]) throws -> (novelID: String, goal: WritingGoal) {
        try row.validateTimestamps()
        _ = try row.text("id")
        return try (
            row.text("novel_id"),
            WritingGoal(target: row.integer("target", minimum: 1), deadline: row.dateKey("deadline"))
        )
    }

    static func progress(_ row: [String: String]) throws -> ProgressRecord {
        try ProgressRecord(
            novelID: row.text("novel_id"), date: row.dateKey("date"), timeZone: row.timeZone(),
            delta: row.integer("delta"))
    }

    static func chapterProgress(_ row: [String: String]) throws -> ChapterProgressRecord {
        try ChapterProgressRecord(
            novelID: row.text("novel_id"), chapterID: row.text("chapter_id"), date: row.dateKey("date"),
            timeZone: row.timeZone(), delta: row.integer("delta", minimum: 0))
    }
}

struct ProgressRecord {
    let novelID: String
    let date: String
    let timeZone: String
    let delta: Int
}

struct ChapterProgressRecord {
    let novelID: String
    let chapterID: String
    let date: String
    let timeZone: String
    let delta: Int
}
