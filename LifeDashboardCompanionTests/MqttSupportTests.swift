import Network
import Security
import XCTest
@testable import LifeDashboardCompanion

final class MqttSupportTests: XCTestCase {

    func testEmptyPayloadYieldsNoSensors() {
        XCTAssertEqual(MqttSupport.sensors(from: [:]), [])
    }

    func testLatestRecordWinsPerType() {
        let payload: [String: Any] = [
            "heart_rate": [
                ["bpm": 70, "time": "2026-01-01T08:00:00Z", "source": "com.app.a"],
                ["bpm": 85, "time": "2026-01-01T09:00:00Z", "source": "com.app.b"]
            ]
        ]
        let sensors = MqttSupport.sensors(from: payload)
        XCTAssertEqual(sensors.count, 1)
        XCTAssertEqual(sensors[0].key, "heart_rate")
        XCTAssertEqual(sensors[0].state, "85")
        XCTAssertEqual(sensors[0].attributes["source"], "com.app.b")
        XCTAssertEqual(sensors[0].attributes["measured_at"], "2026-01-01T09:00:00Z")
    }

    func testBloodPressureYieldsTwoSensors() {
        let payload: [String: Any] = [
            "blood_pressure": [["systolic": 121.0, "diastolic": 79.0, "time": "2026-01-01T08:00:00Z"]]
        ]
        let keys = MqttSupport.sensors(from: payload).map(\.key).sorted()
        XCTAssertEqual(keys, ["blood_pressure_diastolic", "blood_pressure_systolic"])
    }

    func testSleepSensorConvertsSecondsToMinutes() {
        let payload: [String: Any] = [
            "sleep": [["duration_seconds": 27000, "session_end_time": "2026-01-01T07:00:00Z"]]
        ]
        let sensor = MqttSupport.sensors(from: payload)[0]
        XCTAssertEqual(sensor.key, "sleep_duration")
        XCTAssertEqual(sensor.state, "450")
    }

    func testBasalBodyTemperatureAndVo2MaxMatchAndroidSensors() {
        let payload: [String: Any] = [
            "basal_body_temperature": [["celsius": 36.45, "time": "2026-01-01T06:30:00Z"]],
            "vo2_max": [["vo2_ml_per_min_per_kg": 42.5, "time": "2026-01-01T09:00:00Z"]]
        ]
        let sensors = Dictionary(uniqueKeysWithValues: MqttSupport.sensors(from: payload).map { ($0.key, $0) })
        XCTAssertEqual(sensors.count, 2)

        let temperature = sensors["basal_body_temperature"]
        XCTAssertEqual(temperature?.name, "Basal Body Temperature")
        XCTAssertEqual(temperature?.state, "36.5", "one decimal, rounded half up as Android's String.format")
        XCTAssertEqual(temperature?.unit, "°C")
        XCTAssertEqual(temperature?.deviceClass, "temperature")

        let vo2Max = sensors["vo2_max"]
        XCTAssertEqual(vo2Max?.name, "VO2 Max")
        XCTAssertEqual(vo2Max?.state, "42.5")
        XCTAssertEqual(vo2Max?.unit, "mL/min/kg")
        XCTAssertNil(vo2Max?.deviceClass)
    }

    func testStatesKeepAndroidsDecimalsWhateverTheValue() {
        let payload: [String: Any] = [
            "oxygen_saturation": [["percentage": 97, "time": "t"]],
            "height": [["meters": 1.8, "time": "t"]],
            "weight": [["kilograms": 78.25, "time": "t"]],
            "blood_pressure": [["systolic": 121, "diastolic": 79.5, "time": "t"]],
            "blood_glucose": [["mmol_per_liter": 5.5, "time": "t"]],
            "hydration": [["liters": 0.25, "end_time": "t"]],
            "heart_rate_variability": [["heart_rate_variability_millis": 41.97, "time": "t"]],
            "respiratory_rate": [["rate": 15, "time": "t"]],
            "body_fat": [["percentage": 21.04, "time": "t"]],
            "heart_rate": [["bpm": 64, "time": "t"]]
        ]
        let states = Dictionary(uniqueKeysWithValues: MqttSupport.sensors(from: payload).map { ($0.key, $0.state) })
        XCTAssertEqual(states, [
            "oxygen_saturation": "97.0",
            "height": "1.80",
            "weight": "78.3",
            "blood_pressure_systolic": "121.0",
            "blood_pressure_diastolic": "79.5",
            "blood_glucose": "5.50",
            "hydration": "0.25",
            "heart_rate_variability": "42.0",
            "respiratory_rate": "15.0",
            "body_fat": "21.0",
            "heart_rate": "64"
        ])
    }

    func testSleepIsWholeMinutesCutAsAndroidCutsThem() {
        let payload: [String: Any] = [
            "sleep": [["duration_seconds": 27_123, "session_end_time": "2026-01-01T07:00:00Z"]]
        ]
        XCTAssertEqual(MqttSupport.sensors(from: payload).first?.state, "452", "452.05 minutes")
    }

