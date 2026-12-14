import Network
import XCTest
@testable import LifeDashboardCompanion

/// What the catalogs cannot show on their own: the Dutch and German the app actually resolves at
/// run time, and the English it stores. Every test names its language, so the suite passes in
/// any test language; CI runs it in English and again in German.
final class LocalizationTests: XCTestCase {

    /// Every language the app ships besides English, as in scripts/l10n/check.py.
    private let languages = ["nl", "de", "fr", "es", "it", "pt-BR", "ja", "ar", "hi", "zh-Hans"]

    /// True when the number stands on its own in the text, whatever punctuation or space
    /// the language puts around it ("700:", "700 :", "700件").
    private func contains(_ text: String, number: Int) -> Bool {
        text.range(of: "(?<![0-9])\(number)(?![0-9])", options: .regularExpression) != nil
    }

    private func resolve(_ resource: LocalizedStringResource, _ language: String) -> String {
        var resource = resource
        resource.locale = Locale(identifier: language)
        return String(localized: resource)
    }

    // MARK: - The bundle

    func testTheAppShipsEveryLanguage() {
        for language in languages {
            XCTAssertTrue(Bundle.main.localizations.contains(language), language)
        }
    }

    func testButtonsResolveInEachLanguage() {
        XCTAssertEqual(resolve("Sync Now", "nl"), "Nu synchroniseren")
        XCTAssertEqual(resolve("Sync Now", "de"), "Jetzt synchronisieren")
        XCTAssertEqual(resolve("Sync Now", "en"), "Sync Now")
    }

    /// "Set up" is the value on a row that is not set up yet, an invitation to tap. Japanese
    /// and Chinese said "is set up" (設定済み, 已设置), the opposite; these are the Android app's words.
    func testSetUpOnAnEmptyRowInvitesInsteadOfSayingDone() {
        XCTAssertEqual(resolve("Set up", "ja"), "設定")
        XCTAssertEqual(resolve("Set up", "zh-Hans"), "设置")
        XCTAssertEqual(resolve("Set up", "nl"), "Instellen")
    }

    func testEveryDataTypeHasADutchAndGermanName() {
        // Apple's own names, which are the English ones in these two cases.
        let sameAsEnglish: [String: Set<HealthDataType>] = ["nl": [.mindfulness], "de": [.menstruation]]
        for language in ["nl", "de"] {
            for type in HealthDataType.allCases where !sameAsEnglish[language, default: []].contains(type) {
                XCTAssertNotEqual(resolve(type.displayName, language), resolve(type.displayName, "en"),
                                  "\(type) has no \(language) name")
            }
        }
        XCTAssertEqual(resolve(HealthDataType.restingHeartRate.displayName, "nl"), "Hartslag in rust")
        XCTAssertEqual(resolve(HealthDataType.activeCalories.displayName, "de"), "Aktivitätsenergie")
    }

    func testCountsVaryByPlural() {
        XCTAssertEqual(resolve("\(1) pending syncs", "de"), "1 Sync in der Warteschlange")
        XCTAssertEqual(resolve("\(3) pending syncs", "de"), "3 Syncs in der Warteschlange")
        XCTAssertEqual(resolve("\(1) pending syncs", "en"), "1 pending sync")
        XCTAssertEqual(resolve("After \(1) failures", "de"), "Nach 1 Fehler")
    }

    func testAPluralNextToAnotherArgumentUsesItsOwnCount() {
        XCTAssertEqual(resolve("\("Every 60 min") to \(1) webhooks", "nl"), "Every 60 min naar 1 webhook")
        XCTAssertEqual(resolve("\("Every 60 min") to \(2) webhooks", "de"), "Every 60 min an 2 Webhooks")
        XCTAssertEqual(resolve("\(2) of \(10) windows, \(1) records sent", "nl"), "2 van 10 blokken, 1 record verstuurd")
    }

    func testAPartialDeliveryIsSaidInEachLanguage() {
        XCTAssertEqual(resolve("Delivered to \(1) of \(2) destinations, see Logs.", "nl"),
                       "Afgeleverd bij 1 van 2 bestemmingen, zie Logs.")
        XCTAssertEqual(resolve("Delivered to \(1) of \(2) destinations, see Logs.", "de"),
                       "An 1 von 2 Zielen zugestellt, siehe Logs.")
        XCTAssertEqual(resolve("Not every destination gets your \("Apple Gezondheid") data", "nl"),
                       "Niet elke bestemming krijgt je Apple Gezondheid-gegevens")
        XCTAssertEqual(resolve("Not every destination gets your \("Apple Health") data", "de"),
                       "Nicht jedes Ziel bekommt deine Apple Health-Daten")
    }

