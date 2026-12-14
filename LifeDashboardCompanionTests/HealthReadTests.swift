import XCTest
import HealthKit
@testable import LifeDashboardCompanion

final class HealthReadTests: XCTestCase {

    // MARK: - One type at a time

    private struct Stuck: Error {}

    /// A HealthKit query that never answers: only the deadline ends it.
    private final class Hanging: @unchecked Sendable {
        private let lock = NSLock()
        private var deadline: (@Sendable () -> Void)?
        private(set) var stops = 0

        var schedule: BoundedCall.Scheduler {
            { _, work in self.lock.withLock { self.deadline = work } }
        }

        var armed: Bool { lock.withLock { deadline != nil } }

        func expire() {
            let work = lock.withLock { deadline }
            work?()
        }

        func read() async throws -> [(String, Any)]? {
            let _: Int = try await BoundedCall.run(timeout: .seconds(10), schedule: schedule) { _ in
                { self.lock.withLock { self.stops += 1 } }
            }
            return nil
        }
    }

    func testATypeWhoseQueryDoesNotAnswerFailsAloneAndTheOthersGoAhead() async {
        let hanging = Hanging()
        let failures = Recorder<HealthDataType>()
        let task = Task {
            Unchecked(value: await HealthKitManager.gather([.steps, .heartRate, .weight]) { type -> [(String, Any)]? in
                switch type {
                case .heartRate: return try await hanging.read()
                case .weight: throw Stuck()
                default: return [("steps", [["count": 12]])]
                }
            } failed: { type, _ in
                failures.add(type)
            })
        }
        let armed = await settle { hanging.armed }
        XCTAssertTrue(armed)
        hanging.expire()

        let fragments = await task.value.value
        XCTAssertEqual(Set(fragments.keys), [.steps])
        XCTAssertEqual(Set(failures.items), [.heartRate, .weight])
        XCTAssertEqual(hanging.stops, 1, "the query that ran out of time is stopped")
        let payload = HealthKitManager.merge(fragments.values)
        XCTAssertEqual((payload["steps"] as? [[String: Int]])?.first?["count"], 12)
    }

    func testATypeWithNothingToSendIsNotAFailure() async {
        let failures = Recorder<HealthDataType>()
        let fragments = await HealthKitManager.gather([.steps, .weight]) { type -> [(String, Any)]? in
            type == .steps ? nil : [("weight", [["kilograms": 70.0]])]
        } failed: { type, _ in
            failures.add(type)
        }
        XCTAssertEqual(Set(fragments.keys), [.weight])
        XCTAssertTrue(failures.items.isEmpty)
    }

    // MARK: - Sample types HealthKit may not read

    private let notAsked = HKError(.errorAuthorizationNotDetermined)

    func testOnlyARefusalForTheTypeItselfCountsAsUnanswered() {
        XCTAssertTrue(HealthKitManager.isUnanswered(HKError(.errorAuthorizationNotDetermined)))
        XCTAssertTrue(HealthKitManager.isUnanswered(HKError(.errorAuthorizationDenied)))
        XCTAssertFalse(HealthKitManager.isUnanswered(HKError(.errorDatabaseInaccessible)))
        XCTAssertFalse(HealthKitManager.isUnanswered(BoundedCall.TimedOut()))
    }

    func testADistanceNeverAskedForIsLeftOutAndTheOthersAreRead() async throws {
        let read = try await HealthKitManager.eachAnswered(HealthDataType.distanceIdentifiers) { identifier -> [String] in
            guard identifier == .distanceWalkingRunning || identifier == .distanceCycling else { throw self.notAsked }
            return [identifier.rawValue]
        }
        XCTAssertEqual(read.flatMap { $0 }, [HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue, HKQuantityTypeIdentifier.distanceCycling.rawValue])
    }

    func testATypeWithNoSampleTypeToReadStillFails() async {
        do {
            _ = try await HealthKitManager.eachAnswered([1, 2]) { _ -> Int in throw self.notAsked }
            XCTFail("nothing was read, so the type fails as before")
        } catch {
            XCTAssertEqual((error as? HKError)?.code, .errorAuthorizationNotDetermined)
        }
    }