    func testFixedRoundsHalfUpFromTheShortestForm() {
        XCTAssertEqual(MqttSupport.fixed(0.125, decimals: 2), "0.13")
        XCTAssertEqual(MqttSupport.fixed(2.675, decimals: 2), "2.68", "2.67499999... as a double, 2.675 as Android reads it")
        XCTAssertEqual(MqttSupport.fixed(78.19932458800001, decimals: 1), "78.2")
        XCTAssertEqual(MqttSupport.fixed(5921.4, decimals: 0), "5921")
    }

    func testCycleTrackingStaysWebhookOnly() {
        let payload: [String: Any] = [
            "menstruation_flow": [["flow": "light", "time": "2026-01-01T00:00:00Z"]],
            "intermenstrual_bleeding": [["time": "2026-01-02T00:00:00Z"]],
            "ovulation_test": [["result": "positive", "time": "2026-01-03T08:00:00Z"]],
            "cervical_mucus": [["appearance": "egg_white", "sensation": "unknown", "time": "2026-01-03T08:00:00Z"]],
            "sexual_activity": [["protection_used": "unknown", "time": "2026-01-03T22:00:00Z"]]
        ]
        XCTAssertEqual(MqttSupport.sensors(from: payload), [])
    }

    func testTopicsFollowTheExpectedShape() {
        XCTAssertEqual(MqttSupport.stateTopic(baseTopic: "lifedashboard-ios", key: "weight"),
                       "lifedashboard-ios/weight/state")
        XCTAssertEqual(MqttSupport.attributesTopic(baseTopic: "lifedashboard-ios", key: "weight"),
                       "lifedashboard-ios/weight/attributes")
        XCTAssertEqual(MqttSupport.discoveryTopic(discoveryPrefix: "homeassistant", key: "weight"),
                       "homeassistant/sensor/life_dashboard_companion_ios_weight/config")
    }

