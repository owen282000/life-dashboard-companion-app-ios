import XCTest
import HealthKit
@testable import LifeDashboardCompanion

/// Every key the app puts in a payload must be one the Life Dashboard Protocol declares.
/// `docs/webhook-schema.json` is the protocol's schema at a release, copied unchanged (CI checks
/// it against the URL in its `$id`), and this test reads it from the test bundle. The payloads
/// are built by the app's own mapping code from HealthKit samples, then serialized the way they
/// are sent, so a field added to the app fails here until the protocol has it.
///
/// A payload change starts in the protocol: a new key there is a minor release. Copy the new
/// schema over `docs/webhook-schema.json`, and this test passes again.
final class ProtocolSchemaTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_767_254_400)  // 2026-01-01T08:00:00Z

    private func schema() throws -> SchemaKeys {
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "webhook-schema", withExtension: "json"),
            "docs/webhook-schema.json is not in the test bundle"
        )
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return SchemaKeys(root: root)
    }

    /// The payload as a receiver gets it: through PayloadJSON and back.
    private func sent(_ payload: [String: Any]) throws -> [String: Any] {
        let body = try XCTUnwrap(PayloadBody.encode(payload), "the payload does not serialize")
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func assertFollowsTheProtocol(_ payload: [String: Any], file: StaticString = #filePath, line: UInt = #line) throws {
        for problem in try schema().problems(in: payload) {
            XCTFail(problem, file: file, line: line)
        }
    }

    // MARK: - The schema

    func testTheSchemaIsAReleaseOfTheProtocol() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "webhook-schema", withExtension: "json"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let id = try XCTUnwrap(root["$id"] as? String)
        XCTAssertTrue(id.hasPrefix("https://raw.githubusercontent.com/owen282000/life-dashboard-protocol/"), id)
        XCTAssertTrue(id.hasSuffix("/schema/payload.schema.json"), id)
    }

    /// The checker itself: an undeclared key anywhere, a missing required field and a value of
    /// the wrong type are each named by their path.
    func testTheCheckerNamesWhatTheProtocolLacks() throws {
        let problems = try schema().problems(in: [
            "timestamp": "2026-01-01T08:00:00Z",
            "app_version": "1.0.0",
            "source": "healthkit_ios",
            "foo": 1,
            "walking_speed": [["meters_per_second": 1.2, "start_time": "x", "end_time": "x", "foo": 1]],
            "sleep": [["session_end_time": "x", "duration_seconds": 60, "stages": [["stage": "rem", "start_time": "x", "end_time": "x", "foo": 1]]]],
            "steps": [["bucket_start": "x", "bucket_end": "x", "sample_count": 1, "total": 3, "foo": 1]],
            "_resolutions": ["steps": "5m"],
            "writeback": ["answer": "signed", "foo": 1],
            "weight": [["time": "x"]],
            "heart_rate": [["bpm": "71", "time": "x"]]
        ])
        let expected = [
            "foo is not in the Life Dashboard Protocol schema; add it to the protocol first",
            "walking_speed[].foo is not in the Life Dashboard Protocol schema; add it to the protocol first",
            "sleep[].stages[].foo is not in the Life Dashboard Protocol schema; add it to the protocol first",
            "steps[].foo is not in the Life Dashboard Protocol schema; add it to the protocol first",
            "writeback.foo is not in the Life Dashboard Protocol schema; add it to the protocol first",
            "weight[] lacks kilograms, which the Life Dashboard Protocol requires",
            "heart_rate[].bpm is a string, the Life Dashboard Protocol says integer"
        ]
        XCTAssertEqual(Set(problems), Set(expected), problems.joined(separator: "\n"))
    }

    // MARK: - Health payloads

    /// Every type the app can send, read from samples of every HealthKit type it reads, plus
    /// the records built from several samples, under the keys the sync sends them with.
    private func everyRecord() throws -> [String: [[String: Any]]] {
        var records: [String: [[String: Any]]] = [:]
        for type in HealthDataType.available {
            for sampleType in type.hkSampleTypes {
                for sample in try samples(of: sampleType) {
                    guard let fields = HealthRecordMapping.fields(of: type, sample) else { continue }
                    records[type.countedPayloadKey, default: []].append(HealthRecordMapping.record(fields, from: sample))
                }
            }
        }

        let sleep = try samples(of: HKCategoryType(.sleepAnalysis)).compactMap { $0 as? HKCategorySample }
        records["sleep"] = SleepSessionBuilder.sessions(from: sleep.compactMap(HealthRecordMapping.sleepStage))

        // HealthKit builds a workout in a test only through deprecated API, so the record is
        // made from the fields a workout gives, with every optional one present.
        let anySample = try XCTUnwrap(try samples(of: HKQuantityType(.stepCount)).first)
        records["exercise"] = [HealthRecordMapping.record(HealthRecordMapping.exerciseFields(
            type: HKWorkoutActivityType.running.name, start: start, end: start.addingTimeInterval(1800),
            active: 1500, kcal: 250, meters: 5000, sending: Set(HealthDataType.allCases)
        ), from: anySample)]

        let systolic = quantity(.bloodPressureSystolic, HKQuantity(unit: .millimeterOfMercury(), doubleValue: 120))
        let diastolic = quantity(.bloodPressureDiastolic, HKQuantity(unit: .millimeterOfMercury(), doubleValue: 80))
        let reading = HKCorrelation(
            type: HKCorrelationType(.bloodPressure), start: start, end: start.addingTimeInterval(600), objects: [systolic, diastolic]
        )
        records["blood_pressure"] = HealthRecordMapping.bloodPressureRecords(
            correlations: [reading], systolic: [systolic], diastolic: [diastolic], start: start, end: start.addingTimeInterval(60)
        )

        let nutrients = (HealthRecordMapping.mainNutrients + HealthRecordMapping.foodOnlyNutrients).map {
            quantity($0.identifier, HKQuantity(unit: $0.unit, doubleValue: 1))
        }
        let food = HKCorrelation(
            type: HKCorrelationType(.food), start: start, end: start.addingTimeInterval(600), objects: Set(nutrients),
            metadata: [HKMetadataKeyFoodType: "Porridge"]
        )
        records["nutrition"] = HealthRecordMapping.nutritionRecords(
            correlations: [food], samples: [], start: start, end: start.addingTimeInterval(60)
        )

        let flow = try samples(of: HKCategoryType(.menstrualFlow)).filter {
            ($0 as? HKCategorySample).flatMap(HealthRecordMapping.menstrualFlow) != nil
        }
        records["menstruation_period"] = MenstruationPeriodBuilder.periods(from: flow.map {
            FlowSample(start: $0.startDate, end: $0.endDate, uuid: $0.uuid.uuidString, source: $0.sourceRevision.source.name)
        })

        let summary = HKActivitySummary()
        summary.activeEnergyBurned = HKQuantity(unit: .kilocalorie(), doubleValue: 388)
        summary.activeEnergyBurnedGoal = HKQuantity(unit: .kilocalorie(), doubleValue: 450)
        summary.appleExerciseTime = HKQuantity(unit: .minute(), doubleValue: 41)
        summary.exerciseTimeGoal = HKQuantity(unit: .minute(), doubleValue: 30)
        summary.appleStandHours = HKQuantity(unit: .count(), doubleValue: 11)
        summary.standHoursGoal = HKQuantity(unit: .count(), doubleValue: 12)
        // Every field a day can have at once, which no real day has: Move in both units, paused.
        let everyField = ActivityRingDay(
            date: "2026-01-02", moveKcal: 300, moveGoalKcal: 450, moveMinutes: 30, moveGoalMinutes: 45,
            exerciseMinutes: 20, exerciseGoalMinutes: 30, standHours: 8, standGoalHours: 12, paused: true
        )
        records[ActivityRings.payloadKey] = ActivityRings.records([ActivityRings.day(summary, date: "2026-01-01"), everyField])

        return records
    }

    /// A sync's payload with every record type, deletions and daily totals.
    private func healthPayload() throws -> [String: Any] {
        var payload = PayloadBody.envelope(appVersion: "1.15.0")
        for (key, records) in try everyRecord() {
            payload[key] = records
        }
        payload.merge(DeletionTracking.payloadFields(DeletionSummary(
            deleted: [DeletedRecord(type: "steps", uuid: UUID().uuidString)], unavailableTypes: ["sleep"]
        ))) { current, _ in current }
        var sums: [HKQuantityTypeIdentifier: [String: Double]?] = [:]
        for metric in DailyTotals.metrics {
            for identifier in metric.identifiers { sums[identifier] = ["2026-01-01": 100] }
        }
        payload[DailyTotals.payloadKey] = DailyTotals.entries(days: ["2026-01-01"], sums: sums)
        return payload
    }

    func testEveryTypeTheAppSendsIsBuiltHere() throws {
        let records = try everyRecord()
        for type in HealthDataType.available {
            XCTAssertFalse(records[type.countedPayloadKey]?.isEmpty ?? true, "no \(type.countedPayloadKey) record was built; give \(type) a fixture")
        }
        XCTAssertFalse(records["menstruation_period"]?.isEmpty ?? true)
        let stages = (records["sleep"] ?? []).flatMap { $0["stages"] as? [[String: Any]] ?? [] }
        XCTAssertEqual(Set(stages.compactMap { $0["stage"] as? String }), ["in_bed", "sleeping", "awake", "light", "deep", "rem"])
        let payload = try healthPayload()
        XCTAssertNotNil(payload["deleted_records"])
        XCTAssertNotNil(payload["deletions_unavailable"])
        XCTAssertEqual((payload[DailyTotals.payloadKey] as? [[String: Any]])?.first?.count, DailyTotals.metrics.count + 1)
    }

    /// Body mass index and waist circumference came with version 1.1 of the protocol, both iOS
    /// only and instant, and the mapping sends them with the field 1.1 declares.
    func testTheBodyMeasurementsOfProtocol11GoOutAsItDeclares() throws {
        let properties = try XCTUnwrap(try schema().root["properties"] as? [String: Any])
        let records = try everyRecord()
        let expected = ["body_mass_index": "kilograms_per_square_meter", "waist_circumference": "meters"]
        for (key, field) in expected {
            XCTAssertNotNil(properties[key], "\(key) is not in the schema; copy the protocol's 1.1.0 schema or later")
            let record = try XCTUnwrap(records[key]?.first, "no \(key) record")
            XCTAssertEqual(Set(record.keys), [field, "time", "uuid", "source"], key)
            var payload = PayloadBody.envelope(appVersion: "1.16.0")
            payload[key] = [record]
            let sentPayload = try sent(payload)
            let sentRecord = try XCTUnwrap((sentPayload[key] as? [[String: Any]])?.first)
            XCTAssertNotNil(sentRecord[field] as? NSNumber, key)
            try assertFollowsTheProtocol(sentPayload)
        }
    }

    func testAHealthPayloadHasOnlyKeysTheProtocolDeclares() throws {
        try assertFollowsTheProtocol(try sent(try healthPayload()))
    }

    func testBucketedSeriesHaveOnlyKeysTheProtocolDeclares() throws {
        let raw = try everyRecord()
        let types = ResolutionFamily.configurableTypes
        var payload = PayloadBody.envelope(appVersion: "1.15.0")
        for type in types {
            payload[type.countedPayloadKey] = raw[type.countedPayloadKey]
        }
        let resolved = ResolutionApplier.apply(
            to: payload,
            resolutions: Dictionary(uniqueKeysWithValues: types.map { ($0, SeriesResolution.fiveMinutes) }),
            now: start.addingTimeInterval(86_400),
            completeTypes: Set(types.filter { ResolutionFamily.of($0) == .accumulated })
        )
        XCTAssertEqual(resolved.bucketCount, types.count, "every series is bucketed")
        XCTAssertNotNil(resolved.payload[ResolutionPayload.resolutionsKey])
        try assertFollowsTheProtocol(try sent(resolved.payload))
    }

    /// Samples held for a window and sent as records again, once a type is set back to raw.
    func testRecordsSentBackFromTheCarryHaveOnlyKeysTheProtocolDeclares() throws {
        let types = ResolutionFamily.configurableTypes
        let carried = Dictionary(uniqueKeysWithValues: types.map { type in
            (type, [CarriedSample(time: start, value: 3, source: "Watch", uuid: UUID().uuidString, end: start.addingTimeInterval(60))])
        })
        let resolved = ResolutionApplier.apply(
            to: PayloadBody.envelope(appVersion: "1.15.0"), resolutions: [:], carriedIn: carried, now: start
        )
        XCTAssertEqual(resolved.restoredRecords, types.count)
        try assertFollowsTheProtocol(try sent(resolved.payload))
    }

    func testABackfillPayloadHasOnlyKeysTheProtocolDeclares() throws {
        let health = try healthPayload()
        let records = try everyRecord().map { ($0.key, $0.value as Any) }
        let body = try XCTUnwrap(BackfillPayload.body(
            records: records,
            window: DateInterval(start: start, duration: BackfillPlan.windowLength),
            extras: [DailyTotals.payloadKey: health[DailyTotals.payloadKey] as Any],
            appVersion: "1.15.0",
            sequence: 42,
            now: start.addingTimeInterval(86_400)
        ))
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(payload["sequence"] as? Int, 42)
        try assertFollowsTheProtocol(payload)
    }

    func testATestPingHasOnlyKeysTheProtocolDeclares() throws {
        let body = try XCTUnwrap(TestPing.body())
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(payload["test"] as? Bool, true)
        try assertFollowsTheProtocol(payload)
    }

    /// Every array a sync can name, deletions included, is a record array of the protocol.
    func testEveryPayloadKeyIsARecordArrayOfTheProtocol() throws {
        let properties = try XCTUnwrap(try schema().root["properties"] as? [String: Any])
        let keys = HealthDataType.allCases.flatMap { [$0.countedPayloadKey, $0.deletionPayloadKey] }
            + ["menstruation_period", ActivityRings.payloadKey, DailyTotals.payloadKey]
        for key in Set(keys) {
            let property = properties[key] as? [String: Any]
            XCTAssertEqual(property?["type"] as? String, "array", "\(key) is not a record array of the Life Dashboard Protocol; add it to the protocol first")
        }
    }

    // MARK: - Fixtures

    private func quantity(_ identifier: HKQuantityTypeIdentifier, _ value: HKQuantity) -> HKQuantitySample {
        HKQuantitySample(type: HKQuantityType(identifier), quantity: value, start: start, end: start.addingTimeInterval(600))
    }

    /// Units to find one of for any quantity type the app reads.
    private let units: [HKUnit] = [
        .percent(), .count(), .meter(), .kilocalorie(), .gramUnit(with: .kilo), .degreeCelsius(), .liter(),
        .minute(), .millimeterOfMercury(), HKUnit.count().unitDivided(by: .minute()),
        HKUnit.meter().unitDivided(by: .second()), HealthRecordMapping.vo2MaxUnit,
        HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci))
    ]

    /// One or more samples of `type`, with values HealthKit accepts for it.
    private func samples(of type: HKSampleType) throws -> [HKSample] {
        // Workouts, foods and blood pressure readings are built on their own above.
        if type is HKWorkoutType || type is HKCorrelationType { return [] }
        if let quantityType = type as? HKQuantityType {
            let unit = try XCTUnwrap(units.first { quantityType.is(compatibleWith: $0) }, "no unit for \(type.identifier); add one above")
            let value = unit == .percent() ? 0.5 : 70
            return [HKQuantitySample(type: quantityType, quantity: HKQuantity(unit: unit, doubleValue: value), start: start, end: start.addingTimeInterval(600))]
        }
        let categoryType = try XCTUnwrap(type as? HKCategoryType, "\(type.identifier) is neither a quantity nor a category")
        let category = HKCategoryTypeIdentifier(rawValue: categoryType.identifier)
        let values: [Int]
        var metadata: [String: Any]?
        switch category {
        case .sleepAnalysis:
            values = [
                HKCategoryValueSleepAnalysis.inBed, .asleepUnspecified, .awake, .asleepCore, .asleepDeep, .asleepREM
            ].map(\.rawValue)
        case .menstrualFlow:
            values = [HKCategoryValueMenstrualFlow.light.rawValue, HKCategoryValueMenstrualFlow.unspecified.rawValue]
            metadata = [HKMetadataKeyMenstrualCycleStart: true]
        case .ovulationTestResult:
            values = [HKCategoryValueOvulationTestResult.luteinizingHormoneSurge.rawValue]
        case .cervicalMucusQuality:
            values = [HKCategoryValueCervicalMucusQuality.eggWhite.rawValue]
        case .sexualActivity:
            values = [HKCategoryValue.notApplicable.rawValue]
            metadata = [HKMetadataKeySexualActivityProtectionUsed: true]
        case .mindfulSession, .intermenstrualBleeding, .appleStandHour:
            values = [HKCategoryValue.notApplicable.rawValue]
        default:
            XCTFail("no fixture for \(category.rawValue); add its values here")
            return []
        }
        return values.enumerated().map { index, value in
            let from = start.addingTimeInterval(Double(index) * 600)
            return HKCategorySample(type: categoryType, value: value, start: from, end: from.addingTimeInterval(600), metadata: metadata)
        }
    }
}

