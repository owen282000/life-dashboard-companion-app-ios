import SwiftUI

/// The groups of What to send. Every HealthDataType sits in exactly one.
enum LDTypeCategory: String, CaseIterable, Hashable {
    case activity, body, heartAndVitals, sleepAndMind, foodAndDrink, cycleTracking

    var title: LocalizedStringKey {
        switch self {
        case .activity: return "Activity"
        case .body: return "Body"
        case .heartAndVitals: return "Heart and vitals"
        case .sleepAndMind: return "Sleep and mind"
        case .foodAndDrink: return "Food and drink"
        case .cycleTracking: return "Cycle tracking"
        }
    }

    var types: [HealthDataType] {
        allTypes.filter(\.isAvailable)
    }

    /// The category's types on any iOS; `types` leaves out what this iOS does not have.
    var allTypes: [HealthDataType] {
        switch self {
        case .activity:
            return [
                .activityRings, .steps, .distance, .floorsClimbed, .activeCalories, .totalCalories, .exercise,
                .walkingSpeed, .walkingStepLength, .walkingAsymmetry, .walkingDoubleSupport, .walkingSteadiness
            ]
        case .body:
            return [.weight, .height, .bodyMassIndex, .bodyFat, .leanBodyMass, .waistCircumference]
        case .heartAndVitals:
            return [
                .heartRate, .restingHeartRate, .heartRateVariability, .bloodPressure, .oxygenSaturation,
                .respiratoryRate, .bodyTemperature, .basalBodyTemperature, .bloodGlucose, .vo2Max
            ]
        case .sleepAndMind:
            return [.sleep, .sleepingWristTemperature, .breathingDisturbances, .mindfulness, .timeInDaylight]
        case .foodAndDrink:
            return [.hydration, .nutrition]
        case .cycleTracking:
            return [.menstruation, .intermenstrualBleeding, .ovulationTest, .cervicalMucus, .sexualActivity]
        }
    }

    /// What Apple Health has and the app does not read yet, without a promise: a name leaves this
    /// list when its type is built. Clinical records and fixed traits such as blood type are left
    /// out on purpose.
    var notAvailableYet: [LocalizedStringResource] {
        switch self {
        case .activity:
            return [
                "Exercise Minutes", "Move Minutes", "Stand Minutes", "Stand Hours",
                "Wheelchair Pushes", "Swimming Strokes", "Nike Fuel", "Physical Effort",
                "Workout Effort", "Estimated Workout Effort", "Underwater Depth", "Water Temperature",
                "Walking Heart Rate", "Stair Ascent Speed", "Stair Descent Speed", "Six-Minute Walk",
                "Walking Steadiness Events", "Running Speed", "Running Power",
                "Running Stride Length", "Ground Contact Time", "Vertical Oscillation", "Cycling Speed",
                "Cycling Power", "Cycling Cadence", "Functional Threshold Power",
                "Cross-Country Skiing Speed", "Paddle Sports Speed", "Rowing Speed"
            ]
        case .body:
            return []
        case .heartAndVitals:
            return [
                "ECG", "AFib Burden", "Heart Rate Recovery", "Heart Rate Variability (RMSSD)",
                "High Heart Rate Events", "Low Heart Rate Events", "Irregular Rhythm Events",
                "Low Cardio Fitness Events", "Hypertension Events", "Perfusion Index", "Medication",
                "Insulin Delivery", "Blood Alcohol", "Forced Expiratory Volume", "Forced Vital Capacity",
                "Peak Expiratory Flow", "Inhaler Usage", "Number of Falls", "Electrodermal Activity"
            ]
        case .sleepAndMind:
            // Breathing disturbances need iOS 18: on iOS 17 the name stays in this list.
            let needsNewerIOS: [LocalizedStringResource] = HealthDataType.breathingDisturbances.isAvailable
                ? [] : [HealthDataType.breathingDisturbances.displayName]
            return ["State of Mind"] + needsNewerIOS + ["Sleep Apnea Events"]
        case .foodAndDrink:
            return ["Alcoholic Drinks"]
        case .cycleTracking:
            return [
                "Contraceptives", "Lactation", "Pregnancy", "Pregnancy Tests", "Progesterone Tests",
                "Infrequent Cycles", "Irregular Cycles", "Prolonged Periods", "Bleeding After Pregnancy",
                "Bleeding During Pregnancy", "Bleeding After Menopause", "Menopausal State"
            ]
        }
    }

    #if DEBUG
    /// A type added to HealthDataType without a category could not be switched on anywhere.
    static func assertCoversEveryType() {
        let listed = allCases.flatMap(\.allTypes)
        assert(
            listed.count == Set(listed).count && Set(listed) == Set(HealthDataType.allCases),
            "Every HealthDataType must sit in exactly one LDTypeCategory"
        )
    }
    #endif
}

/// What Apple Health has in groups the app has no type in at all. They are not categories, since
/// there is nothing to switch on: one page names them, Not available yet.
enum LDNotAvailableGroup: CaseIterable, Hashable {
    case symptoms, soundAndHabits

    static var nameCount: Int { allCases.flatMap(\.names).count }

    var title: LocalizedStringKey {
        switch self {
        case .symptoms: return "Symptoms"
        case .soundAndHabits: return "Sound, daylight and habits"
        }
    }