    func testAnyOtherErrorStillFailsTheType() async {
        do {
            _ = try await HealthKitManager.eachAnswered([1, 2]) { item -> Int in
                if item == 2 { throw BoundedCall.TimedOut() }
                return item
            }
            XCTFail("a timeout is not a refusal")
        } catch {
            XCTAssertTrue(error is BoundedCall.TimedOut)
        }
    }

    func testTheHealthTabAsksOnceForTypesItHasNotAskedFor() {
        let distance = Set(HealthDataType.distance.hkSampleTypes.map(\.identifier))
        let walking = [HKQuantityType(.distanceWalkingRunning).identifier]
        XCTAssertTrue(HealthKitManager.asksOnce(.shouldRequest, readTypes: distance, asked: []))
        XCTAssertTrue(HealthKitManager.asksOnce(.shouldRequest, readTypes: distance, asked: Set(walking)))
        XCTAssertFalse(HealthKitManager.asksOnce(.shouldRequest, readTypes: distance, asked: distance), "asked once already")
        XCTAssertFalse(HealthKitManager.asksOnce(.unnecessary, readTypes: distance, asked: []), "nothing to ask")
        XCTAssertFalse(HealthKitManager.asksOnce(nil, readTypes: distance, asked: []))
        XCTAssertFalse(HealthKitManager.asksOnce(.shouldRequest, readTypes: [], asked: []))
    }

    func testAReadInWhichNoTypeAnsweredIsTellableFromOneThatFoundNothing() async {
        let silent = await HealthKitManager.gatherReporting([.steps, .weight]) { _ -> [(String, Any)]? in
            throw Stuck()
        } failed: { _, _ in }
        XCTAssertTrue(silent.fragments.isEmpty)
        XCTAssertEqual(Set(silent.failed.keys), [.steps, .weight])
        XCTAssertTrue(silent.failed.values.allSatisfy { $0 is Stuck }, "each failure keeps its error, for the Logs tab")
        XCTAssertTrue(HealthKitManager.answeredNone([.steps, .weight], failed: Set(silent.failed.keys)))

        let nothingNew = await HealthKitManager.gatherReporting([.steps, .weight]) { _ -> [(String, Any)]? in
            nil
        } failed: { _, _ in }
        XCTAssertTrue(nothingNew.fragments.isEmpty)
        XCTAssertTrue(nothingNew.failed.isEmpty)
        XCTAssertFalse(HealthKitManager.answeredNone([.steps, .weight], failed: Set(nothingNew.failed.keys)))

        XCTAssertFalse(HealthKitManager.answeredNone([.steps, .weight], failed: [.weight]), "one type answered")
        XCTAssertFalse(HealthKitManager.answeredNone([], failed: []), "nothing to read is not a failure")
        XCTAssertEqual(
            HealthKitManager.NoTypeAnswered().localizedDescription,
            "Apple Health did not answer for any data type; the next sync tries again"
        )
    }

    // MARK: - Added samples

    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func added(_ id: Int, hours start: Double, _ end: Double? = nil) -> AddedSample {
        AddedSample(
            uuid: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", id))!,
            start: base.addingTimeInterval(start * 3600),
            end: base.addingTimeInterval((end ?? start) * 3600)
        )
    }

    func testAPageNeverHoldsMoreThanOnePayloadCarries() {
        XCTAssertEqual(IncrementalRead.pageBudget(for: .heartRate), 1000)
        XCTAssertEqual(IncrementalRead.pageBudget(for: .distance), 200)
        // The first week takes nine tenths of the cap; the page gets the tenth left.
        XCTAssertEqual(IncrementalRead.pageBudget(for: .heartRate, catchingUp: true), 100)
        // The budget goes round the sample types, one further every minute.
        XCTAssertEqual(IncrementalRead.rotated(["walk", "cycle", "swim"], by: 4), ["cycle", "swim", "walk"])
        XCTAssertEqual(IncrementalRead.rotated(["walk"], by: -3), ["walk"])
    }