/// Which keys a JSON Schema (draft-07, as the protocol writes it) declares where. A key counts
/// as declared when `properties` names it, or when `additionalProperties` is a schema of its
/// own, as for a map like `_resolutions`; `additionalProperties: true`, which every protocol
/// object has so receivers ignore what they do not know, declares nothing. `$ref` is followed,
/// and under `oneOf` or `anyOf` a key declared in any branch counts. Required fields and JSON
/// types are checked too; formats, enums and ranges are not.
struct SchemaKeys {
    let root: [String: Any]

    func problems(in payload: [String: Any]) -> [String] {
        var seen = Set<String>()
        return check(payload, root, path: "").filter { seen.insert($0).inserted }
    }

    private func check(_ value: Any, _ schema: [String: Any], path: String) -> [String] {
        let options = alternatives(schema)
        if let wanted = typeProblem(value, options, path: path) { return [wanted] }
        if let object = value as? [String: Any] {
            return checkObject(object, options, path: path)
        }
        if let array = value as? [Any] {
            let items = options.compactMap { $0["items"] as? [String: Any] }
            guard !items.isEmpty else { return [] }
            return array.flatMap { element in best(items.map { check(element, $0, path: "\(path)[]") }) }
        }
        return []
    }

    private func checkObject(_ object: [String: Any], _ options: [[String: Any]], path: String) -> [String] {
        var problems: [String] = []
        for key in object.keys.sorted() {
            let keyPath = path.isEmpty ? key : "\(path).\(key)"
            let declared = options.compactMap { option -> [String: Any]? in
                if let property = (option["properties"] as? [String: Any])?[key] {
                    return property as? [String: Any] ?? [:]
                }
                return option["additionalProperties"] as? [String: Any]
            }
            guard let value = object[key], !declared.isEmpty else {
                problems.append("\(keyPath) is not in the Life Dashboard Protocol schema; add it to the protocol first")
                continue
            }
            problems += best(declared.map { check(value, $0, path: keyPath) })
        }
        let present = Set(object.keys)
        let missing = options.map { Set($0["required"] as? [String] ?? []).subtracting(present) }
        if let fewest = missing.min(by: { $0.count < $1.count }), !fewest.isEmpty {
            problems.append("\(path.isEmpty ? "the payload" : path) lacks \(fewest.sorted().joined(separator: ", ")), which the Life Dashboard Protocol requires")
        }
        return problems
    }

