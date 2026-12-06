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

        // From the pump: a suspend that is still ongoing (e.g. suspended in the pump
        // menu). A brief one (the pump changing its basal program) does not count.
        let pump = pumpSuspensions.last {
            $0.start <= now.addingTimeInterval(60) && $0.end > now && !PumpSuspension.isBrief($0, now: now)
        }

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

    /// A manual suspend for the chart band (running ones have no end yet).
    struct Band: Equatable {
        let start: Date
        /// `nil` while it is still running.
        let end: Date?
        /// e.g. "30 min, until 14:35" or "suspended on the pump"
        let reason: String
    }

    /// All manual suspends in the downloaded treatments, for the red chart band.
    /// - From Trio's notes: a started note (and the changed notes after it) up
    ///   to its end note, a pump resume, an automatic start, the next start or
    ///   the planned end, whichever comes first.
    /// - From the pump: suspends without such a note (e.g. in the pump menu),
    ///   unless they belong to a manual or automatic suspend already shown.
    static func bands(
        notes: [(date: Date, note: String)],
        pumpSuspensions: [DateInterval],
        autoIntervals: [AutoInsulinSuspend.Interval],
        now: Date
    ) -> [Band] {
        let sorted = notes.sorted { $0.date < $1.date }
        var result: [Band] = []
        var current: (start: Date, planned: Date?, reason: String)?

        func close(at date: Date) {
            guard let c = current else { return }
            let end = min(date, c.planned ?? date)
            if end > c.start { result.append(Band(start: c.start, end: end, reason: c.reason)) }
            current = nil
        }

        for entry in sorted {
            let text = entry.note
            if text.hasPrefix(startedPrefix) || text.hasPrefix(changedPrefix) {
                let planned = minutes(in: text).map { entry.date.addingTimeInterval(TimeInterval($0 * 60)) }
                if text.hasPrefix(startedPrefix) || current == nil {
                    close(at: entry.date)
                    current = (entry.date, planned, reasonText(text))
                } else if let c = current {
                    current = (c.start, planned, reasonText(text))
                }
            } else if text.hasPrefix(endedPrefix)
                || text == PumpSuspension.resumeNote
                || text.hasPrefix(AutoInsulinSuspend.startNotePrefix)
            {
                close(at: entry.date)
            }
        }
        if let c = current {
            if let planned = c.planned, now > planned.addingTimeInterval(endGrace) {
                close(at: planned)
            } else {
                result.append(Band(start: c.start, end: nil, reason: c.reason))
            }
        }

        // Pump suspends that no note explains (e.g. suspended in the pump menu).
        let margin: TimeInterval = 5 * 60
        let covered: [DateInterval] = result.map {
            DateInterval(start: $0.start.addingTimeInterval(-margin), end: ($0.end ?? now).addingTimeInterval(margin))
        } + autoIntervals.map {
            DateInterval(start: $0.start.addingTimeInterval(-margin), end: ($0.end ?? now).addingTimeInterval(margin))
        }
        for pump in pumpSuspensions
            where !covered.contains(where: { $0.intersects(pump) }) && !PumpSuspension.isBrief(pump, now: now)
        {
            let running = pump.end > now
            result.append(Band(start: pump.start, end: running ? nil : pump.end, reason: "suspended on the pump"))
        }
        return result.sorted { $0.start < $1.start }
    }

    /// "Insulin suspend started (in Trio): 30 min, until 14:35" → "30 min, until 14:35 (in Trio)"
    private static func reasonText(_ note: String) -> String {
        guard let colon = note.firstIndex(of: ":") else { return "" }
        let rest = note[note.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if let open = note.firstIndex(of: "("), let close = note.firstIndex(of: ")"), open < close, close < colon {
            return "\(rest) \(note[open ... close])"
        }
        return rest
    }

    /// "…: 30 min, until 14:35" → 30
    static func minutes(in note: String) -> Int? {
        guard let colon = note.firstIndex(of: ":") else { return nil }
        let rest = note[note.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard let range = rest.range(of: " min") else { return nil }
        return Int(rest[..<range.lowerBound])
    }
}
