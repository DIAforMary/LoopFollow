// LoopFollow
// RemoteAlgorithmSettings.swift

import Foundation

/// Fork feature (branch `libre-1min-display`): the settings of Trio's
/// Settings → Algorithm that can be changed with `set_algorithm_settings`.
/// Keys, ranges and steps mirror Trio's own setting screens
/// (`DecimalPickerSettings`); Trio checks everything again.
enum RemoteAlgorithmSettings {
    enum Kind: Equatable {
        case bool
        case decimal(min: Decimal, max: Decimal, step: Decimal, unit: String)
    }

    struct Item: Identifiable, Equatable {
        let key: String
        let label: String
        let kind: Kind
        var id: String { key }
    }

    struct Section: Identifiable {
        let title: String
        let items: [Item]
        var id: String { title }
    }

    private static func dec(_ key: String, _ label: String, _ min: String, _ max: String, _ step: String, _ unit: String) -> Item {
        Item(key: key, label: label, kind: .decimal(min: Decimal(string: min)!, max: Decimal(string: max)!, step: Decimal(string: step)!, unit: unit))
    }

    private static func bool(_ key: String, _ label: String) -> Item {
        Item(key: key, label: label, kind: .bool)
    }

    static let sections: [Section] = [
        Section(title: "Autosens", items: [
            dec("autosensMax", "Autosens Max", "0.5", "2", "0.05", "×"),
            dec("autosensMin", "Autosens Min", "0.5", "1", "0.05", "×"),
            bool("rewindResetsAutosens", "Rewind Resets Autosens"),
        ]),
        Section(title: "Super Micro Bolus (SMB)", items: [
            bool("enableSMBAlways", "Enable SMB Always"),
            bool("enableSMBWithCOB", "Enable SMB With COB"),
            bool("enableSMBWithTemptarget", "Enable SMB With Temp Target"),
            bool("enableSMBAfterCarbs", "Enable SMB After Carbs"),
            bool("allowSMBWithHighTemptarget", "Allow SMB With High Temp Target"),
            bool("enableSMB_high_bg", "Enable SMB With High Glucose"),
            dec("enableSMB_high_bg_target", "High Glucose Target", "70", "200", "1", "mg/dL"),
            bool("enableUAM", "Enable UAM"),
            dec("maxSMBBasalMinutes", "Max SMB Basal Minutes", "15", "180", "5", "min"),
            dec("maxUAMSMBBasalMinutes", "Max UAM SMB Basal Minutes", "15", "180", "5", "min"),
            dec("maxDeltaBGthreshold", "Max Delta-BG Threshold SMB", "0.1", "0.4", "0.05", "×"),
            dec("bolusIncrement", "Bolus Increment", "0.05", "1", "0.05", "U"),
        ]),
        Section(title: "Dynamic Settings", items: [
            bool("useNewFormula", "Activate Dynamic ISF"),
            bool("sigmoid", "Use Sigmoid Formula"),
            dec("adjustmentFactor", "Adjustment Factor (AF)", "0.3", "3", "0.05", "×"),
            dec("adjustmentFactorSigmoid", "Sigmoid Adjustment Factor", "0.1", "2", "0.05", "×"),
            dec("weightPercentage", "Weighted Average of TDD", "0.05", "1", "0.05", "×"),
            bool("tddAdjBasal", "Adjust Basal"),
        ]),
        Section(title: "Target Behavior", items: [
            bool("highTemptargetRaisesSensitivity", "High Temp Target Raises Sensitivity"),
            bool("lowTemptargetLowersSensitivity", "Low Temp Target Lowers Sensitivity"),
            bool("sensitivityRaisesTarget", "Sensitivity Raises Target"),
            bool("resistanceLowersTarget", "Resistance Lowers Target"),
            dec("halfBasalExerciseTarget", "Half Basal Exercise Target", "105", "300", "5", "mg/dL"),
        ]),
        Section(title: "Additionals", items: [
            dec("maxDailySafetyMultiplier", "Max Daily Safety Multiplier", "1", "5", "0.1", "×"),
            dec("currentBasalSafetyMultiplier", "Current Basal Safety Multiplier", "1", "5", "0.1", "×"),
            bool("useCustomPeakTime", "Use Custom Peak Time"),
            dec("insulinPeakTime", "Insulin Peak Time", "35", "120", "1", "min"),
            dec("dia", "Duration of Insulin Action", "5", "10", "0.5", "h"),
            bool("skipNeutralTemps", "Skip Neutral Temps"),
            bool("unsuspendIfNoTemp", "Unsuspend If No Temp"),
            dec("smbDeliveryRatio", "SMB Delivery Ratio", "0.3", "0.7", "0.05", "×"),
            dec("smbInterval", "SMB Interval", "1", "10", "1", "min"),
            dec("min5mCarbimpact", "Min 5m Carb Impact", "1", "20", "1", "mg/dL/5m"),
            dec("remainingCarbsFraction", "Remaining Carbs Fraction", "0.5", "1", "0.05", "×"),
            dec("remainingCarbsCap", "Remaining Carbs Cap", "0", "200", "5", "g"),
            dec("noisyCGMTargetMultiplier", "Noisy CGM Target Multiplier", "1", "2", "0.05", "×"),
        ]),
    ]