    /// Passing under any one schema passes; otherwise the shortest list of problems.
    private func best(_ results: [[String]]) -> [String] {
        results.contains(where: \.isEmpty) ? [] : results.min { $0.count < $1.count } ?? []
    }

    /// The schema with `$ref` followed and every `oneOf` or `anyOf` branch merged into it, one
    /// schema per branch.
    private func alternatives(_ schema: [String: Any]) -> [[String: Any]] {
        let schema = resolved(schema)
        let branches = (schema["oneOf"] as? [[String: Any]] ?? []) + (schema["anyOf"] as? [[String: Any]] ?? [])
        guard !branches.isEmpty else { return [schema] }
        var base = schema
        base["oneOf"] = nil
        base["anyOf"] = nil
        return branches.flatMap(alternatives).map { branch in
            var merged = base.merging(branch) { _, own in own }
            let properties = (base["properties"] as? [String: Any] ?? [:]).merging(branch["properties"] as? [String: Any] ?? [:]) { _, own in own }
            if !properties.isEmpty { merged["properties"] = properties }
            let required = (base["required"] as? [String] ?? []) + (branch["required"] as? [String] ?? [])
            if !required.isEmpty { merged["required"] = required }
            return merged
        }
    }

    /// Follows a local `$ref` such as `#/definitions/recordMetadata`.
    private func resolved(_ schema: [String: Any]) -> [String: Any] {
        guard let ref = schema["$ref"] as? String, ref.hasPrefix("#/") else { return schema }
        var node: Any = root
        for part in ref.dropFirst(2).split(separator: "/") {
            guard let next = (node as? [String: Any])?[String(part)] else { return [:] }
            node = next
        }
        return resolved(node as? [String: Any] ?? [:])
    }

    private func typeProblem(_ value: Any, _ options: [[String: Any]], path: String) -> String? {
        var allowed: [String] = []
        for option in options {
            guard let type = option["type"] else { return nil }
            allowed += type as? [String] ?? [type as? String].compactMap { $0 }
        }
        let actual = jsonType(value)
        if allowed.contains(actual) || (actual == "integer" && allowed.contains("number")) { return nil }
        return "\(path.isEmpty ? "the payload" : path) is a \(actual == "integer" ? "number" : actual), the Life Dashboard Protocol says \(allowed.joined(separator: " or "))"
    }

    private func jsonType(_ value: Any) -> String {
        switch value {
        case is [String: Any]: return "object"
        case is [Any]: return "array"
        case is String: return "string"
        case is NSNull: return "null"
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return "boolean" }
            return number.doubleValue.rounded() == number.doubleValue ? "integer" : "number"
        default: return "unknown"
        }
    }
}
