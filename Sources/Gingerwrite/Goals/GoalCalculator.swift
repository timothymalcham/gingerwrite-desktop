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
}