    static var allItems: [Item] { sections.flatMap(\.items) }

    static func item(_ key: String) -> Item? {
        allItems.first { $0.key == key }
    }

    /// Canonical number text like Trio: max. 3 decimals, no trailing zeros.
    static func text(_ value: Decimal) -> String {
        var rounded = Decimal()
        var copy = value
        NSDecimalRound(&rounded, &copy, 3, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }

    static func decimal(_ text: String?) -> Decimal? {
        guard let text else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// `nil` if the changes can be sent, otherwise why not.
    static func problem(_ changes: [String: String]) -> String? {
        guard !changes.isEmpty else { return "Nothing changed." }
        for key in changes.keys.sorted() {
            guard let item = item(key) else { return "\(key) cannot be changed remotely." }
            let raw = changes[key]!
            switch item.kind {
            case .bool:
                guard raw == "true" || raw == "false" else { return "\(item.label) must be on or off." }
            case let .decimal(min, max, step, _):
                guard let value = decimal(raw) else { return "\(item.label) must be a number." }
                guard value >= min, value <= max else { return "\(item.label) must be \(text(min)) … \(text(max))." }
                let steps = (value - min) / step
                var rounded = Decimal()
                var copy = steps
                NSDecimalRound(&rounded, &copy, 0, .plain)
                guard abs(NSDecimalNumber(decimal: steps - rounded).doubleValue) < 0.0001 else {
                    return "\(item.label) must be in steps of \(text(step))."
                }
            }
        }
        return nil
    }

    /// The values that differ from the current ones.
    static func changes(edited: [String: String], current: [String: String]) -> [String: String] {
        edited.filter { current[$0.key] != $0.value }
    }

    /// Lines for the confirmation, e.g. "Autosens Max: 1.2 → 1.3".
    static func changeLines(_ changes: [String: String], current: [String: String]) -> [String] {
        allItems.compactMap { item in
            guard let new = changes[item.key] else { return nil }
            return "\(item.label): \(display(current[item.key], item)) → \(display(new, item))"
        }
    }

    static func display(_ value: String?, _ item: Item) -> String {
        guard let value else { return "–" }
        switch item.kind {
        case .bool: return value == "true" ? "on" : "off"
        case let .decimal(_, _, _, unit): return unit == "×" ? value : "\(value) \(unit)"
        }
    }

    /// Steps a number one step up or down within its range.
    static func stepped(_ value: String, item: Item, up: Bool) -> String {
        guard case let .decimal(min, max, step, _) = item.kind, let current = decimal(value) else { return value }
        let next = up ? current + step : current - step
        return text(Swift.min(Swift.max(next, min), max))
    }
}
