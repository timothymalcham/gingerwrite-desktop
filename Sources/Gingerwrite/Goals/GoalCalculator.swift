import Foundation

struct GoalStatus: Equatable {
    enum State: Equatable {
        case active
        case overdue
        case complete
    }
    let state: State
    let remaining: Int
    let days: Int
    let pace: Int?
}

struct DailyGoalProgress: Equatable {
    let written: Int
    let target: Int

    var remaining: Int { max(0, target - written) }

    var fraction: Double {
        guard target > 0 else { return 0 }
        return min(1, max(0, Double(written) / Double(target)))
    }

    var isComplete: Bool { target > 0 && written >= target }
}

enum GoalCalculator {
    static func calendar(timeZone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone) ?? .gmt
        return calendar
    }

    static func dateKey(_ date: Date, timeZone: String) -> String {
        let dateComponents = calendar(timeZone: timeZone).dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d", dateComponents.year!, dateComponents.month!, dateComponents.day!)
    }

    static func date(_ dateKeyString: String, calendar: Calendar) -> Date? {
        let dateParts = dateKeyString.split(separator: "-").compactMap { Int($0) }
        guard dateParts.count == 3 else { return nil }
        let dateComponents = DateComponents(year: dateParts[0], month: dateParts[1], day: dateParts[2])
        guard let date = calendar.date(from: dateComponents),
            dateKey(date, timeZone: calendar.timeZone.identifier) == dateKeyString
        else { return nil }
        return date
    }

    static func calculate(goal: WritingGoal, words: Int, now: Date, calendar: Calendar) -> GoalStatus? {
        guard goal.target > 0, let deadline = date(goal.deadline, calendar: calendar) else { return nil }
        let remaining = max(0, goal.target - max(0, words))
        if remaining == 0 { return GoalStatus(state: .complete, remaining: 0, days: 0, pace: 0) }
        let days =
            (calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: deadline).day ?? -1) + 1
        guard days > 0 else { return GoalStatus(state: .overdue, remaining: remaining, days: 0, pace: nil) }
        return GoalStatus(
            state: .active, remaining: remaining, days: days,
            pace: remaining / days + (remaining % days == 0 ? 0 : 1))
    }

    static func dailyProgress(
        goal: WritingGoal, words: Int, todayNetChange: Int, now: Date, calendar: Calendar
    ) -> DailyGoalProgress? {
        guard let current = calculate(goal: goal, words: words, now: now, calendar: calendar),
            current.state == .active, let currentPace = current.pace
        else { return nil }
        let committedToday = max(0, todayNetChange)
        let startOfDayWords = max(0, max(0, words) - committedToday)
        let startOfDayRemaining = max(0, goal.target - startOfDayWords)
        let startOfDayPace =
            startOfDayRemaining / current.days + (startOfDayRemaining % current.days == 0 ? 0 : 1)
        return DailyGoalProgress(written: committedToday, target: max(startOfDayPace, currentPace))
    }
}
