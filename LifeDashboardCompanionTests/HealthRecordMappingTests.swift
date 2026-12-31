import XCTest
import HealthKit
@testable import LifeDashboardCompanion

final class HealthRecordMappingTests: XCTestCase {

    private func intervalSample(_ identifier: HKQuantityTypeIdentifier, _ quantity: HKQuantity, minutes: Double = 10) -> HKQuantitySample {
        HKQuantitySample(type: HKQuantityType(identifier), quantity: quantity, start: start, end: start.addingTimeInterval(minutes * 60))
    }

    private let start = Date(timeIntervalSince1970: 1_767_254_400)  // 2026-01-01T08:00:00Z

    private func quantitySample(_ identifier: HKQuantityTypeIdentifier, _ quantity: HKQuantity) -> HKQuantitySample {
        HKQuantitySample(type: HKQuantityType(identifier), quantity: quantity, start: start, end: start)
    }

    private func categorySample(
        _ identifier: HKCategoryTypeIdentifier,
        value: Int,
        metadata: [String: Any]? = nil
    ) -> HKCategorySample {
        HKCategorySample(type: HKCategoryType(identifier), value: value, start: start, end: start, metadata: metadata)
    }

    // MARK: - Type model

    func testNewTypesUseAndroidEnumNames() {
        XCTAssertEqual(HealthDataType.vo2Max.rawValue, "VO2_MAX")
        XCTAssertEqual(HealthDataType.basalBodyTemperature.rawValue, "BASAL_BODY_TEMPERATURE")
        XCTAssertEqual(HealthDataType.intermenstrualBleeding.rawValue, "INTERMENSTRUAL_BLEEDING")
        XCTAssertEqual(HealthDataType.ovulationTest.rawValue, "OVULATION_TEST")
        XCTAssertEqual(HealthDataType.cervicalMucus.rawValue, "CERVICAL_MUCUS")
        XCTAssertEqual(HealthDataType.sexualActivity.rawValue, "SEXUAL_ACTIVITY")
        XCTAssertEqual(HealthDataType.floorsClimbed.rawValue, "FLOORS_CLIMBED")
        XCTAssertEqual(HealthDataType.breathingDisturbances.rawValue, "BREATHING_DISTURBANCES")
        XCTAssertEqual(HealthDataType.bodyMassIndex.rawValue, "BODY_MASS_INDEX")
        XCTAssertEqual(HealthDataType.waistCircumference.rawValue, "WAIST_CIRCUMFERENCE")
        XCTAssertEqual(HealthDataType.allCases.count, 40)
    }

    func testEveryTypeDecodesFromItsStoredName() {
        for type in HealthDataType.allCases {
            XCTAssertEqual(HealthDataType(rawValue: type.rawValue), type)
            XCTAssertEqual(type.rawValue, type.rawValue.uppercased())
        }
    }

    /// That each key is one the protocol declares is ProtocolSchemaTests' job.
    func testCountedPayloadKeysAreUniqueAndSnakeCase() {
        let keys = HealthDataType.allCases.map(\.countedPayloadKey)
        XCTAssertEqual(Set(keys).count, keys.count)
        for key in keys {
            XCTAssertNotNil(key.range(of: "^[a-z0-9]+(_[a-z0-9]+)*$", options: .regularExpression), key)
        }
    }

    func testTheMobilityAndDaylightTypesReadExactlyOneSampleType() {
        let expected: [HealthDataType: HKQuantityTypeIdentifier] = [
            .floorsClimbed: .flightsClimbed,
            .timeInDaylight: .timeInDaylight,
            .walkingSpeed: .walkingSpeed,
            .walkingStepLength: .walkingStepLength,
            .walkingAsymmetry: .walkingAsymmetryPercentage,
            .walkingDoubleSupport: .walkingDoubleSupportPercentage,
            .walkingSteadiness: .appleWalkingSteadiness,
            .sleepingWristTemperature: .appleSleepingWristTemperature
        ]
        for (type, identifier) in expected {
            XCTAssertEqual(type.hkSampleTypes, [HKQuantityType(identifier)], "\(type)")
            XCTAssertEqual(type.deletionSampleTypes, type.hkSampleTypes, "\(type)")
            XCTAssertEqual(type.deletionPayloadKey, type.countedPayloadKey, "\(type)")
            XCTAssertEqual(type.hkReadTypes, [HKQuantityType(identifier)], "\(type)")
            XCTAssertFalse(type.isDaySummary)
            XCTAssertEqual(SyncLimits.maxRecordsPerSync(for: type), 200)
        }
    }

    // MARK: - Floors, daylight, walking and wrist temperature

    func testFloorsClimbedUsesTheFieldsAgreedWithAndroid() {
        XCTAssertEqual(HealthDataType.floorsClimbed.countedPayloadKey, "floors_climbed")
        let sample = intervalSample(.flightsClimbed, HKQuantity(unit: .count(), doubleValue: 3))
        let record = HealthRecordMapping.record(HealthRecordMapping.floorsClimbedFields(sample), from: sample)
        XCTAssertEqual(Set(record.keys), ["floors", "start_time", "end_time", "uuid", "source"])
        XCTAssertEqual(record["floors"] as? Int, 3)
        XCTAssertEqual(record["start_time"] as? String, "2026-01-01T08:00:00Z")
        XCTAssertEqual(record["end_time"] as? String, "2026-01-01T08:10:00Z")
        XCTAssertEqual(record["uuid"] as? String, sample.uuid.uuidString)
    }

    func testAFractionOfAFlightIsRounded() {
        let sample = intervalSample(.flightsClimbed, HKQuantity(unit: .count(), doubleValue: 1.6))
        XCTAssertEqual(HealthRecordMapping.floorsClimbedFields(sample)["floors"] as? Int, 2)
    }

    func testTimeInDaylightIsSentInMinutes() throws {
        let sample = intervalSample(.timeInDaylight, HKQuantity(unit: .second(), doubleValue: 754), minutes: 30)
        let fields = HealthRecordMapping.timeInDaylightFields(sample)
        XCTAssertEqual(Set(fields.keys), ["minutes", "start_time", "end_time"])
        XCTAssertEqual(fields["minutes"] as? Double ?? 0, 12.5667, accuracy: 0.001)
        XCTAssertEqual(fields["end_time"] as? String, "2026-01-01T08:30:00Z")
        let json = String(bytes: try XCTUnwrap(PayloadJSON.data(["time_in_daylight": [fields]])), encoding: .utf8)
        XCTAssertTrue(json?.contains("\"minutes\":12.6") == true, json ?? "")
    }

    func testWalkingSpeedIsSentInMetersPerSecond() throws {
        let kilometersPerHour = HKUnit.meterUnit(with: .kilo).unitDivided(by: .hour())
        let sample = intervalSample(.walkingSpeed, HKQuantity(unit: kilometersPerHour, doubleValue: 4.7))
        let fields = HealthRecordMapping.walkingSpeedFields(sample)
        XCTAssertEqual(Set(fields.keys), ["meters_per_second", "start_time", "end_time"])
        XCTAssertEqual(fields["meters_per_second"] as? Double ?? 0, 1.30556, accuracy: 0.0001)
        let json = String(bytes: try XCTUnwrap(PayloadJSON.data(["walking_speed": [fields]])), encoding: .utf8)
        XCTAssertTrue(json?.contains("\"meters_per_second\":1.306") == true, json ?? "")
    }

