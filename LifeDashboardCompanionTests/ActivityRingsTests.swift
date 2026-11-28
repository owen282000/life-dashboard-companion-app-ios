import HealthKit
import XCTest
@testable import LifeDashboardCompanion

final class ActivityRingsTests: XCTestCase {

    private let amsterdam = DailyTotals.calendar(timeZone: TimeZone(identifier: "Europe/Amsterdam")!)

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = amsterdam
        formatter.timeZone = amsterdam.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    private func added(_ text: String) -> AddedSample {
        AddedSample(uuid: UUID(), start: date(text), end: date(text).addingTimeInterval(60))
    }

    /// A day with an Apple Watch: three rings, each with its goal.
    private let watchDay = ActivityRingDay(
        date: "2026-09-30",
        moveKcal: 412.34, moveGoalKcal: 500,
        exerciseMinutes: 34, exerciseGoalMinutes: 30,
        standHours: 9, standGoalHours: 12
    )

    // MARK: - Type model

    func testTheRingsAreADaySummaryFedByTheSamplesThatFillThem() {
        let rings = HealthDataType.activityRings
        XCTAssertEqual(rings.rawValue, "ACTIVITY_RINGS")
        XCTAssertEqual(rings.countedPayloadKey, "activity_rings")
        XCTAssertEqual(ActivityRings.payloadKey, rings.countedPayloadKey)
        XCTAssertTrue(rings.isDaySummary)
        XCTAssertEqual(HealthDataType.allCases.filter(\.isDaySummary), [.activityRings])
        XCTAssertEqual(
            rings.hkSampleTypes.map(\.identifier),
            [HKQuantityTypeIdentifier.activeEnergyBurned.rawValue, HKQuantityTypeIdentifier.appleExerciseTime.rawValue,
             HKCategoryTypeIdentifier.appleStandHour.rawValue]
        )
    }

    func testHealthAccessAsksForTheSummaryNextToItsSamples() {
        let asked = HealthDataType.activityRings.hkReadTypes
        XCTAssertTrue(asked.contains(HKObjectType.activitySummaryType()))
        XCTAssertEqual(asked.count, 4)
    }

    /// A day has no uuid to name, so no deletion of a sample is ever reported under the rings.
    func testNoDeletionIsNamedUnderTheRings() {
        XCTAssertTrue(HealthDataType.activityRings.deletionSampleTypes.isEmpty)
        XCTAssertFalse(DeletionTracking.targets(for: [.activityRings, .floorsClimbed]).contains { $0.dataType == .activityRings })
        XCTAssertEqual(DeletionTracking.targets(for: [.floorsClimbed]).map(\.payloadKey), ["floors_climbed"])
    }

    func testTheRingsReadAsManyOfTheirSamplesAsADenseType() {
        XCTAssertEqual(SyncLimits.maxRecordsPerSync(for: .activityRings), 1000)
        XCTAssertNil(ResolutionFamily.of(.activityRings))
    }

    // MARK: - Record

    func testADayCarriesEveryRingWithItsGoal() throws {
        let record = try XCTUnwrap(ActivityRings.record(watchDay))
        XCTAssertEqual(Set(record.keys), [
            "date", "move_kcal", "move_goal_kcal", "exercise_minutes", "exercise_goal_minutes", "stand_hours", "stand_goal_hours"
        ])
        XCTAssertEqual(record["date"] as? String, "2026-09-30")
        XCTAssertEqual(record["move_kcal"] as? Double, 412.34)
        XCTAssertEqual(record["move_goal_kcal"] as? Double, 500)
        XCTAssertEqual(record["exercise_minutes"] as? Int, 34)
        XCTAssertEqual(record["exercise_goal_minutes"] as? Int, 30)
        XCTAssertEqual(record["stand_hours"] as? Int, 9)
        XCTAssertEqual(record["stand_goal_hours"] as? Int, 12)
        XCTAssertNil(record["uuid"])
        XCTAssertNil(record["source"])
    }

    func testTheRecordGoesOutAsPlainNumbers() throws {
        var day = watchDay
        day.moveKcal = 412.3449999
        let body = try XCTUnwrap(PayloadJSON.data([ActivityRings.payloadKey: ActivityRings.records([day])]))
        XCTAssertEqual(
            String(bytes: body, encoding: .utf8),
            #"{"activity_rings":[{"date":"2026-09-30","exercise_goal_minutes":30,"exercise_minutes":34,"#
                + #""move_goal_kcal":500,"move_kcal":412.34,"stand_goal_hours":12,"stand_hours":9}]}"#
        )
    }

    /// A ring that is closed, or not started, still says so: zero with a goal is a real figure.
    func testARingAtZeroWithAGoalIsSent() throws {
        var day = watchDay
        day.exerciseMinutes = 0
        day.standHours = 0
        let record = try XCTUnwrap(ActivityRings.record(day))
        XCTAssertEqual(record["exercise_minutes"] as? Int, 0)
        XCTAssertEqual(record["stand_hours"] as? Int, 0)
    }

