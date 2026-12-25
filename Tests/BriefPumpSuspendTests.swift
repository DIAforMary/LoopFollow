// LoopFollow
// BriefPumpSuspendTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display, 6 Dec 2026): changing the basal rate settings or
/// setting a temp basal makes the pump suspend and resume within seconds. With
/// no insulin suspend running, that must not show a grey dot or a red
/// "Manual insulin suspend" bar/band. Real suspends keep working as before.
struct BriefPumpSuspendTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    private func note(_ text: String, _ minutes: Double) -> (date: Date, note: String) { (at(minutes), text) }

    // MARK: Grey dots

    @Test("Basal change: suspend + resume within seconds → both dots hidden")
    func basalChangeDotsHidden() {
        let notes = [note("PumpSuspend", 10), note("PumpResume", 10.2)]
        let hidden = PumpSuspension.briefNoteDates(notes: notes, now: at(30))
        #expect(hidden == [at(10), at(10.2)])
    }

    @Test("Resume not uploaded yet: the fresh suspend dot is hidden for up to 3 min")
    func pendingSuspendHidden() {
        let notes = [note("PumpSuspend", 10)]
        #expect(PumpSuspension.briefNoteDates(notes: notes, now: at(11)) == [at(10)])
        // Still suspended after 3 min: a real suspend, the dot shows.
        #expect(PumpSuspension.briefNoteDates(notes: notes, now: at(13.5)).isEmpty)
    }

    @Test("A real suspend (longer than 3 min) keeps its dots")
    func realSuspendDotsShown() {
        let notes = [note("PumpSuspend", 10), note("PumpResume", 25)]
        #expect(PumpSuspension.briefNoteDates(notes: notes, now: at(30)).isEmpty)
    }

    @Test("Several basal changes and one real suspend: only the brief ones are hidden")
    func mixed() {
        let notes = [
            note("PumpSuspend", 0), note("PumpResume", 0.1),
            note("PumpSuspend", 20), note("PumpResume", 50),
            note("PumpSuspend", 60), note("PumpResume", 61),
        ]
        let hidden = PumpSuspension.briefNoteDates(notes: notes, now: at(90))
        #expect(hidden == [at(0), at(0.1), at(60), at(61)])
    }

    @Test("Other notes are never affected")
    func otherNotes() {
        let notes = [note("Insulin suspend started (in Trio): 30 min, until 14:35", 0), note("Site change", 1)]
        #expect(PumpSuspension.briefNoteDates(notes: notes, now: at(5)).isEmpty)
    }

    // MARK: Red bar and band

    @Test("Basal change with no insulin suspend: no red bar while the pump is briefly suspended")
    func noBarDuringBasalChange() {
        let notes = [note("PumpSuspend", 10)]
        let pump = PumpSuspension.intervals(notes: notes, tempBasalStarts: [])
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: pump, now: at(10.5)) == nil)
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: pump, now: at(12)) == nil)
    }

    @Test("Basal change with no insulin suspend: no red band in the chart")
    func noBandForBasalChange() {
        let notes = [note("PumpSuspend", 10), note("PumpResume", 10.2)]
        let pump = PumpSuspension.intervals(notes: notes, tempBasalStarts: [])
        #expect(ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: pump, autoIntervals: [], now: at(30)).isEmpty)
        // Ended by the next temp basal a moment later: also brief.
        let byTemp = PumpSuspension.intervals(notes: [note("PumpSuspend", 40)], tempBasalStarts: [at(40.5)])
        #expect(ManualInsulinSuspend.bands(notes: [], pumpSuspensions: byTemp, autoIntervals: [], now: at(60)).isEmpty)
    }

    @Test("Suspended in the pump menu for real: red bar after 3 min, band kept")
    func realPumpMenuSuspend() {
        let notes = [note("PumpSuspend", 10)]
        let pump = PumpSuspension.intervals(notes: notes, tempBasalStarts: [])
        let running = ManualInsulinSuspend.active(notes: notes, pumpSuspensions: pump, now: at(14))
        #expect(running == ManualInsulinSuspend.Interval(start: at(10), end: nil))
        let ended = PumpSuspension.intervals(notes: notes + [note("PumpResume", 30)], tempBasalStarts: [])
        let bands = ManualInsulinSuspend.bands(notes: [], pumpSuspensions: ended, autoIntervals: [], now: at(40))
        #expect(bands.count == 1)
        #expect(bands[0].start == at(10))
        #expect(bands[0].end == at(30))
    }

    @Test("Trio's manual suspend: bar from the start, even in its first 3 min")
    func trioManualSuspendUnchanged() {
        let notes = [note("Insulin suspend started (in Trio): 15 min, until 10:25", 10), note("PumpSuspend", 10.1)]
        let pump = PumpSuspension.intervals(notes: notes, tempBasalStarts: [])
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: pump, now: at(10.5)) != nil)
        #expect(ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: pump, autoIntervals: [], now: at(11)).count == 1)
    }

    @Test("Brief rule: ended < 3 min or ongoing < 3 min") func briefRule() {
        let now = at(100)
        #expect(PumpSuspension.isBrief(DateInterval(start: at(10), end: at(12)), now: now))
        #expect(!PumpSuspension.isBrief(DateInterval(start: at(10), end: at(13)), now: now))
        #expect(PumpSuspension.isBrief(DateInterval(start: at(99), end: .distantFuture), now: now))
        #expect(!PumpSuspension.isBrief(DateInterval(start: at(96), end: .distantFuture), now: now))
    }
}
