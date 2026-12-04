import Foundation
import Network

struct MqttSensor: Equatable, Codable {
    let key: String
    let name: String
    let state: String
    let unit: String?
    let deviceClass: String?
    let attributes: [String: String]
    /// Home Assistant's state_class: a day total only grows until midnight, so HA's statistics
    /// read a drop as a new day instead of a loss.
    var stateClass = "measurement"
}

/// Pure MQTT/Home Assistant mapping logic over the shared webhook payload dictionary, kept
/// free of networking so it is unit testable. Point-in-time types (heart rate, weight) map to
/// the LATEST record; steps, distance and calories map to TODAY'S TOTAL from `daily_totals`,
/// as in the Android app, since a single steps record is a few dozen steps and means nothing on
/// a dashboard. The device id and default base topic are distinct from the Android app so
/// mixed households never fight over the same Home Assistant entities.
enum MqttSupport {

    static let defaultBaseTopic = "lifedashboard-ios"
    static let defaultDiscoveryPrefix = "homeassistant"
    static let deviceId = "life_dashboard_companion_ios"
    static let deviceName = "Life Dashboard Companion (iOS)"

    /// The phone name as it appears in topics and ids, as the Android app makes it: lower case
    /// letters, digits and underscores, nothing else. Accents are stripped rather than replaced,
    /// so "Zoë" is "zoe". Nil for a blank name, which is the signal that this iPhone has no name
    /// and everything stays exactly as it was before names existed.
    static func phoneSlug(_ name: String?) -> String? {
        guard let name else { return nil }
        let plain = String(String.UnicodeScalarView(
            name.trimmingCharacters(in: .whitespacesAndNewlines).decomposedStringWithCanonicalMapping.unicodeScalars
                .filter { !markCategories.contains($0.properties.generalCategory) }
        )).lowercased()
        // Android's [^a-z0-9_]+ -> "_": a run of other characters becomes one underscore, and
        // an underscore that was typed stays as it is.
        var slug = ""
        var inRun = false
        for scalar in plain.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_" {
                slug.unicodeScalars.append(scalar)
                inRun = false
            } else if !inRun {
                slug += "_"
                inRun = true
            }
        }
        let trimmed = slug.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return trimmed.isEmpty ? nil : trimmed
    }

    private static let markCategories: Set<Unicode.GeneralCategory> = [.nonspacingMark, .spacingMark, .enclosingMark]

    /// The Home Assistant device id: the fixed one, or with the phone's slug behind it.
    static func deviceId(slug: String?) -> String {
        slug.map { "\(deviceId)_\($0)" } ?? deviceId
    }

    /// The device name Home Assistant shows: with the phone's name in it when it has one.
    static func deviceName(phoneName: String?) -> String {
        let name = phoneName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? deviceName : "Life Dashboard Companion (iOS, \(name))"
    }

    /// Topics carry the phone's slug between the base topic and the sensor key, so two iPhones
    /// on one broker never publish over each other. Without a slug they are the topics every
    /// receiver has been reading.
    static func stateTopic(baseTopic: String, key: String, slug: String? = nil) -> String {
        "\(topicRoot(baseTopic, slug))/\(key)/state"
    }
    static func attributesTopic(baseTopic: String, key: String, slug: String? = nil) -> String {
        "\(topicRoot(baseTopic, slug))/\(key)/attributes"
    }
    static func discoveryTopic(discoveryPrefix: String, key: String, slug: String? = nil) -> String {
        "\(discoveryPrefix)/sensor/\(deviceId(slug: slug))_\(key)/config"
    }

    private static func topicRoot(_ baseTopic: String, _ slug: String?) -> String {
        slug.map { "\(baseTopic)/\($0)" } ?? baseTopic
    }

    /// Every retained topic the sensors with `keys` occupy under `slug`: state and attributes
    /// first, the discovery config last, the order that clears an entity cleanly (an empty
    /// attributes payload on a living entity makes Home Assistant log "Erroneous JSON"; the
    /// config clear removes it).
    static func topicsFor(baseTopic: String, discoveryPrefix: String, keys: [String], slug: String?) -> [String] {
        keys.flatMap { key in
            [
                stateTopic(baseTopic: baseTopic, key: key, slug: slug),
                attributesTopic(baseTopic: baseTopic, key: key, slug: slug),
                discoveryTopic(discoveryPrefix: discoveryPrefix, key: key, slug: slug)
            ]
        }
    }

    /// What to clear before publishing under `currentSlug` when the iPhone last published under
    /// `previousSlug`: nothing while the name is unchanged, otherwise every topic of every
    /// sensor the app can publish under the old slug, so the old device does not live on with
    /// frozen values next to the new one. An iPhone that never recorded a slug published
    /// nameless.
    static func topicsToClearOnRename(
        baseTopic: String,
        discoveryPrefix: String,
        keys: [String],
        previousSlug: String?,
        currentSlug: String?
    ) -> [String] {
        previousSlug == currentSlug ? [] : topicsFor(baseTopic: baseTopic, discoveryPrefix: discoveryPrefix, keys: keys, slug: previousSlug)
    }

    /// Every sensor key `sensors(from:)` can produce. A rename clears all of them under the old
    /// slug, not only the ones in the sensor cache, which starts empty on the update that
    /// brought it and is not in backups.
    static var allSensorKeys: [String] {
        daySensorKeys + mappings.map(\.sensorKey) + ["blood_pressure_systolic", "blood_pressure_diastolic"]
    }

    /// The keys of today's totals and rings, which hold one day and carry it in a `date`
    /// attribute.
    static var daySensorKeys: [String] {
        dayTotals.map(\.sensorKey) + ringSensors.map(\.sensorKey)
    }

    /// Keys that versions up to 1.4.1 published as "(latest record)" sensors, replaced by the
    /// day totals. Their retained discovery configs would keep a stale entity alive in Home
    /// Assistant for good, so every publish empties their topics, as the Android app does.
    static let retiredSensorKeys = ["steps", "distance", "active_calories", "total_calories"]

    /// Today's totals, from the `daily_totals` entry of today, under the Android app's keys,
    /// names and units. The date goes along as an attribute.
    private struct DayTotal {
        let field: String
        let sensorKey: String
        let name: String
        let unit: String
        let deviceClass: String?
    }

    private static let dayTotals: [DayTotal] = [
        DayTotal(field: "steps", sensorKey: "steps_today", name: "Steps Today", unit: "steps", deviceClass: nil),
        DayTotal(field: "distance_meters", sensorKey: "distance_today", name: "Distance Today", unit: "m", deviceClass: "distance"),
        DayTotal(field: "active_calories", sensorKey: "active_calories_today", name: "Active Calories Today", unit: "kcal", deviceClass: nil),
        DayTotal(field: "total_calories", sensorKey: "total_calories_today", name: "Total Calories Today", unit: "kcal", deviceClass: nil),
        DayTotal(field: "floors_climbed", sensorKey: "floors_climbed_today", name: "Floors Climbed Today", unit: "floors", deviceClass: nil),
        DayTotal(field: "time_in_daylight_minutes", sensorKey: "time_in_daylight_today", name: "Time in Daylight Today",
                 unit: "min", deviceClass: "duration")
    ]

    /// Today's rings, from the `activity_rings` record of today: what each ring reached, with
    /// its goal as an attribute next to the date. Sensors of their own, since a ring is a day
    /// figure like the totals but comes with its own record.
    private struct RingSensor {
        let field: String
        let goalField: String
        let sensorKey: String
        let name: String
        let unit: String
        let deviceClass: String?
    }

    private static let ringSensors: [RingSensor] = [
        RingSensor(field: "move_kcal", goalField: "move_goal_kcal", sensorKey: "move_ring_today",
                   name: "Move Ring Today", unit: "kcal", deviceClass: nil),
        RingSensor(field: "move_minutes", goalField: "move_goal_minutes", sensorKey: "move_minutes_today",
                   name: "Move Minutes Today", unit: "min", deviceClass: "duration"),
        RingSensor(field: "exercise_minutes", goalField: "exercise_goal_minutes", sensorKey: "exercise_ring_today",
                   name: "Exercise Ring Today", unit: "min", deviceClass: "duration"),
        RingSensor(field: "stand_hours", goalField: "stand_goal_hours", sensorKey: "stand_ring_today",
                   name: "Stand Ring Today", unit: "h", deviceClass: nil)
    ]

    private struct Mapping {
        let payloadKey: String
        let sensorKey: String
        let name: String
        let valueField: String
        let timeField: String
        let unit: String?
        let deviceClass: String?
        /// Decimals of the state, the Android app's for the same sensor, so a value shows the
        /// same on both and its precision never changes between publishes.
        let decimals: Int
        /// Seconds shown as whole minutes, cut as Android's Duration.toMinutes() cuts them.
        var wholeMinutes = false
    }

    // Event-like types (exercise, nutrition, mindfulness, cycle tracking, sexual activity) are
    // not mapped, as in the Android app: they do not fit a single-value sensor, and a retained
    // topic on the broker is no place for reproductive data. They remain webhook-only.
    private static let mappings: [Mapping] = [
        Mapping(payloadKey: "heart_rate", sensorKey: "heart_rate", name: "Heart Rate",
                valueField: "bpm", timeField: "time", unit: "bpm", deviceClass: nil, decimals: 0),
        Mapping(payloadKey: "resting_heart_rate", sensorKey: "resting_heart_rate", name: "Resting Heart Rate",
                valueField: "bpm", timeField: "time", unit: "bpm", deviceClass: nil, decimals: 0),
        Mapping(payloadKey: "heart_rate_variability", sensorKey: "heart_rate_variability", name: "Heart Rate Variability",
                valueField: "heart_rate_variability_millis", timeField: "time", unit: "ms", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "sleep", sensorKey: "sleep_duration", name: "Last Sleep Duration",
                valueField: "duration_seconds", timeField: "session_end_time", unit: "min", deviceClass: "duration",
                decimals: 0, wholeMinutes: true),
        Mapping(payloadKey: "weight", sensorKey: "weight", name: "Weight",
                valueField: "kilograms", timeField: "time", unit: "kg", deviceClass: "weight", decimals: 1),
        Mapping(payloadKey: "height", sensorKey: "height", name: "Height",
                valueField: "meters", timeField: "time", unit: "m", deviceClass: "distance", decimals: 2),
        Mapping(payloadKey: "blood_glucose", sensorKey: "blood_glucose", name: "Blood Glucose",
                valueField: "mmol_per_liter", timeField: "time", unit: "mmol/L", deviceClass: nil, decimals: 2),
        Mapping(payloadKey: "oxygen_saturation", sensorKey: "oxygen_saturation", name: "Oxygen Saturation",
                valueField: "percentage", timeField: "time", unit: "%", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "body_temperature", sensorKey: "body_temperature", name: "Body Temperature",
                valueField: "celsius", timeField: "time", unit: "°C", deviceClass: "temperature", decimals: 1),
        Mapping(payloadKey: "basal_body_temperature", sensorKey: "basal_body_temperature", name: "Basal Body Temperature",
                valueField: "celsius", timeField: "time", unit: "°C", deviceClass: "temperature", decimals: 1),
        Mapping(payloadKey: "respiratory_rate", sensorKey: "respiratory_rate", name: "Respiratory Rate",
                valueField: "rate", timeField: "time", unit: "breaths/min", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "hydration", sensorKey: "hydration", name: "Hydration (latest record)",
                valueField: "liters", timeField: "end_time", unit: "L", deviceClass: "volume", decimals: 2),
        Mapping(payloadKey: "body_fat", sensorKey: "body_fat", name: "Body Fat",
                valueField: "percentage", timeField: "time", unit: "%", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "lean_body_mass", sensorKey: "lean_body_mass", name: "Lean Body Mass",
                valueField: "kilograms", timeField: "time", unit: "kg", deviceClass: "weight", decimals: 1),
        Mapping(payloadKey: "body_mass_index", sensorKey: "body_mass_index", name: "Body Mass Index",
                valueField: "kilograms_per_square_meter", timeField: "time", unit: nil, deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "waist_circumference", sensorKey: "waist_circumference", name: "Waist Circumference",
                valueField: "meters", timeField: "time", unit: "m", deviceClass: "distance", decimals: 2),
        Mapping(payloadKey: "vo2_max", sensorKey: "vo2_max", name: "VO2 Max",
                valueField: "vo2_ml_per_min_per_kg", timeField: "time", unit: "mL/min/kg", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "walking_speed", sensorKey: "walking_speed", name: "Walking Speed",
                valueField: "meters_per_second", timeField: "end_time", unit: "m/s", deviceClass: "speed", decimals: 2),
        Mapping(payloadKey: "walking_step_length", sensorKey: "walking_step_length", name: "Walking Step Length",
                valueField: "meters", timeField: "end_time", unit: "m", deviceClass: "distance", decimals: 2),
        Mapping(payloadKey: "walking_asymmetry", sensorKey: "walking_asymmetry", name: "Walking Asymmetry",
                valueField: "percentage", timeField: "end_time", unit: "%", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "walking_double_support", sensorKey: "walking_double_support", name: "Double Support Time",
                valueField: "percentage", timeField: "end_time", unit: "%", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "walking_steadiness", sensorKey: "walking_steadiness", name: "Walking Steadiness",
                valueField: "percentage", timeField: "end_time", unit: "%", deviceClass: nil, decimals: 1),
        Mapping(payloadKey: "sleeping_wrist_temperature", sensorKey: "sleeping_wrist_temperature", name: "Sleeping Wrist Temperature",
                valueField: "celsius", timeField: "end_time", unit: "°C", deviceClass: "temperature", decimals: 2),
        Mapping(payloadKey: "breathing_disturbances", sensorKey: "breathing_disturbances", name: "Breathing Disturbances",
                valueField: "count", timeField: "end_time", unit: "events/h", deviceClass: nil, decimals: 2)
    ]

    /// Android sends a blood pressure value as Kotlin writes the double, 121.0; one decimal is
    /// that for every reading a monitor takes.
    static let bloodPressureDecimals = 1

    /// `today` is the `yyyy-MM-dd` whose `daily_totals` entry becomes the day sensors; an entry
    /// for another day is not today's total, and a type without one publishes no day sensor.
    static func sensors(from payload: [String: Any], today: String? = nil) -> [MqttSensor] {
        var sensors: [MqttSensor] = []

        if let today, let entries = payload[DailyTotals.payloadKey] as? [[String: Any]],
           let entry = entries.first(where: { $0["date"] as? String == today }) {
            for total in dayTotals {
                guard let value = numericValue(entry[total.field]), value.isFinite, value.magnitude < 1e15 else { continue }
                sensors.append(MqttSensor(
                    key: total.sensorKey,
                    name: total.name,
                    state: String(Int(value.rounded())),
                    unit: total.unit,
                    deviceClass: total.deviceClass,
                    attributes: ["date": today],
                    stateClass: "total_increasing"
                ))
            }
        }

        if let today, let days = payload[ActivityRings.payloadKey] as? [[String: Any]],
           let rings = days.first(where: { $0["date"] as? String == today }) {
            for ring in ringSensors {
                guard let value = numericValue(rings[ring.field]), value.isFinite, value.magnitude < 1e15 else { continue }
                var attributes = ["date": today]
                if let goal = numericValue(rings[ring.goalField]), goal.isFinite, goal.magnitude < 1e15 {
                    attributes["goal"] = String(Int(goal.rounded()))
                }
                sensors.append(MqttSensor(
                    key: ring.sensorKey,
                    name: ring.name,
                    state: String(Int(value.rounded())),
                    unit: ring.unit,
                    deviceClass: ring.deviceClass,
                    attributes: attributes,
                    stateClass: "total_increasing"
                ))
            }
        }

        for mapping in mappings {
            guard let records = payload[mapping.payloadKey] as? [[String: Any]],
                  let latest = latestRecord(records, timeField: mapping.timeField),
                  let value = numericValue(latest[mapping.valueField]), value.isFinite, value.magnitude < 1e15 else { continue }
            sensors.append(MqttSensor(
                key: mapping.sensorKey,
                name: mapping.name,
                state: mapping.wholeMinutes ? String(Int(value) / 60) : fixed(value, decimals: mapping.decimals),
                unit: mapping.unit,
                deviceClass: mapping.deviceClass,
                attributes: attributes(from: latest, timeField: mapping.timeField)
            ))
        }

        // Blood pressure carries two values in one record and becomes two sensors.
        if let records = payload["blood_pressure"] as? [[String: Any]],
           let latest = latestRecord(records, timeField: "time") {
            let attrs = attributes(from: latest, timeField: "time")
            if let systolic = numericValue(latest["systolic"]), systolic.isFinite {
                sensors.append(MqttSensor(key: "blood_pressure_systolic", name: "Blood Pressure Systolic",
                                          state: fixed(systolic, decimals: bloodPressureDecimals), unit: "mmHg", deviceClass: nil, attributes: attrs))
            }
            if let diastolic = numericValue(latest["diastolic"]), diastolic.isFinite {
                sensors.append(MqttSensor(key: "blood_pressure_diastolic", name: "Blood Pressure Diastolic",
                                          state: fixed(diastolic, decimals: bloodPressureDecimals), unit: "mmHg", deviceClass: nil, attributes: attrs))
            }
        }
        return sensors
    }

    /// With a `phoneName` the unique ids, the topics and the device all carry it, so a second
    /// iPhone becomes a second device instead of overwriting the first.
    static func discoveryConfigJSON(for sensor: MqttSensor, baseTopic: String, appVersion: String, phoneName: String? = nil) -> Data {
        let slug = phoneSlug(phoneName)
        let device = deviceId(slug: slug)
        var config: [String: Any] = [
            "name": sensor.name,
            "unique_id": "\(device)_\(sensor.key)",
            "state_topic": stateTopic(baseTopic: baseTopic, key: sensor.key, slug: slug),
            "json_attributes_topic": attributesTopic(baseTopic: baseTopic, key: sensor.key, slug: slug),
            "state_class": sensor.stateClass,
            "device": [
                "identifiers": [device],
                "name": deviceName(phoneName: slug == nil ? nil : phoneName),
                "manufacturer": "owen282000",
                "model": "iOS app",
                "sw_version": appVersion
            ] as [String: Any]
        ]
        if let unit = sensor.unit { config["unit_of_measurement"] = unit }
        if let deviceClass = sensor.deviceClass { config["device_class"] = deviceClass }
        // Home Assistant shows a sensor with a convertible device class (distance, weight,
        // duration) with two decimals by default, which turns 5921 m into "5,921.00 m". The
        // state carries the decimals it has, so HA is told to show exactly those.
        if let precision = displayPrecision(sensor.state) { config["suggested_display_precision"] = precision }
        return (try? JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])) ?? Data()
    }

    /// Decimals in a numeric state ("78.2" gives 1, "8002" gives 0), nil for text.
    static func displayPrecision(_ state: String) -> Int? {
        guard Double(state) != nil else { return nil }
        return state.split(separator: ".", maxSplits: 1).dropFirst().first?.count ?? 0
    }

    static func attributesJSON(for sensor: MqttSensor) -> Data {
        (try? JSONSerialization.data(withJSONObject: sensor.attributes, options: [.sortedKeys])) ?? Data()
    }

    // MARK: - Private helpers

    private static func latestRecord(_ records: [[String: Any]], timeField: String) -> [String: Any]? {
        records.max { lhs, rhs in
            (lhs[timeField] as? String ?? "") < (rhs[timeField] as? String ?? "")
        }
    }

    private static func numericValue(_ raw: Any?) -> Double? {
        switch raw {
        case let value as Double: return value
        case let value as Int: return Double(value)
        case let value as NSNumber: return value.doubleValue
        default: return nil
        }
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    /// `value` with exactly `decimals` decimals, as the Android app's String.format("%.Nf")
    /// writes it: rounded half up from the shortest form of the double, in the POSIX locale
    /// whatever the phone's language.
    static func fixed(_ value: Double, decimals: Int) -> String {
        let rounded = PayloadJSON.decimal(value, decimals: decimals).map { NSDecimalNumber(decimal: $0).doubleValue } ?? value
        return String(format: "%.\(decimals)f", locale: posix, rounded)
    }

    private static func attributes(from record: [String: Any], timeField: String) -> [String: String] {
        var attrs: [String: String] = [:]
        if let time = record[timeField] as? String { attrs["measured_at"] = time }
        if let source = record["source"] as? String { attrs["source"] = source }
        if let uuid = record["uuid"] as? String { attrs["uuid"] = uuid }
        return attrs
    }
}

