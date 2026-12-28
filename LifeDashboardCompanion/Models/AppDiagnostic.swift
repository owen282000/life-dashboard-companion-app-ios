import Foundation

/// The messages the app writes itself into the log, a sync result and the MQTT status.
///
/// They are stored in English, as Android stores them: a CSV or JSON export and a bug report
/// read the same on every phone, and the sync history groups one outage as one line after a
/// language switch. They are translated when shown, through `display(_:)`. Text from a server
/// or from iOS is shown as it was stored.
enum AppDiagnostic: String, CaseIterable {
    case healthLocked = "iPhone is locked, Health data can't be read"
    case deviceLocked = "Device locked - data encrypted"
    case serializeFailed = "Failed to serialize payload"
    case queuedForRetry = "Webhook failed - queued for retry"
    case invalidURL = "Invalid URL"
    case plainHTTPBlocked = "iOS blocks plain HTTP to this host. Use its IP address or https."
    case noResponse = "No response"
    /// An empty 2xx from an address the integration answered on before (see
    /// `WebhookAnswer.isFromIntegration`).
    case integrationSilent = "Home Assistant answered, but the Life Dashboard integration did not. Home Assistant may still be starting, or the integration is off or removed. If something else uses this address now, remove the destination and add it again."
    case testPingNotBuilt = "Could not build the test ping"
    case deliveryFailed = "Delivery failed"
    case brokerInvalidPort = "Invalid broker port"
    case brokerTimeout = "Broker did not respond within 10 seconds"
    /// Stored by 1.7.0 and earlier for every refused CONNECT; still translated when shown.
    case brokerRefused = "Broker refused the connection (check credentials)"
    case brokerCancelled = "Connection cancelled"
    case brokerHostNotFound = "Broker host not found. Check the host name."
    case brokerConnectionRefused = "Connection refused. Check the port and that the broker is running."
    case brokerUnreachable = "Broker cannot be reached from this network"
    case brokerTLSFailed = "Secure connection to the broker failed. Check the TLS setting, the port and the broker's certificate."
    case brokerAuthRejected = "The broker rejected the username or password"
    case brokerNotAccepted = "The broker did not accept the connection"
    case brokerNotMqtt = "No MQTT broker answered on this port. Check the port and the TLS setting."
    case brokerConnectionLost = "Connection to the broker was lost"
    case brokerFailed = "Publishing to the broker failed. Check the Logs tab for details."
    case interrupted = "Interrupted"
    case droppedUndelivered = "Not delivered for a week, dropped from the queue"
    case droppedFull = "Dropped from the queue: it was full (700 undelivered syncs), so its records are lost"
    case healthUnanswered = "Apple Health did not answer for any data type; the next sync tries again"
    case clientCertificateUnavailable = "Client certificate is unavailable. Import it again under Advanced."
    case clientCertificateLocked = "Client certificate cannot be read until the iPhone is unlocked"
    /// A backfill run row for a webhook that missed chunks another one took; the failed chunks
    /// have rows of their own.
    case backfillMissed = "Missed part of this backfill; the failed chunks are listed separately"