    func testThePartialNotificationVariesByPluralAndNamesTheHostTwice() {
        let host = "ha.example"
        XCTAssertEqual(resolve("\(host) missed the last \(1) syncs. Another destination took them, so they are not queued for \(host). See the Logs tab.", "en"),
                       "ha.example missed the last sync. Another destination took it, so it is not queued for ha.example. See the Logs tab.")
        XCTAssertEqual(resolve("\(host) missed the last \(3) syncs. Another destination took them, so they are not queued for \(host). See the Logs tab.", "en"),
                       "ha.example missed the last 3 syncs. Another destination took them, so they are not queued for ha.example. See the Logs tab.")
        XCTAssertEqual(resolve("\(host) missed the last \(1) syncs. Another destination took them, so they are not queued for \(host). See the Logs tab.", "nl"),
                       "ha.example heeft de laatste synchronisatie gemist. Een andere bestemming kreeg hem wel, dus voor ha.example staat hij niet in de wachtrij. Zie het tabblad Logs.")
        XCTAssertEqual(resolve("\(host) missed the last \(3) syncs. Another destination took them, so they are not queued for \(host). See the Logs tab.", "nl"),
                       "ha.example heeft de laatste 3 synchronisaties gemist. Een andere bestemming kreeg ze wel, dus voor ha.example staan ze niet in de wachtrij. Zie het tabblad Logs.")
        XCTAssertEqual(resolve("\(host) missed the last \(1) syncs. Another destination took them, so they are not queued for \(host). See the Logs tab.", "de"),
                       "ha.example hat die letzte Synchronisierung verpasst. Ein anderes Ziel hat sie bekommen, deshalb steht sie für ha.example nicht in der Warteschlange. Sieh im Tab Logs nach.")
        XCTAssertEqual(resolve("\(host) missed the last \(3) syncs. Another destination took them, so they are not queued for \(host). See the Logs tab.", "de"),
                       "ha.example hat die letzten 3 Synchronisierungen verpasst. Ein anderes Ziel hat sie bekommen, deshalb stehen sie für ha.example nicht in der Warteschlange. Sieh im Tab Logs nach.")
    }

    func testTheImportPreviewNamesEachAddressWithItsHeaders() {
        XCTAssertEqual(resolve("\("ha.example"), headers: \("Authorization, X-Key")", "nl"), "ha.example, headers: Authorization, X-Key")
        XCTAssertEqual(resolve("\("ha.example"), headers: \("Authorization")", "de"), "ha.example, Header: Authorization")
    }

    func testThePairingResultFitsAnyReceiverInEachLanguage() {
        let name = "Life Dashboard Stack"
        XCTAssertEqual(resolve("\(name) confirmed the pairing.", "en"), "Life Dashboard Stack confirmed the pairing.")
        XCTAssertEqual(resolve("\(name) confirmed the pairing.", "nl"), "Life Dashboard Stack heeft de koppeling bevestigd.")
        XCTAssertEqual(resolve("\("Home Assistant") confirmed the pairing.", "de"), "Home Assistant hat die Kopplung bestätigt.")
        XCTAssertEqual(resolve("The receiver confirmed the pairing.", "nl"), "De ontvanger heeft de koppeling bevestigd.")
        XCTAssertEqual(resolve("The receiver confirmed the pairing.", "de"), "Der Empfänger hat die Kopplung bestätigt.")
        XCTAssertEqual(resolve("Delivered: the receiver accepted the test ping.", "nl"), "Afgeleverd: de ontvanger heeft de testping aangenomen.")
        XCTAssertEqual(resolve("Delivered: the receiver accepted the test ping.", "de"), "Zugestellt: Der Empfänger hat den Test-Ping angenommen.")
    }

    // MARK: - The privacy policy