/// Why a connection to the broker or a publish did not go through, as `MqttPublisher` throws
/// it. Here and not in the publisher, so `MqttFailure` is tested without a broker.
enum MqttConnectionError: Error, Equatable {
    case invalidPort
    /// No answer within the publisher's 10 seconds.
    case timeout
    /// The connection was cancelled before it was ready.
    case cancelled
    /// The broker answered the CONNECT with this return code (MQTT 3.1.1, 3.2.2.3).
    case notAccepted(returnCode: UInt8)
    /// What came back was no CONNACK, or the connection closed without an answer: a TLS port
    /// dialled without TLS, or something other than a broker on the port.
    case noMqttAnswer([UInt8])
    /// What Network.framework reported.
    case network(NWError)
}

/// What a failed publish says to the user, and what it keeps for a bug report.
///
/// iOS's own text for a Network.framework error is "The operation couldn't be completed.
/// (Network.NWError error -65554 - NoSuchRecord)", and it reached the MQTT status, the sync
/// result and the log row as it was. `message` is one of the `AppDiagnostic` lines instead,
/// stored in English and translated when shown; `detail` is the error as iOS reported it, kept
/// in the log row only.
struct MqttFailure: Equatable {
    let message: String
    let detail: String

    init(_ error: Error) {
        message = Self.diagnostic(for: error).rawValue
        detail = Self.detail(of: error)
    }