    var localized: String {
        switch self {
        case .healthLocked, .deviceLocked: return String(localized: "iPhone is locked, Health data can't be read")
        case .serializeFailed: return String(localized: "Failed to serialize payload")
        case .queuedForRetry: return String(localized: "Webhook failed - queued for retry")
        case .invalidURL: return String(localized: "Invalid URL")
        case .plainHTTPBlocked: return String(localized: "iOS blocks plain HTTP to this host. Use its IP address or https.")
        case .noResponse: return String(localized: "No response")
        case .integrationSilent: return String(localized: "Home Assistant answered, but the Life Dashboard integration did not. Home Assistant may still be starting, or the integration is off or removed. If something else uses this address now, remove the destination and add it again.")
        case .testPingNotBuilt: return String(localized: "Could not build the test ping")
        case .deliveryFailed: return String(localized: "Delivery failed")
        case .brokerInvalidPort: return String(localized: "Invalid broker port")
        case .brokerTimeout: return String(localized: "Broker did not respond within 10 seconds")
        case .brokerRefused: return String(localized: "Broker refused the connection (check credentials)")
        case .brokerCancelled: return String(localized: "Connection cancelled")
        case .brokerHostNotFound: return String(localized: "Broker host not found. Check the host name.")
        case .brokerConnectionRefused: return String(localized: "Connection refused. Check the port and that the broker is running.")
        case .brokerUnreachable: return String(localized: "Broker cannot be reached from this network")
        case .brokerTLSFailed: return String(localized: "Secure connection to the broker failed. Check the TLS setting, the port and the broker's certificate.")
        case .brokerAuthRejected: return String(localized: "The broker rejected the username or password")
        case .brokerNotAccepted: return String(localized: "The broker did not accept the connection")
        case .brokerNotMqtt: return String(localized: "No MQTT broker answered on this port. Check the port and the TLS setting.")
        case .brokerConnectionLost: return String(localized: "Connection to the broker was lost")
        case .brokerFailed: return String(localized: "Publishing to the broker failed. Check the Logs tab for details.")
        case .interrupted: return String(localized: "Interrupted")
        case .droppedUndelivered: return String(localized: "Not delivered for a week, dropped from the queue")
        case .droppedFull: return String(localized: "Dropped from the queue: it was full (700 undelivered syncs), so its records are lost")
        case .healthUnanswered: return String(localized: "Apple Health did not answer for any data type; the next sync tries again")
        case .clientCertificateUnavailable: return String(localized: "Client certificate is unavailable. Import it again under Advanced.")
        case .clientCertificateLocked: return String(localized: "Client certificate cannot be read until the iPhone is unlocked")
        case .backfillMissed: return String(localized: "Missed part of this backfill; the failed chunks are listed separately")
        }
    }

    // MARK: - Messages with a value

    /// A backfill window whose records and day totals still disagreed after its last read (see
    /// `BackfillCheck`): Apple Health answered with part of it, and the window went out as read.
    /// Takes the types' raw values and the window's start, so both are translated when shown.
    static func backfillIncomplete(_ types: [String], from start: Date) -> String {
        "Apple Health returned part of \(types.joined(separator: ", ")) in the backfill from \(start.iso8601String). Send history again for this period later."
    }

    static func http(_ status: Int) -> String { "HTTP \(status)" }

    /// A queued payload every webhook kept refusing for what it carries (see
    /// `WebhookRetryPolicy.refusesPayload`), dropped once it was a week old.
    static func droppedRefused(_ status: Int) -> String {
        "Refused for a week (HTTP \(status)), dropped from the queue"
    }

    /// A 3xx the delivery did not follow (see `WebhookRedirect`), worded as Android's
    /// WebhookSupport.redirectMessage.
    static func redirectNotFollowed(_ status: Int, host: String?) -> String {
        guard let host else {
            return "HTTP \(status): redirect not followed, so nothing was sent there. \(redirectAdvice)"
        }
        return "HTTP \(status): redirect to \(host) not followed, so nothing was sent there. \(redirectAdvice)"
    }

    /// A redirect on the same host after the last one the delivery follows.
    static func tooManyRedirects(_ status: Int, host: String) -> String {
        "HTTP \(status): more than \(WebhookRedirect.maxRedirects) redirects, the last to \(host). Enter the final address as the webhook URL."
    }

    /// An Apps Script web app that sent the POST to Google's sign-in page, worded as Android's
    /// WebhookSupport.appsScriptSignInMessage.
    static func appsScriptSignIn(_ status: Int) -> String {
        "HTTP \(status): Google asked for a sign-in, so nothing reached the script. Deploy the Apps Script web app with \"Who has access\" set to Anyone."
    }

    private static let redirectAdvice =
        "Only a redirect on the same host is followed; enter the final address as the webhook URL."

