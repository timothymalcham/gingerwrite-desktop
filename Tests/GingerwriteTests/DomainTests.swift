import AppKit
import XCTest

@testable import Gingerwrite

final class DomainTests: XCTestCase {
    func testMarkdownAndWordDocumentImport() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let markdownURL = folder.appendingPathComponent("Opening.md")
        let markdownBody = "# Opening\n\nThe river carried the light.\n"
        try markdownBody.write(to: markdownURL, atomically: true, encoding: .utf8)
        let markdown = try ManuscriptImporter.load(from: markdownURL)
        XCTAssertEqual(markdown.chapterTitle, "Opening")
        XCTAssertEqual(markdown.body, markdownBody)
        XCTAssertEqual(markdown.format, .markdown)

        let wordURL = folder.appendingPathComponent("Draft.docx")
        let attributed = NSAttributedString(string: "First paragraph\nSecond paragraph")
        let wordData = try attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        try wordData.write(to: wordURL)
        let word = try ManuscriptImporter.load(from: wordURL)
        XCTAssertEqual(word.chapterTitle, "Draft")
        XCTAssertEqual(word.body, attributed.string + "\n")
        XCTAssertEqual(word.format, .word)
    }

    func testCountingPolicyAndUnicode() {
        let examples: [(String, Int)] = [
            ("", 0), (" \n\t", 0), ("... — !!!", 0), ("don't can’t mother-in-law", 3), ("42 3.14", 3),
            ("café cafe\u{301} 👨‍👩‍👧‍👦 🇬🇧", 2), ("你好世界", 1), ("مرحبا بالعالم", 2), ("a\u{0}b\r\nc", 3),
            ("one—two - three", 3),
        ]
        for (text, count) in examples { XCTAssertEqual(WordCounter.count(text), count, text) }
    }

    func testDocumentedGoalExamples() throws {
        let calendar = GoalCalculator.calendar(timeZone: "Europe/London")
        let today = try XCTUnwrap(GoalCalculator.date("2026-09-13", calendar: calendar))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let goal = WritingGoal(target: 80000, deadline: "2026-09-22")

        func status(_ words: Int, _ now: Date) throws -> GoalStatus {
            try XCTUnwrap(GoalCalculator.calculate(goal: goal, words: words, now: now, calendar: calendar))
        }
        XCTAssertEqual(
            try status(60000, today), GoalStatus(state: .active, remaining: 20000, days: 10, pace: 2000))
        XCTAssertEqual(try status(60000, tomorrow).pace, 2223)
        XCTAssertEqual(try status(63000, tomorrow).pace, 1889)
        let due = try XCTUnwrap(GoalCalculator.date(goal.deadline, calendar: calendar))
        XCTAssertEqual(try status(60000, due).pace, 20000)
        let late = try XCTUnwrap(calendar.date(byAdding: .day, value: 3, to: due))
        XCTAssertEqual(try status(60000, late).state, .overdue)
        XCTAssertNil(try status(60000, late).pace)
        XCTAssertEqual(try status(80000, late).pace, 0)
        XCTAssertEqual(try status(90000, late).state, .complete)
        XCTAssertEqual(try status(79999, late).state, .overdue)
        XCTAssertEqual(try status(79999, today).state, .active)
    }

    func testDailyGoalProgressStaysStableDuringWritingAndHandlesDeletions() throws {
        let calendar = GoalCalculator.calendar(timeZone: "UTC")
        let today = try XCTUnwrap(GoalCalculator.date("2026-09-13", calendar: calendar))
        let goal = WritingGoal(target: 10000, deadline: "2026-09-14")

        // Start of day: 9,000 words written, 1,000 left across 2 days -> daily target 500.
        let initial = try XCTUnwrap(
            GoalCalculator.dailyProgress(
                goal: goal, words: 9000, todayNetChange: 0, now: today, calendar: calendar))
        XCTAssertEqual(initial, DailyGoalProgress(written: 0, target: 500))
        XCTAssertEqual(initial.remaining, 500)
        XCTAssertEqual(initial.fraction, 0, accuracy: 0.001)
        XCTAssertFalse(initial.isComplete)

        // Writing 250 words keeps today's target anchored at 500 instead of shrinking mid-day.
        let halfway = try XCTUnwrap(
            GoalCalculator.dailyProgress(
                goal: goal, words: 9250, todayNetChange: 250, now: today, calendar: calendar))
        XCTAssertEqual(halfway, DailyGoalProgress(written: 250, target: 500))
        XCTAssertEqual(halfway.remaining, 250)
        XCTAssertEqual(halfway.fraction, 0.5, accuracy: 0.001)

        // Exceeding today's target caps fraction at 1.0 and marks complete.
        let ahead = try XCTUnwrap(
            GoalCalculator.dailyProgress(
                goal: goal, words: 9650, todayNetChange: 650, now: today, calendar: calendar))
        XCTAssertEqual(ahead, DailyGoalProgress(written: 650, target: 500))
        XCTAssertEqual(ahead.remaining, 0)
        XCTAssertEqual(ahead.fraction, 1.0, accuracy: 0.001)
        XCTAssertTrue(ahead.isComplete)

        // Deletions clamp today's committed count at 0 and raise target to the new required pace.
        let deleted = try XCTUnwrap(
            GoalCalculator.dailyProgress(
                goal: goal, words: 8600, todayNetChange: -400, now: today, calendar: calendar))
        XCTAssertEqual(deleted.written, 0)
        XCTAssertEqual(deleted.target, 700)
        XCTAssertEqual(deleted.remaining, 700)
        XCTAssertEqual(deleted.fraction, 0, accuracy: 0.001)
        XCTAssertFalse(deleted.isComplete)

        // Completed manuscript goals omit daily progress.
        XCTAssertNil(
            GoalCalculator.dailyProgress(
                goal: goal, words: 10000, todayNetChange: 1000, now: today, calendar: calendar))
    }

    func testCalendarBoundaries() throws {
        for (zone, start, deadline, days) in [
            ("Europe/London", "2026-03-28", "2026-03-30", 3),
            ("America/New_York", "2026-10-31", "2026-11-02", 3),
            ("UTC", "2028-02-28", "2028-03-01", 3),
            ("UTC", "2027-02-28", "2027-03-01", 2),
        ] {
            let calendar = GoalCalculator.calendar(timeZone: zone)
            let now = try XCTUnwrap(GoalCalculator.date(start, calendar: calendar))
            XCTAssertEqual(
                GoalCalculator.calculate(
                    goal: .init(target: 100, deadline: deadline), words: 0, now: now, calendar: calendar)?
                    .days, days)
        }
        let instant = ISO8601DateFormatter().date(from: "2026-09-14T00:30:00Z")!
        XCTAssertEqual(GoalCalculator.dateKey(instant, timeZone: "America/Los_Angeles"), "2026-09-13")
        XCTAssertEqual(GoalCalculator.dateKey(instant, timeZone: "Asia/Tokyo"), "2026-09-14")
        XCTAssertNil(GoalCalculator.date("2026-02-30", calendar: .current))
        XCTAssertNil(
            GoalCalculator.calculate(
                goal: .init(target: 0, deadline: "2026-09-13"), words: 0, now: instant, calendar: .current))
    }

    func testLargeFixtures() {
        let chapter = String(repeating: "The river carried the light.\n", count: 10000)
        let start = ContinuousClock.now
        XCTAssertEqual(WordCounter.count(chapter), 50000)
        XCTAssertEqual(WordCounter.count(String(repeating: chapter, count: 4)), 200000)
        print("PERFORMANCE count 50k + 200k words: \(start.duration(to: .now))")
    }
}