    func testWalkingStepLengthIsSentInMeters() {
        let sample = intervalSample(.walkingStepLength, HKQuantity(unit: .meterUnit(with: .centi), doubleValue: 68))
        let fields = HealthRecordMapping.walkingStepLengthFields(sample)
        XCTAssertEqual(Set(fields.keys), ["meters", "start_time", "end_time"])
        XCTAssertEqual(fields["meters"] as? Double ?? 0, 0.68, accuracy: 0.0001)
    }

    func testWalkingAsymmetryAndDoubleSupportAreSentAsZeroToAHundred() {
        let asymmetry = intervalSample(.walkingAsymmetryPercentage, HKQuantity(unit: .percent(), doubleValue: 0.04))
        let support = intervalSample(.walkingDoubleSupportPercentage, HKQuantity(unit: .percent(), doubleValue: 0.287))
        XCTAssertEqual(HealthRecordMapping.walkingShareFields(asymmetry)["percentage"] as? Double ?? 0, 4, accuracy: 0.0001)
        XCTAssertEqual(HealthRecordMapping.walkingShareFields(support)["percentage"] as? Double ?? 0, 28.7, accuracy: 0.0001)
        XCTAssertEqual(Set(HealthRecordMapping.walkingShareFields(support).keys), ["percentage", "start_time", "end_time"])
    }

    func testWalkingSteadinessCarriesItsScoreAndHealthsLevel() {
        let expected: [(Double, String)] = [(0.82, "ok"), (0.31, "low"), (0.12, "very_low")]
        for (score, level) in expected {
            let sample = intervalSample(.appleWalkingSteadiness, HKQuantity(unit: .percent(), doubleValue: score))
            let fields = HealthRecordMapping.walkingSteadinessFields(sample)
            XCTAssertEqual(Set(fields.keys), ["percentage", "classification", "start_time", "end_time"])
            XCTAssertEqual(fields["percentage"] as? Double ?? 0, score * 100, accuracy: 0.0001)
            XCTAssertEqual(fields["classification"] as? String, level, "\(score)")
        }
    }

    func testSleepingWristTemperatureIsSentInCelsiusOverTheNight() throws {
        let sample = intervalSample(.appleSleepingWristTemperature, HKQuantity(unit: .degreeFahrenheit(), doubleValue: 96.26), minutes: 420)
        let fields = HealthRecordMapping.sleepingWristTemperatureFields(sample)
        XCTAssertEqual(Set(fields.keys), ["celsius", "start_time", "end_time"])
        XCTAssertEqual(fields["celsius"] as? Double ?? 0, 35.7, accuracy: 0.001)
        XCTAssertEqual(fields["end_time"] as? String, "2026-01-01T15:00:00Z")
        let json = String(bytes: try XCTUnwrap(PayloadJSON.data(["sleeping_wrist_temperature": [fields]])), encoding: .utf8)
        XCTAssertTrue(json?.contains("\"celsius\":35.7,") == true, json ?? "")
    }

    // MARK: - Breathing disturbances