    /// The policy under About states the limits in the code, translated: the delivery log, the
    /// retry queue and the age past which a failed delivery drops a payload.
    func testThePrivacyPolicyStatesTheLimitsInTheCodeInEachLanguage() {
        let days = Int(PendingSyncStore.maxAge / 86_400)
        let english = resolve(PrivacyPolicyText.stays, "en")
        for language in ["en"] + languages {
            let stays = resolve(PrivacyPolicyText.stays, language)
            if language != "en" { XCTAssertNotEqual(stays, english, language) }
            XCTAssertTrue(contains(stays, number: LogStore.maxLogs), language)
            XCTAssertTrue(contains(stays, number: PendingSyncStore.maxItems), language)
            XCTAssertTrue(contains(stays, number: days), language)
        }
    }

    func testThePrivacyPolicyNamesTheControllerAndTheAddressInEachLanguage() {
        for language in ["en"] + languages {
            let contact = resolve(PrivacyPolicyText.contact, language)
            XCTAssertTrue(contact.contains("(mailto:owen282000@hotmail.com)"), language)
            XCTAssertTrue(contact.contains("oVog Enterprise (KvK 81085583)"), language)
        }
    }

    // MARK: - Shortcuts and Siri

    /// App Store Connect turns a build away when the intent's title or description says "Apple"
    /// (ITMS-90626), so they speak of Health, as iOS itself does in each language.
    func testTheSyncIntentDoesNotSayAppleInAnyLanguage() {
        for language in ["en"] + languages {
            for text in [SyncHealthDataIntent.title, SyncHealthDataIntent.description.descriptionText] {
                XCTAssertFalse(resolve(text, language).localizedCaseInsensitiveContains("apple"), language)
            }
        }
    }

    // MARK: - Stored in English, shown translated

    /// The Apps Script sign-in line names Google's own labels, as Google shows them in each language.
    func testTheAppsScriptSignInLineUsesGooglesLabelsInEachLanguage() {
        let status = 302
        let line: LocalizedStringResource = "HTTP \(status): Google asked for a sign-in, so nothing reached the script. Deploy the Apps Script web app with \"Who has access\" set to Anyone."
        XCTAssertTrue(resolve(line, "nl").contains("\"Wie heeft toegang\" op \"Iedereen\""))
        XCTAssertTrue(resolve(line, "de").contains("\"Wer hat Zugriff\" auf \"Jeder\""))
        XCTAssertEqual(resolve(line, "en"), AppDiagnostic.appsScriptSignIn(status))
    }

    func testEveryStoredMessageIsRecognized() {
        for diagnostic in AppDiagnostic.allCases {
            XCTAssertEqual(AppDiagnostic(rawValue: diagnostic.rawValue), diagnostic)
            XCTAssertEqual(AppDiagnostic.display(diagnostic.rawValue), diagnostic.localized)
        }
    }

    func testMessagesWithAValueAreStoredInEnglishAndReadBack() {
        XCTAssertEqual(AppDiagnostic.http(502), "HTTP 502")
        XCTAssertEqual(AppDiagnostic.display(AppDiagnostic.http(502)), String(localized: "HTTP \(502)"))
        XCTAssertEqual(AppDiagnostic.unknownAfterAttempts(3), "Unknown error after 3 attempts")
        XCTAssertEqual(AppDiagnostic.display(AppDiagnostic.unknownAfterAttempts(3)),
                       String(localized: "Unknown error after \(3) attempts"))
        XCTAssertEqual(AppDiagnostic.notReturned("WEIGHT"), "HealthKit did not return WEIGHT")
        let weight = String(localized: HealthDataType.weight.displayName)
        XCTAssertEqual(AppDiagnostic.display(AppDiagnostic.notReturned("WEIGHT")),
                       String(localized: "HealthKit did not return \(weight)"))
    }

    func testATypeThatCouldNotBeReadIsSaidInEachLanguage() {
        XCTAssertEqual(resolve("timed out", "nl"), "time-out")
        XCTAssertEqual(resolve("too many sleep stages in one window", "de"), "zu viele Schlafphasen in einem Zeitfenster")
        for reason in TypeReadReason.allCases {
            XCTAssertEqual(TypeReadReason.display(reason.rawValue), reason.localized)
            for language in languages {
                XCTAssertNotEqual(resolve(LocalizedStringResource(stringLiteral: reason.rawValue), language), reason.rawValue, language)
            }
        }
        XCTAssertEqual(TypeReadReason.display("NSCocoaErrorDomain error 4097"), "NSCocoaErrorDomain error 4097", "another error as stored")
    }

