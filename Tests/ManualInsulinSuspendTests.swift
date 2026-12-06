// LoopFollow
// ManualInsulinSuspendTests.swift

import Foundation
@testable import LoopFollow
import Testing

/// Fork (libre-1min-display): red "Manual insulin suspend" bar and chart band.
struct ManualInsulinSuspendTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    private func at(_ minutes: Double) -> Date {
        t0.addingTimeInterval(minutes * 60)
    }

    private func note(_ text: String, _ minutes: Double) -> (date: Date, note: String) {
        (at(minutes), text)
    }

    // MARK: Running suspend (main-screen bar)

    @Test("A manual suspend from Trio shows the bar until its planned end")
    func activeFromTrioNote() {
        let notes = [note("Insulin suspend started (in Trio): 30 min, until 14:35", 0)]
        let running = ManualInsulinSuspend.active(notes: notes, pumpSuspensions: [], now: at(10))
        #expect(running == ManualInsulinSuspend.Interval(start: at(0), end: at(30)))
        // 2 min grace after the end, then gone.
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: [], now: at(31)) != nil)
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: [], now: at(33)) == nil)
    }

    @Test("Ended, resumed or replaced by an automatic suspend: no manual bar")
    func activeCleared() {
        let start = note("Insulin suspend started (remote): 30 min, until 14:35", 0)
        for end in [
            note("Insulin suspend ended (ended early (remote)): insulin delivery resumed", 5),
            note("PumpResume", 5),
            note("Automatic insulin suspend started: 76 mg/dL – until glucose ≥ 80 mg/dL", 5),
        ] {
            #expect(ManualInsulinSuspend.active(notes: [start, end], pumpSuspensions: [], now: at(10)) == nil)
        }
    }

    @Test("A changed suspend keeps its start and gets the new end") func changed() {
        let notes = [
            note("Insulin suspend started (in Trio): 30 min, until 14:35", 0),
            note("Insulin suspend changed (in Trio): 45 min, until 15:00", 10),
        ]
        #expect(ManualInsulinSuspend.active(notes: notes, pumpSuspensions: [], now: at(20))
            == ManualInsulinSuspend.Interval(start: at(0), end: at(55)))
    }

    // MARK: Chart bands

    @Test("Chart: one band per manual suspend, ending at its end note or planned end")
    func bands() {
        let notes = [
            note("Insulin suspend started (in Trio): 30 min, until 10:30", 0),
            note("Insulin suspend ended (ended early (in Trio)): insulin delivery resumed", 12),
            note("Insulin suspend started (remote): 15 min, until 11:15", 60),
        ]
        let bands = ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: [], autoIntervals: [], now: at(120))
        #expect(bands.count == 2)
        #expect(bands[0].start == at(0))
        #expect(bands[0].end == at(12))
        #expect(bands[0].reason == "30 min, until 10:30 (in Trio)")
        #expect(bands[1].start == at(60))
        #expect(bands[1].end == at(75))
    }

    @Test("Chart: a running manual suspend has an open band") func runningBand() {
        let notes = [note("Insulin suspend started (in Trio): 30 min, until 10:30", 0)]
        let bands = ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: [], autoIntervals: [], now: at(10))
        #expect(bands.count == 1)
        #expect(bands[0].end == nil)
    }

    @Test("Chart: a suspend in the pump menu (no Trio note) also gets a band")
    func pumpMenuBand() {
        let pump = [DateInterval(start: at(0), end: at(20))]
        let bands = ManualInsulinSuspend.bands(notes: [], pumpSuspensions: pump, autoIntervals: [], now: at(60))
        #expect(bands.count == 1)
        #expect(bands[0].reason == "suspended on the pump")
        #expect(bands[0].end == at(20))
    }

    @Test("Chart: the pump's own suspend entries of Trio's suspends are not drawn twice")
    func noDoubleBands() {
        let notes = [note("Insulin suspend started (in Trio): 30 min, until 10:30", 0)]
        // Trio's manual suspend, seen again in the pump history.
        let pump = [DateInterval(start: at(1), end: at(30))]
        let manual = ManualInsulinSuspend.bands(notes: notes, pumpSuspensions: pump, autoIntervals: [], now: at(60))
        #expect(manual.count == 1)
        // An automatic suspend, seen in the pump history: no manual band.
        let auto = [AutoInsulinSuspend.Interval(start: at(100), end: at(130), reason: "76 mg/dL")]
        let pumpAuto = [DateInterval(start: at(101), end: at(130))]
        #expect(ManualInsulinSuspend.bands(notes: [], pumpSuspensions: pumpAuto, autoIntervals: auto, now: at(140)).isEmpty)
    }
}
