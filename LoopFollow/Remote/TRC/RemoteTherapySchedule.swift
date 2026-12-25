// LoopFollow
// RemoteTherapySchedule.swift

import Foundation

/// Fork feature (branch `libre-1min-display`): Trio's Insulin Sensitivities,
/// Carb Ratios and Glucose Targets (Settings → Therapy), edited and sent with
/// `set_therapy_schedule`. Ranges mirror Trio's editors; Trio checks again.
/// Glucose values are always mg/dL on the way; shown in mmol/L when
/// LoopFollow is set to mmol/L.
enum RemoteTherapySchedule {
    enum Kind: String, CaseIterable, Identifiable {
        case isf
        case carbRatio
        case target

        var id: String { rawValue }

        var title: String {
            switch self {
            case .isf: return "Insulin Sensitivities"
            case .carbRatio: return "Carb Ratios"
            case .target: return "Glucose Targets"
            }
        }

        var icon: String {
            switch self {
            case .isf: return "drop"
            case .carbRatio: return "fork.knife"
            case .target: return "scope"
            }
        }

        /// Range and steps of Trio's editor (glucose in mg/dL).
        var range: (min: Decimal, max: Decimal, step: Decimal) {
            switch self {
            case .isf: return (9, 540, 1)
            case .carbRatio: return (1, 50, Decimal(string: "0.1")!)
            case .target: return (72, 180, 1)
            }
        }

        var isGlucose: Bool { self != .carbRatio }

        /// Default value for a new row.
        var defaultValue: String {
            switch self {
            case .isf: return "50"
            case .carbRatio: return "10"
            case .target: return "100"
            }
        }
    }

    static let maximumEntries = 48

    static func decimal(_ text: String) -> Decimal? {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Canonical text like Trio ("50", "12.5").
    static func text(_ value: Decimal) -> String {
        RemoteAlgorithmSettings.text(value)
    }

    /// `nil` if the schedule can be sent, otherwise why not.
    static func problem(_ entries: [RemoteTherapyEntry], kind: Kind) -> String? {
        guard !entries.isEmpty else { return "Add at least one entry." }
        guard entries.count <= maximumEntries else { return "At most \(maximumEntries) entries." }
        guard entries[0].minutes == 0 else { return "The first entry must start at 00:00." }
        let range = kind.range
        var previous = -1
        for entry in entries {
            guard entry.minutes > previous else { return "Two entries start at \(RemoteBasalSchedule.timeText(entry.minutes))." }
            guard entry.minutes % 30 == 0, entry.minutes < 24 * 60 else { return "Start times must be full or half hours." }
            guard let value = decimal(entry.value) else { return "Every value must be a number." }
            guard value >= range.min, value <= range.max else {
                return "Values must be \(display(text(range.min), kind: kind)) … \(display(text(range.max), kind: kind))."
            }
            let steps = (value - range.min) / range.step
            var rounded = Decimal()
            var copy = steps
            NSDecimalRound(&rounded, &copy, 0, .plain)
            guard abs(NSDecimalNumber(decimal: steps - rounded).doubleValue) < 0.0001 else {
                return "Values must be in steps of \(text(range.step))."
            }
            previous = entry.minutes
        }
        return nil
    }

    /// Sorted, duplicates removed (last one wins), first entry at 00:00.
    static func normalized(_ entries: [RemoteTherapyEntry]) -> [RemoteTherapyEntry] {
        var byMinute: [Int: RemoteTherapyEntry] = [:]
        for entry in entries {
            byMinute[entry.minutes] = entry
        }
        var sorted = byMinute.values.sorted { $0.minutes < $1.minutes }
        if !sorted.isEmpty { sorted[0].minutes = 0 }
        return sorted
    }

    /// One step up or down within the range.
    static func stepped(_ value: String, kind: Kind, up: Bool) -> String {
        guard let current = decimal(value) else { return value }
        let range = kind.range
        let next = up ? current + range.step : current - range.step
        return text(Swift.min(Swift.max(next, range.min), range.max))
    }

    static var showsMmol: Bool { Storage.shared.units.value != "mg/dL" }

    /// "50 mg/dL/U", "2.8 mmol/L/U", "12.5 g/U".
    static func display(_ value: String, kind: Kind, mmol: Bool = showsMmol) -> String {
        switch kind {
        case .carbRatio:
            return "\(value) g/U"
        case .isf, .target:
            let unit = kind == .isf ? "/U" : ""
            if mmol, let mgdl = decimal(value) {
                let mmolValue = NSDecimalNumber(decimal: mgdl).doubleValue * 0.0555
                return String(format: "%.1f mmol/L%@", mmolValue, unit)
            }
            return "\(value) mg/dL\(unit)"
        }
    }

    /// Lines for the confirmation, e.g. "06:00  45 → 48 mg/dL/U".
    static func changes(from old: [RemoteTherapyEntry], to new: [RemoteTherapyEntry], kind: Kind, mmol: Bool = showsMmol) -> [String] {
        let oldByMinute = Dictionary(old.map { ($0.minutes, $0.value) }, uniquingKeysWith: { $1 })
        let newByMinute = Dictionary(new.map { ($0.minutes, $0.value) }, uniquingKeysWith: { $1 })
        let minutes = Set(oldByMinute.keys).union(newByMinute.keys).sorted()
        return minutes.compactMap { minute in
            let time = RemoteBasalSchedule.timeText(minute)
            switch (oldByMinute[minute], newByMinute[minute]) {
            case let (o?, n?) where o != n:
                return "\(time)  \(display(o, kind: kind, mmol: mmol)) → \(display(n, kind: kind, mmol: mmol))"
            case let (nil, n?): return "\(time)  new: \(display(n, kind: kind, mmol: mmol))"
            case (_?, nil): return "\(time)  removed"
            default: return nil
            }
        }
    }
}
