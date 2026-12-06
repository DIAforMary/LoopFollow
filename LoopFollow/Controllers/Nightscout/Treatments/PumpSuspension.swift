// LoopFollow
// PumpSuspension.swift

import Foundation

/// Periods when the pump delivers no basal, from Trio's `PumpSuspend` and `PumpResume` notes.
enum PumpSuspension {
    static let suspendNote = "PumpSuspend"
    static let resumeNote = "PumpResume"

    /// Pairs each suspend with the next resume. A suspend without a resume lasts until the next
    /// temp basal starts, as Trio sets no temp basal while the pump is suspended. Without either it
    /// is still ongoing and ends at `.distantFuture`.
    static func intervals(notes: [(date: Date, note: String)], tempBasalStarts: [Date]) -> [DateInterval] {
        let events = notes
            .filter { $0.note == suspendNote || $0.note == resumeNote }
            .sorted { $0.date < $1.date }
        let tempStarts = tempBasalStarts.sorted()

        var result: [DateInterval] = []
        var suspendStart: Date?

        func close(at resume: Date?) {
            guard let start = suspendStart else { return }
            let nextTemp = tempStarts.first { $0 > start }
            let end = [resume, nextTemp].compactMap { $0 }.min() ?? .distantFuture
            if end > start {
                result.append(DateInterval(start: start, end: end))
            }
            suspendStart = nil
        }

        for event in events {
            if event.note == suspendNote {
                if let start = suspendStart, let nextTemp = tempStarts.first(where: { $0 > start }), nextTemp <= event.date {
                    close(at: nil)
                }
                if suspendStart == nil {
                    suspendStart = event.date
                }
            } else {
                close(at: event.date)
            }
        }
        close(at: nil)
        return result
    }

    /// Fork (libre-1min-display): a pump suspend shorter than this, without a
    /// Trio insulin suspend note, is the pump changing its basal program (basal
    /// rate settings, temp basal), not an insulin suspend: no red bar, no red
    /// band and no grey dots for it.
    static let briefLimit: TimeInterval = 3 * 60

    /// Dates of `PumpSuspend`/`PumpResume` notes that belong to such a brief
    /// suspend and are not drawn as dots: a suspend followed by a resume within
    /// `briefLimit`, and a suspend without a resume yet that is younger than
    /// `briefLimit` (its resume usually arrives a moment later).
    static func briefNoteDates(notes: [(date: Date, note: String)], now: Date) -> Set<Date> {
        let events = notes
            .filter { $0.note == suspendNote || $0.note == resumeNote }
            .sorted { $0.date < $1.date }
        var hidden = Set<Date>()
        var pendingSuspend: Date?
        for event in events {
            if event.note == suspendNote {
                if pendingSuspend == nil { pendingSuspend = event.date }
            } else if let start = pendingSuspend {
                if event.date.timeIntervalSince(start) < briefLimit {
                    hidden.insert(start)
                    hidden.insert(event.date)
                }
                pendingSuspend = nil
            }
        }
        if let start = pendingSuspend, now.timeIntervalSince(start) < briefLimit {
            hidden.insert(start)
        }
        return hidden
    }

    /// `true` for a suspend that is only the pump changing its basal program:
    /// ended within `briefLimit`, or still ongoing but younger than that.
    static func isBrief(_ interval: DateInterval, now: Date) -> Bool {
        if interval.end > now { return now.timeIntervalSince(interval.start) < briefLimit }
        return interval.duration < briefLimit
    }

    /// Fork (libre-1min-display): `true` while a suspend is still ongoing (no resume
    /// and no later temp basal yet).
    static func isSuspended(_ intervals: [DateInterval], now: Date) -> Bool {
        intervals.contains { $0.start <= now.addingTimeInterval(60) && $0.end > now }
    }

    /// The basal steps with the rate set to 0 inside the intervals. Each point's rate holds until
    /// the next point, as the chart draws them.
    static func applying(_ intervals: [DateInterval], to basal: [MainViewController.basalGraphStruct]) -> [MainViewController.basalGraphStruct] {
        guard !intervals.isEmpty else { return basal }
        let points = basal.sorted { $0.date < $1.date }
        let suspensions = intervals.sorted { $0.start < $1.start }
        var result: [MainViewController.basalGraphStruct] = []

        for (index, point) in points.enumerated() where index + 1 < points.count {
            let end = points[index + 1].date
            guard end > point.date else { continue }

            var cursor = point.date
            for suspension in suspensions {
                let suspendStart = max(suspension.start.timeIntervalSince1970, cursor)
                let suspendEnd = min(suspension.end.timeIntervalSince1970, end)
                guard suspendStart < suspendEnd else { continue }
                if cursor < suspendStart {
                    result.append(.init(basalRate: point.basalRate, date: cursor))
                    result.append(.init(basalRate: point.basalRate, date: suspendStart))
                }
                result.append(.init(basalRate: 0, date: suspendStart))
                result.append(.init(basalRate: 0, date: suspendEnd))
                cursor = suspendEnd
            }
            if cursor < end {
                result.append(.init(basalRate: point.basalRate, date: cursor))
                result.append(.init(basalRate: point.basalRate, date: end))
            }
        }
        if let last = points.last {
            let lastDate = Date(timeIntervalSince1970: last.date)
            let suspended = suspensions.contains { $0.start <= lastDate && lastDate < $0.end }
            result.append(.init(basalRate: suspended ? 0 : last.basalRate, date: last.date))
        }
        return result
    }
}
