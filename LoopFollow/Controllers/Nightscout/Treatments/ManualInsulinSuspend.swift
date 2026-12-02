// LoopFollow
// ManualInsulinSuspend.swift

import Foundation

/// Fork feature (DIAforMary/LoopFollow, branch libre-1min-display): manual
/// (timed) insulin suspend of the DIAforMary/Trio test branch.
///
/// Trio writes `Insulin suspend started (…): 30 min, until 14:35` when a manual
/// suspend starts, `Insulin suspend changed (…): 45 min, until 14:50` when its
/// end is changed, and `Insulin suspend ended …` when it ends. From these (and
/// the pump's `PumpSuspend`/`PumpResume` notes, which can arrive a few minutes
/// later) LoopFollow draws a red "Manual insulin suspend" bar. An automatic
/// suspend is handled by `AutoInsulinSuspend` and takes precedence.
enum ManualInsulinSuspend {
    static let startedPrefix = "Insulin suspend started"
    static let changedPrefix = "Insulin suspend changed"
    static let endedPrefix = "Insulin suspend ended"
    /// Trio resumes at the end time; allow a little delay before the bar goes.
    static let endGrace: TimeInterval = 2 * 60

    struct Interval: Equatable {
        let start: Date
        /// Planned end, if known (from Trio's note).
        let end: Date?
    }

    /// The running manual suspend, if any.
    /// - Parameters:
    ///   - notes: all "Note" treatments.
    ///   - pumpSuspensions: intervals from `PumpSuspension.intervals`.
    static func active(notes: [(date: Date, note: String)], pumpSuspensions: [DateInterval], now: Date) -> Interval? {
        let sorted = notes.sorted { $0.date < $1.date }

        // From Trio's own notes: the newest started/changed note that was not
        // followed by an end, a pump resume, or an automatic suspend.
        var fromNotes: Interval?
        var chainStart: Date?
        for entry in sorted {
            let text = entry.note
            if text.hasPrefix(startedPrefix) || text.hasPrefix(changedPrefix) {
                let start = text.hasPrefix(startedPrefix) ? entry.date : (chainStart ?? entry.date)
                chainStart = start
                let end = minutes(in: text).map { entry.date.addingTimeInterval(TimeInterval($0 * 60)) }
                fromNotes = Interval(start: start, end: end)
            } else if text.hasPrefix(endedPrefix)
                || text == PumpSuspension.resumeNote
                || text.hasPrefix(AutoInsulinSuspend.startNotePrefix)
            {
                fromNotes = nil
                chainStart = nil
            }
        }
        if let interval = fromNotes, let end = interval.end, now > end.addingTimeInterval(endGrace) {
            fromNotes = nil
        }

        // From the pump: a suspend that is still ongoing (e.g. suspended in the pump menu).
        let pump = pumpSuspensions.last { $0.start <= now.addingTimeInterval(60) && $0.end > now }

        switch (fromNotes, pump) {
        case let (notes?, pump?):
            return Interval(start: min(notes.start, pump.start), end: notes.end)
        case let (notes?, nil):
            return notes
        case let (nil, pump?):
            // Without Trio's note, the pump suspend has no known end.
            return Interval(start: pump.start, end: nil)
        default:
            return nil
        }
    }

    /// "…: 30 min, until 14:35" → 30
    static func minutes(in note: String) -> Int? {
        guard let colon = note.firstIndex(of: ":") else { return nil }
        let rest = note[note.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard let range = rest.range(of: " min") else { return nil }
        return Int(rest[..<range.lowerBound])
    }
}