    /// An iPhone without a Watch has a Move ring and nothing else.
    func testAnIPhoneWithoutAWatchSendsOnlyTheMoveRing() throws {
        let day = ActivityRingDay(date: "2026-09-30", moveKcal: 221.5, moveGoalKcal: 300, standGoalHours: 0)
        let record = try XCTUnwrap(ActivityRings.record(day))
        XCTAssertEqual(Set(record.keys), ["date", "move_kcal", "move_goal_kcal"])
    }

    func testProgressWithoutAGoalIsSentWithoutOne() throws {
        let day = ActivityRingDay(date: "2026-09-30", moveKcal: 180, exerciseMinutes: 12)
        let record = try XCTUnwrap(ActivityRings.record(day))
        XCTAssertEqual(Set(record.keys), ["date", "move_kcal", "exercise_minutes"])
    }

    /// A Watch set up for a child counts the Move ring in minutes.
    func testAMoveRingInMinutesHasItsOwnFields() throws {
        let day = ActivityRingDay(
            date: "2026-09-30", moveMinutes: 47.6, moveGoalMinutes: 60, exerciseMinutes: 20, exerciseGoalMinutes: 30,
            standHours: 8, standGoalHours: 10
        )
        let record = try XCTUnwrap(ActivityRings.record(day))
        XCTAssertEqual(record["move_minutes"] as? Int, 48)
        XCTAssertEqual(record["move_goal_minutes"] as? Int, 60)
        XCTAssertNil(record["move_kcal"])
        XCTAssertNil(record["move_goal_kcal"])
    }

    func testAPausedDaySaysSo() throws {
        var day = watchDay
        XCTAssertNil(try XCTUnwrap(ActivityRings.record(day))["paused"])
        day.paused = true
        XCTAssertEqual(try XCTUnwrap(ActivityRings.record(day))["paused"] as? Bool, true)
    }

    func testADayWithoutAnyRingIsNoRecord() {
        XCTAssertNil(ActivityRings.record(ActivityRingDay(date: "2026-09-30")))
        XCTAssertNil(ActivityRings.record(ActivityRingDay(date: "2026-09-30", moveKcal: 0, paused: true)))
    }

    func testAValueJSONCannotHoldLeavesItsRingOut() throws {
        var day = watchDay
        day.moveKcal = .nan
        day.exerciseMinutes = .infinity
        day.standGoalHours = .nan
        let record = try XCTUnwrap(ActivityRings.record(day))
        XCTAssertEqual(Set(record.keys), ["date", "stand_hours"])
        XCTAssertNotNil(PayloadJSON.data([ActivityRings.payloadKey: [record]]))
    }

    func testDaysGoOutOldestFirstAndOnce() {
        var earlier = watchDay
        earlier.date = "2026-09-28"
        let records = ActivityRings.records([watchDay, earlier, watchDay, ActivityRingDay(date: "2026-09-29")])
        XCTAssertEqual(records.compactMap { $0["date"] as? String }, ["2026-09-28", "2026-09-30"])
    }

    // MARK: - HealthKit summary

    func testASummaryBecomesADay() throws {
        let summary = HKActivitySummary()
        summary.activeEnergyBurned = HKQuantity(unit: .kilocalorie(), doubleValue: 388.2)
        summary.activeEnergyBurnedGoal = HKQuantity(unit: .kilocalorie(), doubleValue: 450)
        summary.appleExerciseTime = HKQuantity(unit: .minute(), doubleValue: 41)
        summary.exerciseTimeGoal = HKQuantity(unit: .minute(), doubleValue: 30)
        summary.appleStandHours = HKQuantity(unit: .count(), doubleValue: 11)
        summary.standHoursGoal = HKQuantity(unit: .count(), doubleValue: 12)

        let day = ActivityRings.day(summary, date: "2026-11-02")
        XCTAssertEqual(day.date, "2026-11-02")
        XCTAssertEqual(day.moveKcal ?? 0, 388.2, accuracy: 0.0001)
        XCTAssertEqual(day.moveGoalKcal, 450)
        XCTAssertNil(day.moveMinutes)
        XCTAssertEqual(day.exerciseMinutes, 41)
        XCTAssertEqual(day.exerciseGoalMinutes, 30)
        XCTAssertEqual(day.standHours, 11)
        XCTAssertEqual(day.standGoalHours, 12)
        XCTAssertFalse(day.paused)
        XCTAssertEqual(try XCTUnwrap(ActivityRings.record(day))["exercise_minutes"] as? Int, 41)
    }