    func testDiscoveryConfigContainsRequiredHomeAssistantFields() {
        let sensor = MqttSensor(key: "weight", name: "Weight", state: "80.5",
                                unit: "kg", deviceClass: "weight",
                                attributes: ["measured_at": "2026-01-01T08:00:00Z"])
        let json = String(data: MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.3.0"), encoding: .utf8) ?? ""
        for expected in [
            "\"unique_id\":\"life_dashboard_companion_ios_weight\"",
            "\"state_topic\":\"lifedashboard-ios\\/weight\\/state\"",
            "\"unit_of_measurement\":\"kg\"",
            "\"device_class\":\"weight\"",
            "\"sw_version\":\"1.3.0\"",
            "\"identifiers\":[\"life_dashboard_companion_ios\"]"
        ] {
            XCTAssertTrue(json.contains(expected), "missing \(expected) in \(json)")
        }
    }
    // MARK: - Phone name

    /// Android's MqttSupportTest vectors, so a name gives the same slug on both apps.
    func testPhoneSlugFollowsTheAndroidApp() {
        XCTAssertNil(MqttSupport.phoneSlug(nil))
        XCTAssertNil(MqttSupport.phoneSlug("   "))
        XCTAssertEqual(MqttSupport.phoneSlug("Pixel 8"), "pixel_8")
        XCTAssertEqual(MqttSupport.phoneSlug("  Zoë's phone  "), "zoe_s_phone")
        XCTAssertEqual(MqttSupport.phoneSlug("Owen--Phone!"), "owen_phone")
        XCTAssertEqual(MqttSupport.phoneSlug("a_b"), "a_b")
        XCTAssertEqual(MqttSupport.phoneSlug("a_ b"), "a__b", "a typed underscore stays next to a replaced run")
        XCTAssertNil(MqttSupport.phoneSlug("!!!"), "a name with nothing usable in it is no name")
        XCTAssertEqual(MqttSupport.phoneSlug("Åse’s iPhone 15"), "ase_s_iphone_15")
    }

    func testWithoutANameTheTopicsAndIdsStayAsTheyWere() {
        XCTAssertEqual(MqttSupport.stateTopic(baseTopic: "lifedashboard-ios", key: "weight", slug: nil), "lifedashboard-ios/weight/state")
        XCTAssertEqual(MqttSupport.deviceId(slug: nil), "life_dashboard_companion_ios")
        XCTAssertEqual(MqttSupport.deviceName(phoneName: nil), "Life Dashboard Companion (iOS)")
        XCTAssertEqual(MqttSupport.deviceName(phoneName: " "), "Life Dashboard Companion (iOS)")

        let sensor = MqttSensor(key: "weight", name: "Weight", state: "80.5", unit: "kg", deviceClass: "weight", attributes: [:])
        XCTAssertEqual(
            MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.4.1", phoneName: ""),
            MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.4.1"),
            "an empty name is no name"
        )
        XCTAssertEqual(
            MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.4.1", phoneName: "!!!"),
            MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.4.1"),
            "a name without a slug publishes nameless, device name included"
        )
    }

    func testANamedIPhoneGetsItsOwnDeviceAndTopics() throws {
        let slug = MqttSupport.phoneSlug("Owen's iPhone")
        XCTAssertEqual(MqttSupport.stateTopic(baseTopic: "lifedashboard-ios", key: "weight", slug: slug),
                       "lifedashboard-ios/owen_s_iphone/weight/state")
        XCTAssertEqual(MqttSupport.attributesTopic(baseTopic: "lifedashboard-ios", key: "weight", slug: slug),
                       "lifedashboard-ios/owen_s_iphone/weight/attributes")
        XCTAssertEqual(MqttSupport.discoveryTopic(discoveryPrefix: "homeassistant", key: "weight", slug: slug),
                       "homeassistant/sensor/life_dashboard_companion_ios_owen_s_iphone_weight/config")

        let sensor = MqttSensor(key: "weight", name: "Weight", state: "80.5", unit: "kg", deviceClass: "weight", attributes: [:])
        let data = MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.4.1", phoneName: "Owen's iPhone")
        let config = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(config["unique_id"] as? String, "life_dashboard_companion_ios_owen_s_iphone_weight")
        XCTAssertEqual(config["state_topic"] as? String, "lifedashboard-ios/owen_s_iphone/weight/state")
        XCTAssertEqual(config["json_attributes_topic"] as? String, "lifedashboard-ios/owen_s_iphone/weight/attributes")
        let device = try XCTUnwrap(config["device"] as? [String: Any])
        XCTAssertEqual(device["identifiers"] as? [String], ["life_dashboard_companion_ios_owen_s_iphone"])
        XCTAssertEqual(device["name"] as? String, "Life Dashboard Companion (iOS, Owen's iPhone)")
    }

    func testARenameClearsTheOldDeviceOnce() {
        let keys = ["weight", "heart_rate"]
        func clear(_ previous: String?, _ current: String?) -> [String] {
            MqttSupport.topicsToClearOnRename(baseTopic: "lifedashboard-ios", discoveryPrefix: "homeassistant",
                                              keys: keys, previousSlug: previous, currentSlug: current)
        }
        XCTAssertEqual(clear(nil, nil), [], "an iPhone that never had a name changes nothing")
        XCTAssertEqual(clear("owen", "owen"), [])

        // Nameless until now, then named: the nameless device goes, state and attributes first.
        XCTAssertEqual(clear(nil, "owen"), [
            "lifedashboard-ios/weight/state",
            "lifedashboard-ios/weight/attributes",
            "homeassistant/sensor/life_dashboard_companion_ios_weight/config",
            "lifedashboard-ios/heart_rate/state",
            "lifedashboard-ios/heart_rate/attributes",
            "homeassistant/sensor/life_dashboard_companion_ios_heart_rate/config"
        ])
        // Renamed again: the previous name's device goes, the nameless topics are left alone.
        XCTAssertEqual(clear("owen", "zoe").first, "lifedashboard-ios/owen/weight/state")
        // Name removed: back to nameless, the named device goes.
        XCTAssertEqual(clear("zoe", nil).last, "homeassistant/sensor/life_dashboard_companion_ios_zoe_heart_rate/config")
    }

    /// Only an iPhone that published before clears an old device: a second iPhone set up with a
    /// name must not empty the first one's nameless topics.
    func testAnIPhoneWithoutAPublishOnRecordClearsNothing() {
        let name = "mqtt-support-tests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        let prefs = PreferencesManager(defaults: UserDefaults(suiteName: name)!, secrets: InMemorySecretStore())
        XCTAssertFalse(prefs.mqttHasPublished)

        prefs.mqttLastStatus = MqttStatus.published(sensors: 3, at: Date())
        XCTAssertTrue(prefs.mqttHasPublished, "an install from before the record published nameless")
        XCTAssertNil(prefs.mqttPublishedSlug)

        prefs.mqttLastStatus = ""
        prefs.mqttPublishedSlug = nil
        XCTAssertTrue(prefs.mqttHasPublished, "a nameless publish is on record")
        XCTAssertNil(prefs.mqttPublishedSlug)
        prefs.mqttPublishedSlug = "owen"
        XCTAssertEqual(prefs.mqttPublishedSlug, "owen")
    }

    /// A rename clears every key the iPhone can publish, since it keeps no list of what it did.
    func testAllSensorKeysCoverEverySensor() {
        let payload: [String: Any] = [
            "steps": [["count": 10, "end_time": "2026-01-01T08:00:00Z"]],
            "heart_rate": [["bpm": 60, "time": "2026-01-01T08:00:00Z"]],
            "resting_heart_rate": [["bpm": 50, "time": "2026-01-01T08:00:00Z"]],
            "heart_rate_variability": [["heart_rate_variability_millis": 40, "time": "2026-01-01T08:00:00Z"]],
            "sleep": [["duration_seconds": 3600, "session_end_time": "2026-01-01T08:00:00Z"]],
            "weight": [["kilograms": 80, "time": "2026-01-01T08:00:00Z"]],
            "height": [["meters": 1.8, "time": "2026-01-01T08:00:00Z"]],
            "blood_glucose": [["mmol_per_liter": 5.5, "time": "2026-01-01T08:00:00Z"]],
            "oxygen_saturation": [["percentage": 98, "time": "2026-01-01T08:00:00Z"]],
            "body_temperature": [["celsius": 36.8, "time": "2026-01-01T08:00:00Z"]],
            "basal_body_temperature": [["celsius": 36.4, "time": "2026-01-01T08:00:00Z"]],
            "respiratory_rate": [["rate": 14, "time": "2026-01-01T08:00:00Z"]],
            "distance": [["meters": 100, "end_time": "2026-01-01T08:00:00Z"]],
            "active_calories": [["calories": 10, "end_time": "2026-01-01T08:00:00Z"]],
            "total_calories": [["calories": 20, "end_time": "2026-01-01T08:00:00Z"]],
            "hydration": [["liters": 0.25, "end_time": "2026-01-01T08:00:00Z"]],
            "body_fat": [["percentage": 20, "time": "2026-01-01T08:00:00Z"]],
            "lean_body_mass": [["kilograms": 60, "time": "2026-01-01T08:00:00Z"]],
            "body_mass_index": [["kilograms_per_square_meter": 23.4, "time": "2026-01-01T08:00:00Z"]],
            "waist_circumference": [["meters": 0.84, "time": "2026-01-01T08:00:00Z"]],
            "vo2_max": [["vo2_ml_per_min_per_kg": 42, "time": "2026-01-01T08:00:00Z"]],
            "blood_pressure": [["systolic": 120, "diastolic": 80, "time": "2026-01-01T08:00:00Z"]],
            "daily_totals": [["date": "2026-01-01", "steps": 10, "distance_meters": 100, "active_calories": 10, "total_calories": 20]]
        ]
        let published = Set(MqttSupport.sensors(from: payload, today: "2026-01-01").map(\.key))
        XCTAssertTrue(published.isDisjoint(with: MqttSupport.retiredSensorKeys))
        XCTAssertFalse(published.isEmpty)
        XCTAssertTrue(published.isSubset(of: Set(MqttSupport.allSensorKeys)), "missing \(published.subtracting(MqttSupport.allSensorKeys))")
    }
    // MARK: - Today's totals

    private let totals: [String: Any] = [
        "steps": [["count": 40, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:10:00Z"]],
        "distance": [["meters": 31.5, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:10:00Z"]],
        "daily_totals": [
            ["date": "2026-09-29", "steps": 12_000, "distance_meters": 9000.0, "active_calories": 600.0, "total_calories": 2400.0],
            ["date": "2026-09-30", "steps": 8002, "distance_meters": 5920.6, "active_calories": 312.4, "total_calories": 1890.5]
        ]
    ]

    /// Android's four day sensors, from today's entry, and no latest-record sensor for the raw
    /// steps and distance records.
    func testTodaysTotalsBecomeTheAndroidAppsDaySensors() throws {
        let sensors = Dictionary(uniqueKeysWithValues: MqttSupport.sensors(from: totals, today: "2026-09-30").map { ($0.key, $0) })
        XCTAssertEqual(Set(sensors.keys), ["steps_today", "distance_today", "active_calories_today", "total_calories_today"])

        let steps = try XCTUnwrap(sensors["steps_today"])
        XCTAssertEqual(steps.name, "Steps Today")
        XCTAssertEqual(steps.state, "8002")
        XCTAssertEqual(steps.unit, "steps")
        XCTAssertNil(steps.deviceClass)
        XCTAssertEqual(steps.stateClass, "total_increasing")
        XCTAssertEqual(steps.attributes, ["date": "2026-09-30"])

        let distance = try XCTUnwrap(sensors["distance_today"])
        XCTAssertEqual(distance.name, "Distance Today")
        XCTAssertEqual(distance.state, "5921")
        XCTAssertEqual(distance.unit, "m")
        XCTAssertEqual(distance.deviceClass, "distance")

        XCTAssertEqual(sensors["active_calories_today"]?.name, "Active Calories Today")
        XCTAssertEqual(sensors["active_calories_today"]?.state, "312")
        XCTAssertEqual(sensors["active_calories_today"]?.unit, "kcal")
        XCTAssertEqual(sensors["total_calories_today"]?.name, "Total Calories Today")
        XCTAssertEqual(sensors["total_calories_today"]?.state, "1891")
    }

    func testFloorsAndDaylightBecomeDaySensors() throws {
        let payload: [String: Any] = [
            "floors_climbed": [["floors": 2, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:10:00Z"]],
            "time_in_daylight": [["minutes": 6.5, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:10:00Z"]],
            "daily_totals": [["date": "2026-09-30", "floors_climbed": 14, "time_in_daylight_minutes": 73.6]]
        ]
        let sensors = Dictionary(uniqueKeysWithValues: MqttSupport.sensors(from: payload, today: "2026-09-30").map { ($0.key, $0) })
        XCTAssertEqual(Set(sensors.keys), ["floors_climbed_today", "time_in_daylight_today"], "no latest-record sensor for one stretch")

        let floors = try XCTUnwrap(sensors["floors_climbed_today"])
        XCTAssertEqual(floors.name, "Floors Climbed Today")
        XCTAssertEqual(floors.state, "14")
        XCTAssertEqual(floors.unit, "floors")
        XCTAssertEqual(floors.stateClass, "total_increasing")
        XCTAssertEqual(floors.attributes, ["date": "2026-09-30"])

        let daylight = try XCTUnwrap(sensors["time_in_daylight_today"])
        XCTAssertEqual(daylight.name, "Time in Daylight Today")
        XCTAssertEqual(daylight.state, "74")
        XCTAssertEqual(daylight.unit, "min")
        XCTAssertEqual(daylight.deviceClass, "duration")
    }

    // MARK: - Activity rings

    private let rings: [String: Any] = [
        "activity_rings": [
            ["date": "2026-09-29", "move_kcal": 640.0, "move_goal_kcal": 500, "exercise_minutes": 55, "exercise_goal_minutes": 30,
             "stand_hours": 13, "stand_goal_hours": 12],
            ["date": "2026-09-30", "move_kcal": 412.34, "move_goal_kcal": 500, "exercise_minutes": 34, "exercise_goal_minutes": 30,
             "stand_hours": 9, "stand_goal_hours": 12]
        ]
    ]

    func testTodaysRingsBecomeThreeSensorsWithTheirGoal() throws {
        let sensors = Dictionary(uniqueKeysWithValues: MqttSupport.sensors(from: rings, today: "2026-09-30").map { ($0.key, $0) })
        XCTAssertEqual(Set(sensors.keys), ["move_ring_today", "exercise_ring_today", "stand_ring_today"])

        let move = try XCTUnwrap(sensors["move_ring_today"])
        XCTAssertEqual(move.name, "Move Ring Today")
        XCTAssertEqual(move.state, "412")
        XCTAssertEqual(move.unit, "kcal")
        XCTAssertEqual(move.stateClass, "total_increasing")
        XCTAssertEqual(move.attributes, ["date": "2026-09-30", "goal": "500"])

        let exercise = try XCTUnwrap(sensors["exercise_ring_today"])
        XCTAssertEqual(exercise.state, "34")
        XCTAssertEqual(exercise.unit, "min")
        XCTAssertEqual(exercise.deviceClass, "duration")
        XCTAssertEqual(exercise.attributes["goal"], "30")

        let stand = try XCTUnwrap(sensors["stand_ring_today"])
        XCTAssertEqual(stand.state, "9")
        XCTAssertEqual(stand.unit, "h")
        XCTAssertEqual(stand.attributes["goal"], "12")

        for sensor in sensors.values {
            let config = try XCTUnwrap(JSONSerialization.jsonObject(
                with: MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.0")
            ) as? [String: Any])
            XCTAssertEqual(config["unique_id"] as? String, "life_dashboard_companion_ios_\(sensor.key)")
            XCTAssertEqual(config["suggested_display_precision"] as? Int, 0)
        }
    }

    func testAnotherDaysRingsAreNotTodays() {
        XCTAssertEqual(MqttSupport.sensors(from: rings, today: "2026-10-01"), [])
        XCTAssertEqual(MqttSupport.sensors(from: rings), [], "without a day nothing says which rings are today's")
    }

    func testARingTheDayDoesNotHaveGetsNoSensor() {
        let payload: [String: Any] = ["activity_rings": [["date": "2026-09-30", "move_minutes": 48, "move_goal_minutes": 60]]]
        let sensors = MqttSupport.sensors(from: payload, today: "2026-09-30")
        XCTAssertEqual(sensors.map(\.key), ["move_minutes_today"])
        XCTAssertEqual(sensors.first?.unit, "min")
    }

    func testEveryRingSensorHoldsOneDayAndIsClearedOnARename() {
        for key in ["move_ring_today", "move_minutes_today", "exercise_ring_today", "stand_ring_today",
                    "floors_climbed_today", "time_in_daylight_today"] {
            XCTAssertTrue(MqttSupport.daySensorKeys.contains(key), key)
            XCTAssertTrue(MqttSupport.allSensorKeys.contains(key), key)
        }
        XCTAssertEqual(Set(MqttSupport.allSensorKeys).count, MqttSupport.allSensorKeys.count)
    }

    // MARK: - Walking and wrist temperature

    func testWalkingMetricsAndWristTemperatureBecomeLatestValueSensors() throws {
        let payload: [String: Any] = [
            "walking_speed": [
                ["meters_per_second": 1.1, "start_time": "2026-09-30T07:00:00Z", "end_time": "2026-09-30T07:05:00Z"],
                ["meters_per_second": 1.306, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:05:00Z", "source": "iPhone"]
            ],
            "walking_step_length": [["meters": 0.684, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:05:00Z"]],
            "walking_asymmetry": [["percentage": 4.0, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:05:00Z"]],
            "walking_double_support": [["percentage": 28.74, "start_time": "2026-09-30T08:00:00Z", "end_time": "2026-09-30T08:05:00Z"]],
            "walking_steadiness": [["percentage": 82.0, "classification": "ok", "start_time": "2026-09-23T00:00:00Z", "end_time": "2026-09-30T00:00:00Z"]],
            "sleeping_wrist_temperature": [["celsius": 35.704, "start_time": "2026-09-29T22:00:00Z", "end_time": "2026-09-30T05:00:00Z"]]
        ]
        let sensors = Dictionary(uniqueKeysWithValues: MqttSupport.sensors(from: payload).map { ($0.key, $0) })
        XCTAssertEqual(Set(sensors.keys), [
            "walking_speed", "walking_step_length", "walking_asymmetry", "walking_double_support", "walking_steadiness",
            "sleeping_wrist_temperature"
        ])
        XCTAssertTrue(Set(sensors.keys).isSubset(of: Set(MqttSupport.allSensorKeys)))

        let speed = try XCTUnwrap(sensors["walking_speed"])
        XCTAssertEqual(speed.name, "Walking Speed")
        XCTAssertEqual(speed.state, "1.31")
        XCTAssertEqual(speed.unit, "m/s")
        XCTAssertEqual(speed.deviceClass, "speed")
        XCTAssertEqual(speed.attributes, ["measured_at": "2026-09-30T08:05:00Z", "source": "iPhone"])

        XCTAssertEqual(sensors["walking_step_length"]?.state, "0.68")
        XCTAssertEqual(sensors["walking_step_length"]?.unit, "m")
        XCTAssertEqual(sensors["walking_asymmetry"]?.state, "4.0")
        XCTAssertEqual(sensors["walking_double_support"]?.state, "28.7")
        XCTAssertEqual(sensors["walking_double_support"]?.name, "Double Support Time")
        XCTAssertEqual(sensors["walking_steadiness"]?.state, "82.0")
        XCTAssertEqual(sensors["walking_steadiness"]?.unit, "%")

        let wrist = try XCTUnwrap(sensors["sleeping_wrist_temperature"])
        XCTAssertEqual(wrist.name, "Sleeping Wrist Temperature")
        XCTAssertEqual(wrist.state, "35.70")
        XCTAssertEqual(wrist.unit, "°C")
        XCTAssertEqual(wrist.deviceClass, "temperature")
        XCTAssertEqual(wrist.attributes["measured_at"], "2026-09-30T05:00:00Z")
    }

    // MARK: - Body mass index and waist circumference

    func testBodyMassIndexAndWaistBecomeLatestValueSensors() throws {
        let payload: [String: Any] = [
            "body_mass_index": [
                ["kilograms_per_square_meter": 24.1, "time": "2026-09-28T07:00:00Z", "source": "Scale"],
                ["kilograms_per_square_meter": 23.46, "time": "2026-09-30T07:00:00Z", "source": "Scale", "uuid": "U1"]
            ],
            "waist_circumference": [["meters": 0.8509, "time": "2026-09-29T07:30:00Z", "source": "Health"]]
        ]
        let sensors = Dictionary(uniqueKeysWithValues: MqttSupport.sensors(from: payload).map { ($0.key, $0) })
        XCTAssertEqual(Set(sensors.keys), ["body_mass_index", "waist_circumference"])
        XCTAssertTrue(Set(sensors.keys).isSubset(of: Set(MqttSupport.allSensorKeys)))
        XCTAssertTrue(Set(sensors.keys).isDisjoint(with: MqttSupport.daySensorKeys))

        let bmi = try XCTUnwrap(sensors["body_mass_index"])
        XCTAssertEqual(bmi.name, "Body Mass Index")
        XCTAssertEqual(bmi.state, "23.5")
        XCTAssertNil(bmi.unit)
        XCTAssertNil(bmi.deviceClass)
        XCTAssertEqual(bmi.stateClass, "measurement")
        XCTAssertEqual(bmi.attributes, ["measured_at": "2026-09-30T07:00:00Z", "source": "Scale", "uuid": "U1"])

        let waist = try XCTUnwrap(sensors["waist_circumference"])
        XCTAssertEqual(waist.name, "Waist Circumference")
        XCTAssertEqual(waist.state, "0.85")
        XCTAssertEqual(waist.unit, "m")
        XCTAssertEqual(waist.deviceClass, "distance")
        XCTAssertEqual(waist.stateClass, "measurement")
        XCTAssertEqual(waist.attributes["measured_at"], "2026-09-29T07:30:00Z")
    }

    /// No unit, so Home Assistant gets none to show next to the index.
    func testTheBodyMassIndexSensorIsDiscoveredWithoutAUnit() throws {
        let payload: [String: Any] = ["body_mass_index": [["kilograms_per_square_meter": 23.4, "time": "2026-09-30T07:00:00Z"]]]
        let sensor = try XCTUnwrap(MqttSupport.sensors(from: payload).first)
        let data = MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.16.0")
        let config = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(config["unit_of_measurement"])
        XCTAssertNil(config["device_class"])
        XCTAssertEqual(config["state_class"] as? String, "measurement")
        XCTAssertEqual(config["suggested_display_precision"] as? Int, 1)
    }

    // MARK: - Breathing disturbances

    func testBreathingDisturbancesBecomeALatestValueSensor() throws {
        let payload: [String: Any] = [
            "breathing_disturbances": [
                ["count": 9.4, "start_time": "2026-09-28T21:40:00Z", "end_time": "2026-09-29T05:10:00Z", "source": "Apple Watch"],
                ["count": 6.237, "start_time": "2026-09-29T22:00:00Z", "end_time": "2026-09-30T05:30:00Z", "source": "Apple Watch"]
            ]
        ]
        let sensors = MqttSupport.sensors(from: payload)
        XCTAssertEqual(sensors.map(\.key), ["breathing_disturbances"])
        XCTAssertTrue(MqttSupport.allSensorKeys.contains("breathing_disturbances"))
        XCTAssertFalse(MqttSupport.daySensorKeys.contains("breathing_disturbances"))

        let sensor = try XCTUnwrap(sensors.first)
        XCTAssertEqual(sensor.name, "Breathing Disturbances")
        XCTAssertEqual(sensor.state, "6.24")
        XCTAssertEqual(sensor.unit, "events/h")
        XCTAssertNil(sensor.deviceClass)
        XCTAssertEqual(sensor.attributes, ["measured_at": "2026-09-30T05:30:00Z", "source": "Apple Watch"])
    }

    func testAQuietNightOfBreathingDisturbancesStillPublishesItsZero() throws {
        let payload: [String: Any] = [
            "breathing_disturbances": [["count": 0.0, "start_time": "2026-09-29T22:00:00Z", "end_time": "2026-09-30T05:30:00Z"]]
        ]
        XCTAssertEqual(MqttSupport.sensors(from: payload).first?.state, "0.00")
    }

    /// Yesterday's entry is not today's total: shortly after midnight it would pass for one.
    func testNoEntryForTodayPublishesNoDaySensors() {
        XCTAssertEqual(MqttSupport.sensors(from: totals, today: "2026-10-01"), [])
        XCTAssertEqual(MqttSupport.sensors(from: totals), [])
    }

    /// A day without distance has no distance field, and gets no sensor rather than a 0.
    func testAMissingFieldGivesNoSensor() {
        let payload: [String: Any] = ["daily_totals": [["date": "2026-09-30", "steps": 120]]]
        XCTAssertEqual(MqttSupport.sensors(from: payload, today: "2026-09-30").map(\.key), ["steps_today"])
    }

    func testTheRetiredKeysAreTheOnesAndroidRetired() {
        XCTAssertEqual(MqttSupport.retiredSensorKeys, ["steps", "distance", "active_calories", "total_calories"])
        XCTAssertTrue(Set(MqttSupport.allSensorKeys).isDisjoint(with: MqttSupport.retiredSensorKeys))
    }

    func testDiscoveryConfigCarriesStateClassAndDisplayPrecision() throws {
        func config(_ sensor: MqttSensor) throws -> [String: Any] {
            let data = MqttSupport.discoveryConfigJSON(for: sensor, baseTopic: "lifedashboard-ios", appVersion: "1.4.1")
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let distance = try config(MqttSensor(key: "distance_today", name: "Distance Today", state: "5921", unit: "m",
                                             deviceClass: "distance", attributes: ["date": "2026-09-30"], stateClass: "total_increasing"))
        XCTAssertEqual(distance["state_class"] as? String, "total_increasing")
        XCTAssertEqual(distance["suggested_display_precision"] as? Int, 0)

        let weight = try config(MqttSensor(key: "weight", name: "Weight", state: "78.2", unit: "kg", deviceClass: "weight", attributes: [:]))
        XCTAssertEqual(weight["state_class"] as? String, "measurement")
        XCTAssertEqual(weight["suggested_display_precision"] as? Int, 1)
    }

    func testDisplayPrecisionCountsTheStatesDecimals() {
        XCTAssertEqual(MqttSupport.displayPrecision("5921"), 0)
        XCTAssertEqual(MqttSupport.displayPrecision("78.2"), 1)
        XCTAssertEqual(MqttSupport.displayPrecision("5.55"), 2)
        XCTAssertNil(MqttSupport.displayPrecision("Life Dashboard"))
    }

    // MARK: - Failures in plain words

    private func message(_ error: Error) -> AppDiagnostic? {
        AppDiagnostic(rawValue: MqttFailure(error).message)
    }

    func testAHostThatDoesNotResolveSaysSo() {
        let failure = MqttFailure(MqttConnectionError.network(.dns(-65554)))
        XCTAssertEqual(failure.message, AppDiagnostic.brokerHostNotFound.rawValue)
        XCTAssertEqual(failure.detail, "NWError: -65554: NoSuchRecord", "the Logs row keeps what iOS said")
        XCTAssertEqual(message(NWError.dns(-65540)), .brokerHostNotFound)
    }

    func testAPortWithNothingListeningIsARefusedConnection() {
        let failure = MqttFailure(MqttConnectionError.network(.posix(.ECONNREFUSED)))
        XCTAssertEqual(failure.message, AppDiagnostic.brokerConnectionRefused.rawValue)
        XCTAssertTrue(failure.detail.contains("Connection refused"), failure.detail)
    }

    func testNoAnswerIsATimeout() {
        XCTAssertEqual(message(MqttConnectionError.timeout), .brokerTimeout)
        XCTAssertEqual(message(NWError.posix(.ETIMEDOUT)), .brokerTimeout)
    }

    func testNoRouteMeansTheNetworkCannotReachTheBroker() {
        XCTAssertEqual(message(NWError.posix(.EHOSTUNREACH)), .brokerUnreachable)
        XCTAssertEqual(message(NWError.posix(.ENETDOWN)), .brokerUnreachable)
    }

    func testTLSAndCertificateProblemsAreOneMessage() {
        XCTAssertEqual(message(MqttConnectionError.network(.tls(errSSLBadCert))), .brokerTLSFailed)
        XCTAssertEqual(message(NWError.tls(errSSLClosedAbort)), .brokerTLSFailed)
        XCTAssertEqual(message(NSError(domain: NSOSStatusErrorDomain, code: Int(errSSLXCertChainInvalid))), .brokerTLSFailed)
        XCTAssertEqual(message(NSError(domain: NSOSStatusErrorDomain, code: Int(errSecParam))), .brokerFailed)
    }

    func testTheBrokersReturnCodeTellsCredentialsFromOtherRefusals() {
        XCTAssertEqual(message(MqttConnectionError.notAccepted(returnCode: 4)), .brokerAuthRejected)
        XCTAssertEqual(message(MqttConnectionError.notAccepted(returnCode: 5)), .brokerAuthRejected)
        XCTAssertEqual(message(MqttConnectionError.notAccepted(returnCode: 2)), .brokerNotAccepted)
        XCTAssertEqual(message(MqttConnectionError.notAccepted(returnCode: 3)), .brokerNotAccepted)
        let failure = MqttFailure(MqttConnectionError.notAccepted(returnCode: 5))
        XCTAssertEqual(failure.detail, "MqttConnectionError: notAccepted(returnCode: 5)")
    }

    func testAnAnswerThatIsNoMqttPointsAtThePortAndTLS() {
        XCTAssertEqual(message(MqttConnectionError.noMqttAnswer([0x15, 0x03, 0x01, 0x00])), .brokerNotMqtt)
        XCTAssertEqual(message(MqttConnectionError.noMqttAnswer([])), .brokerNotMqtt)
    }

    func testADroppedConnectionIsLost() {
        XCTAssertEqual(message(NWError.posix(.ECONNRESET)), .brokerConnectionLost)
        XCTAssertEqual(message(NWError.posix(.EPIPE)), .brokerConnectionLost)
        XCTAssertEqual(message(POSIXError(.ECONNABORTED)), .brokerConnectionLost)
        XCTAssertEqual(message(NSError(domain: "kNWErrorDomainPOSIX", code: Int(ENOTCONN))), .brokerConnectionLost)
    }

    func testTheAppsOwnErrorsKeepTheirMessages() {
        XCTAssertEqual(message(MqttConnectionError.invalidPort), .brokerInvalidPort)
        XCTAssertEqual(message(MqttConnectionError.cancelled), .brokerCancelled)
    }

    func testAnythingElseIsOnePlainSentenceWithTheDetailInTheLog() {
        let failure = MqttFailure(NSError(domain: "SomeDomain", code: 42, userInfo: [NSLocalizedDescriptionKey: "Something odd"]))
        XCTAssertEqual(failure.message, AppDiagnostic.brokerFailed.rawValue)
        XCTAssertEqual(failure.detail, "SomeDomain 42: Something odd")
        XCTAssertEqual(message(NWError.posix(.EPERM)), .brokerFailed)
    }

    /// What reached the status line before: iOS's text with the error's type, domain and code.
    func testNoMessageCarriesTheRawError() {
        let errors: [Error] = [
            NWError.dns(-65554), NWError.posix(.ECONNREFUSED), NWError.tls(errSSLBadCert),
            MqttConnectionError.notAccepted(returnCode: 1), POSIXError(.ECONNRESET),
            NSError(domain: "SomeDomain", code: 42)
        ]
        for error in errors {
            let failure = MqttFailure(error)
            XCTAssertNotNil(AppDiagnostic(rawValue: failure.message), failure.message)
            for raw in ["NWError", "Domain", "error ", "POSIX", "couldn"] {
                XCTAssertFalse(failure.message.contains(raw), failure.message)
            }
        }
    }
}