    static func diagnostic(for error: Error) -> AppDiagnostic {
        switch error {
        case let error as MqttConnectionError: return diagnostic(for: error)
        case let error as NWError: return diagnostic(for: error)
        default: return diagnostic(for: error as NSError)
        }
    }

    private static func diagnostic(for error: MqttConnectionError) -> AppDiagnostic {
        switch error {
        case .invalidPort: return .brokerInvalidPort
        case .timeout: return .brokerTimeout
        case .cancelled: return .brokerCancelled
        // 4 is a bad username or password, 5 not authorized.
        case .notAccepted(let code): return code == 4 || code == 5 ? .brokerAuthRejected : .brokerNotAccepted
        case .noMqttAnswer: return .brokerNotMqtt
        case .network(let error): return diagnostic(for: error)
        }
    }

    private static func diagnostic(for error: NWError) -> AppDiagnostic {
        switch error {
        case .posix(let code): return diagnostic(for: code)
        // The name did not resolve, whichever way DNS said so.
        case .dns: return .brokerHostNotFound
        case .tls: return .brokerTLSFailed
        default: return .brokerFailed
        }
    }

    /// The bridged forms of the same errors: POSIX, the C API's Network.framework domains, and a
    /// Secure Transport status.
    private static func diagnostic(for error: NSError) -> AppDiagnostic {
        switch error.domain {
        case NSPOSIXErrorDomain, "kNWErrorDomainPOSIX":
            return POSIXErrorCode(rawValue: Int32(clamping: error.code)).map(diagnostic(for:)) ?? .brokerFailed
        case "kNWErrorDomainDNS": return .brokerHostNotFound
        case "kNWErrorDomainTLS": return .brokerTLSFailed
        case NSOSStatusErrorDomain where secureTransportStatuses.contains(error.code): return .brokerTLSFailed
        default: return .brokerFailed
        }
    }