    func testTextFromAServerOrFromIOSIsShownAsStored() {
        XCTAssertEqual(AppDiagnostic.display("The request timed out."), "The request timed out.")
        XCTAssertEqual(AppDiagnostic.display("HTTP 5xx"), "HTTP 5xx")
        // A job from an older version stored the display name; it is shown as it was.
        XCTAssertEqual(AppDiagnostic.display("HealthKit did not return Steps"),
                       String(localized: "HealthKit did not return \("Steps")"))
    }

    // MARK: - MQTT status

    func testMqttStatusColourComesFromWhatHappened() throws {
        let published = try XCTUnwrap(MqttStatus(stored: MqttStatus.published(sensors: 4, at: Date(timeIntervalSince1970: 0))))
        XCTAssertTrue(published.success)
        XCTAssertEqual(published.sensors, 4)
        XCTAssertEqual(published.date, Date(timeIntervalSince1970: 0))

        let failed = try XCTUnwrap(MqttStatus(stored: MqttStatus.failed(AppDiagnostic.brokerRefused.rawValue)))
        XCTAssertFalse(failed.success)
        XCTAssertEqual(failed.detail, AppDiagnostic.brokerRefused.rawValue)

        XCTAssertNil(MqttStatus(stored: ""))
    }

    func testAFailedPublishReadsInPlainWordsInEachLanguage() throws {
        // Stored in English, whatever the language: CI runs this class in German too, where the
        // status reads "Fehler: ...", so the screen text is checked per language below instead.
        let stored = MqttStatus.failed(MqttFailure(NWError.dns(-65554)).message)
        XCTAssertEqual(stored, "Error: Broker host not found. Check the host name.")
        XCTAssertEqual(try XCTUnwrap(MqttStatus(stored: stored)).detail, "Broker host not found. Check the host name.")
        XCTAssertEqual(resolve("Broker host not found. Check the host name.", "nl"), "Brokerhost niet gevonden. Controleer de hostnaam.")
        XCTAssertEqual(resolve("Broker host not found. Check the host name.", "de"), "Broker-Host nicht gefunden. Prüfe den Hostnamen.")
    }

    func testMqttStatusFromAnOlderVersionStillReads() throws {
        let old = try XCTUnwrap(MqttStatus(stored: "OK: 12 sensors published at 2026-09-01T10:00:00Z"))
        XCTAssertTrue(old.success)
        XCTAssertEqual(old.sensors, 12)
        let error = try XCTUnwrap(MqttStatus(stored: "Error: The operation couldn't be completed."))
        XCTAssertFalse(error.success)
        XCTAssertEqual(error.detail, "The operation couldn't be completed.")
    }

    // MARK: - Exports stay the same in every language

    func testCsvTimestampIgnoresThePhoneLanguage() {
        let formatter = ExportManager.fixedFormatter("yyyy-MM-dd HH:mm:ss")
        formatter.timeZone = TimeZone(identifier: "UTC")
        XCTAssertEqual(formatter.string(from: Date(timeIntervalSince1970: 1_790_000_000)), "2026-09-21 14:13:20")
    }

    func testThePayloadPreviewSaysWhatItShowsInEachLanguage() {
        XCTAssertEqual(resolve("Showing the first \("12.000") of \("40.000") characters.", "nl"),
                       "De eerste 12.000 van 40.000 tekens worden getoond.")
        XCTAssertEqual(resolve("Showing the first \("12.000") of \("40.000") characters.", "de"),
                       "Die ersten 12.000 von 40.000 Zeichen werden angezeigt.")
        XCTAssertEqual(resolve("Payload, \("40.000") characters", "nl"), "Payload, 40.000 tekens")
        XCTAssertEqual(resolve("Use Copy payload or Share payload for the full payload.", "de"),
                       "Nutze Payload kopieren oder Payload teilen für den vollständigen Payload.")
        XCTAssertEqual(resolve("Copied, for this iPhone only. The clipboard clears it in \("2 minuten").", "nl"),
                       "Gekopieerd, alleen voor deze iPhone. Het klembord wist het over 2 minuten.")
    }
}