    func testBreathingDisturbancesReadOneSampleTypeOnAnIOSThatHasIt() throws {
        guard #available(iOS 18.0, *) else {
            XCTAssertFalse(HealthDataType.breathingDisturbances.isAvailable)
            XCTAssertEqual(HealthDataType.breathingDisturbances.hkSampleTypes, [])
            XCTAssertFalse(HealthDataType.available.contains(.breathingDisturbances))
            XCTAssertFalse(LDTypeCategory.sleepAndMind.types.contains(.breathingDisturbances))
            return
        }
        let type = HealthDataType.breathingDisturbances
        let sampleType = HKQuantityType(.appleSleepingBreathingDisturbances)
        XCTAssertTrue(type.isAvailable)
        XCTAssertEqual(HealthDataType.available, HealthDataType.allCases)
        XCTAssertEqual(type.hkSampleTypes, [sampleType])
        XCTAssertEqual(type.hkReadTypes, [sampleType])
        XCTAssertEqual(type.deletionSampleTypes, [sampleType])
        XCTAssertEqual(type.countedPayloadKey, "breathing_disturbances")
        XCTAssertEqual(type.deletionPayloadKey, "breathing_disturbances")
        XCTAssertFalse(type.isDaySummary)
        XCTAssertEqual(SyncLimits.maxRecordsPerSync(for: type), 200)
        XCTAssertTrue(sampleType.is(compatibleWith: .count()))
        let sleep = LDTypeCategory.sleepAndMind.types
        XCTAssertEqual(sleep.firstIndex(of: type), sleep.firstIndex(of: .sleepingWristTemperature).map { $0 + 1 })
    }

    func testBreathingDisturbancesAreSentAsStoredWithTwoDecimalsOverTheNight() throws {
        guard #available(iOS 18.0, *) else { throw XCTSkip("Breathing disturbances need iOS 18") }
        let sample = intervalSample(.appleSleepingBreathingDisturbances, HKQuantity(unit: .count(), doubleValue: 6.2371), minutes: 450)
        let fields = HealthRecordMapping.breathingDisturbancesFields(sample)
        XCTAssertEqual(Set(fields.keys), ["count", "start_time", "end_time"])
        XCTAssertEqual(fields["count"] as? Double, 6.24)
        XCTAssertEqual(fields["start_time"] as? String, "2026-01-01T08:00:00Z")
        XCTAssertEqual(fields["end_time"] as? String, "2026-01-01T15:30:00Z")

        let record = HealthRecordMapping.record(fields, from: sample)
        XCTAssertEqual(Set(record.keys), ["count", "start_time", "end_time", "uuid", "source"])
        XCTAssertEqual(record["uuid"] as? String, sample.uuid.uuidString)

        let json = String(bytes: try XCTUnwrap(PayloadJSON.data(["breathing_disturbances": [fields]])), encoding: .utf8)
        XCTAssertTrue(json?.contains("\"count\":6.24,") == true, json ?? "")
    }

    func testBreathingDisturbancesKeepAQuietNightAndRoundHalfUp() throws {
        guard #available(iOS 18.0, *) else { throw XCTSkip("Breathing disturbances need iOS 18") }
        let expected: [(Double, Double)] = [(0, 0), (0.005, 0.01), (3, 3), (11.994, 11.99), (24.126, 24.13)]
        for (stored, sent) in expected {
            let sample = intervalSample(.appleSleepingBreathingDisturbances, HKQuantity(unit: .count(), doubleValue: stored), minutes: 400)
            XCTAssertEqual(HealthRecordMapping.breathingDisturbancesFields(sample)["count"] as? Double, sent, "\(stored)")
        }
        // Steps keep their whole `count`: the two decimals belong to this key alone.
        let steps = HealthRecordMapping.stepsFields(intervalSample(.stepCount, HKQuantity(unit: .count(), doubleValue: 412.6)))
        XCTAssertEqual(steps["count"] as? Int, 413)
    }

    // MARK: - Body mass index and waist circumference

    func testBodyMassIndexAndWaistCircumferenceReadOneSampleTypeEach() {
        let expected: [HealthDataType: (HKQuantityTypeIdentifier, String)] = [
            .bodyMassIndex: (.bodyMassIndex, "body_mass_index"),
            .waistCircumference: (.waistCircumference, "waist_circumference")
        ]
        for (type, (identifier, key)) in expected {
            let sampleType = HKQuantityType(identifier)
            XCTAssertTrue(type.isAvailable, "\(type)")
            XCTAssertEqual(type.hkSampleTypes, [sampleType], "\(type)")
            XCTAssertEqual(type.hkReadTypes, [sampleType], "\(type)")
            XCTAssertEqual(type.deletionSampleTypes, [sampleType], "\(type)")
            XCTAssertEqual(type.countedPayloadKey, key)
            XCTAssertEqual(type.deletionPayloadKey, key)
            XCTAssertFalse(type.isDaySummary)
            XCTAssertEqual(SyncLimits.maxRecordsPerSync(for: type), 200)
        }
        XCTAssertTrue(HKQuantityType(.bodyMassIndex).is(compatibleWith: .count()))
        XCTAssertTrue(HKQuantityType(.waistCircumference).is(compatibleWith: .meter()))
        XCTAssertEqual(LDTypeCategory.body.types, [.weight, .height, .bodyMassIndex, .bodyFat, .leanBodyMass, .waistCircumference])
        XCTAssertEqual(LDTypeCategory.body.notAvailableYet.count, 0)
    }

    func testBodyMassIndexIsSentAsStoredWithOneDecimal() throws {
        let sample = quantitySample(.bodyMassIndex, HKQuantity(unit: .count(), doubleValue: 23.456))
        let fields = try XCTUnwrap(HealthRecordMapping.fields(of: .bodyMassIndex, sample))
        XCTAssertEqual(Set(fields.keys), ["kilograms_per_square_meter", "time"])
        XCTAssertEqual(fields["kilograms_per_square_meter"] as? Double ?? 0, 23.456, accuracy: 0.0001)
        XCTAssertEqual(fields["time"] as? String, "2026-01-01T08:00:00Z")

        let record = HealthRecordMapping.record(fields, from: sample)
        XCTAssertEqual(Set(record.keys), ["kilograms_per_square_meter", "time", "uuid", "source"])
        XCTAssertEqual(record["uuid"] as? String, sample.uuid.uuidString)

        let json = String(bytes: try XCTUnwrap(PayloadJSON.data(["body_mass_index": [fields]])), encoding: .utf8)
        XCTAssertTrue(json?.contains(#""kilograms_per_square_meter":23.5,"#) == true, json ?? "")
    }

    func testWaistCircumferenceIsSentInMetersWithThreeDecimals() throws {
        let sample = quantitySample(.waistCircumference, HKQuantity(unit: .inch(), doubleValue: 33.5))
        let fields = try XCTUnwrap(HealthRecordMapping.fields(of: .waistCircumference, sample))
        XCTAssertEqual(Set(fields.keys), ["meters", "time"])
        XCTAssertEqual(fields["meters"] as? Double ?? 0, 0.8509, accuracy: 0.00001)
        XCTAssertEqual(fields["time"] as? String, "2026-01-01T08:00:00Z")

        let record = HealthRecordMapping.record(fields, from: sample)
        XCTAssertEqual(Set(record.keys), ["meters", "time", "uuid", "source"])

        let json = String(bytes: try XCTUnwrap(PayloadJSON.data(["waist_circumference": [fields]])), encoding: .utf8)
        XCTAssertTrue(json?.contains(#""meters":0.851,"#) == true, json ?? "")
    }

    func testBodyMassIndexAndWaistMapOnlyTheirOwnKindOfSample() {
        let category = categorySample(.mindfulSession, value: HKCategoryValue.notApplicable.rawValue)
        XCTAssertNil(HealthRecordMapping.fields(of: .bodyMassIndex, category))
        XCTAssertNil(HealthRecordMapping.fields(of: .waistCircumference, category))
    }

    func testNewTypesReadExactlyOneSampleType() {
        let expected: [HealthDataType: HKSampleType] = [
            .vo2Max: HKQuantityType(.vo2Max),
            .basalBodyTemperature: HKQuantityType(.basalBodyTemperature),
            .intermenstrualBleeding: HKCategoryType(.intermenstrualBleeding),
            .ovulationTest: HKCategoryType(.ovulationTestResult),
            .cervicalMucus: HKCategoryType(.cervicalMucusQuality),
            .sexualActivity: HKCategoryType(.sexualActivity)
        ]
        for (type, sampleType) in expected {
            XCTAssertEqual(type.hkSampleTypes, [sampleType], "\(type)")
        }
    }

    func testDistanceReadsEveryActivity() {
        let identifiers = HealthDataType.distance.hkSampleTypes.map(\.identifier)
        for identifier: HKQuantityTypeIdentifier in [.distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceWheelchair, .distanceDownhillSnowSports] {
            XCTAssertTrue(identifiers.contains(identifier.rawValue), identifier.rawValue)
        }
        if #available(iOS 18.0, *) {
            XCTAssertEqual(identifiers.count, 9)
        }
        XCTAssertEqual(Set(identifiers).count, identifiers.count)
        XCTAssertEqual(HealthDataType.distance.deletionSampleTypes, HealthDataType.distance.hkSampleTypes)
        for sampleType in HealthDataType.distance.hkSampleTypes {
            XCTAssertTrue((sampleType as? HKQuantityType)?.is(compatibleWith: .meter()) == true, sampleType.identifier)
        }
    }

    // MARK: - Value mappings

    func testOvulationTestResultMapsToAndroidValues() {
        XCTAssertEqual(HealthRecordMapping.ovulationTestResult(1), "negative")
        XCTAssertEqual(HealthRecordMapping.ovulationTestResult(2), "positive")
        XCTAssertEqual(HealthRecordMapping.ovulationTestResult(3), "inconclusive")
        XCTAssertEqual(HealthRecordMapping.ovulationTestResult(4), "high")
        for raw in [0, 5, 99, -1] {
            XCTAssertEqual(HealthRecordMapping.ovulationTestResult(raw), "unknown", "\(raw)")
        }
    }

    func testCervicalMucusAppearanceMapsToAndroidValues() {
        let expected = [1: "dry", 2: "sticky", 3: "creamy", 4: "watery", 5: "egg_white", 0: "unknown", 6: "unknown"]
        for (raw, appearance) in expected {
            XCTAssertEqual(HealthRecordMapping.cervicalMucusAppearance(raw), appearance, "\(raw)")
        }
    }

    func testProtectionUsedReadsTheOptionalMetadata() {
        let key = HKMetadataKeySexualActivityProtectionUsed
        XCTAssertEqual(HealthRecordMapping.protectionUsed([key: true]), "protected")
        XCTAssertEqual(HealthRecordMapping.protectionUsed([key: NSNumber(value: false)]), "unprotected")
        XCTAssertEqual(HealthRecordMapping.protectionUsed(nil), "unknown")
        XCTAssertEqual(HealthRecordMapping.protectionUsed([:]), "unknown")
        XCTAssertEqual(HealthRecordMapping.protectionUsed([key: "yes"]), "unknown")
    }

    // MARK: - Records

    func testVo2MaxRecordKeepsTheValueInAndroidsUnit() {
        let quantity = HKQuantity(unit: HKUnit(from: "ml/kg*min"), doubleValue: 42.5)
        let fields = HealthRecordMapping.vo2MaxFields(quantitySample(.vo2Max, quantity))
        XCTAssertEqual(Set(fields.keys), ["vo2_ml_per_min_per_kg", "time"])
        XCTAssertEqual(fields["vo2_ml_per_min_per_kg"] as? Double ?? 0, 42.5, accuracy: 0.0001)
        XCTAssertEqual(fields["time"] as? String, "2026-01-01T08:00:00Z")
        XCTAssertTrue(HKQuantityType(.vo2Max).is(compatibleWith: HealthRecordMapping.vo2MaxUnit))
    }

    func testBasalBodyTemperatureIsSentInCelsius() {
        let quantity = HKQuantity(unit: .degreeFahrenheit(), doubleValue: 97.7)
        let fields = HealthRecordMapping.basalBodyTemperatureFields(quantitySample(.basalBodyTemperature, quantity))
        XCTAssertEqual(Set(fields.keys), ["celsius", "time"])
        XCTAssertEqual(fields["celsius"] as? Double ?? 0, 36.5, accuracy: 0.0001)
    }

    func testIntermenstrualBleedingCarriesOnlyItsTime() {
        let sample = categorySample(.intermenstrualBleeding, value: HKCategoryValue.notApplicable.rawValue)
        let fields = HealthRecordMapping.intermenstrualBleedingFields(sample)
        XCTAssertEqual(Set(fields.keys), ["time"])
    }

    func testOvulationTestRecord() {
        let sample = categorySample(.ovulationTestResult, value: HKCategoryValueOvulationTestResult.estrogenSurge.rawValue)
        let fields = HealthRecordMapping.ovulationTestFields(sample)
        XCTAssertEqual(Set(fields.keys), ["result", "time"])
        XCTAssertEqual(fields["result"] as? String, "high")
    }

    func testCervicalMucusRecordAlwaysHasAnUnknownSensation() {
        let sample = categorySample(.cervicalMucusQuality, value: HKCategoryValueCervicalMucusQuality.eggWhite.rawValue)
        let fields = HealthRecordMapping.cervicalMucusFields(sample)
        XCTAssertEqual(Set(fields.keys), ["appearance", "sensation", "time"])
        XCTAssertEqual(fields["appearance"] as? String, "egg_white")
        XCTAssertEqual(fields["sensation"] as? String, "unknown")
    }

    func testSexualActivityRecord() {
        let sample = categorySample(
            .sexualActivity,
            value: HKCategoryValue.notApplicable.rawValue,
            metadata: [HKMetadataKeySexualActivityProtectionUsed: true]
        )
        let fields = HealthRecordMapping.sexualActivityFields(sample)
        XCTAssertEqual(Set(fields.keys), ["protection_used", "time"])
        XCTAssertEqual(fields["protection_used"] as? String, "protected")
        XCTAssertEqual(
            HealthRecordMapping.sexualActivityFields(categorySample(.sexualActivity, value: 0))["protection_used"] as? String,
            "unknown"
        )
    }

    func testHeartRateIsRoundedNotTruncated() {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        for (value, expected) in [(71.9, 72), (71.4, 71), (59.5, 60), (60, 60)] {
            let sample = quantitySample(.heartRate, HKQuantity(unit: perMinute, doubleValue: value))
            XCTAssertEqual(HealthRecordMapping.heartRateFields(sample)["bpm"] as? Int, expected, "\(value)")
        }
        let resting = quantitySample(.restingHeartRate, HKQuantity(unit: perMinute, doubleValue: 52.7))
        XCTAssertEqual(HealthRecordMapping.bpm(resting), 53)
    }

    func testStepCountIsRounded() {
        let sample = HKQuantitySample(
            type: HKQuantityType(.stepCount),
            quantity: HKQuantity(unit: .count(), doubleValue: 99.8),
            start: start, end: start.addingTimeInterval(60)
        )
        let fields = HealthRecordMapping.stepsFields(sample)
        XCTAssertEqual(fields["count"] as? Int, 100)
        XCTAssertEqual(Set(fields.keys), ["count", "start_time", "end_time"])
    }

    // MARK: - Blood pressure

    private func pressure(_ identifier: HKQuantityTypeIdentifier, _ mmHg: Double, at offset: TimeInterval = 0) -> HKQuantitySample {
        let time = start.addingTimeInterval(offset)
        return HKQuantitySample(
            type: HKQuantityType(identifier),
            quantity: HKQuantity(unit: .millimeterOfMercury(), doubleValue: mmHg),
            start: time, end: time
        )
    }

    private func reading(_ systolic: HKQuantitySample, _ diastolic: HKQuantitySample) -> HKCorrelation {
        HKCorrelation(
            type: HKCorrelationType(.bloodPressure),
            start: systolic.startDate, end: systolic.endDate,
            objects: [systolic, diastolic]
        )
    }

    private func pressureRecords(
        _ correlations: [HKCorrelation],
        systolic: [HKQuantitySample],
        diastolic: [HKQuantitySample],
        from windowStart: Date? = nil
    ) -> [[String: Any]] {
        HealthRecordMapping.bloodPressureRecords(
            correlations: correlations,
            systolic: systolic,
            diastolic: diastolic,
            start: windowStart ?? start,
            end: start.addingTimeInterval(3600)
        )
    }

    func testBloodPressureReadingsComeFromTheirCorrelation() {
        // Two readings a moment apart: time matching could hand both the same diastolic.
        let first = (pressure(.bloodPressureSystolic, 121), pressure(.bloodPressureDiastolic, 79))
        let second = (pressure(.bloodPressureSystolic, 134, at: 0.4), pressure(.bloodPressureDiastolic, 88, at: 0.4))
        let records = pressureRecords(
            [reading(second.0, second.1), reading(first.0, first.1)],
            systolic: [first.0, second.0],
            diastolic: [second.1, first.1]
        )
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0]["systolic"] as? Double, 121)
        XCTAssertEqual(records[0]["diastolic"] as? Double, 79)
        XCTAssertEqual(records[1]["systolic"] as? Double, 134)
        XCTAssertEqual(records[1]["diastolic"] as? Double, 88)
        // The systolic sample's uuid, as 1.4 sent it and as deleted_records names it.
        XCTAssertEqual(records[0]["uuid"] as? String, first.0.uuid.uuidString)
        XCTAssertEqual(records[0]["time"] as? String, "2026-01-01T08:00:00Z")
        XCTAssertNotNil(records[0]["source"] as? String)
    }

    func testBloodPressureRecordsAlwaysCarryWhatAndroidRequires() {
        let lone = pressure(.bloodPressureSystolic, 118)
        let pair = (pressure(.bloodPressureSystolic, 125, at: 600), pressure(.bloodPressureDiastolic, 81, at: 600))
        let records = pressureRecords([reading(pair.0, pair.1)], systolic: [lone, pair.0], diastolic: [pair.1])
        XCTAssertEqual(records.count, 1, "a systolic value without a diastolic one is not sent")
        for record in records {
            XCTAssertTrue(["systolic", "diastolic", "time"].allSatisfy { record[$0] != nil })
        }
        XCTAssertTrue(JSONSerialization.isValidJSONObject(records))
    }

    func testLoneBloodPressureValuesArePairedByTime() {
        let high = pressure(.bloodPressureSystolic, 140)
        let low = pressure(.bloodPressureDiastolic, 90, at: 0.3)
        let lateHigh = pressure(.bloodPressureSystolic, 150, at: 60)
        let lateLow = pressure(.bloodPressureDiastolic, 95, at: 62)
        let records = pressureRecords([], systolic: [lateHigh, high], diastolic: [lateLow, low])
        XCTAssertEqual(records.count, 1, "two seconds apart is two measurements")
        XCTAssertEqual(records[0]["systolic"] as? Double, 140)
        XCTAssertEqual(records[0]["diastolic"] as? Double, 90)
        XCTAssertEqual(records[0]["uuid"] as? String, high.uuid.uuidString)
    }

    func testLoneBloodPressureValuesPairWithTheNearestAndOnlyOnce() {
        let highs = [pressure(.bloodPressureSystolic, 120), pressure(.bloodPressureSystolic, 130, at: 0.6)]
        let lows = [pressure(.bloodPressureDiastolic, 85, at: 0.5), pressure(.bloodPressureDiastolic, 80, at: 0.1)]
        let records = pressureRecords([], systolic: highs, diastolic: lows)
        XCTAssertEqual(records.map { $0["diastolic"] as? Double }, [80, 85])
    }

    func testALonePairAcrossASliceBoundIsSentByTheWindowOfItsSystolicValue() {
        let high = pressure(.bloodPressureSystolic, 128, at: -0.5)
        let low = pressure(.bloodPressureDiastolic, 84, at: 0.2)
        let before = HealthRecordMapping.bloodPressureRecords(
            correlations: [], systolic: [high], diastolic: [low],
            start: start.addingTimeInterval(-60), end: start
        )
        let after = HealthRecordMapping.bloodPressureRecords(
            correlations: [], systolic: [high], diastolic: [low],
            start: start, end: start.addingTimeInterval(60)
        )
        XCTAssertEqual(before.count, 1)
        XCTAssertEqual(before.first?["diastolic"] as? Double, 84)
        XCTAssertTrue(after.isEmpty)
    }

    func testAReadingIsSentInTheWindowItsCorrelationStartsIn() {
        let high = pressure(.bloodPressureSystolic, 120, at: 5)
        let low = pressure(.bloodPressureDiastolic, 80, at: 5)
        // The app dated the correlation a minute before its values.
        let correlation = HKCorrelation(
            type: HKCorrelationType(.bloodPressure),
            start: start.addingTimeInterval(-55), end: start.addingTimeInterval(5),
            objects: [high, low]
        )
        XCTAssertTrue(pressureRecords([correlation], systolic: [high], diastolic: [low]).isEmpty)
        XCTAssertEqual(pressureRecords([correlation], systolic: [], diastolic: [], from: start.addingTimeInterval(-60)).count, 1)
    }

    // MARK: - Nutrition

    /// The nutrition fields of Android's docs/webhook-schema.json.
    private let androidNutritionFields: Set<String> = [
        "calories", "protein_grams", "carbs_grams", "fat_grams", "name", "meal_type",
        "energy_from_fat_kcal", "dietary_fibre_g", "sugars_g", "saturated_fat_g",
        "monounsaturated_fat_g", "polyunsaturated_fat_g", "unsaturated_fat_g", "trans_fat_g",
        "cholesterol_mg", "sodium_mg", "potassium_mg", "calcium_mg", "chloride_mg", "chromium_mcg",
        "copper_mg", "iodine_mcg", "iron_mg", "magnesium_mg", "manganese_mg", "molybdenum_mcg",
        "phosphorus_mg", "selenium_mcg", "zinc_mg", "vitamin_a_mcg", "vitamin_b6_mg",
        "vitamin_b12_mcg", "vitamin_c_mg", "vitamin_d_mcg", "vitamin_e_mg", "vitamin_k_mcg",
        "thiamin_mg", "riboflavin_mg", "niacin_mg", "pantothenic_acid_mg", "biotin_mcg",
        "folate_mcg", "folic_acid_mcg", "caffeine_mg", "start_time", "end_time", "source", "uuid"
    ]

    private func nutrient(
        _ identifier: HKQuantityTypeIdentifier,
        _ value: Double,
        _ unit: HKUnit = .gram(),
        at offset: TimeInterval = 0,
        name: String? = nil
    ) -> HKQuantitySample {
        let time = start.addingTimeInterval(offset)
        return HKQuantitySample(
            type: HKQuantityType(identifier),
            quantity: HKQuantity(unit: unit, doubleValue: value),
            start: time, end: time,
            metadata: name.map { [HKMetadataKeyFoodType: $0] }
        )
    }

    private func food(_ samples: [HKQuantitySample], name: String? = nil, at offset: TimeInterval = 0) -> HKCorrelation {
        let time = start.addingTimeInterval(offset)
        return HKCorrelation(
            type: HKCorrelationType(.food),
            start: time, end: time,
            objects: Set(samples),
            metadata: name.map { [HKMetadataKeyFoodType: $0] }
        )
    }

    private func nutritionRecords(
        _ foods: [HKCorrelation],
        loose: [HKQuantitySample] = [],
        from windowStart: Date? = nil
    ) -> [[String: Any]] {
        let inFoods = foods.flatMap { $0.objects.compactMap { $0 as? HKQuantitySample } }
        return HealthRecordMapping.nutritionRecords(
            correlations: foods,
            samples: (inFoods + loose).filter { HealthRecordMapping.mainNutrients.map(\.identifier.rawValue).contains($0.quantityType.identifier) },
            start: windowStart ?? start,
            end: start.addingTimeInterval(3600)
        )
    }

    func testEveryNutrientFieldIsOneOfAndroids() {
        let fields = (HealthRecordMapping.mainNutrients + HealthRecordMapping.foodOnlyNutrients).map(\.field)
        XCTAssertEqual(Set(fields).count, fields.count)
        XCTAssertEqual(HealthRecordMapping.foodOnlyNutrients.count, 34, "docs/webhook.md and docs/features.md give the number")
        XCTAssertTrue(Set(fields).isSubset(of: androidNutritionFields), "unknown: \(Set(fields).subtracting(androidNutritionFields))")
        for nutrient in HealthRecordMapping.mainNutrients + HealthRecordMapping.foodOnlyNutrients {
            XCTAssertTrue(HKQuantityType(nutrient.identifier).is(compatibleWith: nutrient.unit), nutrient.field)
        }
    }

    func testNutritionAsksForEveryNutrientButReadsTheMainOnesOnTheirOwn() {
        let main = HealthRecordMapping.mainNutrients.map { HKQuantityType($0.identifier) as HKSampleType }
        XCTAssertEqual(HealthDataType.nutrition.hkSampleTypes, main)
        XCTAssertEqual(HealthDataType.nutrition.deletionSampleTypes, main)
        XCTAssertEqual(HealthDataType.nutrition.hkReadTypes.count, 4 + HealthRecordMapping.foodOnlyNutrients.count)
        XCTAssertTrue(HealthDataType.nutrition.hkReadTypes.contains(HKQuantityType(.dietaryCaffeine)))
    }

    func testTwoFoodsAtTheSameMomentKeepTheirOwnValues() {
        let toastEnergy = nutrient(.dietaryEnergyConsumed, 180, .kilocalorie())
        let toast = food([
            toastEnergy,
            nutrient(.dietaryProtein, 6),
            nutrient(.dietaryCarbohydrates, 30),
            nutrient(.dietaryFatTotal, 3),
            nutrient(.dietarySodium, 0.35),
            nutrient(.dietaryFiber, 4)
        ], name: "Toast")
        let coffeeEnergy = nutrient(.dietaryEnergyConsumed, 5, .kilocalorie())
        let coffee = food([coffeeEnergy, nutrient(.dietaryCaffeine, 95, .gramUnit(with: .milli))], name: "Coffee")

        let records = nutritionRecords([coffee, toast])
        XCTAssertEqual(records.count, 2)
        let byName = Dictionary(uniqueKeysWithValues: records.map { ($0["name"] as? String ?? "", $0) })
        XCTAssertEqual(byName["Toast"]?["calories"] as? Double, 180)
        XCTAssertEqual(byName["Toast"]?["carbs_grams"] as? Double, 30)
        XCTAssertEqual(byName["Toast"]?["sodium_mg"] as? Double ?? 0, 350, accuracy: 0.0001)
        XCTAssertEqual(byName["Toast"]?["dietary_fibre_g"] as? Double, 4)
        XCTAssertNil(byName["Toast"]?["caffeine_mg"])
        XCTAssertEqual(byName["Coffee"]?["caffeine_mg"] as? Double ?? 0, 95, accuracy: 0.0001)
        XCTAssertNil(byName["Coffee"]?["protein_grams"])
        // The energy sample's uuid, as 1.4 sent it, and a deletion target.
        XCTAssertEqual(byName["Toast"]?["uuid"] as? String, toastEnergy.uuid.uuidString)
        XCTAssertEqual(byName["Coffee"]?["uuid"] as? String, coffeeEnergy.uuid.uuidString)
        for record in records {
            XCTAssertTrue(Set(record.keys).isSubset(of: androidNutritionFields))
            XCTAssertEqual(record["start_time"] as? String, "2026-01-01T08:00:00Z")
        }
        XCTAssertTrue(JSONSerialization.isValidJSONObject(records))
    }

    func testAFoodWithoutEnergyIsStillSentButOneWithoutAMainNutrientIsNot() {
        let carbs = nutrient(.dietaryCarbohydrates, 22)
        let records = nutritionRecords([food([carbs, nutrient(.dietaryFatTotal, 1)])])
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0]["carbs_grams"] as? Double, 22)
        XCTAssertNil(records[0]["calories"])
        XCTAssertNil(records[0]["name"])
        XCTAssertEqual(records[0]["uuid"] as? String, carbs.uuid.uuidString)

        // Nothing observes or anchors caffeine, so such a food would go out only by chance.
        XCTAssertTrue(nutritionRecords([food([nutrient(.dietaryCaffeine, 0.08)])]).isEmpty)
    }

    func testLoneNutrientsOfOneEntryBecomeOneRecord() {
        let energy = nutrient(.dietaryEnergyConsumed, 420, .kilocalorie(), name: "Lunch")
        let protein = nutrient(.dietaryProtein, 25, name: "Lunch")
        let laterFat = nutrient(.dietaryFatTotal, 9, at: 1800)
        let records = nutritionRecords([], loose: [protein, laterFat, energy])
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0]["calories"] as? Double, 420)
        XCTAssertEqual(records[0]["protein_grams"] as? Double, 25)
        XCTAssertEqual(records[0]["name"] as? String, "Lunch")
        XCTAssertEqual(records[0]["uuid"] as? String, energy.uuid.uuidString)
        XCTAssertEqual(records[1]["fat_grams"] as? Double, 9)
        XCTAssertEqual(records[1]["uuid"] as? String, laterFat.uuid.uuidString)
    }

    func testLoneNutrientsThatCannotBeToldApartAreSentOneByOne() {
        // Two energy values at one moment: which protein goes with which is unknown.
        let samples = [
            nutrient(.dietaryEnergyConsumed, 100, .kilocalorie()),
            nutrient(.dietaryEnergyConsumed, 250, .kilocalorie()),
            nutrient(.dietaryProtein, 12)
        ]
        let records = nutritionRecords([], loose: samples)
        XCTAssertEqual(records.count, 3)
        XCTAssertEqual(records.compactMap { $0["calories"] as? Double }.reduce(0, +), 350)
        XCTAssertEqual(records.compactMap { $0["protein_grams"] as? Double }, [12])
        XCTAssertEqual(Set(records.compactMap { $0["uuid"] as? String }), Set(samples.map(\.uuid.uuidString)))
    }

    func testAFoodIsSentInTheWindowItStartsIn() {
        let energy = nutrient(.dietaryEnergyConsumed, 300, .kilocalorie(), at: 10)
        let early = food([energy], at: -50)
        XCTAssertTrue(nutritionRecords([early]).isEmpty, "its energy is part of a food, not a lone value")
        XCTAssertEqual(nutritionRecords([early], from: start.addingTimeInterval(-60)).count, 1)
    }

    // MARK: - Workouts

    /// Every HKWorkoutActivityType of the SDK the app builds with: 1 to 84 without 81, which
    /// Apple never used, and 3000 for other. A case added later is named by the compiler, as
    /// `name` switches over every case.
    private let workoutRawValues: [UInt] = Array(1...80) + Array(82...84) + [3000]

    func testEveryWorkoutTypeHasANameOfItsOwn() throws {
        var seen: [String: UInt] = [:]
        for raw in workoutRawValues {
            let type = try XCTUnwrap(HKWorkoutActivityType(rawValue: raw))
            let name = type.name
            XCTAssertTrue(type == .other || name != "other", "\(raw) is sent as other")
            XCTAssertNotNil(name.range(of: "^[a-z]+(_[a-z]+)*$", options: .regularExpression), "\(name) is not snake_case")
            XCTAssertNil(seen[name], "\(raw) and \(seen[name] ?? 0) share \(name)")
            seen[name] = raw
        }
    }

    func testExerciseDurationIsEndMinusStartAsOnAndroid() {
        let fields = HealthRecordMapping.exerciseFields(type: "running", start: start, end: start.addingTimeInterval(3_725.9))
        XCTAssertEqual(fields["duration_seconds"] as? Int, 3_725, "whole seconds, pauses included, as Duration.seconds")
        XCTAssertEqual(fields["type"] as? String, "running")
        XCTAssertEqual(fields["start_time"] as? String, "2026-01-01T08:00:00Z")
        XCTAssertEqual(fields["end_time"] as? String, "2026-01-01T09:02:05Z")
    }

    /// The workout of issue 316: 3:31 of workout time in 4:38.
    func testAPausedWorkoutSendsItsActiveDurationNextToTheWholeOne() throws {
        let fields = HealthRecordMapping.exerciseFields(
            type: "walking", start: start, end: start.addingTimeInterval(278.6), active: 211.3
        )
        XCTAssertEqual(fields["duration_seconds"] as? Int, 278)
        XCTAssertEqual(fields["active_duration_seconds"] as? Int, 211)
        XCTAssertTrue(try json(["exercise": [fields]]).contains(#""active_duration_seconds":211"#))
    }

    func testAnActiveDurationIsNeverMoreThanTheWorkout() {
        func active(_ value: TimeInterval?, of length: TimeInterval = 1_800) -> Int? {
            HealthRecordMapping.exerciseFields(
                type: "running", start: start, end: start.addingTimeInterval(length), active: value
            )["active_duration_seconds"] as? Int
        }
        XCTAssertEqual(active(1_800), 1_800, "a workout without a pause")
        XCTAssertEqual(active(1_800.2, of: 1_799.9), 1_799, "a rounding apart")
        XCTAssertNil(active(3_600), "longer than the workout")
        XCTAssertNil(active(0), "none recorded")
        XCTAssertNil(active(0.4), "never 0")
        XCTAssertNil(active(nil))
        XCTAssertNil(active(.nan))
    }

    private func exercise(
        kcal: Double?, meters: Double?, sending: Set<HealthDataType> = [.exercise, .activeCalories, .distance]
    ) -> [String: Any] {
        HealthRecordMapping.exerciseFields(
            type: "running", start: start, end: start.addingTimeInterval(1_800), kcal: kcal, meters: meters,
            sending: sending
        )
    }

    func testAWorkoutsEnergyNeedsActiveCaloriesSwitchedOn() {
        let fields = exercise(kcal: 412, meters: 5_012, sending: [.exercise, .distance])
        XCTAssertNil(fields["kcal"])
        XCTAssertEqual(fields["meters"] as? Double, 5_012)
    }

    func testAWorkoutsDistanceNeedsDistanceSwitchedOn() {
        let fields = exercise(kcal: 412, meters: 5_012, sending: [.exercise, .activeCalories])
        XCTAssertEqual(fields["kcal"] as? Double, 412)
        XCTAssertNil(fields["meters"])
    }

    func testAWorkoutWithBothSwitchesOffIsWhatItWasBefore() throws {
        let fields = exercise(kcal: 412, meters: 5_012, sending: [.exercise, .steps, .totalCalories])
        XCTAssertEqual(Set(fields.keys), ["type", "start_time", "end_time", "duration_seconds"])
        let text = try json(["exercise": [fields]])
        XCTAssertFalse(text.contains("kcal"), text)
        XCTAssertFalse(text.contains("meters"), text)
    }

    func testAWorkoutWithEnergyAndDistanceSendsBoth() throws {
        let kcal = HealthRecordMapping.workoutKilocalories(recorded: 412.3456, legacyTotal: nil)
        let meters = HealthRecordMapping.workoutMeters(activity: .running, legacyTotal: nil) {
            $0 == .distanceWalkingRunning ? 5_012.3456 : nil
        }
        let fields = exercise(kcal: kcal, meters: meters)
        XCTAssertEqual(fields["kcal"] as? Double, 412.3456)
        XCTAssertEqual(fields["meters"] as? Double, 5_012.3456)
        let text = try json(["exercise": [fields]])
        XCTAssertTrue(text.contains(#""kcal":412.35"#), text)
        XCTAssertTrue(text.contains(#""meters":5012.346"#), text)
        XCTAssertTrue(text.contains(#""duration_seconds":1800"#), text)
    }

    func testAWorkoutWithoutDistanceLeavesMetersOut() throws {
        let kcal = HealthRecordMapping.workoutKilocalories(recorded: 187, legacyTotal: nil)
        let meters = HealthRecordMapping.workoutMeters(activity: .traditionalStrengthTraining, legacyTotal: nil) { _ in nil }
        let fields = exercise(kcal: kcal, meters: meters)
        XCTAssertEqual(fields["kcal"] as? Double, 187)
        XCTAssertNil(fields["meters"])
        XCTAssertFalse(try json(["exercise": [fields]]).contains("meters"))
    }

    func testAWorkoutWithoutDataLeavesBothOut() {
        let kcal = HealthRecordMapping.workoutKilocalories(recorded: nil, legacyTotal: nil)
        let meters = HealthRecordMapping.workoutMeters(activity: .yoga, legacyTotal: nil) { _ in nil }
        let fields = exercise(kcal: kcal, meters: meters)
        XCTAssertEqual(Set(fields.keys), ["type", "start_time", "end_time", "duration_seconds"])
    }

    func testAZeroIsLeftOutNotSent() {
        XCTAssertNil(HealthRecordMapping.workoutKilocalories(recorded: 0, legacyTotal: nil))
        XCTAssertNil(HealthRecordMapping.workoutKilocalories(recorded: nil, legacyTotal: 0))
        XCTAssertNil(HealthRecordMapping.workoutMeters(activity: .running, legacyTotal: nil) { _ in 0 })
        XCTAssertNil(HealthRecordMapping.workoutMeters(activity: .running, legacyTotal: 0) { _ in nil })
    }

    func testAWorkoutsDistanceIsTheOneOfItsActivity() {
        let recorded: [HKQuantityTypeIdentifier: Double] = [
            .distanceWalkingRunning: 10_000, .distanceCycling: 40_000, .distanceSwimming: 1_500,
            .distanceWheelchair: 3_000, .distanceDownhillSnowSports: 12_000
        ]
        func meters(_ activity: HKWorkoutActivityType) -> Double? {
            HealthRecordMapping.workoutMeters(activity: activity, legacyTotal: nil) { recorded[$0] }
        }
        XCTAssertEqual(meters(.running), 10_000)
        XCTAssertEqual(meters(.walking), 10_000)
        XCTAssertEqual(meters(.hiking), 10_000)
        XCTAssertEqual(meters(.soccer), 10_000, "on foot unless HealthKit has a distance of its own for it")
        XCTAssertEqual(meters(.cycling), 40_000)
        XCTAssertEqual(meters(.swimming), 1_500)
        XCTAssertEqual(meters(.wheelchairRunPace), 3_000)
        XCTAssertEqual(meters(.snowboarding), 12_000)
        XCTAssertEqual(meters(.swimBikeRun), 51_500, "a triathlon is the three together")
    }

    func testAnOlderWorkoutFallsBackOnItsSavedTotals() {
        XCTAssertEqual(HealthRecordMapping.workoutKilocalories(recorded: nil, legacyTotal: 300), 300)
        XCTAssertEqual(HealthRecordMapping.workoutKilocalories(recorded: 280, legacyTotal: 300), 280, "what it recorded comes first")
        XCTAssertEqual(HealthRecordMapping.workoutMeters(activity: .rowing, legacyTotal: 2_000) { _ in nil }, 2_000)
        XCTAssertEqual(HealthRecordMapping.workoutMeters(activity: .cycling, legacyTotal: 2_000) { $0 == .distanceCycling ? 1_900 : nil }, 1_900)
    }

    func testTheWorkoutsThatWereOtherHaveTheirNames() {
        let named: [(HKWorkoutActivityType, String)] = [
            (.downhillSkiing, "downhill_skiing"), (.snowboarding, "snowboarding"), (.crossCountrySkiing, "cross_country_skiing"),
            (.kickboxing, "kickboxing"), (.jumpRope, "jump_rope"), (.taiChi, "tai_chi"), (.pickleball, "pickleball"),
            (.barre, "barre"), (.cardioDance, "cardio_dance"), (.socialDance, "social_dance"), (.mixedCardio, "mixed_cardio"),
            (.stepTraining, "step_training"), (.fitnessGaming, "fitness_gaming"), (.discSports, "disc_sports"),
            (.handCycling, "hand_cycling"), (.swimBikeRun, "swim_bike_run"), (.transition, "transition"),
            (.underwaterDiving, "underwater_diving"), (.wheelchairWalkPace, "wheelchair_walk_pace"),
            (.wheelchairRunPace, "wheelchair_run_pace"), (.stairs, "stairs")
        ]
        for (type, name) in named { XCTAssertEqual(type.name, name) }
        // Names that went out before stay as they were.
        XCTAssertEqual(HKWorkoutActivityType.highIntensityIntervalTraining.name, "hiit")
        XCTAssertEqual(HKWorkoutActivityType.running.name, "running")
        XCTAssertEqual(HKWorkoutActivityType.other.name, "other")
        XCTAssertEqual(HKWorkoutActivityType(rawValue: 81)?.name, "other", "a value HealthKit does not define")
    }

    // MARK: - Serialization

    private func json(_ payload: [String: Any]) throws -> String {
        try XCTUnwrap(PayloadJSON.data(payload).flatMap { String(data: $0, encoding: .utf8) })
    }

    func testNumbersGoOutWithoutFloatNoise() throws {
        let text = try json([
            "weight": [["kilograms": 172.4 * 0.45359237, "time": "t"]],
            "height": [["meters": 1.8]],
            "distance": [["meters": 12.300000000000001]],
            "oxygen_saturation": [["percentage": 0.97 * 100]],
            "body_temperature": [["celsius": (98.7 - 32) / 1.8]],
            "hydration": [["liters": 0.1 + 0.2]],
            "blood_pressure": [["systolic": 121.0, "diastolic": 79.99999999999999]],
            "nutrition": [["calories": 452.05, "sodium_mg": 0.1 + 0.2, "protein_grams": 20.000000000000004]],
            "daily_totals": [["date": "2026-10-01", "steps": 8002, "distance_meters": 6210.4567, "active_calories": 312.5000001]]
        ])
        for expected in [
            #""kilograms":78.2"#, #""meters":1.8"#, #""meters":12.3"#, #""percentage":97"#, #""celsius":37.06"#,
            #""liters":0.3"#, #""systolic":121"#, #""diastolic":80"#, #""calories":452.05"#, #""sodium_mg":0.3"#,
            #""protein_grams":20"#, #""steps":8002"#, #""distance_meters":6210.46"#, #""active_calories":312.5"#
        ] {
            XCTAssertTrue(text.contains(expected), "\(expected) in \(text)")
        }
        XCTAssertFalse(text.contains("0000"), text)
        XCTAssertFalse(text.contains("9999"), text)
    }

    func testIntegersBooleansAndTextStayAsTheyAre() throws {
        let text = try json([
            "backfill": true, "window_complete": false, "app_version": "1.6.0",
            "heart_rate": [["bpm": 72, "time": "t"]],
            "sleep": [["duration_seconds": 27_000, "stages": [["stage": "deep", "duration_seconds": 600]]]]
        ])
        for expected in [#""backfill":true"#, #""window_complete":false"#, #""app_version":"1.6.0""#, #""bpm":72"#, #""duration_seconds":600"#] {
            XCTAssertTrue(text.contains(expected), "\(expected) in \(text)")
        }
    }

    func testAFieldWithoutFixedDecimalsKeepsItsShortestExactForm() throws {
        let text = try json(["future": [["ratio": 0.1 + 0.2, "small": 0.000123]]])
        XCTAssertTrue(text.contains(#""ratio":0.30000000000000004"#), text)
        XCTAssertTrue(text.contains(#""small":0.000123"#), text)
    }

    func testFractionsRoundHalfUpFromTheirShortestForm() throws {
        let text = try json(["oxygen_saturation": [["percentage": 97.45]], "weight": [["kilograms": 0.125]]])
        XCTAssertTrue(text.contains(#""percentage":97.5"#), text)
        XCTAssertTrue(text.contains(#""kilograms":0.13"#), text)
    }

    /// The fields of every record a mapper builds, and the fields readDataForType writes
    /// itself, each with fixed decimals wherever it holds a fraction.
    func testEveryNumericFieldTheAppSendsHasItsDecimals() {
        func fractionFields(_ value: Any, field: String? = nil) -> Set<String> {
            switch value {
            case let dictionary as [String: Any]:
                return dictionary.reduce(into: Set<String>()) { $0.formUnion(fractionFields($1.value, field: $1.key)) }
            case let array as [Any]:
                return array.reduce(into: Set<String>()) { $0.formUnion(fractionFields($1, field: field)) }
            case is Double:
                return field.map { [$0] } ?? []
            default:
                return []
            }
        }
        let everyNutrient = (HealthRecordMapping.mainNutrients + HealthRecordMapping.foodOnlyNutrients).map {
            nutrient($0.identifier, 1.5, $0.unit)
        }
        let records: [Any] = [
            HealthRecordMapping.vo2MaxFields(quantitySample(.vo2Max, HKQuantity(unit: HealthRecordMapping.vo2MaxUnit, doubleValue: 40.5))),
            HealthRecordMapping.basalBodyTemperatureFields(quantitySample(.basalBodyTemperature, HKQuantity(unit: .degreeCelsius(), doubleValue: 36.4))),
            HealthRecordMapping.fields(of: .bodyMassIndex, quantitySample(.bodyMassIndex, HKQuantity(unit: .count(), doubleValue: 23.4))) ?? [:],
            HealthRecordMapping.fields(of: .waistCircumference, quantitySample(.waistCircumference, HKQuantity(unit: .meter(), doubleValue: 0.84))) ?? [:],
            pressureRecords([reading(pressure(.bloodPressureSystolic, 121.5), pressure(.bloodPressureDiastolic, 79.5))], systolic: [], diastolic: []),
            nutritionRecords([food(everyNutrient)]),
            DailyTotals.entries(days: ["2026-01-01"], sums: [
                .stepCount: ["2026-01-01": 8002], .activeEnergyBurned: ["2026-01-01": 312.5],
                .basalEnergyBurned: ["2026-01-01": 1600.5]
            ].merging(HealthDataType.distanceIdentifiers.map { ($0, ["2026-01-01": 10.5]) }) { $1 })
        ]
        let mapped = fractionFields(records)
        XCTAssertTrue(mapped.isSuperset(of: [
            "vo2_ml_per_min_per_kg", "celsius", "systolic", "calories", "caffeine_mg", "distance_meters", "kilograms_per_square_meter", "meters"
        ]))
        let written = ["meters", "kcal", "kilograms", "calories", "celsius", "liters", "mmol_per_liter", "percentage", "rate",
                       "heart_rate_variability_millis"]
        for field in mapped.union(written) {
            XCTAssertNotNil(PayloadJSON.decimals(for: field), field)
        }
    }

    func testANumberJSONCannotHoldIsLeftOutAndTheRestGoes() throws {
        let text = try json([
            "weight": [["kilograms": Double.nan, "time": "t"]],
            "height": [["meters": 5e-324, "time": "t"]],
            "steps": [["count": 5]]
        ])
        XCTAssertFalse(text.contains("kilograms"), text)
        XCTAssertTrue(text.contains(#""time":"t""#), text)
        XCTAssertTrue(text.contains(#""meters":0"#), text)
        XCTAssertTrue(text.contains(#""count":5"#), text)
    }

    func testRecordsSerializeAsJSON() {
        let records: [[String: Any]] = [
            HealthRecordMapping.vo2MaxFields(quantitySample(.vo2Max, HKQuantity(unit: HealthRecordMapping.vo2MaxUnit, doubleValue: 40))),
            HealthRecordMapping.basalBodyTemperatureFields(quantitySample(.basalBodyTemperature, HKQuantity(unit: .degreeCelsius(), doubleValue: 36.4))),
            HealthRecordMapping.cervicalMucusFields(categorySample(.cervicalMucusQuality, value: 1)),
            HealthRecordMapping.sexualActivityFields(categorySample(.sexualActivity, value: 0))
        ]
        XCTAssertTrue(JSONSerialization.isValidJSONObject(records))
    }
}