    /// errSSLProtocol to errSSLLast in SecureTransport.h.
    private static let secureTransportStatuses = -9899 ... -9800

    private static func diagnostic(for code: POSIXErrorCode) -> AppDiagnostic {
        switch code {
        case .ECONNREFUSED: return .brokerConnectionRefused
        case .ETIMEDOUT: return .brokerTimeout
        // No route: offline, or a LAN address dialled from outside the LAN.
        case .ENETUNREACH, .EHOSTUNREACH, .ENETDOWN, .EHOSTDOWN, .EADDRNOTAVAIL: return .brokerUnreachable
        case .ECONNRESET, .ECONNABORTED, .EPIPE, .ENOTCONN, .ESHUTDOWN, .ENODATA: return .brokerConnectionLost
        case .ECANCELED: return .brokerCancelled
        default: return .brokerFailed
        }
    }

    /// The error as a developer reads it: the type and its own description for the app's and
    /// Network.framework's errors ("NWError: -65554: NoSuchRecord"), the domain and code for
    /// any other.
    static func detail(of error: Error) -> String {
        switch error {
        case let error as MqttConnectionError:
            if case .network(let underlying) = error { return detail(of: underlying) }
            return "\(type(of: error)): \(error)"
        case let error as NWError:
            return "\(type(of: error)): \(error.debugDescription)"
        default:
            let error = error as NSError
            return "\(error.domain) \(error.code): \(error.localizedDescription)"
        }
    }
}
