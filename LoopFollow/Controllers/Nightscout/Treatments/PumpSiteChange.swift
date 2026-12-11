// LoopFollow
// PumpSiteChange.swift

import Foundation

/// Fork feature (DIAforMary/LoopFollow, branch libre-1min-display): Omnipod
/// pod change of the DIAforMary/Trio test branch.
///
/// Trio writes `Pump site change started` when the pod is deactivated (no pod
/// in use) and `Pump site change ended: …` when a new pod is active. In
/// between LoopFollow shows a yellow "Pump site change" bar and band. The pump
/// suspend of the deactivation (Trio's `PumpSuspend` note) is part of the pod
/// change and is no longer shown as a red "Manual insulin suspend".
enum PumpSiteChange {
    static let startNote = "Pump site change started"
    static let endNotePrefix = "Pump site change ended"
    /// Without an end note the bar goes after this time (e.g. end note lost).
    static let maximumDuration: TimeInterval = 12 * 3600
    /// The pod is suspended by the deactivation a little before Trio notices
    /// that no pod is in use.
    static let suspendLeadTime: TimeInterval = 10 * 60

    struct Interval: Equatable {
        let start: Date
        /// `nil` while the pod change is still running.
        let end: Date?
    }

    /// Notes LoopFollow shows as a bar instead of a note dot.
    static func isMarker(_ note: String) -> Bool {
        note == startNote || note.hasPrefix(endNotePrefix)
    }

    /// All pod changes in the downloaded treatments.
    /// - Parameters:
    ///   - notes: all "Note" treatments.
    ///   - siteChanges: dates of "Site Change" treatments (Trio uploads one when
    ///     the new pod is set up); they end a running pod change too.
    static func intervals(notes: [(date: Date, note: String)], siteChanges: [Date], now: Date) -> [Interval] {
        enum Mark { case start, end }
        var marks: [(date: Date, mark: Mark)] = notes.compactMap { entry in
            if entry.note == startNote { return (entry.date, .start) }
            if entry.note.hasPrefix(endNotePrefix) { return (entry.date, .end) }
            return nil
        }
        marks += siteChanges.map { ($0, .end) }
        // At the same time an end sorts before a start (a start right after an end is a new change).
        marks.sort { $0.date != $1.date ? $0.date < $1.date : ($0.mark == .end && $1.mark == .start) }

        var result: [Interval] = []
        var open: Date?
        for entry in marks {
            switch entry.mark {
            case .start:
                // A repeated start note (e.g. uploaded twice) keeps the first start.
                if open == nil { open = entry.date }
            case .end:
                if let start = open {
                    result.append(Interval(start: start, end: entry.date))
                    open = nil
                }
            }
        }
        if let start = open {
            if now.timeIntervalSince(start) > maximumDuration {
                result.append(Interval(start: start, end: start.addingTimeInterval(maximumDuration)))
            } else {
                result.append(Interval(start: start, end: nil))
            }
        }
        return result
    }

    /// The running pod change, if any.
    static func active(_ intervals: [Interval]) -> Interval? {
        intervals.last { $0.end == nil }
    }

    /// Whether a pump suspend belongs to a pod change: it starts between a
    /// little before the pod change started and the end of the pod change.
    static func covers(_ suspension: DateInterval, intervals: [Interval], now: Date) -> Bool {
        intervals.contains { interval in
            let from = interval.start.addingTimeInterval(-suspendLeadTime)
            let to = interval.end ?? now
            return suspension.start >= from && suspension.start <= to
        }
    }

    /// Pump suspends without those of pod changes (for the manual suspend bar).
    static func withoutSiteChanges(_ suspensions: [DateInterval], intervals: [Interval], now: Date) -> [DateInterval] {
        guard !intervals.isEmpty else { return suspensions }
        return suspensions.filter { !covers($0, intervals: intervals, now: now) }
    }
}
