// LoopFollow
// AutoInsulinSuspend.swift

import Foundation

/// Fork feature (DIAforMary/LoopFollow, branch libre-1min-display): automatic
/// insulin suspend of the DIAforMary/Trio test branch.
///
/// Trio writes a Nightscout note when an automatic insulin suspend starts and
/// one when it ends (fixed prefixes, see Trio's `AutoInsulinPause`). From these
/// LoopFollow draws a red "Automatic insulin suspend" bar on the main screen and
/// in the chart for as long as it runs. If the end note is missing (upload
/// failed), the suspend also counts as ended at Trio's next `PumpResume` note or
/// the next temp basal, as Trio sets no temp basal while the pump is suspended.
enum AutoInsulinSuspend {
    static let startNotePrefix = "Automatic insulin suspend started"
    static let endNotePrefix = "Automatic insulin suspend ended"
    /// A start note without any end is no longer trusted after this time.
    static let maximumOpenDuration: TimeInterval = 12 * 3600
    /// Temp basals this close to the start belong to the suspend itself.
    static let tempBasalMargin: TimeInterval = 120

    struct Interval: Equatable {
        let start: Date
        /// `nil` while it is still running.
        let end: Date?
        /// e.g. "76 mg/dL, IOB 1.4 U – until glucose ≥ 80 mg/dL"
        let reason: String
    }

    static func intervals(
        notes: [(date: Date, note: String)],
        tempBasalStarts: [Date],
        now: Date
    ) -> [Interval] {
        let sorted = notes.sorted { $0.date < $1.date }
        let starts = sorted.filter { $0.note.hasPrefix(startNotePrefix) }
        let ends = sorted.filter { $0.note.hasPrefix(endNotePrefix) }.map(\.date)
        let resumes = sorted.filter { $0.note == PumpSuspension.resumeNote }.map(\.date)
        let temps = tempBasalStarts.sorted()

        var result: [Interval] = []
        for (index, start) in starts.enumerated() {
            let nextStart = index + 1 < starts.count ? starts[index + 1].date : nil
            let candidates: [Date?] = [
                ends.first { $0 >= start.date },
                resumes.first { $0 > start.date },
                temps.first { $0 > start.date.addingTimeInterval(tempBasalMargin) },
                nextStart,
            ]
            var end = candidates.compactMap { $0 }.min()
            if end == nil, now.timeIntervalSince(start.date) > maximumOpenDuration {
                end = start.date.addingTimeInterval(maximumOpenDuration)
            }
            result.append(Interval(start: start.date, end: end, reason: reasonText(start.note)))
        }
        return result
    }

    /// The running interval, if any.
    static func active(in intervals: [Interval], now: Date) -> Interval? {
        intervals.last { $0.end == nil && $0.start <= now.addingTimeInterval(60) }
    }

    private static func reasonText(_ note: String) -> String {
        var text = String(note.dropFirst(startNotePrefix.count))
        while text.first == ":" || text.first == " " {
            text.removeFirst()
        }
        return text
    }

    /// Called from `updateTreatments` with the "Note" and "Temp Basal" treatments.
    static func update(notes: [[String: AnyObject]], tempBasals: [[String: AnyObject]]) {
        let parsed: [(date: Date, note: String)] = notes.compactMap { entry in
            guard let date = NightscoutUtils.treatmentDate(from: entry), let text = entry["notes"] as? String else { return nil }
            return (date, text)
        }
        let now = Date()
        let all = intervals(
            notes: parsed,
            tempBasalStarts: tempBasals.compactMap { NightscoutUtils.treatmentDate(from: $0) },
            now: now
        )
        if Observable.shared.autoInsulinSuspends.value != all {
            Observable.shared.autoInsulinSuspends.value = all
        }
        let running = active(in: all, now: now)
        if Observable.shared.autoInsulinSuspendActive.value != running {
            Observable.shared.autoInsulinSuspendActive.value = running
            #if !targetEnvironment(macCatalyst)
                LiveActivityManager.shared.refreshFromCurrentState(reason: "autoInsulinSuspend")
            #endif
        }
    }
}