    var names: [LocalizedStringResource] {
        switch self {
        case .symptoms:
            return [
                "Abdominal Cramps", "Acne", "Appetite Changes", "Bladder Incontinence", "Bloating",
                "Breast Pain", "Chest Tightness or Pain", "Chills", "Constipation", "Coughing", "Diarrhea",
                "Dizziness", "Dry Skin", "Fainting", "Fatigue", "Fever", "Body and Muscle Ache", "Hair Loss",
                "Headache", "Heartburn", "Hot Flashes", "Loss of Smell", "Loss of Taste", "Lower Back Pain",
                "Memory Lapse", "Mood Changes", "Nausea", "Night Sweats", "Pelvic Pain",
                "Rapid or Fluttering Heartbeat", "Runny Nose", "Shortness of Breath", "Sinus Congestion",
                "Skipped Heartbeat", "Sleep Changes", "Sore Throat", "Vaginal Dryness", "Vomiting", "Wheezing"
            ]
        case .soundAndHabits:
            return [
                "UV Exposure", "Environmental Sound Levels", "Headphone Audio Levels",
                "Environmental Sound Reduction", "Loud Environment Events", "Loud Headphone Events",
                "Hearing Tests", "Handwashing", "Toothbrushing"
            ]
        }
    }
}

/// Switching types on and off, for every page of What to send.
@MainActor
enum WhatToSendSelection {
    /// One type's switch: switching on asks iOS for that type alone.
    static func binding(for type: HealthDataType, prefs: PreferencesManager) -> Binding<Bool> {
        Binding(
            get: { prefs.healthEnabledDataTypes.contains(type) },
            set: { enabled in
                if enabled {
                    prefs.healthEnabledDataTypes.insert(type)
                    Task {
                        try? await HealthKitManager.shared.requestAuthorization(for: [type])
                    }
                } else {
                    prefs.healthEnabledDataTypes.remove(type)
                }
                changed()
            }
        )
    }

    /// The presets of What to send. Anything else is someone's own choice.
    static func isPreset(_ types: Set<HealthDataType>) -> Bool {
        types == OnboardingView.essentials || types == Set(HealthDataType.available)
    }

    /// A preset replaces the selection, so a choice made by hand is kept to come back to.
    static func applyPreset(_ types: Set<HealthDataType>, prefs: PreferencesManager) async {
        if !isPreset(prefs.healthEnabledDataTypes) {
            prefs.healthCustomDataTypes = prefs.healthEnabledDataTypes
        }
        await apply(types, prefs: prefs)
    }

    /// A preset or a saved choice: iOS is asked once, for the types it brings in.
    static func apply(_ types: Set<HealthDataType>, prefs: PreferencesManager) async {
        let added = types.subtracting(prefs.healthEnabledDataTypes)
        prefs.healthEnabledDataTypes = types
        changed()
        try? await HealthKitManager.shared.requestAuthorization(for: added)
    }

    /// Reconfigure observer queries for changed data types, and the background tasks, which the
    /// first type (or the last one gone) starts or stops.
    private static func changed() {
        BackgroundSyncManager.shared.reconfigureObservers()
        BackgroundSyncManager.shared.replan()
    }
}

struct TypeCategoryScreen: View {
    let category: LDTypeCategory

    @ObservedObject private var prefs = PreferencesManager.shared

    var body: some View {
        let types = category.types
        LDScreen {
            LDHeading(category.title)
            if category == .cycleTracking {
                LDNote("This only goes to your own destinations.", top: 4)
            } else {
                LDNote(Text("\(types.filter(prefs.healthEnabledDataTypes.contains).count) of \(types.count) selected."), top: 4)
            }
            LDGap(12)
            LDCard {
                ForEach(types) { type in
                    LDToggleRow(Text(type.displayName), isOn: WhatToSendSelection.binding(for: type, prefs: prefs))
                }
            }
            .ldStaggerRise(0)
            // A category with nothing left to name, such as Body, shows no card for it.
            if !category.notAvailableYet.isEmpty {
                LDGap(10)
                NotAvailableYetCard(names: category.notAvailableYet)
                    .ldStaggerRise(1)
            }
        }
        .navigationTitle("What to send")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The page behind the last row of By category: groups with names only, nothing to switch.
struct NotAvailableYetScreen: View {
    var body: some View {
        LDScreen {
            LDHeading("Not available yet")
            ForEach(Array(LDNotAvailableGroup.allCases.enumerated()), id: \.element) { index, group in
                LDSectionLabel(group.title)
                LDCard {
                    NotAvailableNames(names: group.names)
                }
                .ldStaggerRise(index)
            }
        }
        .navigationTitle("What to send")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The names of what the app cannot send yet, as a sentence: nothing to switch, so it does not read
/// as a broken control.
private struct NotAvailableNames: View {
    let names: [LocalizedStringResource]

    var body: some View {
        Text(verbatim: names.map { String(localized: $0) }.formatted(.list(type: .and, width: .narrow)))
            .font(LDType.rowSubtitle)
            .foregroundStyle(LDTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
    }
}

/// The types of a category that the app cannot send yet, folded.
private struct NotAvailableYetCard: View {
    let names: [LocalizedStringResource]
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LDCard {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("Not available yet")
                        .font(LDType.row)
                        .foregroundStyle(LDTheme.text)
                    Spacer(minLength: 0)
                    Text(verbatim: names.count.formatted())
                        .font(LDType.row)
                        .foregroundStyle(LDTheme.muted)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(LDTheme.muted)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.ldPress)
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
            if isOpen {
                NotAvailableNames(names: names)
            }
        }
    }
}
