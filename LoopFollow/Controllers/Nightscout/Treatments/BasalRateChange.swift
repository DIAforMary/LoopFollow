// LoopFollow
// BasalRateChange.swift

import Foundation

/// Fork (libre-1min-display): when basal rates are changed, the pump suspends
/// for a few seconds and resumes. Trio uploads the suspend at once but the
/// resume only once the pod confirmed it, so for a few minutes Nightscout shows
/// a suspend without resume. These pump notes are a basal rate change, not an
/// insulin suspend: no red "Manual insulin suspend" bar, one grey dot
/// "Basal rate change" instead of "PumpSuspend"/"PumpResume" dots.
enum BasalRateChange {
    /// Start of the note the Trio test branch sends when basal rates are saved.
    static let notePrefix = "Basal rate change"
    static let title = "Basal rate change"

    /// Pump notes from this long before to this long after Trio's note belong to it.
    static let noteWindowBefore: TimeInterval = 2 * 60
    static let noteWindowAfter: TimeInterval = 10 * 60
    /// A suspend and a resume this close together are the pump changing its basal program.
    static let pairLimit: TimeInterval = 3 * 60
    /// A suspend without a resume yet counts as a basal change this long; after
    /// that, a still missing resume makes it a real suspend.
    static let pendingLimit: TimeInterval = 10 * 60

    struct Change: Equatable {
        let date: Date
        /// Trio's note text, or "Basal rate change" when found from the pump notes.
        let text: String
        let fromTrio: Bool
    }

    static func isTrioNote(_ note: String) -> Bool {
        note.hasPrefix(notePrefix)
    }

    private static func isPumpNote(_ note: String) -> Bool {
        note == PumpSuspension.suspendNote || note == PumpSuspension.resumeNote
    }

    /// Dates of `PumpSuspend`/`PumpResume` notes that belong to a basal rate change:
    /// - near a Trio "Basal rate change" note;
    /// - a suspend and a resume within 3 min of each other (also with duplicates);
    /// - a suspend without a later resume that is younger than 10 min.
    static func pumpNoteDates(notes: [(date: Date, note: String)], now: Date) -> Set<Date> {
        let pump = notes.filter { isPumpNote($0.note) }.sorted { $0.date < $1.date }
        let trioDates = notes.filter { isTrioNote($0.note) }.map(\.date)
        var dates = Set<Date>()
        for event in pump {
            if nearTrioNote(event.date, trioDates) {
                dates.insert(event.date)
                continue
            }
            let hasPartner = pump.contains {
                $0.note != event.note && abs($0.date.timeIntervalSince(event.date)) < pairLimit
            }
            if hasPartner {
                dates.insert(event.date)
                continue
            }
            if event.note == PumpSuspension.suspendNote,
               !pump.contains(where: { $0.note == PumpSuspension.resumeNote && $0.date > event.date }),
               now.timeIntervalSince(event.date) < pendingLimit
            {
                dates.insert(event.date)
            }
        }
        return dates
    }

    /// Basal rate changes to draw as grey dots: each Trio note, plus each group
    /// of paired pump notes without a Trio note (older Trio), drawn at its
    /// first note. A suspend still waiting for its resume gets no dot yet.
    static func changes(notes: [(date: Date, note: String)], now _: Date) -> [Change] {
        let trio = notes.filter { isTrioNote($0.note) }
        let trioDates = trio.map(\.date)
        var result = trio.map { Change(date: $0.date, text: $0.note, fromTrio: true) }

        let pump = notes.filter { isPumpNote($0.note) }.sorted { $0.date < $1.date }
        let paired = pump.filter { event in
            !nearTrioNote(event.date, trioDates) && pump.contains {
                $0.note != event.note && abs($0.date.timeIntervalSince(event.date)) < pairLimit
            }
        }
        var groupStart: Date?
        var last: Date?
        for event in paired {
            if let previous = last, event.date.timeIntervalSince(previous) < pairLimit {
                last = event.date
                continue
            }
            if let start = groupStart { result.append(Change(date: start, text: title, fromTrio: false)) }
            groupStart = event.date
            last = event.date
        }
        if let start = groupStart { result.append(Change(date: start, text: title, fromTrio: false)) }
        return result.sorted { $0.date < $1.date }
    }

    /// The pump suspends without those that are a basal rate change.
    static func withoutBasalChanges(
        _ suspensions: [DateInterval],
        notes: [(date: Date, note: String)],
        now: Date
    ) -> [DateInterval] {
        let dates = pumpNoteDates(notes: notes, now: now)
        return suspensions.filter { !dates.contains($0.start) }
    }

    private static func nearTrioNote(_ date: Date, _ trioDates: [Date]) -> Bool {
        trioDates.contains {
            date >= $0.addingTimeInterval(-noteWindowBefore) && date <= $0.addingTimeInterval(noteWindowAfter)
        }
    }
}

/// Fork (libre-1min-display): texts of the grey dots on the main chart.
enum GreyDot {
    /// Readable title for a Nightscout note.
    static func title(forNote note: String) -> String {
        switch note {
        case PumpSuspension.suspendNote: return "Pump suspended"
        case PumpSuspension.resumeNote: return "Pump resumed"
        default: return note
        }
    }

    /// Pop-up text: title, the BG at that moment (the dot covers the reading)
    /// and the time. `bgText` nil or empty leaves the BG line out.
    static func pillText(title: String, bgText: String?, time: String) -> String {
        var lines = [title]
        if let bgText, !bgText.isEmpty { lines.append("BG \(bgText)") }
        lines.append(time)
        return lines.joined(separator: "\n")
    }
}