    func testASummaryCountedInMoveMinutesBecomesAMinutesDay() {
        let summary = HKActivitySummary()
        summary.activityMoveMode = .appleMoveTime
        summary.appleMoveTime = HKQuantity(unit: .minute(), doubleValue: 52)
        summary.appleMoveTimeGoal = HKQuantity(unit: .minute(), doubleValue: 60)
        let day = ActivityRings.day(summary, date: "2026-11-02")
        XCTAssertEqual(day.moveMinutes, 52)
        XCTAssertEqual(day.moveGoalMinutes, 60)
        XCTAssertNil(day.moveKcal)
        XCTAssertNil(day.exerciseGoalMinutes)
        XCTAssertNil(day.standGoalHours)
    }

    // MARK: - Days

    func testADateIsTheSummarysOwnDay() {
        XCTAssertEqual(ActivityRings.dateString(DateComponents(year: 2026, month: 3, day: 7)), "2026-03-07")
        XCTAssertNil(ActivityRings.dateString(DateComponents(year: 2026, month: 3)))
    }

    /// A sample at 00:30 in Amsterdam is 22:30 UTC the day before: its ring is the local day's.
    func testAddedSamplesNameTheirLocalDays() {
        let days = ActivityRings.days(of: [added("2026-09-30 00:30"), added("2026-09-30 23:59"), added("2026-09-28 12:00")], calendar: amsterdam)
        XCTAssertEqual(days, ["2026-09-28", "2026-09-30"])
        XCTAssertTrue(ActivityRings.days(of: [], calendar: amsterdam).isEmpty)
    }

    func testAReadCoversEveryDayItTouchesAndNotTheDayItEndsAt() throws {
        let bounds = try XCTUnwrap(ActivityRings.dayBounds(start: date("2026-09-28 14:00"), end: date("2026-10-01 00:00"), calendar: amsterdam))
        XCTAssertEqual(ActivityRings.dateString(bounds.first), "2026-09-28")
        XCTAssertEqual(ActivityRings.dateString(bounds.last), "2026-09-30")
        XCTAssertEqual(bounds.first.calendar?.identifier, .gregorian)
        XCTAssertNotNil(bounds.first.era)
        // HealthKit raises for date components it cannot use; these build a predicate.
        XCTAssertNotNil(HKQuery.predicate(forActivitySummariesBetweenStart: bounds.first, end: bounds.last))

        let sameDay = try XCTUnwrap(ActivityRings.dayBounds(start: date("2026-09-30 08:00"), end: date("2026-09-30 08:05"), calendar: amsterdam))
        XCTAssertEqual(ActivityRings.dateString(sameDay.first), ActivityRings.dateString(sameDay.last))
        XCTAssertNil(ActivityRings.dayBounds(start: date("2026-09-30 08:00"), end: date("2026-09-30 08:00"), calendar: amsterdam))
    }

    func testADayStringReadsBackAsItsLocalMidnight() {
        XCTAssertEqual(ActivityRings.date(of: "2026-09-30", calendar: amsterdam), date("2026-09-30 00:00"))
        XCTAssertNil(ActivityRings.date(of: "2026-09", calendar: amsterdam))
    }

    /// The year in the date is Gregorian whatever calendar the phone shows.
    func testTheDayIsGregorianOnAPhoneWithAnotherCalendar() {
        let days = ActivityRings.days(of: [added("2026-09-30 12:00")], calendar: DailyTotals.calendar(timeZone: amsterdam.timeZone))
        XCTAssertEqual(days, ["2026-09-30"])
    }

    // MARK: - Sync

    /// Two reads of one sync can both hold a day; it goes out once, and other days stay.
    func testADayReadTwiceInOneSyncIsSentOnce() throws {
        let today = try XCTUnwrap(ActivityRings.record(watchDay))
        var other = watchDay
        other.date = "2026-09-29"
        let yesterday = try XCTUnwrap(ActivityRings.record(other))
        let merged = try XCTUnwrap(IncrementalRead.merge(
            [(ActivityRings.payloadKey, [yesterday, today])], [(ActivityRings.payloadKey, [today])]
        ))
        XCTAssertEqual((merged.first?.1 as? [[String: Any]])?.compactMap { $0["date"] as? String }, ["2026-09-29", "2026-09-30"])
    }

    func testAPageOfRingSamplesFitsTheirCap() {
        XCTAssertEqual(IncrementalRead.pageBudget(for: .activityRings), 1000)
        XCTAssertEqual(IncrementalRead.pageBudget(for: .activityRings, catchingUp: true), 100)
    }

    func testMqttGetsTodaysRingsFromAFullRead() {
        let read: [String: Any] = [ActivityRings.payloadKey: [["date": "2026-09-30", "move_kcal": 412.3]], "steps": [["count": 10]]]
        let payload = HealthKitManager.newest(in: read, types: [.activityRings, .steps], reads: [.activityRings: .whole])
        XCTAssertNotNil(payload[ActivityRings.payloadKey])
        XCTAssertNil(payload["steps"], "a type whose newest records could not be read is left out")
    }
}