    func testAddedSamplesAreReadInSpansSoABackdatedOneDoesNotStretchTheRead() {
        let samples = [added(1, hours: -8760), added(2, hours: -2), added(3, hours: -1), added(4, hours: -20)]
        XCTAssertEqual(IncrementalRead.spans(of: samples, gap: 86_400, maxCount: 24), [
            DateInterval(start: base.addingTimeInterval(-8760 * 3600), end: base.addingTimeInterval(-8760 * 3600)),
            DateInterval(start: base.addingTimeInterval(-20 * 3600), end: base.addingTimeInterval(-3600))
        ])
        // Past the most spans, the closest ones are joined first: an hour apart makes three
        // spans, of which the two closest become one.
        XCTAssertEqual(IncrementalRead.spans(of: samples, gap: 1800, maxCount: 24).count, 4)
        XCTAssertEqual(IncrementalRead.spans(of: samples, gap: 3600, maxCount: 2).count, 2)
        XCTAssertEqual(
            IncrementalRead.spans(of: samples, gap: 3600, maxCount: 2).last,
            DateInterval(start: base.addingTimeInterval(-20 * 3600), end: base.addingTimeInterval(-3600))
        )
        XCTAssertTrue(IncrementalRead.spans(of: [], gap: 3600, maxCount: 2).isEmpty)
    }

    func testOnlyRecordsOfAddedSamplesAreSent() throws {
        let new = added(1, hours: 0)
        let old = added(2, hours: 0)
        // A reading found through its correlation, whose systolic sample went out before.
        let kept = try XCTUnwrap(IncrementalRead.records(
            [("blood_pressure", [["uuid": new.uuid.uuidString], ["uuid": old.uuid.uuidString]] as [[String: Any]]),
             ("nutrition", [["uuid": old.uuid.uuidString]] as [[String: Any]])],
            withUuidIn: [new.uuid]
        ))
        XCTAssertEqual(kept.map(\.0), ["blood_pressure"])
        XCTAssertEqual((kept.first?.1 as? [[String: Any]])?.count, 1)
        XCTAssertNil(IncrementalRead.records([("steps", [["uuid": old.uuid.uuidString]] as [[String: Any]])], withUuidIn: [new.uuid]))
    }

    func testAddedSamplesTheTimeReadCoversAreNotReadTwice() {
        let samples = [added(1, hours: -200), added(2, hours: -10), added(3, hours: 5)]
        let now = base

        XCTAssertEqual(IncrementalRead.byUuid(samples, timeReadFrom: nil, now: now), samples)
        // From -24 h on the time read reaches everything up to now; the future one it never does.
        XCTAssertEqual(
            IncrementalRead.byUuid(samples, timeReadFrom: base.addingTimeInterval(-24 * 3600), now: now).map(\.uuid),
            [samples[0].uuid, samples[2].uuid]
        )
        let plan = IncrementalRead.plan(cursor: base.addingTimeInterval(-24 * 3600), firstRead: nil, added: samples, now: now)
        XCTAssertEqual(plan.timeReadStart, base.addingTimeInterval(-24 * 3600))
        XCTAssertEqual(plan.byUuid.map(\.uuid), [samples[0].uuid, samples[2].uuid])
        XCTAssertEqual(SyncLimits.timeReadStart(cursor: nil, firstRead: nil), nil)
        XCTAssertEqual(SyncLimits.timeReadStart(cursor: base, firstRead: base.addingTimeInterval(-60)), base.addingTimeInterval(-60))
    }

    func testSessionWindowsSurroundEachNightWithoutJoiningNights() {
        // Two stages of one night and one stage of a night a year earlier.
        let windows = IncrementalRead.sessionWindows(
            for: [added(1, hours: 1, 2), added(2, hours: 2.5, 4), added(3, hours: -8760, -8759)],
            gap: 3600, padding: 86_400
        )
        XCTAssertEqual(windows, [
            DateInterval(start: base.addingTimeInterval(-8760 * 3600 - 86_400), end: base.addingTimeInterval(-8759 * 3600 + 86_400)),
            DateInterval(start: base.addingTimeInterval(3600 - 86_400), end: base.addingTimeInterval(4 * 3600 + 86_400))
        ])
        // A stage every 20 hours for a week is seven groups, however the padding overlaps.
        let spread = (0..<7).map { added($0, hours: Double($0) * 20) }
        XCTAssertEqual(IncrementalRead.sessionWindows(for: spread, gap: 3600, padding: 86_400).count, 7)
    }

