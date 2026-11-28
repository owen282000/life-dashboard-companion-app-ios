import Foundation
import HealthKit

/// One day of the Activity rings as HealthKit's activity summary holds it, apart from HealthKit
/// so the payload record is tested without a health store.
struct ActivityRingDay: Equatable, Sendable {
    /// The local day, `yyyy-MM-dd`, as `daily_totals` writes it.
    var date: String
    /// The Move ring in active kilocalories, which is how nearly every Watch counts it.
    var moveKcal: Double?
    var moveGoalKcal: Double?
    /// The Move ring in minutes, for a Watch set up for a child, which counts no calories.
    var moveMinutes: Double?
    var moveGoalMinutes: Double?
    var exerciseMinutes: Double = 0
    var exerciseGoalMinutes: Double?
    var standHours: Double = 0
    var standGoalHours: Double?
    /// The rings were paused for the day (iOS 18 and later).
    var paused = false
}

/// The `activity_rings` records: one per local day, with what each ring reached and its goal.
/// A day is known by its `date`, like an entry of `daily_totals`, and has no `uuid`: the same
/// day comes again whenever it changed, with the figures it has then, and replaces what a
/// receiver holds for that date.
enum ActivityRings {
    static let payloadKey = "activity_rings"

    /// The record of a day. A ring goes in with its goal when HealthKit has one. A ring with
    /// neither a goal nor any progress is left out rather than sent as 0: an iPhone without an
    /// Apple Watch has a Move ring only, and no Exercise or Stand ring to be at zero. Nil for a
    /// day without any ring.
    static func record(_ day: ActivityRingDay) -> [String: Any]? {
        var record: [String: Any] = [:]
        add(&record, "move_kcal", "move_goal_kcal", value: day.moveKcal, goal: day.moveGoalKcal, whole: false)
        add(&record, "move_minutes", "move_goal_minutes", value: day.moveMinutes, goal: day.moveGoalMinutes, whole: true)
        add(&record, "exercise_minutes", "exercise_goal_minutes", value: day.exerciseMinutes, goal: day.exerciseGoalMinutes, whole: true)
        add(&record, "stand_hours", "stand_goal_hours", value: day.standHours, goal: day.standGoalHours, whole: true)
        guard !record.isEmpty else { return nil }
        if day.paused { record["paused"] = true }
        record["date"] = day.date
        return record
    }

    private static func add(
        _ record: inout [String: Any], _ field: String, _ goalField: String, value: Double?, goal: Double?, whole: Bool
    ) {
        let goal = goal.flatMap { $0.isFinite && $0 > 0 && $0 < 1e9 ? $0 : nil }
        guard let value, value.isFinite, value >= 0, value < 1e9, goal != nil || value > 0 else { return }
        record[field] = whole ? Int(value.rounded()) as Any : value
        if let goal { record[goalField] = whole ? Int(goal.rounded()) as Any : goal }
    }

    /// The records of some days, oldest first, each day once.
    static func records(_ days: [ActivityRingDay]) -> [[String: Any]] {
        var seen = Set<String>()
        return days.sorted { $0.date < $1.date }.filter { seen.insert($0.date).inserted }.compactMap(record)
    }

    /// The local days the added samples start in: the days whose rings they changed.
    static func days(of added: [AddedSample], calendar: Calendar) -> Set<String> {
        Set(added.map { DailyTotals.dateString($0.start, calendar: calendar) })
    }

    /// The first and last local day of `[start, end)` as the date components an activity
    /// summary query asks for; nil for an empty stretch.
    static func dayBounds(start: Date, end: Date, calendar: Calendar) -> (first: DateComponents, last: DateComponents)? {
        guard start < end else { return nil }
        return (components(start, calendar), components(max(start, end.addingTimeInterval(-0.001)), calendar))
    }

    private static func components(_ date: Date, _ calendar: Calendar) -> DateComponents {
        var parts = calendar.dateComponents([.era, .year, .month, .day], from: date)
        parts.calendar = calendar
        return parts
    }

    /// `yyyy-MM-dd` for a summary's own date components.
    static func dateString(_ parts: DateComponents) -> String? {
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return String(format: "%04ld-%02ld-%02ld", year, month, day)
    }

    /// A HealthKit summary as a day. The goals HealthKit may not have, on an iPhone without a
    /// Watch among others, stay nil.
    static func day(_ summary: HKActivitySummary, date: String) -> ActivityRingDay {
        var day = ActivityRingDay(date: date)
        if summary.activityMoveMode == .appleMoveTime {
            day.moveMinutes = summary.appleMoveTime.doubleValue(for: .minute())
            day.moveGoalMinutes = summary.appleMoveTimeGoal.doubleValue(for: .minute())
        } else {
            day.moveKcal = summary.activeEnergyBurned.doubleValue(for: .kilocalorie())
            day.moveGoalKcal = summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie())
        }
        day.exerciseMinutes = summary.appleExerciseTime.doubleValue(for: .minute())
        day.exerciseGoalMinutes = summary.exerciseTimeGoal?.doubleValue(for: .minute())
        day.standHours = summary.appleStandHours.doubleValue(for: .count())
        day.standGoalHours = summary.standHoursGoal?.doubleValue(for: .count())
        if #available(iOS 18.0, *) { day.paused = summary.isPaused }
        return day
    }
}

extension HealthKitManager {

    /// The rings of every local day `[start, end)` touches, oldest first, one record per day
    /// that has any. Days are the Gregorian days of the phone's time zone, as in `daily_totals`.
    /// One query whatever the stretch, under `recordQueryTimeout` like every record query.
    func readActivityRings(
        start: Date,
        end: Date,
        calendar: Calendar = DailyTotals.calendar()
    ) async throws -> [[String: Any]] {
        guard let bounds = ActivityRings.dayBounds(start: start, end: end, calendar: calendar) else { return [] }
        let store = healthStore
        let predicate = Unchecked(value: HKQuery.predicate(forActivitySummariesBetweenStart: bounds.first, end: bounds.last))
        let days: [ActivityRingDay] = try await BoundedCall.run(timeout: HealthKitManager.recordQueryTimeout) { finish in
            let query = HKActivitySummaryQuery(predicate: predicate.value) { _, summaries, error in
                if let error {
                    finish(.failure(error))
                    return
                }
                finish(.success((summaries ?? []).compactMap { summary in
                    ActivityRings.dateString(summary.dateComponents(for: calendar)).map { ActivityRings.day(summary, date: $0) }
                }))
            }
            store.execute(query)
            let running = Unchecked(value: query as HKQuery)
            return { store.stop(running.value) }
        }
        return ActivityRings.records(days)
    }

    /// The rings of the days in `days`, read in one query from the first to the last of them.
    func readActivityRings(days: Set<String>, calendar: Calendar = DailyTotals.calendar()) async throws -> [[String: Any]] {
        guard let first = days.min().flatMap({ ActivityRings.date(of: $0, calendar: calendar) }),
              let last = days.max().flatMap({ ActivityRings.date(of: $0, calendar: calendar) }) else { return [] }
        let records = try await readActivityRings(start: first, end: last.addingTimeInterval(1), calendar: calendar)
        return records.filter { ($0["date"] as? String).map(days.contains) ?? false }
    }
}

extension ActivityRings {
    /// The local midnight a `yyyy-MM-dd` starts at.
    static func date(of day: String, calendar: Calendar) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