    /// A custom header iOS would drop or split (see `SettingsValidation`): the request is not
    /// sent, so the server is never blamed for it. A header saved by an earlier version can be one.
    static func invalidHeader(_ name: String) -> String {
        "Custom header \"\(SettingsValidation.printable(name))\" is not valid, so nothing was sent. Remove it under Webhook and add it again."
    }

    static func unknownAfterAttempts(_ attempts: Int) -> String {
        "Unknown error after \(attempts) attempts"
    }

    /// Takes the type's raw value, so the name is translated when shown.
    static func notReturned(_ typeRawValue: String) -> String {
        "HealthKit did not return \(typeRawValue)"
    }

    /// A type the incremental sync could not read (see `TypeReadFailures`), with the reason
    /// from `HealthKitManager.failureReason`. Takes the type's raw value, so the name and a
    /// known reason are translated when shown.
    static func typeNotRead(_ typeRawValue: String, reason: String) -> String {
        "\(typeRawValue) could not be read from Apple Health: \(reason). The next sync tries again."
    }

    /// The text to show for a stored message: translated when the app wrote it, as stored
    /// otherwise.
    static func display(_ stored: String) -> String {
        if let known = AppDiagnostic(rawValue: stored) { return known.localized }
        if let status = number(in: stored, prefix: "HTTP ", suffix: "") {
            return String(localized: "HTTP \(status)")
        }
        if let status = number(in: stored, prefix: "Refused for a week (HTTP ", suffix: "), dropped from the queue") {
            return String(localized: "Refused for a week (HTTP \(status)), dropped from the queue")
        }
        if let redirect = displayRedirect(stored) { return redirect }
        if let match = stored.wholeMatch(of: /Custom header "([^"]*)" is not valid, so nothing was sent\. Remove it under Webhook and add it again\./) {
            let name = String(match.1)
            return String(localized: "Custom header \"\(name)\" is not valid, so nothing was sent. Remove it under Webhook and add it again.")
        }
        if let attempts = number(in: stored, prefix: "Unknown error after ", suffix: " attempts") {
            return String(localized: "Unknown error after \(attempts) attempts")
        }
        if let match = stored.wholeMatch(of: /Apple Health returned part of (.+) in the backfill from (\S+)\. Send history again for this period later\./) {
            let names = String(match.1).components(separatedBy: ", ").map { raw in
                HealthDataType(rawValue: raw).map { String(localized: $0.displayName) } ?? raw
            }.formatted(.list(type: .and))
            let start = String(match.2)
            let day = BackfillController.parseDate(start)?.formatted(date: .abbreviated, time: .omitted) ?? start
            return String(localized: "Apple Health returned part of \(names) in the backfill from \(day). Send history again for this period later.")
        }
        if let match = stored.wholeMatch(of: /([A-Z_]+) could not be read from Apple Health: (.+)\. The next sync tries again\./) {
            let raw = String(match.1)
            let name = HealthDataType(rawValue: raw).map { String(localized: $0.displayName) } ?? raw
            let reason = TypeReadReason.display(String(match.2))
            return String(localized: "\(name) could not be read from Apple Health: \(reason). The next sync tries again.")
        }
        if stored.hasPrefix("HealthKit did not return ") {
            let raw = String(stored.dropFirst("HealthKit did not return ".count))
            let name = HealthDataType(rawValue: raw).map { String(localized: $0.displayName) } ?? raw
            return String(localized: "HealthKit did not return \(name)")
        }
        return stored
    }

    /// The redirect lines, recognised by building them again from the status and host they
    /// carry, so the English wording lives in one place.
    private static func displayRedirect(_ stored: String) -> String? {
        guard let head = stored.prefixMatch(of: /HTTP (\d+):/), let status = Int(head.1) else { return nil }
        if stored == appsScriptSignIn(status) {
            return String(localized: "HTTP \(status): Google asked for a sign-in, so nothing reached the script. Deploy the Apps Script web app with \"Who has access\" set to Anyone.")
        }
        if stored == redirectNotFollowed(status, host: nil) {
            return String(localized: "HTTP \(status): redirect not followed, so nothing was sent there. Only a redirect on the same host is followed; enter the final address as the webhook URL.")
        }
        if let match = stored.firstMatch(of: /: redirect to (.+) not followed,/),
           stored == redirectNotFollowed(status, host: String(match.1)) {
            let host = String(match.1)
            return String(localized: "HTTP \(status): redirect to \(host) not followed, so nothing was sent there. Only a redirect on the same host is followed; enter the final address as the webhook URL.")
        }
        if let match = stored.firstMatch(of: /redirects, the last to (.+)\. Enter/),
           stored == tooManyRedirects(status, host: String(match.1)) {
            let host = String(match.1)
            let limit = WebhookRedirect.maxRedirects
            return String(localized: "HTTP \(status): more than \(limit) redirects, the last to \(host). Enter the final address as the webhook URL.")
        }
        return nil
    }

    private static func number(in text: String, prefix: String, suffix: String) -> Int? {
        guard text.hasPrefix(prefix), text.hasSuffix(suffix), text.count > prefix.count + suffix.count else { return nil }
        return Int(text.dropFirst(prefix.count).dropLast(suffix.count))
    }
}