    func testOnlySessionsAndPeriodsHoldingAnAddedSampleAreSent() {
        let new = added(7, hours: 3)
        let stage: (Int) -> [String: Any] = { ["uuid": UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))!.uuidString] }
        let sessions: [[String: Any]] = [
            ["uuid": "night-a", "stages": [stage(5), stage(6)]],
            ["uuid": "night-b", "stages": [stage(6), stage(7)]]
        ]
        XCTAssertEqual(IncrementalRead.sessions(sessions, holding: [new.uuid]).map { $0["uuid"] as? String }, ["night-b"])

        let periods: [[String: Any]] = [
            ["start_time": base.iso8601String, "end_time": base.addingTimeInterval(2 * 3600).iso8601String],
            ["start_time": base.addingTimeInterval(2.5 * 3600).iso8601String, "end_time": base.addingTimeInterval(9 * 3600).iso8601String]
        ]
        XCTAssertEqual(IncrementalRead.periods(periods, holding: [new]).count, 1)
        // A flow day at the very end of a period, with a fraction of a second the period's
        // whole-second end has lost.
        let lastDay = AddedSample(uuid: UUID(), start: base.addingTimeInterval(9 * 3600 + 0.4), end: base.addingTimeInterval(9 * 3600 + 0.4))
        XCTAssertEqual(IncrementalRead.periods(periods, holding: [lastDay]).count, 1)
        XCTAssertEqual(IncrementalRead.periods(periods, holding: [new]).first?["end_time"] as? String, base.addingTimeInterval(9 * 3600).iso8601String)
    }

    func testTheTimeReadAndTheUuidReadSendEachRecordOnce() throws {
        let merged = try XCTUnwrap(IncrementalRead.merge(
            [("weight", [["uuid": "a", "kilograms": 70.0], ["uuid": "b", "kilograms": 71.0]] as [[String: Any]])],
            [("weight", [["uuid": "b", "kilograms": 71.0], ["uuid": "c", "kilograms": 72.0]] as [[String: Any]]),
             ("menstruation_period", [["start_time": "x", "end_time": "y"], ["start_time": "x", "end_time": "y"]] as [[String: Any]])]
        ))
        let byKey = Dictionary(uniqueKeysWithValues: merged.map { ($0.0, ($0.1 as? [[String: Any]])?.count ?? 0) })
        XCTAssertEqual(byKey, ["weight": 3, "menstruation_period": 1])
        XCTAssertNil(IncrementalRead.merge(nil, nil))
    }

    func testMqttGetsATypeOnlyWhenItsNewestSampleIsInTheRead() {
        let today = base
        let lastYear = base.addingTimeInterval(-365 * 86_400)
        // A weight entered for last year, while HealthKit holds one from today.
        let now = base.addingTimeInterval(60)
        XCTAssertFalse(IncrementalRead.holdsNewest(behind: false, timeReadReachedNow: false, byUuidStarts: [lastYear], newestInStore: today, now: now))
        XCTAssertTrue(IncrementalRead.holdsNewest(behind: false, timeReadReachedNow: false, byUuidStarts: [lastYear, today], newestInStore: today, now: now))
        XCTAssertTrue(IncrementalRead.holdsNewest(behind: false, timeReadReachedNow: true, byUuidStarts: [], newestInStore: today, now: now))
        XCTAssertFalse(IncrementalRead.holdsNewest(behind: true, timeReadReachedNow: true, byUuidStarts: [today], newestInStore: today, now: now))
        // A weight dated next year is no current value.
        let nextYear = base.addingTimeInterval(365 * 86_400)
        XCTAssertFalse(IncrementalRead.holdsNewest(behind: false, timeReadReachedNow: false, byUuidStarts: [nextYear], newestInStore: today, now: now))
        // A probe that failed says nothing is known to be newest.
        XCTAssertFalse(IncrementalRead.holdsNewest(behind: false, timeReadReachedNow: false, byUuidStarts: [today], newestInStore: .distantFuture, now: now))
    }

    // MARK: - Late, back-dated nights

    /// Sleep as HealthKit answers a query by start date: the samples that start in
    /// `[start, end)`, oldest first, at most `limit`.
    private struct SleepStore {
        var samples: [SleepStageSample] = []

        func read(_ start: Date, _ end: Date, _ limit: Int) -> [SleepStageSample] {
            Array(samples
                .filter { $0.start >= start && $0.start < end }
                .sorted { ($0.start, $0.uuid ?? "") < ($1.start, $1.uuid ?? "") }
                .prefix(limit))
        }
    }

    /// The night that starts `day` days after `base`, 8 hours long, as `count` stages after
    /// each other from `source`, after one in_bed for the whole night when `inBed` is set.
    private func night(_ day: Int, stages count: Int, source: String, inBed: Bool = false) -> [SleepStageSample] {
        let start = base.addingTimeInterval(Double(day) * 86_400)
        let length = 8 * 3600 / Double(count)
        let kinds = ["light", "deep", "light", "rem", "awake"]
        var samples = (0..<count).map { index in
            SleepStageSample(
                stage: kinds[index % kinds.count],
                start: start.addingTimeInterval(Double(index) * length),
                end: start.addingTimeInterval(Double(index + 1) * length),
                uuid: UUID().uuidString,
                source: source
            )
        }
        if inBed {
            samples.append(SleepStageSample(stage: "in_bed", start: start, end: start.addingTimeInterval(8 * 3600), uuid: UUID().uuidString, source: source))
        }
        return samples
    }

    private func addedSamples(_ samples: [SleepStageSample]) -> [AddedSample] {
        samples.map { AddedSample(uuid: UUID(uuidString: $0.uuid!)!, start: $0.start, end: $0.end) }
    }

    /// What the incremental sync sends for added sleep stages, as `readAdded` reads them.
    private func sleepSent(for added: [AddedSample], from store: SleepStore, pages: Recorder<Int>? = nil) async throws -> [[String: Any]] {
        var sent: [(String, Any)]?
        for window in IncrementalRead.sessionWindows(for: added, gap: SleepSessionBuilder.sessionGap, padding: BackfillPlan.sleepPadding) {
            var reads = 0
            let stages = try await IncrementalRead.readWhole(
                from: window.start, to: window.end, pageSize: 2000, maxPages: 10,
                startOf: \SleepStageSample.start, idOf: { UUID(uuidString: $0.uuid!)! }, keep: { $0 },
                read: { start, end, limit in
                    reads += 1
                    return store.read(start, end, limit)
                }
            )
            pages?.add(reads)
            let holding = IncrementalRead.sessions(SleepSessionBuilder.sessions(from: stages), holding: Set(added.map(\.uuid)))
            if !holding.isEmpty { sent = IncrementalRead.merge(sent, [("sleep", holding)]) }
        }
        return sent?.first { $0.0 == "sleep" }?.1 as? [[String: Any]] ?? []
    }

    /// TAG Heuer writes a night to Apple Health hours after it ended, sometimes several at
    /// once, back-dated to when they were slept. Next to an app that writes a stage every 30
    /// seconds, the window around one night holds three nights and more than 2000 samples,
    /// where the single read of 2000 failed the type at every sync. Read in pages, each added
    /// night goes out whole, once, under the uuid of its first stage.
    func testNightsWrittenLateAndBackDatedGoOutWholePastOneReadsLimit() async throws {
        var store = SleepStore()
        var nights: [Int: [SleepStageSample]] = [:]
        for day in -6 ... -1 {
            nights[day] = night(day, stages: 960, source: "Epochs")
        }
        for day in -6 ... -4 {
            nights[day]! += night(day, stages: 30, source: "TAG Heuer", inBed: true)
        }
        // Synced before. Then, the morning after night -1, TAG Heuer writes three nights at once.
        store.samples = nights.values.flatMap { $0 }
        var written: [SleepStageSample] = []
        for day in -3 ... -1 {
            let tag = night(day, stages: 30, source: "TAG Heuer", inBed: true)
            nights[day]! += tag
            written += tag
        }
        store.samples += written
        let added = addedSamples(written)
        let now = base.addingTimeInterval(-86_400 + 8 * 3600 + 5 * 3600)

        // Without a catch-up cursor all of them go by uuid, none by time.
        XCTAssertEqual(IncrementalRead.plan(cursor: nil, firstRead: nil, added: added, now: now).byUuid.count, 93)
        let windows = IncrementalRead.sessionWindows(for: added, gap: SleepSessionBuilder.sessionGap, padding: BackfillPlan.sleepPadding)
        XCTAssertEqual(windows.count, 3, "one window per night, not one over all three")
        XCTAssertTrue(windows.contains { store.read($0.start, $0.end, 2000).count == 2000 }, "one read of 2000 would cut a window")

        let pages = Recorder<Int>()
        let sent = try await sleepSent(for: added, from: store, pages: pages)
        XCTAssertTrue(pages.items.contains { $0 > 1 }, "a window was read in more than one page")
        XCTAssertEqual(sent.count, 3, "the three added nights, not their neighbours")
        for day in -3 ... -1 {
            let whole = try XCTUnwrap(nights[day])
            let session = try XCTUnwrap(sent.first { $0["uuid"] as? String == SleepSessionBuilder.sessionUuid(for: whole) }, "night \(day)")
            XCTAssertEqual((session["stages"] as? [[String: Any]])?.count, whole.count, "night \(day) whole")
        }
    }

    /// A night that gains a stage later, as TAG Heuer adds the end of a night it wrote before,
    /// goes out again whole under the same uuid, so a receiver replaces the night.
    func testANightThatGainsALateStageGoesOutAgainUnderItsOwnUuid() async throws {
        let first = night(-1, stages: 20, source: "TAG Heuer", inBed: true)
        let end = base.addingTimeInterval(-86_400 + 8 * 3600)
        let late = SleepStageSample(stage: "awake", start: end, end: end.addingTimeInterval(600), uuid: UUID().uuidString, source: "TAG Heuer")
        let store = SleepStore(samples: first + [late])

        let sent = try await sleepSent(for: addedSamples([late]), from: store)
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent.first?["uuid"] as? String, SleepSessionBuilder.sessionUuid(for: first))
        XCTAssertEqual((sent.first?["stages"] as? [[String: Any]])?.count, 22)
    }

    func testAWindowIsReadInPagesWithoutSkippingOrRepeatingASample() async throws {
        let moments = [0.0, 1, 1, 1, 2].map { base.addingTimeInterval($0) }
        let samples = moments.enumerated().map { added($0.offset, hours: $0.element.timeIntervalSince(base) / 3600) }
        var starts: [Date] = []
        let read = try await IncrementalRead.readWhole(
            from: base, to: base.addingTimeInterval(10), pageSize: 4, maxPages: 5,
            startOf: \AddedSample.start, idOf: \.uuid, keep: { $0 },
            read: { start, end, limit in
                starts.append(start)
                return Array(samples.filter { $0.start >= start && $0.start < end }.prefix(limit))
            }
        )
        XCTAssertEqual(read, samples, "the three that share a moment across the page end are each kept once")
        XCTAssertEqual(starts, [base, moments[1], moments[4]])

        // Exactly a page: one more query says there is nothing after it.
        let page = try await IncrementalRead.readWhole(
            from: base, to: base.addingTimeInterval(10), pageSize: 5, maxPages: 5,
            startOf: \AddedSample.start, idOf: \.uuid, keep: { $0 },
            read: { start, end, limit in Array(samples.filter { $0.start >= start && $0.start < end }.prefix(limit)) }
        )
        XCTAssertEqual(page.count, 5)
    }

    func testAWindowPastItsPagesFailsTheTypeInsteadOfCuttingANight() async {
        let crowded = (0..<10).map { added($0, hours: Double($0) / 3600) }
        let sameMoment = (0..<4).map { added($0, hours: 0) }
        for (samples, maxPages) in [(crowded, 3), (sameMoment, 5)] {
            do {
                _ = try await IncrementalRead.readWhole(
                    from: base, to: base.addingTimeInterval(3600), pageSize: 3, maxPages: maxPages,
                    startOf: \AddedSample.start, idOf: \.uuid, keep: { $0 },
                    read: { start, end, limit in Array(samples.filter { $0.start >= start && $0.start < end }.prefix(limit)) }
                )
                XCTFail("a window it cannot read whole is not sent cut")
            } catch {
                XCTAssertTrue(error is SessionReadTooLarge)
            }
        }
    }

    // MARK: - A type that keeps failing

    func testATypeThatKeepsFailingGetsARowOnItsSecondFailureAndThenOnceADay() {
        var failures = TypeReadFailures()
        let timedOut = TypeReadReason.timedOut.rawValue
        var now = base

        XCTAssertTrue(failures.record(succeeded: [.steps], failed: [.sleep: timedOut], now: now).isEmpty, "one failure the next sync may make good")
        now += 600
        XCTAssertEqual(failures.record(succeeded: [.steps], failed: [.sleep: timedOut], now: now), [.sleep: timedOut])
        now += 600
        XCTAssertTrue(failures.record(succeeded: [], failed: [.sleep: timedOut], now: now).isEmpty, "not a row per sync")
        // A sync cut off, or one that did not read sleep, leaves the streak alone.
        XCTAssertTrue(failures.record(succeeded: [.steps], failed: [:], now: now).isEmpty)
        let tooMany = TypeReadReason.tooManySleepStages.rawValue
        XCTAssertEqual(failures.record(succeeded: [], failed: [.sleep: tooMany], now: now), [.sleep: tooMany], "a new reason")
        now += 86_400
        XCTAssertEqual(failures.record(succeeded: [], failed: [.sleep: tooMany], now: now), [.sleep: tooMany], "a day later")
        XCTAssertEqual(failures.record(succeeded: [], failed: [.sleep: tooMany], now: now - 3600), [.sleep: tooMany], "clock set back")

        // Read once, it starts over.
        XCTAssertTrue(failures.record(succeeded: [.sleep], failed: [:], now: now).isEmpty)
        XCTAssertTrue(failures.streaks.isEmpty)
        XCTAssertTrue(failures.record(succeeded: [], failed: [.sleep: timedOut], now: now).isEmpty)

        let stored = try? JSONDecoder().decode(TypeReadFailures.self, from: JSONEncoder().encode(failures))
        XCTAssertEqual(stored, failures)
    }

    func testTheRowSaysWhichTypeFailedAndWhyInWordsThatStayTheSame() {
        XCTAssertEqual(HealthKitManager.failureReason(BoundedCall.TimedOut(), of: .sleep), "timed out")
        XCTAssertEqual(HealthKitManager.failureReason(SessionReadTooLarge(), of: .sleep), "too many sleep stages in one window")
        XCTAssertEqual(HealthKitManager.failureReason(SessionReadTooLarge(), of: .menstruation), "too many flow days in one window")
        XCTAssertEqual(HealthKitManager.failureReason(HKError(.errorInvalidArgument), of: .sleep), "HealthKit error \(HKError.Code.errorInvalidArgument.rawValue)")
        XCTAssertEqual(HealthKitManager.failureReason(NSError(domain: "Other", code: 7), of: .sleep), "Other error 7")
        XCTAssertNotNil(HealthKitManager.failureDetail(HKError(.errorInvalidArgument)), "iOS's own words go in the details")
        XCTAssertNil(HealthKitManager.failureDetail(BoundedCall.TimedOut()))
        // No fault of the type: a sync cut off, the iPhone locked, or no access.
        XCTAssertNil(HealthKitManager.failureReason(CancellationError(), of: .sleep))
        XCTAssertNil(HealthKitManager.failureReason(HKError(.errorDatabaseInaccessible), of: .sleep))
        XCTAssertNil(HealthKitManager.failureReason(HKError(.errorAuthorizationNotDetermined), of: .sleep))

        let stored = AppDiagnostic.typeNotRead("SLEEP", reason: "timed out")
        XCTAssertEqual(stored, "SLEEP could not be read from Apple Health: timed out. The next sync tries again.")
        let sleep = String(localized: HealthDataType.sleep.displayName)
        let reason = String(localized: "timed out")
        XCTAssertEqual(AppDiagnostic.display(stored), String(localized: "\(sleep) could not be read from Apple Health: \(reason). The next sync tries again."))
        let code = String(localized: "HealthKit error \(5)")
        XCTAssertEqual(
            AppDiagnostic.display(AppDiagnostic.typeNotRead("SLEEP", reason: TypeReadReason.healthKit(5))),
            String(localized: "\(sleep) could not be read from Apple Health: \(code). The next sync tries again.")
        )
        XCTAssertEqual(WebhookLog(url: SyncStats.readFailureSource, success: false, errorMessage: stored, dataType: WebhookLog.readFailureDataType, logType: .healthConnect).syncKind, .readFailure)
    }

    func testAnAnchorSearchThatRanOutOfTimeIsKeptUntilTheAnchorIsSaved() {
        let name = "anchor-search-tests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        let prefs = PreferencesManager(defaults: UserDefaults(suiteName: name)!, secrets: InMemorySecretStore())
        let sleep = HKCategoryType(.sleepAnalysis)

        XCTAssertNil(prefs.loadAnchorSearch(for: .sleep, sampleType: sleep))
        prefs.saveAnchorSearch(HKQueryAnchor(fromValue: 5000), for: .sleep, sampleType: sleep)
        XCTAssertNotNil(prefs.loadAnchorSearch(for: .sleep, sampleType: sleep), "the next sync goes on from here")
        XCTAssertNil(prefs.loadAnchor(for: .sleep, sampleType: sleep), "a position in the history is no anchor")

        prefs.saveAnchor(HKQueryAnchor(fromValue: 9000), for: .sleep, sampleType: sleep)
        XCTAssertNil(prefs.loadAnchorSearch(for: .sleep, sampleType: sleep))

        prefs.saveAnchorSearch(HKQueryAnchor(fromValue: 5000), for: .sleep, sampleType: sleep)
        prefs.clearAllAnchors()
        XCTAssertNil(prefs.loadAnchorSearch(for: .sleep, sampleType: sleep))

        let rows = prefs.updateTypeReadFailures { $0.record(succeeded: [], failed: [.sleep: "timed out"], now: base) }
        XCTAssertTrue(rows.isEmpty)
        XCTAssertEqual(prefs.updateTypeReadFailures { $0.record(succeeded: [], failed: [.sleep: "timed out"], now: base) }, [.sleep: "timed out"], "the streak is kept between syncs")
    }

    // MARK: - Sync Now and MQTT

    func testAWeekPastTheCapIsReadFromItsNewestEnd() {
        let week = (0..<3000).map { base.addingTimeInterval(TimeInterval($0 * 200)) }
        let newestFirst = Array(week.reversed().prefix(1000))
        let start = SyncLimits.tailStart(probedStartDates: newestFirst, limit: 1000)
        // The newest 900, a tenth of the cap left for what shares the boundary.
        XCTAssertEqual(start, week[2100])
        XCTAssertEqual(week.filter { $0 >= start! }.count, 900)
        XCTAssertNil(SyncLimits.tailStart(probedStartDates: Array(week.prefix(899)), limit: 1000), "fits whole")
    }

    func testMqttGetsTheNewestRecordsOfACappedTypeAndNothingOfAFailedOne() {
        let read: [String: Any] = [
            "heart_rate": [["bpm": 60, "time": "days ago"]],
            "weight": [["kilograms": 70.0]],
            "steps": [["count": 10]]
        ]
        let payload = HealthKitManager.newest(
            in: read,
            types: [.heartRate, .weight, .steps],
            reads: [.heartRate: .tail([("heart_rate", [["bpm": 72, "time": "now"]])]), .weight: .whole]
        )
        XCTAssertEqual((payload["heart_rate"] as? [[String: Any]])?.first?["bpm"] as? Int, 72)
        XCTAssertNotNil(payload["weight"])
        XCTAssertNil(payload["steps"], "a type whose probe failed keeps the sensor's value")
    }
}

/// Collects values from any thread.
final class Recorder<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Value] = []

    var items: [Value] { lock.withLock { values } }

    func add(_ value: Value) { lock.withLock { values.append(value) } }
}