/// Why a type could not be read in an incremental sync, as `AppDiagnostic.typeNotRead`
/// stores it: in English, a few words that stay the same from sync to sync, so a user can
/// quote them. Translated when shown; a reason from another error is shown as stored.
enum TypeReadReason: String, CaseIterable {
    case timedOut = "timed out"
    case tooManySleepStages = "too many sleep stages in one window"
    case tooManyFlowDays = "too many flow days in one window"

    /// An error HealthKit gave, by its code.
    static func healthKit(_ code: Int) -> String { "HealthKit error \(code)" }

    var localized: String {
        switch self {
        case .timedOut: return String(localized: "timed out")
        case .tooManySleepStages: return String(localized: "too many sleep stages in one window")
        case .tooManyFlowDays: return String(localized: "too many flow days in one window")
        }
    }

    static func display(_ stored: String) -> String {
        if let known = TypeReadReason(rawValue: stored) { return known.localized }
        if let match = stored.wholeMatch(of: /HealthKit error (-?\d+)/), let code = Int(match.1) {
            return String(localized: "HealthKit error \(code)")
        }
        return stored
    }
}

/// The MQTT section's last publish, read from the English line `MqttPublisher` stores, so its
/// colour comes from what happened instead of from the words, and its text is translated.
struct MqttStatus: Equatable {
    let success: Bool
    let sensors: Int?
    let date: Date?
    let detail: String?

    init?(stored: String) {
        guard !stored.isEmpty else { return nil }
        if let match = stored.wholeMatch(of: /OK: (\d+) sensors published at (.+)/) {
            success = true
            sensors = Int(match.1)
            date = ISO8601DateFormatter().date(from: String(match.2))
            detail = nil
        } else if stored.hasPrefix("OK") {
            success = true
            sensors = nil
            date = nil
            detail = nil
        } else {
            success = false
            sensors = nil
            date = nil
            detail = stored.hasPrefix("Error: ") ? String(stored.dropFirst("Error: ".count)) : stored
        }
    }

    static func published(sensors: Int, at date: Date) -> String {
        "OK: \(sensors) sensors published at \(date.iso8601String)"
    }

    static func failed(_ detail: String) -> String { "Error: \(detail)" }

    var text: String {
        if success {
            guard let sensors else { return String(localized: "Published") }
            guard let date else { return String(localized: "\(sensors) sensors published") }
            let time = date.formatted(date: .abbreviated, time: .shortened)
            return String(localized: "\(sensors) sensors published at \(time)")
        }
        return String(localized: "Error: \(AppDiagnostic.display(detail ?? ""))")
    }
}
